import IronroadCore
import SwiftUI
import UIKit

/// The run recorder as this app has it. Without Apple's live workouts, which come
/// with iOS 26, there is none. An iPad measures no distance and never asks where
/// it is: its run is a clock, and the distance is typed at the end.
@MainActor
enum RunRecording {
    /// For Apple opening the app again after a crash, before any page is up.
    private(set) static weak var current: LiveRun?
    /// The gym machine a row is joined to. It has no radio until its list is opened.
    private(set) static var machine: MachineSession?

    /// An iPad is propped up beside a treadmill, not carried.
    static var measures: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    static func make(settings: ConnectionSettings, cardio: CardioAwardStore, inbox: PhoneOutcomeInbox) -> LiveRun? {
        guard #available(iOS 26.0, *) else { return nil }
        let heart = SessionHeartRateSource(), recorder = AppleWorkoutRecorder(heart: heart)
        let machine = MachineSession(link: machineLink(), known: KnownMachines(), log: MachineRawLogFile())
        self.machine = machine
        let run = LiveRun(.init(
            client: { settings.configuration.map { SkillsAPIClient(baseURL: $0.url, readKey: $0.key, appWriteKey: settings.appWriteKey) } },
            scope: { settings.accountScope },
            recorder: recorder,
            distance: { kind, file in
                if kind.activity == .rowing, machine.isHeld {
                    machine.record(besideRoute: file)
                    return machine
                }
                return kind.isIndoor || !measures ? nil : GPSDistanceSource(routeFile: file)
            },
            rejoin: { machine.resume($0) },
            heart: { heart },
            heartReference: { cardio.maximumHeartRate.map { .init(maximumHeartRate: $0, restingHeartRate: cardio.restingHeartRate) } },
            prepare: { kind in
                await recorder.ask(for: kind.activity)
                if !kind.isIndoor, measures { await GPSDistanceSource.ask() }
            },
            claim: { inbox.claimResult(workoutID: $0) }, release: { inbox.releaseClaim(workoutID: $0) },
            trial: TrialRecordFile()))
        current = run
        return run
    }

    private static func machineLink() -> any MachineLink {
        #if DEBUG
        if let scripted = ScriptedMachineLink.asked() { return scripted }
        #endif
        return BluetoothMachineLink()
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
        let files = [run?.trialRecord].compactMap { $0 } + (RunRecording.machine?.records ?? [])
        if train?.home?.parts[.run] == true, !files.isEmpty {
            ShareLink(items: files) { Text(SettingsCopy.sendTrialRecord) }
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.settings.trial-record")
        }
    }
}
