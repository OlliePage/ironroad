import IronroadCore
import SwiftUI
import UIKit

/// The page that stands open beside the Settings list.
struct PadSettingsDetail: View {
    let screen: SettingsScreen
    let form: SettingsForm
    let page: SettingsPage
    let layout: SettingsPadLayout
    let least: CGFloat
    let most: CGFloat

    var body: some View {
        switch page {
        case .bodyWeight:
            if let store = screen.bodyMassStore {
                pane(fills: layout.showsMonth, refresh: screen.refreshWorkoutProgress) {
                    PadSettingsBodyWeight(store: store, healthSync: screen.bodyMassHealthSyncStore,
                                          settings: screen.settings, entry: form.weight, layout: layout,
                                          touched: { form.chosen = page }, refresh: screen.refreshWorkoutProgress)
                }
            }
        case .name:
            if let store = screen.friends {
                pane { FriendNameForm(store: store).frame(maxWidth: 460).frame(maxWidth: .infinity).padding(.top, 10) }
            }
        case .fadingSpeed:
            if let store = screen.fadingSpeedStore, let skills = screen.skillModel {
                pane { FadingSpeedChoices(store: store, skills: skills) }
            }
        case .notifications:
            pane { PadSettingsNotifications(notifications: screen.notifications, layout: layout) }
        case .privacy:
            pane { PrivacyWords(size: PadPanes.Size.button).padSettingsCard() }
        case .whatsNew:
            pane(scrolls: false) { PadSettingsWhatsNew(layout: layout) }
        #if DEBUG
        case .avatarLab: AvatarRuntimeProofScreen()
        #endif
        default:
            pane { screen.connectorPage(page, form: form, isWide: layout.hasTwoColumns, onConnected: { screen.onConnected?() }) }
        }
    }

    private func pane<Content: View>(fills: Bool = false, scrolls: Bool = true, refresh: (() async -> Void)? = nil,
                                     @ViewBuilder content: @escaping () -> Content) -> some View {
        PadSettingsPane(title: page.title, layout: layout, least: least, most: most, fills: fills,
                        scrolls: scrolls, refresh: refresh, back: page.parent.map { parent in { form.chosen = parent } },
                        content: content)
            .containerIdentifier("pad.settings.page.\(page.rawValue)")
    }
}

// MARK: - Notifications

struct PadSettingsNotifications: View {
    @ObservedObject var notifications: PhoneNotificationCoordinator
    let layout: SettingsPadLayout
    private var state: PhoneNotificationAuthorizationState { notifications.authorizationState }

    var body: some View {
        let pair = layout.hasTwoColumns
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 14)) : AnyLayout(VStackLayout(spacing: 14))
        pair {
            status(SettingsCopy.applePermission, state.displayName, SettingsScreen.colour(of: state))
            status("This \(DeviceWords.kind)", notifications.registrationState.displayName, IronroadStyle.cream)
        }
        .fixedSize(horizontal: false, vertical: true)
        if state == .notDetermined {
            VStack(alignment: .leading, spacing: 14) {
                PadSettingsWords(SettingsCopy.whyNotifications)
                Button(SettingsCopy.enableNotifications) { Task { await notifications.requestPermissionFromUser() } }
                    .buttonStyle(SettingsButtonStyle())
                    .accessibilityIdentifier("phone.settings.notifications.enable")
            }
            .padSettingsCard()
        }
        if state.needsSystemSettings || notifications.registrationState.offersRetry(authorization: state) {
            HStack(spacing: 22) {
                if state.needsSystemSettings {
                    SystemSettingsLink(words: SettingsCopy.openSystemSettings)
                        .accessibilityIdentifier("phone.settings.notifications.system")
                }
                if notifications.registrationState.offersRetry(authorization: state) {
                    PadSettingsLink(words: SettingsCopy.retryRegistration) {
                        Task { await notifications.retryRegistration() }
                    }
                    .accessibilityIdentifier("phone.settings.notifications.retry")
                }
            }
            .padding(.vertical, -8)
        }
        VStack(alignment: .leading, spacing: 0) {
            PadSettingsLabel(SettingsCopy.workoutAlerts).padding(.bottom, 6)
            alerts.disabled(notifications.preferenceRevision == nil)
            Button(SettingsCopy.saveNotifications) { Task { await notifications.savePreferences() } }
                .buttonStyle(SettingsButtonStyle())
                .disabled(notifications.preferenceRevision == nil || notifications.isLoadingPreferences)
                .accessibilityIdentifier("phone.settings.notifications.save")
                .padding(.top, 14)
        }
        .padSettingsCard()
        VStack(alignment: .leading, spacing: 8) {
            note(SettingsCopy.notificationsRule, IronroadStyle.muted)
            if let delivery = SettingsScreen.deliveryNote(state) { note(delivery, IronroadStyle.muted) }
            if let message = notifications.registrationMessage { note(message, IronroadStyle.lagging) }
            if let message = notifications.preferenceMessage {
                note(message, notifications.hasPreferenceConflict ? IronroadStyle.levelUp : IronroadStyle.muted)
            }
        }
    }

    private func note(_ words: String, _ colour: Color) -> some View {
        PadSettingsWords(words, size: PadPanes.Size.small, colour: colour)
    }

    private func status(_ name: String, _ value: String, _ colour: Color) -> some View {
        HStack(spacing: 12) {
            PadSettingsWords(name, size: PadPanes.Size.button)
            Spacer(minLength: 0)
            PadSettingsWords(value, size: PadPanes.Size.button, colour: colour).multilineTextAlignment(.trailing)
        }
        .frame(maxHeight: .infinity)
        .padSettingsCard()
    }

    @ViewBuilder
    private var alerts: some View {
        let all = NotificationPreference.allCases
        if layout.hasTwoColumns {
            let half = (all.count + 1) / 2
            HStack(alignment: .top, spacing: 20) {
                switches(Array(all.prefix(half)))
                Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.5)).frame(width: 1)
                switches(Array(all.dropFirst(half)))
            }
        } else {
            switches(Array(all))
        }
    }

    private func switches(_ preferences: [NotificationPreference]) -> some View {
        VStack(spacing: 0) {
            ForEach(preferences, id: \.self) { preference in
                if preference != preferences.first { PadSettingsLine() }
                Toggle(isOn: Binding(get: { notifications.isEnabled(preference) },
                                     set: { notifications.set(preference, enabled: $0) })) {
                    PadSettingsWords(preference.displayName, size: PadPanes.Size.button)
                }
                .toggleStyle(SettingsSwitchStyle())
                .frame(minHeight: 60)
            }
        }
    }
}

