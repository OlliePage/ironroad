import Combine
import Foundation
import IronroadCore

private struct EquipmentDiscoveryAPIErrorBody: Decodable {
    struct Detail: Decodable { let code: String }
    let error: Detail
}

struct EquipmentDiscoveryRelayRequest: Codable, Sendable {
    let findID: String
    let readScope: String
    let action: EquipmentDiscoveryActionRequest

    func isValid(expectedScope: String) -> Bool {
        readScope == expectedScope
            && WorkoutOutcomeIdentifiers.isValidEventID(findID)
            && UUID(uuidString: action.operationID) != nil
    }
}

@MainActor
struct EquipmentDiscoveryOperationPersistence {
    let defaults: UserDefaults?
    static let standard = Self(defaults: .standard)
    static let ephemeral = Self(defaults: nil)

    private func key(scope: String, id: String) -> String { "ironroad.equipmentDiscovery.action.\(scope).\(id)" }

    func load(scope: String, id: String) -> EquipmentDiscoveryActionRequest? {
        guard let data = defaults?.data(forKey: key(scope: scope, id: id)) else { return nil }
        return try? JSONDecoder().decode(EquipmentDiscoveryActionRequest.self, from: data)
    }

    func save(_ action: EquipmentDiscoveryActionRequest?, scope: String, id: String) {
        let key = key(scope: scope, id: id)
        guard let action else { defaults?.removeObject(forKey: key); return }
        guard let data = try? JSONEncoder().encode(action) else { return }
        defaults?.set(data, forKey: key)
    }
}

@MainActor
final class EquipmentDiscoveryNotificationSelection: ObservableObject {
    static let shared = EquipmentDiscoveryNotificationSelection()
    @Published private(set) var findID: String?
    /// The player opened it from its notification. Otherwise it came by itself.
    @Published private(set) var isTapped = false

    @discardableResult
    func receive(_ userInfo: [AnyHashable: Any], categoryIdentifier: String, isTapped: Bool = false) -> Bool {
        let aps = userInfo["aps"] as? [String: Any]
        guard categoryIdentifier == WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue,
              let id = EquipmentDiscoveryNotificationRoute.parse(
                schemaVersion: userInfo["schema_version"] as? Int,
                route: userInfo["route"] as? String,
                category: aps?["category"] as? String,
                eventID: userInfo["event_id"] as? String
              ) else { return false }
        self.isTapped = isTapped
        findID = id
        return true
    }

    func clear() {
        findID = nil
        isTapped = false
    }
}

struct EquipmentDiscoveryAppliedAction: Equatable {
    let findID: String
    let scope: String
    let configurationVersion: Int

    @MainActor
    func matches(_ settings: ConnectionSettings) -> Bool {
        scope == ReadRequestIdentity.current(settings).scope
            && configurationVersion == settings.configurationVersion
    }
}

@MainActor
final class EquipmentDiscoveryChangeSignal: ObservableObject {
    static let shared = EquipmentDiscoveryChangeSignal()
    @Published private(set) var latest: EquipmentDiscoveryAppliedAction?

    func publish(_ action: EquipmentDiscoveryAppliedAction) { latest = action }
}

enum EquipmentDiscoveryClientError: Error, LocalizedError, Equatable {
    case notConfigured, writeNotConfigured, invalidRequest, unauthorized, notFound
    case itemNotOwned, requirementNotMet, broken, staleSlot, operationConflict
    case transport, malformedResponse, server(Int)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Set up the server and read key in Settings."
        case .writeNotConfigured: ConnectionCopy.needsFullAccess(to: "equip or keep this find")
        case .invalidRequest: "The server refused this item action. Refresh and try again."
        case .unauthorized: "The server rejected this connection. Check Settings."
        case .notFound: "This saved find is no longer available."
        case .itemNotOwned: "This item is no longer in your inventory. The find remains in your history."
        case .requirementNotMet: "You do not yet meet this item's wear requirement. It remains in your inventory."
        case .broken: GearWearCopy.broken
        case .staleSlot: "That worn slot changed. Its current item has been refreshed. Choose again."
        case .operationConflict: "This action ID was already used for a different choice. Refresh and choose again."
        case .transport: "Couldn't reach the server. Retry to check the same action."
        case .malformedResponse: "The server returned an unreadable item result. Retry to check the same action."
        case .server(let code): "The server returned HTTP \(code). Retry to check the same action."
        }
    }

    var canRetrySameOperation: Bool {
        switch self {
        case .transport, .malformedResponse, .server: true
        default: false
        }
    }

    /// What an older Watch app is told when it asks the iPhone to act on a find.
    var relayCode: String {
        switch self {
        case .notConfigured: "notConfigured"
        case .writeNotConfigured: "writeNotConfigured"
        case .invalidRequest: "invalidRequest"
        case .unauthorized: "unauthorized"
        case .notFound: "notFound"
        case .itemNotOwned: "itemNotOwned"
        case .requirementNotMet: "requirementNotMet"
        case .broken: "broken"
        case .staleSlot: "staleSlot"
        case .operationConflict: "operationConflict"
        case .transport: "transport"
        case .malformedResponse: "malformedResponse"
        case .server(let code): "server:\(code)"
        }
    }
}

