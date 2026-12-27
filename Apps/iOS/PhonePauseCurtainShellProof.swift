#if DEBUG
import Foundation
import IronroadCore

/// Exercises the production shell, Settings, store and renderer together.
/// All responses are in memory. Other live services remain disabled by
/// DeveloperLaunchMode; the fake HTTPS identity has no usable credential.
enum PhonePauseCurtainShellProof {
    static let launchArgument = "--ironroad-pause-curtain-shell-proof"
    static var isRequested: Bool { CommandLine.arguments.contains(launchArgument) }

    @MainActor static func makeSettings(
        profileWriter: @escaping (Data) -> Int32 = { _ in 0 }
    ) -> ConnectionSettings {
        // Settings remains fully interactive in this proof, including Save.
        // Isolate both durable boundaries as well as automatic networking.
        let defaults = UserDefaults(suiteName: "PauseShellProof-" + UUID().uuidString)!
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
                                  loadsStoredValues: false, bundledCredentials: { _ in nil },
                                  phoneProfileWriter: profileWriter)
        // Configure drafts before constructing the observed app hierarchy.
        settings.serverURLString = "https://pause-proof.invalid"
        settings.readKey = "isolated-pause-proof"
        return settings
    }

    @MainActor static func makeStore(settings: ConnectionSettings) -> PhoneDecayPauseStore {
        precondition(DeveloperLaunchMode.isIsolated)
        let api = PauseShellAPI(failsFirstResume: CommandLine.arguments.contains("--pause-shell-fail-resume"))
        let cache = FileManager.default.temporaryDirectory
            .appendingPathComponent("PauseShellProof-" + UUID().uuidString, isDirectory: true)
        return PhoneDecayPauseStore(settings: settings, cache: .decayPause(rootURL: cache),
                                   clientProvider: { api })
    }
}

private actor PauseShellAPI: DecayPauseAPI {
    private var startedAt: Date?
    private var failsNextResume: Bool

    init(failsFirstResume: Bool) {
        failsNextResume = failsFirstResume
        // For a picture of the curtain, without going through Settings first.
        if CommandLine.arguments.contains("--pause-shell-paused") { startedAt = Date() }
    }

    func state() async throws -> DecayPauseStatePayload { payload() }
    func start() async throws -> DecayPauseStatePayload {
        startedAt = Date()
        return payload()
    }
    func end() async throws -> DecayPauseStatePayload {
        if failsNextResume {
            failsNextResume = false
            throw DecayPauseClientError.transport
        }
        startedAt = nil
        return payload()
    }
    private func payload() -> DecayPauseStatePayload {
        let now = Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return .init(active: startedAt.map {
            .init(pauseID: "isolated-pause", startedAt: $0, endsByAllowanceAt: nil)
        }, year: calendar.component(.year, from: now), asOf: now,
                     allowanceSeconds: 28 * 86_400, remainingSeconds: 27 * 86_400,
                     pausesThisYear: [])
    }
}
#endif
