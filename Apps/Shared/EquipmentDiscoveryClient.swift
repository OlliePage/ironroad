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

enum EquipmentDiscoveryRelayResponse: Sendable {
    case payload(Data)
    case error(String)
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

    @discardableResult
    func receive(_ userInfo: [AnyHashable: Any], categoryIdentifier: String) -> Bool {
        let aps = userInfo["aps"] as? [String: Any]
        guard categoryIdentifier == WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue,
              let id = EquipmentDiscoveryNotificationRoute.parse(
                schemaVersion: userInfo["schema_version"] as? Int,
                route: userInfo["route"] as? String,
                category: aps?["category"] as? String,
                eventID: userInfo["event_id"] as? String
              ) else { return false }
        findID = id
        return true
    }

    func clear() { findID = nil }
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
    case itemNotOwned, requirementNotMet, staleSlot, operationConflict
    case transport, malformedResponse, server(Int), phoneUnavailable, connectionChanged

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Set up the server and read key in Settings."
        case .writeNotConfigured: "Add the app write key on iPhone to equip or keep this find."
        case .invalidRequest: "The server refused this item action. Refresh and try again."
        case .unauthorized: "The server rejected this connection. Check Settings."
        case .notFound: "This saved find is no longer available on this server."
        case .itemNotOwned: "This item is no longer in your inventory. The find remains in your history."
        case .requirementNotMet: "You do not yet meet this item's wear requirement. It remains in your inventory."
        case .staleSlot: "That worn slot changed. Its current item has been refreshed. Choose again."
        case .operationConflict: "This action ID was already used for a different choice. Refresh and choose again."
        case .transport: "Couldn't reach the server. Retry to check the same action."
        case .malformedResponse: "The server returned an unreadable item result. Retry to check the same action."
        case .server(let code): "The server returned HTTP \(code). Retry to check the same action."
        case .phoneUnavailable: "iPhone is unreachable. Bring it nearby and retry the same action."
        case .connectionChanged: "The connected server changed. Open this find again."
        }
    }

    var canRetrySameOperation: Bool {
        switch self {
        case .transport, .malformedResponse, .server, .phoneUnavailable: true
        default: false
        }
    }

    var relayCode: String {
        switch self {
        case .notConfigured: "notConfigured"
        case .writeNotConfigured: "writeNotConfigured"
        case .invalidRequest: "invalidRequest"
        case .unauthorized: "unauthorized"
        case .notFound: "notFound"
        case .itemNotOwned: "itemNotOwned"
        case .requirementNotMet: "requirementNotMet"
        case .staleSlot: "staleSlot"
        case .operationConflict: "operationConflict"
        case .transport: "transport"
        case .malformedResponse: "malformedResponse"
        case .server(let code): "server:\(code)"
        case .phoneUnavailable: "phoneUnavailable"
        case .connectionChanged: "connectionChanged"
        }
    }

    init(relayCode: String) {
        switch relayCode {
        case "notConfigured": self = .notConfigured
        case "writeNotConfigured": self = .writeNotConfigured
        case "invalidRequest": self = .invalidRequest
        case "unauthorized": self = .unauthorized
        case "notFound": self = .notFound
        case "itemNotOwned": self = .itemNotOwned
        case "requirementNotMet": self = .requirementNotMet
        case "staleSlot": self = .staleSlot
        case "operationConflict": self = .operationConflict
        case "transport": self = .transport
        case "malformedResponse": self = .malformedResponse
        case "phoneUnavailable": self = .phoneUnavailable
        case "connectionChanged": self = .connectionChanged
        default:
            if relayCode.hasPrefix("server:"), let code = Int(relayCode.dropFirst(7)) { self = .server(code) }
            else { self = .malformedResponse }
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
        self.transport = transport ?? { try await session.data(for: $0) }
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
    typealias Action = @Sendable (URL, String, String?, String, EquipmentDiscoveryActionRequest) async throws -> EquipmentDiscoveryPayload

    @Published private(set) var items: [EquipmentDiscoveryPayload] = []
    @Published private(set) var selected: EquipmentDiscoveryPayload?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var isActing = false
    private let settings: ConnectionSettings
    private let listRequest: List
    private let detailRequest: Detail
    private let actionRequest: Action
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

    init(settings: ConnectionSettings, list: List? = nil, detail: Detail? = nil, action: Action? = nil,
         operationPersistence: EquipmentDiscoveryOperationPersistence = .standard) {
        self.settings = settings
        self.operationPersistence = operationPersistence
        listRequest = list ?? { try await EquipmentDiscoveryClient(baseURL: $0, readKey: $1).list(unseen: $2, workoutID: $3) }
        detailRequest = detail ?? { try await EquipmentDiscoveryClient(baseURL: $0, readKey: $1).detail(id: $2) }
        #if os(iOS)
        actionRequest = action ?? { try await EquipmentDiscoveryClient(baseURL: $0, readKey: $1, appWriteKey: $2).action(id: $3, request: $4) }
        #else
        actionRequest = action ?? { [weak settings] _, _, _, id, request in
            guard let settings else { throw EquipmentDiscoveryClientError.phoneUnavailable }
            return try await settings.relayEquipmentDiscoveryAction(id: id, request: request)
        }
        #endif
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
            return
        }
        generation &+= 1
        let owner = generation
        let scope = ReadRequestIdentity.current(settings)
        isLoading = true
        defer { if owner == generation { isLoading = false } }
        do {
            let page = try await listRequest(configuration.url, configuration.key, unseen, workoutID)
            guard accepts(owner, scope), page.items.allSatisfy(EquipmentDiscoveryClient.valid) else { return }
            items = page.items
            errorMessage = nil
        } catch {
            guard accepts(owner, scope) else { return }
            errorMessage = Self.message(error)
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
            if let pendingAction = pending?.request,
               (pendingAction.choice == .keep && find.seenAt != nil
                || pendingAction.choice == .equip && find.isEquipped) {
                pending = nil
                operationPersistence.save(nil, scope: scope.scope, id: id)
            }
            errorMessage = nil
        } catch {
            guard accepts(owner, scope) else { return }
            errorMessage = Self.message(error)
        }
    }

    func choose(_ choice: EquipmentDiscoveryChoice) async {
        connectionDidChange()
        guard !isActing, let find = selected, let configuration = settings.configuration else { return }
        let scope = ReadRequestIdentity.current(settings)
        let writeKey: String?
        #if os(iOS)
        writeKey = settings.writeConfiguration?.url == configuration.url ? settings.writeConfiguration?.key : nil
        if writeKey == nil {
            errorMessage = EquipmentDiscoveryClientError.writeNotConfigured.errorDescription
            return
        }
        #else
        writeKey = nil
        #endif
        let request: EquipmentDiscoveryActionRequest
        if pending == nil, let saved = operationPersistence.load(scope: scope.scope, id: find.id) {
            pending = (find.id, saved)
        }
        if let pending, pending.id == find.id, pending.request.choice != choice {
            errorMessage = "A previous choice is still awaiting confirmation. Retry that choice first."
            return
        }
        if let pending, pending.id == find.id, pending.request.choice == choice {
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
            let updated = try await actionRequest(configuration.url, configuration.key, writeKey, find.id, request)
            guard accepts(owner, scope), updated.id == find.id,
                  EquipmentDiscoveryClient.valid(updated) else { return }
            selected = updated
            if let index = items.firstIndex(where: { $0.id == updated.id }) { items[index] = updated }
            pending = nil
            operationPersistence.save(nil, scope: scope.scope, id: find.id)
            errorMessage = nil
            EquipmentDiscoveryChangeSignal.shared.publish(.init(findID: find.id,
                scope: scope.scope, configurationVersion: settings.configurationVersion))
        } catch {
            guard accepts(owner, scope) else { return }
            let typed = error as? EquipmentDiscoveryClientError
            errorMessage = Self.message(error)
            if typed?.canRetrySameOperation != true {
                pending = nil
                operationPersistence.save(nil, scope: scope.scope, id: find.id)
                if typed == .staleSlot || typed == .itemNotOwned || typed == .requirementNotMet {
                    await reloadSelected(id: find.id, owner: owner, scope: scope)
                }
            }
        }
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
