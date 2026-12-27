import Foundation

/// A saved read configuration, separate from the notification-write credential.
/// Scope identifies cached data; version invalidates even same-scope requests.
struct ReadRequestIdentity: Equatable, Sendable {
    let scope: String
    let configurationVersion: Int

    @MainActor
    static func current(_ settings: ConnectionSettings, version: Int? = nil) -> Self {
        .init(scope: settings.accountScope, configurationVersion: version ?? settings.configurationVersion)
    }
}
