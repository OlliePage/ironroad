import IronroadCore
import SwiftUI
import UIKit

/// The run recorder as this app has it. Without Apple's live workouts, which an
/// iPhone has from iOS 26, or on an iPad, there is none.
@MainActor
enum RunRecording {
    /// For Apple opening the app again after a crash, before any page is up.
    private(set) static weak var current: LiveRun?

    static func make(settings: ConnectionSettings, cardio: CardioAwardStore, inbox: PhoneOutcomeInbox) -> LiveRun? {
        guard #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .phone else { return nil }
        let heart = SessionHeartRateSource(), recorder = AppleWorkoutRecorder(heart: heart)
        let run = LiveRun(.init(
            client: { settings.configuration.map { SkillsAPIClient(baseURL: $0.url, readKey: $0.key, appWriteKey: settings.appWriteKey) } },
            scope: { settings.accountScope },
            recorder: recorder,
            distance: { kind, file in kind.isIndoor ? nil : GPSDistanceSource(routeFile: file) },
            heartRate: { heart },
            heartReference: { cardio.maximumHeartRate.map { .init(maximumHeartRate: $0, restingHeartRate: cardio.restingHeartRate) } },
            prepare: { kind in
                await recorder.ask()
                if !kind.isIndoor { await GPSDistanceSource.ask() }
            },
            claim: { inbox.claimResult(workoutID: $0) }, release: { inbox.releaseClaim(workoutID: $0) },
            trial: TrialRecordFile()))
        current = run
        return run
    }
}

/// Takes up a run, and sends what waits, whenever the app is there to do it.
struct RunUpkeep: ViewModifier {
    let run: LiveRun?
    let settings: ConnectionSettings
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .environment(run)
            .task(id: scenePhase) {
                guard scenePhase != .inactive else { return }
                run?.went(away: scenePhase == .background)
                guard scenePhase == .active else { return }
                await run?.load()
                await run?.sendUnsent()
            }
            .onChange(of: settings.configurationVersion) {
                Task {
                    await run?.accountChanged()
                    await run?.sendUnsent()
                }
            }
    }
}

/// "Send trial record", in Settings while runs are switched on.
struct TrialRecordRow: View {
    @Environment(LiveWorkoutStore.self) private var train: LiveWorkoutStore?
    @Environment(LiveRun.self) private var run: LiveRun?

    var body: some View {
        // A list, because the Watch keeps one of its own.
        let files = [run?.trialRecord].compactMap { $0 }
        if train?.home?.parts[.run] == true, !files.isEmpty {
            ShareLink(items: files) { Text(SettingsCopy.sendTrialRecord) }
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.settings.trial-record")
        }
    }
}