/// A choice sent from the Watch that settled nothing. It is kept, so that the
/// next try asks the server about the same operation.
enum EquipmentDiscoveryUnsettled: Error, Equatable {
    case notSent(WatchNotSent), unanswered

    /// `isRetry`: this choice has been sent before.
    func message(isRetry: Bool) -> String {
        switch self {
        case .notSent(let reason): WatchActionCopy.message(for: reason, isRetry: isRetry)
        case .unanswered: WatchActionCopy.unanswered
        }
    }
}

struct EquipmentDiscoveryClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    let baseURL: URL
    let readKey: String
    let appWriteKey: String?
    let transport: Transport

    init(baseURL: URL, readKey: String, appWriteKey: String? = nil,
         session: URLSession = .shared, transport: Transport? = nil) {
        self.baseURL = baseURL
        self.readKey = readKey
        self.appWriteKey = appWriteKey
        self.transport = transport ?? { try await session.serverData(for: $0) }
    }

    func list(unseen: Bool = false, limit: Int = 100, workoutID: String? = nil) async throws -> EquipmentDiscoveryPage {
        guard (1...100).contains(limit), workoutID?.isEmpty != true else { throw EquipmentDiscoveryClientError.invalidRequest }
        var query = [URLQueryItem(name: "unseen", value: unseen ? "true" : "false"),
                     URLQueryItem(name: "limit", value: String(limit))]
        if let workoutID { query.append(.init(name: "workoutID", value: workoutID)) }
        let result: EquipmentDiscoveryPage = try await send(try request("equipment-discoveries", query: query))
        guard result.items.count <= limit, Set(result.items.map(\.id)).count == result.items.count,
              result.items.allSatisfy(Self.valid) else { throw EquipmentDiscoveryClientError.malformedResponse }
        return result
    }

    func detail(id: String) async throws -> EquipmentDiscoveryPayload {
        guard WorkoutOutcomeIdentifiers.isValidEventID(id) else { throw EquipmentDiscoveryClientError.invalidRequest }
        let result: EquipmentDiscoveryPayload = try await send(try request("equipment-discoveries/\(id)"))
        guard result.id == id, Self.valid(result) else { throw EquipmentDiscoveryClientError.malformedResponse }
        return result
    }

    func action(id: String, request action: EquipmentDiscoveryActionRequest) async throws -> EquipmentDiscoveryPayload {
        guard WorkoutOutcomeIdentifiers.isValidEventID(id), UUID(uuidString: action.operationID) != nil else {
            throw EquipmentDiscoveryClientError.invalidRequest
        }
        guard let appWriteKey, !appWriteKey.isEmpty else { throw EquipmentDiscoveryClientError.writeNotConfigured }
        var request = try self.request("equipment-discoveries/\(id)/action", key: appWriteKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try APIJSONCoding.encode(action)
        let result: EquipmentDiscoveryPayload = try await send(request)
        guard result.id == id, Self.valid(result) else { throw EquipmentDiscoveryClientError.malformedResponse }
        return result
    }

    private func request(_ path: String, query: [URLQueryItem] = [], key override: String? = nil) throws -> URLRequest {
        guard baseURL.scheme?.lowercased() == "https", baseURL.host?.isEmpty == false,
              baseURL.user == nil, baseURL.password == nil,
              baseURL.query == nil, baseURL.fragment == nil else { throw EquipmentDiscoveryClientError.notConfigured }
        let key = override ?? readKey
        guard !key.isEmpty, key.trimmingCharacters(in: .whitespacesAndNewlines) == key else {
            throw EquipmentDiscoveryClientError.notConfigured
        }
        var url = baseURL
        for segment in path.split(separator: "/") { url.appendPathComponent(String(segment)) }
        if !query.isEmpty {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw EquipmentDiscoveryClientError.invalidRequest
            }
            components.queryItems = query
            guard let queryURL = components.url else { throw EquipmentDiscoveryClientError.invalidRequest }
            url = queryURL
        }
        var result = URLRequest(url: url)
        result.cachePolicy = .reloadIgnoringLocalCacheData
        result.timeoutInterval = 15
        result.setValue(key, forHTTPHeaderField: "Authorization")
        result.setValue("application/json", forHTTPHeaderField: "Accept")
        return result
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data: Data
        let response: URLResponse
        do { (data, response) = try await transport(request) }
        catch { throw EquipmentDiscoveryClientError.transport }
        guard data.count <= 2 * 1_024 * 1_024,
              let http = response as? HTTPURLResponse,
              http.url?.scheme?.lowercased() == "https",
              http.url?.host?.lowercased() == baseURL.host?.lowercased(),
              (http.url?.port ?? 443) == (baseURL.port ?? 443) else {
            throw EquipmentDiscoveryClientError.malformedResponse
        }
        guard http.statusCode == 200 else {
            let code = try? JSONDecoder().decode(EquipmentDiscoveryAPIErrorBody.self, from: data).error.code
            switch (http.statusCode, code) {
            case (400, _): throw EquipmentDiscoveryClientError.invalidRequest
            case (401, _), (403, _): throw EquipmentDiscoveryClientError.unauthorized
            case (404, _): throw EquipmentDiscoveryClientError.notFound
            case (409, "item_not_owned"): throw EquipmentDiscoveryClientError.itemNotOwned
            case (409, "requirement_not_met"): throw EquipmentDiscoveryClientError.requirementNotMet
            case (409, "item_broken"): throw EquipmentDiscoveryClientError.broken
            case (409, "stale_slot"): throw EquipmentDiscoveryClientError.staleSlot
            case (409, "operation_conflict"): throw EquipmentDiscoveryClientError.operationConflict
            default: throw EquipmentDiscoveryClientError.server(http.statusCode)
            }
        }
        guard let result = try? APIJSONCoding.decode(T.self, from: data) else {
            throw EquipmentDiscoveryClientError.malformedResponse
        }
        return result
    }

    static func valid(_ find: EquipmentDiscoveryPayload) -> Bool {
        WorkoutOutcomeIdentifiers.isValidEventID(find.id)
            && !find.workoutID.isEmpty
            && EquipmentPilotCatalog.item(find.item.id) != nil
            && find.item.slot != nil
            && find.quantityOwned >= 0
            && (1...4096).contains(find.equipmentStateToken.utf8.count)
            && find.acquiredAt.timeIntervalSince1970.isFinite
            && find.finalizedAt.timeIntervalSince1970.isFinite
            && (find.seenAt?.timeIntervalSince1970.isFinite ?? true)
    }
}

