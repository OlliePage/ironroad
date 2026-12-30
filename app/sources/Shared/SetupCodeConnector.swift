import Foundation
import IronroadCore

enum SetupCodeConnectOutcome: Equatable {
    case connected(summary: String, canWrite: Bool)
    case confirmationRequired(summary: String, canWrite: Bool)
    case failed(message: String)
}

/// One paste connects a fresh install. Replacing an existing connection
/// needs confirmation tied to its current configuration version, so a held
/// confirmation cannot overwrite a connection saved in the meantime.
/// It decodes with `SetupCode.decode` and saves through
/// the same `ConnectionSettings.save` and `remember` calls as Settings'
/// "Save connection", only without that separate step; the credential
/// format, its checks and the Keychain are untouched.
@MainActor
enum SetupCodeConnector {
    static func connect(_ pasted: String, settings: ConnectionSettings, forReview: Bool = false,
                        replacingConfigurationVersion: Int? = nil) -> SetupCodeConnectOutcome {
        let credentials: ServerWorldCredentials
        do {
            let decoded = try SetupCode.decode(pasted)
            if forReview, ServerWorld.world(matching: decoded.urlString) != .dev
                || decoded.appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .failed(message: "App Review needs a full code for the test server.")
            }
            credentials = settings.completing(decoded)
        } catch let error as SetupCode.DecodingError {
            return .failed(message: error.description)
        } catch {
            return .failed(message: "That setup code could not be read.")
        }
        let world = ServerWorld.world(matching: credentials.urlString)
        let summary = ConnectionPageLayout.statusLine(connectedURLString: credentials.urlString)
        let canWrite = !credentials.appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let replacesConnection = settings.configuration != nil
            && (settings.serverURLString != credentials.urlString
                || settings.readKey != credentials.readKey
                || settings.appWriteKey != credentials.appWriteKey
                || settings.notificationWriteKey != credentials.notificationWriteKey)
        if replacesConnection && replacingConfigurationVersion != settings.configurationVersion {
            return .confirmationRequired(summary: summary, canWrite: canWrite)
        }
        guard settings.save(serverURLString: credentials.urlString, readKey: credentials.readKey,
                            appWriteKey: credentials.appWriteKey,
                            notificationWriteKey: credentials.notificationWriteKey,
                            accountTag: credentials.accountTag, appleUserID: credentials.appleUserID) else {
            return .failed(message: settings.persistenceErrorMessage ?? "That setup code could not be saved.")
        }
        if let world { settings.remember(credentials, for: world) }
        return .connected(summary: summary, canWrite: canWrite)
    }
}
