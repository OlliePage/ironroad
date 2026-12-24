import Combine
import Foundation
import IronroadCore

/// Opens a loot box or clue casket for the Watch, which never holds the app write key. The server puts a box's items
/// in the bag once and answers a repeat with the same ones, so unlike a lamp's rub this needs no journal.
@MainActor
final class PhoneDropRelay: ObservableObject {
    typealias Open = @Sendable (URL, String, String, String) async throws -> OpenDropsResponse

    /// A box the server has opened for the Watch, and the account it is in.
    struct Opened: Equatable {
        let dropID: String
        let identity: ReadRequestIdentity
    }

    /// The shell shows this box open wherever this iPhone offered it.
    @Published private(set) var lastOpened: Opened?

    private let settings: ConnectionSettings
    private let openDrop: Open

    init(settings: ConnectionSettings, open: @escaping Open = {
        try await SkillsAPIClient(baseURL: $0, readKey: $1, appWriteKey: $2).openDrop(workoutID: $3)
    }) {
        self.settings = settings
        openDrop = open
    }

    func open(_ request: DropRelayRequest) async -> DropRelayReply {
        let identity = ReadRequestIdentity.current(settings)
        guard request.isValid(expectedScope: identity.scope) else { return .failed(.connectionChanged) }
        guard let read = settings.configuration, let write = settings.writeConfiguration, read.url == write.url else {
            return .failed(.writeNotConfigured)
        }
        do {
            let response = try await openDrop(read.url, read.key, write.key, request.dropID)
            guard identity == ReadRequestIdentity.current(settings) else { return .failed(.connectionChanged) }
            _ = try WorkoutLogDrops.opened(response, requestedWorkoutID: request.dropID)
            lastOpened = Opened(dropID: request.dropID, identity: identity)
            return .opened(response)
        } catch {
            return .failed(Self.failure(error))
        }
    }

    /// Only what the server has said for certain. After anything else the box may be open.
    private static func failure(_ error: any Error) -> DropRelayFailure {
        switch error as? SkillsAPIError {
        case .writeNotConfigured: .writeNotConfigured
        // `409 drops_pending`: the workout's Energy result is not final.
        case .conflict: .notFinal
        case .server(status: 404): .missing
        case .unauthorised: .unauthorised
        default: .unconfirmed
        }
    }
}