/// A saved find is read-only until an explicit choice. Failed/ambiguous writes
/// retain their UUID so a second tap asks the server about the same operation.
@MainActor
final class EquipmentDiscoveryStore: ObservableObject {
    typealias List = @Sendable (URL, String, Bool, String?) async throws -> EquipmentDiscoveryPage
    typealias Detail = @Sendable (URL, String, String) async throws -> EquipmentDiscoveryPayload
    /// Sends the choice made about one find. Each app has a way of its own.
    typealias Send = @MainActor (String, EquipmentDiscoveryActionRequest) async throws -> EquipmentDiscoveryPayload

    @Published private(set) var items: [EquipmentDiscoveryPayload] = []
    @Published private(set) var selected: EquipmentDiscoveryPayload?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var isActing = false
    /// The last try to read the list failed, or this app does not know what is
    /// in it. An empty one then does not mean that nothing was found.
    @Published private(set) var listCouldNotBeRead = false
    private let settings: ConnectionSettings
    private let listRequest: List
    private let detailRequest: Detail
    private let whyNot: @MainActor () -> EquipmentDiscoveryClientError?
    private let send: Send
    private let operationPersistence: EquipmentDiscoveryOperationPersistence
    private var generation = 0
    private var identity: ReadRequestIdentity?
    private var pending: (id: String, request: EquipmentDiscoveryActionRequest)?
    private var celebratedFindIDs: Set<String> = []

