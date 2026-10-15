import Foundation
import IronroadCore
import SwiftUI
import UIKit

@main
struct IronroadApp: App {
    @UIApplicationDelegateAdaptor(IronroadAppDelegate.self)
    private var appDelegate
    @StateObject private var settings: ConnectionSettings
    @StateObject private var viewModel: SkillGridViewModel
    @StateObject private var energyStore: RecoveryEnergyStore
    @StateObject private var cardioStore: CardioAwardStore
    @StateObject private var prayerStore: PrayerAwardStore
    @StateObject private var bodyMassHealthSync: BodyMassHealthSyncStore
    @StateObject private var notifications: PhoneNotificationCoordinator
    @StateObject private var lampSpends: PhoneLampSpendBook
    private let runsLiveRefreshes: Bool
    #if DEBUG
    @State private var activityReceiptFixture = PhoneActivityReceiptDemoFixture()
    #endif

    init() {
        #if DEBUG
            let isUISmokeTest = DeveloperLaunchMode.isIsolated
            let demoBundledWorlds: [ServerWorld] = ProcessInfo.processInfo.arguments
                .contains("--ironroad-demo-bundled-worlds") ? ServerWorld.all
                : (ProcessInfo.processInfo.arguments.contains("--ironroad-demo-bundled-worlds=dev") ? [.dev] : [])
            let settings = ProcessInfo.processInfo.arguments.contains("--ironroad-mindful-detail-proof")
                ? PhoneMindfulDetailProofScreen.makeSettings()
                : (PhonePauseCurtainShellProof.isRequested
                    ? PhonePauseCurtainShellProof.makeSettings()
                    // `--ironroad-energy-debt-review`: Energy in rules-v2 debt
                    // (-12), for review and `IronroadEnergyDebtCaptureTests`.
                    : (isUISmokeTest
                        ? ConnectionSettings.preview(snapshot: ProcessInfo.processInfo.arguments
                            .contains("--ironroad-energy-debt-review") ? RecoveryEnergyPreviewFixtures.debt : .initial(),
                            bundledCredentials: { world in
                                guard demoBundledWorlds.contains(world) else { return nil }
                                return .init(urlString: world.defaultURLString,
                                    readKey: "fixture-bundled-read-\(world.id)", appWriteKey: "",
                                    notificationWriteKey: "fixture-bundled-notification-\(world.id)")
                            })
                        : ConnectionSettings()))
        #else
            let isUISmokeTest = false
            let settings = ConnectionSettings()
        #endif
        runsLiveRefreshes = !isUISmokeTest
        #if DEBUG
            // Developer-only live demo bootstrap. A host-side script places
            // the read key in this simulator's sandbox without putting it in
            // source, a scheme, launch arguments or terminal output. The app
            // immediately moves it to Keychain and removes the one-use file.
            // Release builds contain none of this path.
            if !isUISmokeTest {
                let demoKeyURL = FileManager.default.urls(
                    for: .cachesDirectory,
                    in: .userDomainMask
                )[0].appendingPathComponent(".ironroad-live-demo-key")
                let environmentKey = ProcessInfo.processInfo.environment[
                    "IRONROAD_LIVE_DEMO_KEY"
                ]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let oneUseFileKey = try? String(
                    contentsOf: demoKeyURL,
                    encoding: .utf8
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                if ProcessInfo.processInfo.arguments.contains("--ironroad-live-demo"),
                   let demoKey = [environmentKey, oneUseFileKey]
                       .compactMap({ $0 })
                       .first(where: { !$0.isEmpty }),
                   !demoKey.isEmpty {
                    settings.serverURLString = "https://ironroad.fly.dev"
                    settings.readKey = demoKey
                    if settings.save() {
                        if oneUseFileKey != nil {
                            try? FileManager.default.removeItem(at: demoKeyURL)
                        }
                    }
                }
            }
        #endif

        // A phone that has never been configured connects itself to the real
        // server using the keys inside this build, so a fresh install shows
        // training instead of an empty Settings sheet (Ollie, 2026-09-07).
        // It refuses if anything is already configured, and does nothing at
        // all in the UI-smoke profile or on a build made without stored
        // keys, so it can never replace a choice someone made.
        if !isUISmokeTest { settings.connectToDefaultWorldIfUnconfigured() }

        #if DEBUG
        // Stage 5, Task 3: `--ironroad-demo-activity-receipts` needs a
        // "configured" profile so `ConnectionSettings.configuration` resolves
        // and the Adventure Log's own read/write closures run — the fixture
        // below answers every one of them, so nothing here ever reaches
        // this made-up host.
        if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-demo-activity-receipts") {
            settings.serverURLString = "https://ironroad-activity-demo.invalid"
            settings.readKey = "demo-activity-read"
            settings.appWriteKey = "demo-activity-write"
        }
        #endif

        _settings = StateObject(wrappedValue: settings)
        #if DEBUG
        if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-lamp-ritual-review") {
            _viewModel = StateObject(wrappedValue: SkillGridViewModel.lampRitualReview())
        } else if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-inventory-review") {
            let balance = Int64(ProcessInfo.processInfo.environment["IRONROAD_REVIEW_BALANCE"] ?? "8") ?? 8
            _viewModel = StateObject(wrappedValue: SkillGridViewModel.preview(kineticsBalance: balance))
        } else {
            _viewModel = StateObject(wrappedValue: SkillGridViewModel(settings: settings))
        }
        #else
        _viewModel = StateObject(wrappedValue: SkillGridViewModel(settings: settings))
        #endif
        _energyStore = StateObject(wrappedValue: RecoveryEnergyStore(settings: settings, permitsRefresh: { !isUISmokeTest }))
        // Created at launch, like the Energy store, so a HealthKit background
        // delivery that wakes the app finds a store already listening.
        _cardioStore = StateObject(wrappedValue: CardioAwardStore(settings: settings, permitsRefresh: { !isUISmokeTest }))
        // Mindful minutes for Prayer share cardio's reasoning: a Health
        // background delivery must find a listening store at launch.
        _prayerStore = StateObject(wrappedValue: PrayerAwardStore(settings: settings, permitsRefresh: { !isUISmokeTest }))
        // Weigh-ins from Health share the same reasoning again: a background
        // delivery that wakes the app for a new bodyMass sample must find a
        // listening store already in place.
        _bodyMassHealthSync = StateObject(wrappedValue: BodyMassHealthSyncStore(settings: settings, permitsRefresh: { !isUISmokeTest }))
        let notifications = PhoneNotificationCoordinator.shared
        if !isUISmokeTest {
            notifications.configure(settings: settings)
        }
        _notifications = StateObject(wrappedValue: notifications)

        // The Watch can wake Iron Road in the background to rub a lamp, with no
        // scene and so no shell. The book that spends it, and the handler the
        // Watch's message reaches, are therefore set up here at launch; until
        // this line runs the iPhone answers "not ready" and nothing is spent.
        // The handler holds the book strongly: both live as long as the app.
        #if DEBUG
        let lampSpends: PhoneLampSpendBook
        if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-lamp-ritual-review") {
            lampSpends = PhoneLampSpendBook.review(settings: settings)
            // The review account now set, its slots start from the default
            // layout, so the UI tests' slot index is always the Lesser Lamp.
            settings.forgetInventoryArrangementForReview()
        } else {
            lampSpends = PhoneLampSpendBook(settings: settings)
        }
        #else
        let lampSpends = PhoneLampSpendBook(settings: settings)
        #endif
        settings.lampRelayHandler = { request in await lampSpends.relay(request) }
        _lampSpends = StateObject(wrappedValue: lampSpends)
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                if PhonePauseCurtainProof.isRequested {
                    PhonePauseCurtainProof()
                } else if RoadwardenProofConfiguration.isRequested {
                    RoadwardenProof { rootScreen }
                } else if EquipmentArtProof.isRequested {
                    EquipmentArtProof()
                } else if EquipmentDiscoveryProof.isRequested {
                    PhoneEquipmentDiscoveryProof()
                } else if LootCasketReviewScreen.isRequested {
                    LootCasketReviewScreen()
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-lift-history-review") {
                    NavigationStack {
                        PhoneLiftRecordScreen(
                            record: LiftHistoryReviewSamples.record, skill: .biceps,
                            reviewHistory: LiftHistoryReviewSamples.history
                        )
                    }
                    .environmentObject(settings)
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-avatar-proof") {
                    AvatarRuntimeProofScreen()
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-demo-forge") {
                    PhoneForgeProof()
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-mindful-detail-proof") {
                    PhoneMindfulDetailProofScreen(settings: settings)
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-demo-set-ledger"
                ) {
                    PhoneSkillSetLedgerDemoScreen(settings: settings)
                        .environmentObject(settings)
                        .preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-demo-item-log") {
                    PhoneItemLogDemoScreen()
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-demo-drop-log"
                ) {
                    PhoneWorkoutDropDemoScreen()
                        .preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-diaries-review"
                ) {
                    PhoneDiaryReviewScreen()
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-demo-activity-receipts"
                ) {
                    // Stage 5, Task 3: the real app shell, opened on the
                    // Adventure Log, with the workout list, detail and
                    // "Same activity?" answer all served by the fixture
                    // instead of a network read — for manual review and
                    // `IronroadActivityReceiptAcceptanceTests`.
                    let fixture = activityReceiptFixture
                    PhoneRootScreen(
                        viewModel: viewModel, settings: settings, energyStore: energyStore,
                        notifications: notifications, lampSpends: lampSpends,
                        // `--ironroad-ui-smoke`'s own `runsLiveRefreshes`
                        // would leave `workoutCoordinator` never `setActive`,
                        // so the Adventure Log would never read even this
                        // fixture. Every read this unlocks is answered by the
                        // fixture below, never a real network call.
                        runsLiveRefreshes: true,
                        workoutCoordinator: PhoneWorkoutRefreshCoordinator(
                            settings: settings, inbox: notifications.inbox, skills: viewModel,
                            history: PhoneAdventureLogViewModel(
                                settings: settings,
                                request: { _, _ in await fixture.workoutList }
                            )
                        ),
                        // No initial destination: `select(_:)` toggles a
                        // destination closed when it is tapped while already
                        // open, so the test's own first tap on Adventure Log
                        // must be the one that opens it.
                        cardioStore: cardioStore, prayerStore: prayerStore,
                        activityDetailRequest: { _, _, id in try await fixture.detail(for: id) },
                        activityAnswerRequest: { _, _, _, recordID, answer in
                            await fixture.answer(recordID: recordID, answer: answer)
                        }
                    )
                    .environmentObject(settings)
                    .preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-diary-celebration-review"
                ) {
                    PhoneDiaryCelebrationReviewScreen()
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-sealed-reward-review"
                ) {
                    PhoneSealedRewardReviewScreen()
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-diaries-review-lifts"
                ) {
                    // The Log tab's Lifts list and a lift's record page,
                    // seeded from the same fixed review book
                    // `--ironroad-diaries-review` uses, so a screenshot can
                    // show the diary mark and "Counts towards" with no
                    // simulator interaction (it-diaries-polish task 3).
                    PhoneLogLiftsReviewScreen()
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-visitor-qualification") {
                    PhoneVisitorQualificationScreen(settings: settings, cardio: cardioStore) { events in
                        PhoneRootScreen(viewModel: viewModel, settings: settings, energyStore: energyStore,
                            notifications: notifications, lampSpends: lampSpends, runsLiveRefreshes: true, initialDestination: .quests,
                            cardioStore: cardioStore, prayerStore: prayerStore, bodyMassHealthSync: bodyMassHealthSync,
                            diaries: PhoneDiaryStore(settings: settings, initialBook: DiarySamples.review(now: Date())),
                            randomEvents: events)
                    }
                    .environmentObject(settings)
                    .preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-diaries-review-shell"
                ) {
                    // The real app shell (top/bottom navigation intact),
                    // opened straight on Notice Board, with the diaries
                    // store seeded from the fixed review book instead of a
                    // fetch — for a screenshot that needs the whole chrome
                    // around the Board | Achievements switch, not just the
                    // isolated screen `--ironroad-diaries-review` shows.
                    PhoneRootScreen(
                        viewModel: viewModel, settings: settings, energyStore: energyStore,
                        notifications: notifications, lampSpends: lampSpends, runsLiveRefreshes: runsLiveRefreshes,
                        initialDestination: .quests, cardioStore: cardioStore, prayerStore: prayerStore,
                        bodyMassHealthSync: bodyMassHealthSync,
                        diaries: PhoneDiaryStore(settings: settings, initialBook: DiarySamples.review(now: Date()))
                    )
                    .environmentObject(settings)
                    .preferredColorScheme(.dark)
                } else {
                    rootScreen
                }
            #else
                rootScreen
            #endif
        }
    }

    private var rootScreen: some View {
        PhoneRootScreen(viewModel: viewModel, settings: settings, energyStore: energyStore,
            notifications: notifications, lampSpends: lampSpends, runsLiveRefreshes: runsLiveRefreshes,
            cardioStore: cardioStore, prayerStore: prayerStore, bodyMassHealthSync: bodyMassHealthSync,
            pauseStore: pauseReviewStore)
            .environmentObject(settings)
            .preferredColorScheme(.dark)
    }

    private var pauseReviewStore: (() -> PhoneDecayPauseStore)? {
        #if DEBUG
        if PhonePauseCurtainShellProof.isRequested {
            return { PhonePauseCurtainShellProof.makeStore(settings: settings) }
        }
        #endif
        return nil
    }

}