// MARK: - What's new

struct PadSettingsWhatsNew: View {
    let layout: SettingsPadLayout
    private static let dateWidth: CGFloat = 190
    /// The room a date and its label need, which the first notes share.
    private static let dateHeight: CGFloat = 58

    var body: some View {
        Group {
            // An iPhone's page scrolls as a whole.
            if layout == .phone { log } else {
                ScrollView { log }
                    .scrollIndicators(.hidden)
                    .contentMargins(.vertical, 8, for: .scrollContent)
                    .frame(maxHeight: .infinity)
            }
        }
        .padSettingsStone()
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }

    @ViewBuilder private var log: some View {
        let releases = ReleaseLog.current.releases
        if releases.isEmpty {
            PadSettingsWords(SettingsCopy.nothingReleased + ".", colour: IronroadStyle.muted).padding(18)
        } else {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                ForEach(releases) { release in
                    Section {
                        notes(of: release)
                    } header: {
                        heading(of: release)
                    }
                }
            }
        }
    }

    /// Beside its notes the date stays in view while they scroll past it.
    @ViewBuilder
    private func heading(of release: ReleaseLog.Release) -> some View {
        let date = PadSettingsWords(release.displayDate, size: PadPanes.Size.button, colour: IronroadStyle.figure)
        let label = release.label.flatMap { $0.isEmpty ? nil : PadSettingsWords($0, colour: IronroadStyle.muted) }
        if layout.hasTwoColumns {
            VStack(alignment: .leading, spacing: 2) { date; label }
                .frame(width: Self.dateWidth - 18, alignment: .topLeading)
                .padding(.top, 12)
                .frame(height: Self.dateHeight, alignment: .topLeading)
                .padding(.leading, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
        } else {
            HStack(spacing: 12) { date; label }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(IronroadStyle.phoneRail)
        }
    }

    private func notes(of release: ReleaseLog.Release) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(release.notes, id: \.self) { note in
                if note != release.notes.first { PadSettingsLine() }
                PadSettingsWords(note, leading: 6).padding(.vertical, 12)
            }
        }
        .frame(maxWidth: .infinity, minHeight: layout.hasTwoColumns ? Self.dateHeight : 0, alignment: .topLeading)
        .padding(.leading, layout.hasTwoColumns ? Self.dateWidth - 18 : 0)
        .padding(.bottom, layout.hasTwoColumns ? 10 : 0)
        .overlay(alignment: .bottom) {
            if release.id != ReleaseLog.current.releases.last?.id {
                Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.6)).frame(height: 1)
            }
        }
        .padding(.horizontal, layout.hasTwoColumns ? 18 : 14)
        .padding(.top, layout.hasTwoColumns ? -Self.dateHeight : 0)
    }
}