    /// True once per find per app run. A find the player has not yet
    /// decided on can be re-selected many times; only its first reveal gets
    /// a celebration.
    func claimFirstReveal(of id: String) -> Bool {
        celebratedFindIDs.insert(id).inserted
    }

    /// `whyNot` is asked before a choice is made into a request: this device cannot send one now.
    init(settings: ConnectionSettings, list: List? = nil, detail: Detail? = nil,
         operationPersistence: EquipmentDiscoveryOperationPersistence = .standard,
         whyNot: @escaping @MainActor () -> EquipmentDiscoveryClientError? = { nil }, send: @escaping Send) {
        self.settings = settings
        self.operationPersistence = operationPersistence
        listRequest = list ?? { try await EquipmentDiscoveryClient(baseURL: $0, readKey: $1).list(unseen: $2, workoutID: $3) }
        detailRequest = detail ?? { try await EquipmentDiscoveryClient(baseURL: $0, readKey: $1).detail(id: $2) }
        self.whyNot = whyNot
        self.send = send
        identity = ReadRequestIdentity.current(settings)
    }

    func connectionDidChange() {
        let current = ReadRequestIdentity.current(settings)
        guard current != identity else { return }
        generation &+= 1
        identity = current
        items = []
        selected = nil
        pending = nil
        errorMessage = nil
        listCouldNotBeRead = false
        isActing = false
        isLoading = false
    }

    func showList() {
        generation &+= 1
        selected = nil
        pending = nil
        errorMessage = nil
        isActing = false
        isLoading = false
    }

    func refresh(workoutID: String? = nil, unseen: Bool = false) async {
        connectionDidChange()
        guard let configuration = settings.configuration else {
            errorMessage = EquipmentDiscoveryClientError.notConfigured.errorDescription
            listCouldNotBeRead = true
            return
        }
        generation &+= 1
        let owner = generation
        let scope = ReadRequestIdentity.current(settings)
        isLoading = true
        defer { if owner == generation { isLoading = false } }
        do {
            let page = try await listRequest(configuration.url, configuration.key, unseen, workoutID)
            guard accepts(owner, scope) else { return }
            guard page.items.allSatisfy(EquipmentDiscoveryClient.valid) else {
                listCouldNotBeRead = true
                return
            }
            items = page.items
            errorMessage = nil
            listCouldNotBeRead = false
        } catch {
            guard accepts(owner, scope) else { return }
            errorMessage = Self.message(error)
            listCouldNotBeRead = true
        }
    }

    func open(id: String) async {
        connectionDidChange()
        guard WorkoutOutcomeIdentifiers.isValidEventID(id), let configuration = settings.configuration else {
            errorMessage = EquipmentDiscoveryClientError.notConfigured.errorDescription
            return
        }
        generation &+= 1
        let owner = generation
        let scope = ReadRequestIdentity.current(settings)
        selected = nil
        pending = operationPersistence.load(scope: scope.scope, id: id).map { (id, $0) }
        isLoading = true
        defer { if owner == generation { isLoading = false } }
        do {
            let find = try await detailRequest(configuration.url, configuration.key, id)
            guard accepts(owner, scope), find.id == id, EquipmentDiscoveryClient.valid(find) else { return }
            selected = find
            settlePending(shownBy: find, scope: scope)
            errorMessage = nil
        } catch {
            guard accepts(owner, scope) else { return }
            errorMessage = Self.message(error)
        }
    }

    /// Puts the find on, and gives the notice to show for it: nil when nothing was put on.
    func equip() async -> SmallCelebrationNotice? {
        guard let find = selected, !find.isEquipped else { return nil }
        let version = settings.configurationVersion
        guard await choose(.equip), version == settings.configurationVersion,
              let worn = selected, worn.id == find.id, worn.isEquipped else { return nil }
        return SmallCelebrationNotice.worn(itemID: worn.item.id, configurationVersion: version)
    }

