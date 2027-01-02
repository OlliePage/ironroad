import AudioToolbox
import IronroadCore
import SwiftUI
import UIKit

/// The run recorder as this app has it. Without Apple's live workouts, which come
/// with iOS 26, there is none. An iPad measures no distance and never asks where
/// it is, or to count steps: its run is a clock, and the distance is typed at the end.
@MainActor
enum RunRecording {
    /// For Apple opening the app again after a crash, before any page is up.
    private(set) static weak var current: LiveRun?
    /// The gym machine a workout is joined to. It has no radio until its list is opened.
    private(set) static var machine: MachineSession?
    /// Which medals run along was changed here. The Watch runs with the same ones.
    private(set) static var medalsSwitched: () -> Void = {}

    /// An iPad is propped up beside a treadmill, not carried.
    static var measures: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// It is carried, and may count the steps of whoever carries it.
    static var countsSteps: Bool { measures && StepDistanceSource.isAllowed }

    static func make(settings: ConnectionSettings, cardio: CardioAwardStore, inbox: PhoneOutcomeInbox, heart: WatchFirstHeart,
                     askForAlerts: @escaping () async -> Void) -> LiveRun? {
        guard #available(iOS 26.0, *) else { return nil }
        let strap = SessionHeartRateSource(), recorder = AppleWorkoutRecorder(heart: strap)
        heart.strap = strap
        let machine = MachineSession(link: machineLink(), known: KnownMachines(), log: MachineRawLogFile())
        self.machine = machine
        medalsSwitched = { [weak settings] in settings?.sendConfigurationToWatch() }
        // "Workouts" under Apple Health is the player's yes to reading any of this. What was saved of it is asked for, since the app may just have been opened.
        func readsHealth() async -> Bool { await CardioAwardStore.savedSwitch(scope: settings.accountScope) == true }
        let run = LiveRun(.init(
            client: { settings.configuration.map { SkillsAPIClient(baseURL: $0.url, readKey: $0.key, appWriteKey: settings.appWriteKey) } },
            scope: { settings.accountScope },
            hearts: measures ? HeartTraceFiles() : nil,
            olderHeart: { await readsHealth() ? HealthKitWorkoutClient.shared.gymBikeRide($0) : nil },
            olderRides: { await readsHealth() ? HealthKitWorkoutClient.shared.gymBikeRides(most: 20, before: .now) : [] },
            recorder: recorder,
            distance: { kind, file in
                if kind.machine != nil, machine.isHeld(for: kind.machine) {
                    machine.record(besideRoute: file)
                    return machine
                }
                if kind.countsSteps, countsSteps { return StepDistanceSource() }
                return kind.isMeasured && measures ? GPSDistanceSource(routeFile: file, activity: kind.activity) : nil
            },
            rejoin: { machine.resume($0, for: $1) },
            heart: { heart },
            heartReference: { cardio.maximumHeartRate.map { .init(maximumHeartRate: $0, restingHeartRate: cardio.restingHeartRate) } },
            prepare: { kind in
                await recorder.ask(for: kind)
                if kind.isMeasured, measures { await GPSDistanceSource.ask() }
                if kind.countsSteps, measures, !machine.isHeld(for: kind.machine) { await StepDistanceSource.ask() }
            },
            timeAlert: LocalRestAlert(request: TimeAlert.request, category: TimeAlert.category), askForAlerts: askForAlerts, timeIsUp: { ring() }, passed: { tap(for: $0) },
            claim: { inbox.claimResult(workoutID: $0) }, release: { inbox.releaseClaim(workoutID: $0) },
            trial: .shared))
        machine.movesByHeart = { [weak run] in run?.movesByHeart == true }
        current = run
        return run
    }

    private static func machineLink() -> any MachineLink {
        #if DEBUG
        if let scripted = ScriptedMachineLink.asked() { return scripted }
        #endif
        return BluetoothMachineLink()
    }

    /// The time set is up: a sound and a tap, or the tap alone with the iPhone
    /// silenced. With Vibration off it is the sound alone. Away from the screen the notice does it.
    private static func ring() {
        guard UIApplication.shared.applicationState != .background else { return }
        if Vibration.isOn() { AudioServicesPlayAlertSound(1007) } else { AudioServicesPlaySystemSound(1007) }
    }

    /// Heavy and twice when the ghost goes past the player, and once and light when they go past it. Away from the screen the panel's alert does it.
    private static func tap(for turn: GhostTurn) {
        guard UIApplication.shared.applicationState == .active else { return }
        guard turn == .itPassed else { return Vibration.tap(.light) }
        Vibration.tap(.heavy)
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            Vibration.tap(.heavy)
        }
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

/// "Send trial record", in Settings while lifts or runs are switched on.
struct TrialRecordRow: View {
    @Environment(LiveWorkoutStore.self) private var train: LiveWorkoutStore?
    @Environment(LiveRun.self) private var run: LiveRun?

    var body: some View {
        let files = TrialRecordFile.toShare(own: run?.trialRecord) + (RunRecording.machine?.records ?? [])
        if let parts = train?.home?.parts, parts[.lift] || parts[.run], !files.isEmpty {
            ShareLink(items: files) { Text(SettingsCopy.sendTrialRecord) }
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.settings.trial-record")
        }
    }
}
