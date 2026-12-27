import Combine
import CryptoKit
import Foundation
import IronroadCore

/// Each account has one atomic document. A checksum detects damaged intent
/// bodies; neither connection addresses nor credentials are stored.
struct LampSpendIntentStorage {
    let directory: URL
    private let write: (Data, URL) throws -> Void
    private struct Document: Codable {
        let version: Int
        let scopeDigest: String
        let request: LampSpendRequest?
        let requestDigest: String?
    }

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Ironroad/LampRecovery", isDirectory: true),
         write: @escaping (Data, URL) throws -> Void = {
             try $0.write(to: $1, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
         }) {
        self.directory = directory
        self.write = write
    }

    func fileURL(scope: String) -> URL { directory.appendingPathComponent(Self.digest(Data(scope.utf8)) + ".json") }

    func load(_ scope: String) throws -> LampSpendRequest? {
        let url = fileURL(scope: scope)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let bytes = try Data(contentsOf: url)
        guard bytes.count <= 16_384 else { throw SkillsAPIError.malformedResponse }
        let document = try JSONDecoder().decode(Document.self, from: bytes)
        guard document.version == 1, document.scopeDigest == Self.digest(Data(scope.utf8)),
              document.requestDigest == (try document.request.map { Self.digest(try APIJSONCoding.encode($0)) }) else {
            throw SkillsAPIError.malformedResponse
        }
        if let request = document.request { try Self.validate(request) }
        return document.request
    }

    func save(_ request: LampSpendRequest?, _ scope: String) throws {
        guard scope != "unconfigured" else { throw SkillsAPIError.notConfigured }
        if let request { try Self.validate(request) }
        let document = Document(version: 1, scopeDigest: Self.digest(Data(scope.utf8)), request: request,
            requestDigest: try request.map { Self.digest(try APIJSONCoding.encode($0)) })
        let bytes = try JSONEncoder().encode(document)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(bytes, fileURL(scope: scope))
    }

    private static func validate(_ request: LampSpendRequest) throws {
        guard LampSpendConstants.isValidRequestID(request.requestID),
              LampGrade(itemID: ItemID(rawValue: request.itemID)) != nil,
              (1...LampSpendConstants.maximumQuantity).contains(request.quantity) else {
            throw SkillsAPIError.malformedResponse
        }
    }
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// One unresolved intent blocks further spends until its original request is
/// reconciled. Persistence succeeds before transport, never after it starts.
@MainActor
final class PhoneLampSpendBook: ObservableObject {
    typealias Send = @MainActor (URL, String, String, LampSpendRequest) async throws -> LampSpendResponse
    @Published private var storedRequest: LampSpendRequest?
    @Published private var storedError: String?
    @Published private var storedResult: String?
    @Published private var storedOutcome: LampRitualOutcome?
    @Published private var storedResponse: LampSpendResponse?
    @Published private var storedFailure: LampRitualFailure?
    @Published private var storageBlocked = false
    @Published private(set) var isSpending = false
    private let settings: ConnectionSettings
    private let storage: LampSpendIntentStorage
    private let send: Send
    private let feedback: CelebrationFeedbackPlaying
    private var identity: ReadRequestIdentity?
    private var activeToken: UUID?
    private var observations: Set<AnyCancellable> = []

    private var isCurrent: Bool { identity == .current(settings) && settings.configuration != nil }
    var pendingRequest: LampSpendRequest? { isCurrent ? storedRequest : nil }
    var errorMessage: String? { isCurrent ? storedError : nil }
    var resultMessage: String? { isCurrent ? storedResult : nil }
    var lastOutcome: LampRitualOutcome? { isCurrent ? storedOutcome : nil }
    var lastFailure: LampRitualFailure? { isCurrent ? storedFailure : nil }
    var isStorageBlocked: Bool { isCurrent && storageBlocked }
    var needsRecovery: Bool { pendingRequest != nil || isStorageBlocked }
    var canStartNewSpend: Bool { isCurrent && !storageBlocked && storedRequest == nil && !isSpending }

    init(settings: ConnectionSettings, storage: LampSpendIntentStorage = .init(),
         send: @escaping Send = { url, read, write, request in
             try await SkillsAPIClient(baseURL: url, readKey: read, appWriteKey: write).spendLamps(request)
         },
         feedback: CelebrationFeedbackPlaying = CelebrationFeedback.shared) {
        self.feedback = feedback
        self.settings = settings
        self.storage = storage
        self.send = send
        synchronize()
        settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.synchronize(version: version)
        }.store(in: &observations)
        settings.objectWillChange.sink { [weak self] in
            Task { @MainActor [weak self] in self?.synchronize() }
        }.store(in: &observations)
    }