    /// Whether the server confirmed it.
    @discardableResult
    func choose(_ choice: EquipmentDiscoveryChoice) async -> Bool {
        connectionDidChange()
        guard !isActing, let find = selected, settings.configuration != nil else { return false }
        let scope = ReadRequestIdentity.current(settings)
        if let reason = whyNot() {
            errorMessage = reason.errorDescription
            return false
        }
        if pending == nil, let saved = operationPersistence.load(scope: scope.scope, id: find.id) {
            pending = (find.id, saved)
        }
        // The other choice takes the place of one that never got its answer. The server
        // judges each by itself, and the page may no longer offer the one before.
        let request: EquipmentDiscoveryActionRequest
        let isRetry = pending?.id == find.id && pending?.request.choice == choice
        if isRetry, let pending {
            request = pending.request
        } else {
            request = .init(operationID: UUID().uuidString.lowercased(), choice: choice,
                            expectedSlotItemID: find.currentSlotItemID,
                            expectedEquipmentStateToken: find.equipmentStateToken)
            pending = (find.id, request)
            operationPersistence.save(request, scope: scope.scope, id: find.id)
        }
        let owner = generation
        isActing = true
        defer { if owner == generation { isActing = false } }
        do {
            let updated = try await send(find.id, request)
            guard accepts(owner, scope), updated.id == find.id,
                  EquipmentDiscoveryClient.valid(updated) else { return false }
            selected = updated
            if let index = items.firstIndex(where: { $0.id == updated.id }) { items[index] = updated }
            pending = nil
            operationPersistence.save(nil, scope: scope.scope, id: find.id)
            errorMessage = nil
            EquipmentDiscoveryChangeSignal.shared.publish(.init(findID: find.id,
                scope: scope.scope, configurationVersion: settings.configurationVersion))
            return true
        } catch let unsettled as EquipmentDiscoveryUnsettled {
            guard accepts(owner, scope) else { return false }
            errorMessage = unsettled.message(isRetry: isRetry)
            guard unsettled == .unanswered else { return false }
            // It may have been done all the same, and the find itself would say so.
            await reloadSelected(id: find.id, owner: owner, scope: scope)
            guard accepts(owner, scope), let selected, settlePending(shownBy: selected, scope: scope) else { return false }
            errorMessage = nil
            return true
        } catch {
            guard accepts(owner, scope) else { return false }
            let typed = error as? EquipmentDiscoveryClientError
            errorMessage = Self.message(error)
            if typed?.canRetrySameOperation != true {
                pending = nil
                operationPersistence.save(nil, scope: scope.scope, id: find.id)
                if typed == .staleSlot || typed == .itemNotOwned || typed == .requirementNotMet || typed == .broken {
                    await reloadSelected(id: find.id, owner: owner, scope: scope)
                }
            }
            return false
        }
    }

    /// Lets go of a choice still waiting for its answer once the find shows it was made.
    @discardableResult
    private func settlePending(shownBy find: EquipmentDiscoveryPayload, scope: ReadRequestIdentity) -> Bool {
        guard let pending, pending.id == find.id,
              pending.request.choice == .keep && find.seenAt != nil
                || pending.request.choice == .equip && find.isEquipped else { return false }
        self.pending = nil
        operationPersistence.save(nil, scope: scope.scope, id: find.id)
        return true
    }

    private func reloadSelected(id: String, owner: Int, scope: ReadRequestIdentity) async {
        guard let configuration = settings.configuration else { return }
        if let refreshed = try? await detailRequest(configuration.url, configuration.key, id),
           accepts(owner, scope), refreshed.id == id, EquipmentDiscoveryClient.valid(refreshed) {
            selected = refreshed
        }
    }

    private func accepts(_ owner: Int, _ scope: ReadRequestIdentity) -> Bool {
        owner == generation && scope == ReadRequestIdentity.current(settings)
    }

    private static func message(_ error: Error) -> String {
        (error as? EquipmentDiscoveryClientError)?.errorDescription ?? error.localizedDescription
    }
}