/// Shows `ScreenReaderPointer` once, to a player who launches with VoiceOver running.
/// A DEBUG build launched with `--force-voiceover-pointer` shows it regardless, so the
/// sheet can be reviewed on a simulator; that path reads no accessibility setting and
/// does not mark the note as shown.
private struct ScreenReaderPointerSheet: ViewModifier {
    @State private var isPresented = false
    @State private var forced = false
    private let pointer = ScreenReaderPointer()

    func body(content: Content) -> some View {
        content
            .task {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--force-voiceover-pointer") {
                    forced = true
                    isPresented = true
                    return
                }
                #endif
                let running = UIAccessibility.isVoiceOverRunning
                if pointer.shouldShow(screenReaderActive: running) { isPresented = true }
            }
            .sheet(isPresented: $isPresented, onDismiss: { if !forced { pointer.markShown() } }) {
                ScreenReaderPointerNote { isPresented = false }
                    .presentationDetents([.height(340)])
                    .presentationBackground(IronroadStyle.background)
                    .preferredColorScheme(.dark)
                    // The sheet's fixed 340 pt height holds the OK button only
                    // at the app's capped text size.
                    .dynamicTypeSize(...DynamicTypeSize.large)
            }
    }
}

/// The note itself, on the same parchment as the level-up notice.
private struct ScreenReaderPointerNote: View {
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(ScreenReaderPointer.title)
                    .font(IronroadStyle.gameFont(size: 24))
                    .foregroundStyle(LevelUpNotice.blue)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ScreenReaderPointer.message)
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(LevelUpNotice.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 22)
            .background { LevelUpParchment() }
            EventAction(title: "OK", identifier: "phone.screen-reader-pointer.ok", action: dismiss)
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityIdentifier("phone.screen-reader-pointer")
    }
}
