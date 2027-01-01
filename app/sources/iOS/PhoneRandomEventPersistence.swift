import Foundation
import IronroadCore

struct PhoneRandomEventDocument: Codable, Sendable, Equatable {
    struct Presentation: Codable, Sendable, Equatable {
        var stage: String = "arrival"
        var bestMetres: Int = 0
        /// What was visible in Challenges. Neither receipt advances the encounter.
        var sawArrival: Bool?
        var sawReward: Bool?
        var returnDestination: String?
        var returnDestinationRecorded: Bool?
        /// Passed over on a first ever read. Never shown, so never reported as seen.
        var skipped: Bool?
    }

    struct Proof: Codable, Sendable, Equatable {
        let eventID: Int64
        let body: Data
        let request: RandomEventCompletionRequest
        /// Whose visit it is. Absent for the Roadwarden's, as in every document
        /// saved before he had company.
        let visitorID: RandomEventVisitorID?

        init(eventID: Int64, request: RandomEventCompletionRequest,
             visitorID: RandomEventVisitorID = .roadwarden) throws {
            self.eventID = eventID
            self.visitorID = visitorID == .roadwarden ? nil : visitorID
            body = try APIJSONCoding.encode(request)
            self.request = try APIJSONCoding.decode(RandomEventCompletionRequest.self, from: body)
        }
    }

    struct RejectedProof: Codable, Sendable, Equatable {
        let proof: Proof
        let statusCode: Int
        let rejectedAt: Date
    }

    /// Optional for documents saved before rejected-proof receipts existed.
    var rejectedProofs: [String: RejectedProof]?
    /// Departure dates, scoped by the same account file; absent in old documents.
    var seenFarewells: [String: Date]?
    /// This device's cardio was on while it had the Roadwarden, so turning it
    /// off here may send him away. Absent in documents saved before 27 Dec 2026.
    var hasRoadwarden: Bool?
    /// The same for each of the other visitors that this device can judge.
    var declaredVisitors: Set<RandomEventVisitorID>?
    var schemaVersion = 1
    var cachedPayload: RandomEventsPayload?
    var cachedAt: Date?
    var dismissedSmithID: String?
    var seenSmithOfferID: String?
    /// Closing the farewell is separate from hiding the shortcut while he is visiting.
    var seenSmithFarewellID: String?
    var presentations: [String: Presentation] = [:]
    var proofs: [String: Proof] = [:]

    static func rejectionKey(eventID: Int64, awardID: String) -> String { "\(eventID):\(awardID)" }

    func validated() throws -> Self {
        let stages: Set<String> = ["arrival", "challenge", "board", "stamp", "casket", "opening", "lamp", "cosmetic", "farewell", "finished"]
        guard schemaVersion == 1, presentations.count <= 10_000, proofs.count <= 100,
              presentations.allSatisfy({ Int64($0.key) != nil && stages.contains($0.value.stage) && $0.value.bestMetres >= 0 })
        else { throw PhoneRandomEventPersistenceError.invalidDocument }
        let farewells = seenFarewells ?? [:]
        guard farewells.count <= 64, farewells.allSatisfy({
            (Int64($0.key) ?? 0) > 0 && $0.value.timeIntervalSince1970.isFinite
        }) else { throw PhoneRandomEventPersistenceError.invalidDocument }
        let rejected = rejectedProofs ?? [:]
        guard rejected.count <= 10_000 else { throw PhoneRandomEventPersistenceError.invalidDocument }
        for (key, receipt) in rejected {
            guard key == Self.rejectionKey(eventID: receipt.proof.eventID, awardID: receipt.proof.request.awardID),
                  [400, 404, 409].contains(receipt.statusCode), receipt.rejectedAt.timeIntervalSince1970.isFinite
            else { throw PhoneRandomEventPersistenceError.invalidDocument }
        }
        let allProofs = Array(proofs.map { ($0.key, $0.value) })
            + rejected.values.map { (String($0.proof.eventID), $0.proof) }
        for (id, proof) in allProofs {
            guard String(proof.eventID) == id, proof.body.count <= 4_096,
                  try APIJSONCoding.decode(RandomEventCompletionRequest.self, from: proof.body) == proof.request,
                  let object = try JSONSerialization.jsonObject(with: proof.body) as? [String: Any],
                  Set(object.keys) == ["awardID", "startedAt", "endedAt", "formulaVersion", "satisfied"]
            else { throw PhoneRandomEventPersistenceError.invalidDocument }
        }
        return self
    }
}

enum PhoneRandomEventPersistenceError: Error { case invalidDocument, inactiveScope }

/// One atomic protected file per server/account. Reward grants remain entirely
/// server-owned; this file remembers proof retries and which animation was seen.
actor PhoneRandomEventPersistence {
    private let rootOverride: URL?
    init(rootOverride: URL? = nil) { self.rootOverride = rootOverride }

    func load(scope: String) throws -> PhoneRandomEventDocument {
        let url = try fileURL(scope: scope)
        guard FileManager.default.fileExists(atPath: url.path) else { return .init() }
        // I/O failures (including locked protected files) must never be replaced
        // by an empty outbox. Preserve corrupt bytes for diagnosis as well.
        return try JSONDecoder().decode(PhoneRandomEventDocument.self, from: Data(contentsOf: url)).validated()
    }

    func save(_ document: PhoneRandomEventDocument, scope: String) throws {
        _ = try document.validated()
        let url = try fileURL(scope: scope)
        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(document).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func fileURL(scope: String) throws -> URL {
        let root = try rootOverride ?? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return root.appendingPathComponent("Ironroad/RandomEvents", isDirectory: true)
            .appendingPathComponent("events-\(RecoveryEnergyPersistence.scopeToken(scope)).json")
    }
}