    func reload() {
        synchronize()
        guard !isSpending else { return }
        synchronize(force: true)
    }

    private func synchronize(version: Int? = nil, force: Bool = false) {
        let current = ReadRequestIdentity.current(settings, version: version)
        guard force || identity != current else { return }
        identity = current
        activeToken = nil
        isSpending = false
        storedRequest = nil
        storedError = nil
        storedResult = nil
        storedOutcome = nil
        storedResponse = nil
        storedFailure = nil
        storageBlocked = false
        guard settings.configuration != nil else { return }
        do { storedRequest = try storage.load(current.scope) }
        catch { blockStorage() }
    }

    private func blockStorage() {
        storageBlocked = true
        storedError = LampRitualCopy.recoveryBlocked
        storedFailure = .recoveryBlocked
    }

    /// True only when the call passed its guards and attempted the spend. Read
    /// `lastOutcome` and `lastFailure` only after a true return; a refused call
    /// leaves whatever the screen is already showing.
    @discardableResult
    func spend(grade: LampGrade, skill: Skill, quantity: Int,
               requestID: String = LampSpendPendingRequests.newRequestID(), relayed: Bool = false) async -> Bool {
        synchronize()
        guard canStartNewSpend, !Task.isCancelled, let identity else { return false }
        storedError = nil
        storedResult = nil
        storedOutcome = nil
        storedResponse = nil
        storedFailure = nil
        guard validWriteConnection != nil else {
            storedError = LampSpendPresentation.failureWriteKey
            storedFailure = .writeKeyMissing
            return true
        }
        let request = LampSpendRequest(requestID: requestID,
            itemID: grade.itemID.rawValue, skill: skill, quantity: quantity)
        do {
            try storage.save(request, identity.scope)
            storedRequest = request
        } catch { blockStorage(); return true }
        await perform(request, identity: identity, relayed: relayed)
        return true
    }

