import Foundation
import IronroadCore

enum SetupCodeConnectOutcome: Equatable {
    case connected(summary: String, canWrite: Bool)
    case failed(message: String)
}

/// One paste connects. It decodes with `SetupCode.decode` and saves through
/// the same `ConnectionSettings.save` and `remember` calls as Settings'
/// "Save connection", only without that separate step; the credential
/// format, its checks and the Keychain are untouched.
@MainActor
enum SetupCodeConnector {
    static func connect(_ pasted: String, settings: ConnectionSettings) -> SetupCodeConnectOutcome {
        let credentials: ServerWorldCredentials
        do {
            credentials = try SetupCode.decode(pasted)
        } catch let error as SetupCode.DecodingError {
            return .failed(message: error.description)
        } catch {
            return .failed(message: "That setup code could not be read.")
        }
        guard settings.save(serverURLString: credentials.urlString, readKey: credentials.readKey,
                            appWriteKey: credentials.appWriteKey,
                            notificationWriteKey: credentials.notificationWriteKey) else {
            return .failed(message: settings.persistenceErrorMessage ?? "That setup code could not be saved.")
        }
        let world = ServerWorld.world(matching: credentials.urlString)
        if let world { settings.remember(credentials, for: world) }
        let summary: String = switch world?.id {
        case ServerWorld.production.id: ConnectionCopy.connectedProduction
        case ServerWorld.dev.id: ConnectionCopy.connectedTest
        default: ConnectionCopy.connectedOther
        }
        return .connected(summary: summary, canWrite: !credentials.appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}
