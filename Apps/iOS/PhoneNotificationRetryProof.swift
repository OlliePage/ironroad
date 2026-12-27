#if DEBUG
import IronroadCore
import SwiftUI

/// Isolated Settings acceptance fixture: memory only, no Apple registration,
/// Keychain, server transport or notification permission prompts.
struct PhoneNotificationRetryProof: View {
    static let launchArgument = "--ironroad-notification-retry-proof"
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains(launchArgument) }
    @StateObject private var fixture = PhoneNotificationRetryFixture()

    var body: some View {
        Group {
            if fixture.ready {
                SettingsScreen(settings: fixture.settings, notifications: fixture.coordinator)
            } else {
                ProgressView()
            }
        }
            .safeAreaInset(edge: .bottom) {
                Text("Checks: \(fixture.checks), registrations: \(fixture.registrations)")
                    .accessibilityIdentifier("phone.notifications.proof.counts")
            }
            .task { await fixture.start() }
    }
}

@MainActor
private final class PhoneNotificationRetryFixture: ObservableObject,
    PhoneNotificationCenterClient, PhoneRemoteNotificationApplication, PhoneWorkoutOutcomeAPI
{
    let settings = ConnectionSettings.preview()
    let installation = NotificationInstallation(platform: .ios, storage: RetryProofStorage())
    @Published private(set) var ready = false
    @Published private(set) var checks = 0
    @Published private(set) var registrations = 0
    private let losesRegistration = ProcessInfo.processInfo.arguments.contains("--retry-proof-lost")
    private let denied = ProcessInfo.processInfo.arguments.contains("--retry-proof-denied")
    private var started = false
    lazy var coordinator: PhoneNotificationCoordinator = {
        let result = PhoneNotificationCoordinator(center: self, application: self,
            installation: installation, environmentProvider: { .sandbox }, appVersion: "1.0")
        result.configure(clientProvider: { [weak self] in self }, retryImmediately: false)
        return result
    }()

    func start() async {
        guard !started else { return }
        started = true
        do {
            _ = try await installation.setNotificationsDesired(true)
            let token = Data([0x11, 0x22])
            _ = try await installation.recordAPNSToken(token)
            _ = try await installation.markRegistered(token: token, revision: 4)
            _ = try await installation.recordReportedTimeZone(TimeZone.current.identifier)
            await coordinator.refreshAuthorizationAndRegistration()
            ready = true
        } catch { assertionFailure("Could not prepare isolated registration fixture: \(error)") }
    }

    func registerPhaseOneCategories() {}
    func authorizationState() async -> PhoneNotificationAuthorizationState { denied ? .denied : .authorized }
    func requestAuthorization() async throws -> Bool { false }
    func removeDelivered() {}
    let isInBackground = false
    func unregisterForRemoteNotifications() {}
    func registerForRemoteNotifications() {}
    func unseenOutcomes(limit: Int) async throws -> WorkoutOutcomeListPayload {
        try APIJSONCoding.decode(WorkoutOutcomeListPayload.self,
            from: Data(#"{"schemaVersion":1,"outcomes":[],"unseenCount":0,"hasMore":false}"#.utf8))
    }
    func outcome(eventID: String) async throws -> WorkoutOutcomePayload { throw WorkoutOutcomeClientError.transport }
    func markSeen(eventID: String) async throws -> WorkoutOutcomePayload { throw WorkoutOutcomeClientError.transport }
    func notificationPreferences() async throws -> NotificationPreferencesPayload {
        .init(revision: 1, preferences: .defaults)
    }
    func replaceNotificationPreferences(_ preferences: NotificationPreferenceSet,
        expectedRevision: Int) async throws -> NotificationPreferenceReplacementResult {
        .updated(.init(revision: expectedRevision + 1, preferences: preferences))
    }
    func registerPush(installationID: String, platform: NotificationPushPlatform,
        environment: NotificationPushEnvironment, token: Data, expectedRevision: Int?,
        appVersion: String) async throws -> DevicePushRegistrationResult {
        registrations += 1
        return .updated(try APIJSONCoding.decode(DevicePushRegistrationPayload.self,
            from: JSONSerialization.data(withJSONObject: [
                "schemaVersion": 1, "installationID": installationID,
                "platform": platform.rawValue, "environment": environment.rawValue,
                "topic": platform.topic, "revision": (expectedRevision ?? 0) + 1,
                "enabled": true, "appVersion": appVersion
            ])))
    }
    func disablePush(installationID: String, platform: NotificationPushPlatform,
        token: Data, expectedRevision: Int) async throws -> DevicePushDisableResult { .disabled }
    func updateTimeZone(installationID: String, platform: NotificationPushPlatform,
        timeZone: String) async throws -> Bool {
        checks += 1
        return !(losesRegistration && checks == 2)
    }
    func pushRegistration(installationID: String, platform: NotificationPushPlatform)
        async throws -> PushServerRegistration<NotificationPushEnvironment> {
        throw WorkoutOutcomeClientError.notFound
    }
}

private actor RetryProofStorage: NotificationInstallationStorage {
    private var values: [String: Data] = [:]
    func load(account: String) -> Data? { values[account] }
    func store(_ data: Data, account: String) { values[account] = data }
}
#endif