    /// A Watch's rub, spent here because the write key never leaves the
    /// iPhone. `notAccepted` only when nothing was sent; a retried operation
    /// resumes its own pending request; anyone else's pending request makes
    /// the Watch wait.
    func relay(_ request: LampRelayRequest) async -> LampRelayReply {
        synchronize()
        guard let identity, isCurrent, request.isValid(expectedScope: identity.scope),
              let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)) else { return .notAccepted(.connectionChanged) }
        let entry = identity
        let requestID = request.serverRequestID
        if let pending = storedRequest {
            guard pending.requestID == requestID else { return .notAccepted(.busy) }
            guard await retry(relayed: true) else { return .pending }
            guard self.identity == entry else { return .pending }
        } else {
            if storageBlocked { return .notAccepted(.recoveryBlocked) }
            if isSpending { return .notAccepted(.busy) }
            guard await spend(grade: grade, skill: request.skill, quantity: 1, requestID: requestID, relayed: true) else {
                return .notAccepted(.busy)
            }
            guard self.identity == entry else { return .pending }
        }
        if let response = storedResponse, response.requestID == requestID { return .confirmed(response) }
        switch storedFailure {
        case .refused: return .refused
        case .writeKeyMissing: return .notAccepted(.writeNotConfigured)
        case .recoveryBlocked where storedRequest?.requestID != requestID: return .notAccepted(.recoveryBlocked)
        default: return .pending
        }
    }

    /// True only when the call passed its guards and re-sent the pending request.
    @discardableResult
    func retry(relayed: Bool = false) async -> Bool {
        synchronize()
        guard !isSpending, !storageBlocked, let request = pendingRequest, let identity else { return false }
        await perform(request, identity: identity, relayed: relayed)
        return true
    }

    private var validWriteConnection: (url: URL, read: String, write: String)? {
        guard let read = settings.configuration, let write = settings.writeConfiguration,
              read.url == write.url else { return nil }
        return (read.url, read.key, write.key)
    }

    /// `relayed` marks a Watch's rub: the Watch plays its own success tap, and
    /// the iPhone may be in a pocket, so it stays still.
    private func perform(_ request: LampSpendRequest, identity: ReadRequestIdentity, relayed: Bool = false) async {
        guard let connection = validWriteConnection else {
            storedError = LampRitualCopy.checkNeedsWriteKey
            storedResult = nil
            storedOutcome = nil
            storedResponse = nil
            storedFailure = .checkNeedsWriteKey
            return
        }
        let token = UUID()
        activeToken = token
        isSpending = true
        storedError = nil
        storedResult = nil
        storedOutcome = nil
        storedResponse = nil
        storedFailure = nil
        defer { if activeToken == token { isSpending = false } }
        do {
            let response = try await send(connection.url, connection.read, connection.write, request)
            guard accepts(token, identity: identity) else { return }
            try Self.validate(response, request: request)
            guard settle(identity.scope) else { return }
            storedResult = LampSpendPresentation.resultMessage(response)
            storedOutcome = LampRitualOutcome(response: response)
            storedResponse = response
            // A replayed answer confirms a rub the player already felt (or
            // whose reply was lost); it is not a new reward.
            if !relayed, !response.duplicate, let grade = LampGrade(itemID: ItemID(rawValue: response.itemID)) {
                feedback.celebrate(CelebrationSize.forLamp(grade))
            }
        } catch is LampSpendRefusal {
            guard accepts(token, identity: identity), settle(identity.scope) else { return }
            storedError = LampSpendPresentation.failureNotApplied
            storedFailure = .refused
        } catch {
            guard accepts(token, identity: identity) else { return }
            storedError = LampRitualCopy.unconfirmed
            storedFailure = .unconfirmed
        }
    }

    private func accepts(_ token: UUID, identity: ReadRequestIdentity) -> Bool {
        activeToken == token && self.identity == identity && identity == .current(settings)
    }

    private func settle(_ scope: String) -> Bool {
        do {
            try storage.save(nil, scope)
            storedRequest = nil
            storageBlocked = false
            return true
        } catch { blockStorage(); return false }
    }

    private static func validate(_ response: LampSpendResponse, request: LampSpendRequest) throws {
        guard response.requestID == request.requestID, response.itemID == request.itemID,
              response.skill == request.skill, response.quantity == request.quantity,
              response.xpByLamp.count == request.quantity,
              response.xpByLamp.allSatisfy({ (0...(Int.max / request.quantity)).contains($0) }),
              response.xp == response.xpByLamp.reduce(0, +),
              (1...99).contains(response.levelBefore), (response.levelBefore...99).contains(response.levelAfter) else {
            throw SkillsAPIError.malformedResponse
        }
        _ = try BagInventoryProjection.rows(response.bag)
    }

    #if DEBUG
    private final class ReviewReplies { var lostOne = false; var stored: [String: LampSpendResponse] = [:] }

    static func review(settings: ConnectionSettings) -> PhoneLampSpendBook {
        settings.serverURLString = "https://lamp-review.invalid"
        settings.readKey = "review-read"
        settings.appWriteKey = "review-write"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lamp-review-\(UUID().uuidString)")
        let losesFirstReply = ProcessInfo.processInfo.environment["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY"] == "1"
            || ProcessInfo.processInfo.arguments.contains("--ironroad-lamp-review-loses-reply")
        // Long enough to see the light go out before the answer comes.
        let replyTakes: Duration = ProcessInfo.processInfo.arguments.contains("--ironroad-lamp-review-slow-reply")
            ? .seconds(30) : .milliseconds(250)
        let replies = ReviewReplies()
        return PhoneLampSpendBook(settings: settings, storage: .init(directory: directory)) { _, _, _, request in
            // About a real server's round trip, so the review shows the rub as players will see it.
            try await Task.sleep(for: replyTakes)
            // The real server answers a repeated request ID with the stored reply flagged duplicate.
            if let stored = replies.stored[request.requestID] {
                return LampSpendResponse(requestID: stored.requestID, itemID: stored.itemID, skill: stored.skill,
                    quantity: stored.quantity, xpByLamp: stored.xpByLamp, levelBefore: stored.levelBefore,
                    levelAfter: stored.levelAfter, bag: stored.bag, duplicate: true)
            }
            // Priced by the lamp rule from the review grid's own levels, so the reply agrees with
            // the gain the drawer previewed, and then awarded so the next read shows it.
            let server = LampRitualReviewServer.shared
            let total = PreviewSkillState.lampRitualReviewSkills(awarded: server.awarded)
                .first { $0.skill == request.skill }?.totalXP ?? 0
            guard let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)),
                  case .success(let outcome) = LampSpend.spend(grade: grade, quantity: request.quantity,
                                                               atTotalXP: total, rules: .default) else {
                throw SkillsAPIError.malformedResponse
            }
            let reply = LampSpendResponse(requestID: request.requestID, itemID: request.itemID, skill: request.skill,
                quantity: request.quantity, xpByLamp: outcome.lamps.map(\.xp),
                levelBefore: outcome.levelBefore, levelAfter: outcome.levelAfter,
                bag: .init(stacks: [], worn: [], coins: 0), duplicate: false)
            replies.stored[request.requestID] = reply
            server.spend(request.quantity, of: ItemID(rawValue: request.itemID), awarding: outcome.xp, to: request.skill)
            // A lost reply: the spend landed on the server but the phone never heard.
            if losesFirstReply, !replies.lostOne { replies.lostOne = true; throw SkillsAPIError.transport }
            return reply
        }
    }
    #endif
}
