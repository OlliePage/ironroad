import Foundation

/// A saved read configuration, separate from the notification-write credential.
/// Scope identifies cached data; version invalidates even same-scope requests.
struct ReadRequestIdentity: Equatable, Sendable {
    let scope: String
    let configurationVersion: Int

    @MainActor
    static func current(_ settings: ConnectionSettings, version: Int? = nil) -> Self {
        .init(scope: RecoveryEnergyScopeIdentity.make(
            baseURL: settings.configuration?.url,
            readKey: settings.configuration?.key ?? ""
        ), configurationVersion: version ?? settings.configurationVersion)
    }
}
