import Combine
import CryptoKit
import Foundation
import IronroadCore

/// The merchant's stall for one account: what the server offers, and the one
/// trade that may be waiting for an answer. Every price, count and refusal is
/// the server's. Nothing is sent without a tap, a saved trade included.
@MainActor
final class PhoneShopStore: ObservableObject {
    typealias FetchShop = @Sendable (URL, _ readKey: String) async throws -> ShopPayload
    typealias SendTrade = @Sendable (URL, _ readKey: String, _ writeKey: String, ShopTrade) async throws -> ShopReply

    @Published private var storedShop: ShopPayload?
    @Published private var storedPending: ShopTrade?
    @Published private(set) var isLoading = false
    @Published private(set) var isTrading = false
    @Published private(set) var couldNotRead = false
    /// What the last trade came to.
    @Published private(set) var notice: String?

    var shop: ShopPayload? { scope == settings.accountScope ? storedShop : nil }
    /// A trade whose answer never came. The stall can be reached for as long as
    /// there is one, even after the shop has shut.
    var pending: ShopTrade? { scope == settings.accountScope ? storedPending : nil }

    private let settings: ConnectionSettings
    private let directory: URL
    private let fetchShop: FetchShop
    private let sendTrade: SendTrade
    private var scope: String?
    private var generation = 0
    private var active = true
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, directory: URL = ShopTradeFile.folder, fetchShop: FetchShop? = nil, sendTrade: SendTrade? = nil) {
        self.settings = settings
        self.directory = directory
        self.fetchShop = fetchShop ?? { url, key in try await SkillsAPIClient(baseURL: url, readKey: key).shop() }
        self.sendTrade = sendTrade ?? { url, readKey, writeKey, trade in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey).trade(trade)
        }
        loadScopeIfNeeded()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in self?.loadScopeIfNeeded() }
    }

    func setActive(_ value: Bool) {
        active = value
        if !value { retire() }
    }

    func refresh() async {
        guard active, !isTrading, !Task.isCancelled else { return }
        loadScopeIfNeeded()
        guard let connection = settings.configuration else { return }
        let request = begin()
        isLoading = true
        defer { if generation == request.generation { isLoading = false } }
        do {
            let answer = try await fetchShop(connection.url, connection.key)
            guard isCurrent(request) else { return }
            storedShop = answer
            couldNotRead = false
        } catch {
            guard isCurrent(request) else { return }
            couldNotRead = true
        }
    }

    /// Makes `trade`, or asks again about it when it is the one waiting, then
    /// reads the stall again.
    func trade(_ trade: ShopTrade) async {
        guard active, !isTrading, !Task.isCancelled else { return }
        loadScopeIfNeeded()
        guard let read = settings.configuration, let write = settings.writeConfiguration, write.url == read.url else {
            notice = ShopCopy.needsFullAccess
            return
        }
        // A read already on its way is from before this trade.
        let request = begin(), file = ShopTradeFile(scope: request.scope, directory: directory), send = sendTrade
        isLoading = false
        isTrading = true
        notice = nil
        let outcome = await ShopTrader.send(trade, store: file) { try await send(read.url, read.key, write.key, $0) }
        // Its own account's file says whether it still waits, whoever is looking now.
        if settings.accountScope == request.scope { storedPending = try? file.pendingTrade() }
        if generation == request.generation { isTrading = false }
        guard isCurrent(request) else { return }
        switch outcome {
        case .traded: notice = ShopCopy.traded(trade)
        case .refused(let refusal): notice = ShopCopy.refusal(refusal)
        case .blocked: notice = ShopCopy.blocked
        case .notSaved: notice = ShopCopy.notSaved
        // The trade is on show, with a button to ask again.
        case .unanswered: break
        }
        await refresh()
    }

    /// The player has seen what the last trade came to.
    func forgetNotice() { notice = nil }

    private struct Request {
        let generation: Int
        let scope: String
        let configurationVersion: Int
    }

    private func begin() -> Request {
        generation &+= 1
        return Request(generation: generation, scope: settings.accountScope, configurationVersion: settings.configurationVersion)
    }

    private func isCurrent(_ request: Request) -> Bool {
        active && !Task.isCancelled && request.generation == generation && request.scope == settings.accountScope
            && request.configurationVersion == settings.configurationVersion
    }

    private func retire() {
        generation &+= 1
        isLoading = false
        isTrading = false
    }

    private func loadScopeIfNeeded() {
        let next = settings.accountScope
        guard scope != next else { return }
        retire()
        scope = next
        storedShop = nil
        couldNotRead = false
        notice = nil
        storedPending = try? ShopTradeFile(scope: next, directory: directory).pendingTrade()
    }
}

/// One account's unanswered trade, on disk before it is sent. Neither the
/// server's address nor a key is written: the file is named by a digest of the
/// account's scope, and answers to no other.
struct ShopTradeFile: ShopPendingTradeStore {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ironroad/ShopRecovery", isDirectory: true)
    }

    private struct Document: Codable {
        let scopeDigest: String
        let request: ShopTrade
    }

    private let scopeDigest: String
    private let url: URL

    init(scope: String, directory: URL = folder) {
        scopeDigest = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        url = directory.appendingPathComponent(scopeDigest + ".json")
    }

    /// Throws when the file is there and cannot be read, as before the phone's
    /// first unlock, so that no second trade is sent over the first. A file that
    /// holds no trade can never be answered, so it does not count as one.
    func pendingTrade() throws -> ShopTrade? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let bytes = try Data(contentsOf: url)
        guard let document = try? JSONDecoder().decode(Document.self, from: bytes),
              document.scopeDigest == scopeDigest else { return nil }
        return document.request
    }

    func save(_ trade: ShopTrade?) throws {
        guard let trade else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Document(scopeDigest: scopeDigest, request: trade))
            .write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
