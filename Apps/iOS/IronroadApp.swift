import Foundation
import SwiftUI

@main
struct IronroadApp: App {
    @UIApplicationDelegateAdaptor(IronroadAppDelegate.self)
    private var appDelegate
    @StateObject private var settings: ConnectionSettings
    @StateObject private var experience: PhoneExperiencePreference
    @StateObject private var notifications: PhoneNotificationCoordinator
    private let runsLiveRefreshes: Bool

    init() {
        #if DEBUG
            let isUISmokeTest = ProcessInfo.processInfo.arguments.contains(
                "--ironroad-ui-smoke"
            )
            let settings = isUISmokeTest
                ? ConnectionSettings.preview()
                : ConnectionSettings()
        #else
            let isUISmokeTest = false
            let settings = ConnectionSettings()
        #endif
        runsLiveRefreshes = !isUISmokeTest
        #if DEBUG
            let override = PhoneExperience.launchOverride(arguments: ProcessInfo.processInfo.arguments)
            let preferenceDefaults = isUISmokeTest
                ? UserDefaults(suiteName: ProcessInfo.processInfo.environment["IRONROAD_UI_EXPERIENCE_SUITE"]
                    ?? "uk.co.ollie.ironroad.ui-smoke.experience")!
                : .standard
        #else
            let override: PhoneExperience? = nil
            let preferenceDefaults = UserDefaults.standard
        #endif
        _experience = StateObject(wrappedValue: PhoneExperiencePreference(
            defaults: preferenceDefaults, initialOverride: override
        ))

        #if DEBUG
            // Developer-only live demo bootstrap. A host-side script places
            // the read key in this simulator's sandbox without putting it in
            // source, a scheme, launch arguments or terminal output. The app
            // immediately moves it to Keychain and removes the one-use file.
            // Release builds contain none of this path.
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
        #endif

        // A phone that has never been configured connects itself to the real
        // server using the keys inside this build, so a fresh install shows
        // training instead of an empty Settings sheet (Ollie, 2026-09-07).
        // It refuses if anything is already configured, and does nothing at
        // all in the UI-smoke profile or on a build made without stored
        // keys, so it can never replace a choice someone made.
        settings.connectToDefaultWorldIfUnconfigured()

        _settings = StateObject(wrappedValue: settings)
        let notifications = PhoneNotificationCoordinator.shared
        if !isUISmokeTest {
            notifications.configure(settings: settings)
        }
        _notifications = StateObject(wrappedValue: notifications)
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-demo-set-ledger"
                ) {
                    PhoneSkillSetLedgerDemoScreen(settings: settings)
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
        PhoneExperienceRoot(preference: experience, workouts: {
            PhoneWorkoutRootScreen(settings: settings, notifications: notifications,
                experience: experience, runsLiveRefreshes: runsLiveRefreshes)
        }, journey: {
            PhoneJourneyExperienceScreen(settings: settings, notifications: notifications,
                experience: experience, runsLiveRefreshes: runsLiveRefreshes)
        })
            .environmentObject(settings)
            .preferredColorScheme(.dark)
    }
}

/// These services exist only while the Journey experience is selected.
private struct PhoneJourneyExperienceScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: PhoneNotificationCoordinator
    @ObservedObject var experience: PhoneExperiencePreference
    @StateObject private var viewModel: SkillGridViewModel
    @StateObject private var energyStore: RecoveryEnergyStore
    let runsLiveRefreshes: Bool

    init(settings: ConnectionSettings, notifications: PhoneNotificationCoordinator,
         experience: PhoneExperiencePreference, runsLiveRefreshes: Bool) {
        self.settings = settings
        self.notifications = notifications
        self.experience = experience
        self.runsLiveRefreshes = runsLiveRefreshes
        _viewModel = StateObject(wrappedValue: SkillGridViewModel(settings: settings))
        _energyStore = StateObject(wrappedValue: RecoveryEnergyStore(settings: settings,
            permitsRefresh: { experience.selection == .journey }))
    }

    var body: some View {
        PhoneRootScreen(viewModel: viewModel, settings: settings, energyStore: energyStore,
            notifications: notifications, runsLiveRefreshes: runsLiveRefreshes,
            experience: experience)
            .onDisappear {
                if experience.selection != .journey {
                    energyStore.suspend()
                    viewModel.cancelRefresh()
                }
            }
    }
}
