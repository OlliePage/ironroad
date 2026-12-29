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
        case .sleep:
            if let store = screen.energyStore { pane { PadSettingsSleep(store: store, screen: screen) } }
        case .everyWorkoutCounts:
            if let store = screen.cardioStore {
                pane { PadSettingsWorkouts(screen: screen, store: store, entry: form.cardio, layout: layout) }
            }
        case .mindfulness:
            if let store = screen.prayerStore { pane { PadSettingsMindfulness(store: store, screen: screen) } }
        case .fadingSpeed:
            if let store = screen.fadingSpeedStore, let skills = screen.skillModel {
                pane { FadingSpeedChoices(store: store, skills: skills) }
            }
        case .decay:
            if let store = screen.decayPauseStore { pane { PadSettingsDecay(store: store) } }
        case .notifications:
            pane { PadSettingsNotifications(notifications: screen.notifications, layout: layout) }
        case .connection:
            pane { 
                PadSettingsConnection(settings: screen.settings, form: form, layout: layout,
                                      hevy: screen.hevyConnection, onConnected: screen.onConnected)
             }
        case .privacy:
            pane { PrivacyWords(size: PadPanes.Size.button).padSettingsCard() }
        case .diagnostics:
            if let skills = screen.skillModel, let sync = screen.syncStatus {
                pane { PadSettingsDiagnostics(skills: skills, sync: sync, layout: layout) }
            }
        case .whatsNew:
            pane(scrolls: false) { PadSettingsWhatsNew(layout: layout) }
        #if DEBUG
        case .avatarLab: AvatarRuntimeProofScreen()
        #endif
        }
    }

    private func pane<Content: View>(fills: Bool = false, scrolls: Bool = true, refresh: (() async -> Void)? = nil,
                                     @ViewBuilder content: @escaping () -> Content) -> some View {
        PadSettingsPane(title: page.title, layout: layout, least: least, most: most, fills: fills,
                        scrolls: scrolls, refresh: refresh, content: content)
            .containerIdentifier("pad.settings.page.\(page.rawValue)")
    }
}

/// Opens this app's own page in the system's Settings.
private struct PadSystemSettingsLink: View {
    var words = SettingsCopy.reviewHealthAccess
    @Environment(\.openURL) private var openURL

    var body: some View {
        PadSettingsLink(words: words) {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }
}

// MARK: - The three switches' own pages

private struct PadSettingsSleep: View {
    @ObservedObject var store: RecoveryEnergyStore
    let screen: SettingsScreen

    var body: some View {
        HStack(spacing: 14) {
            RecoverySleepMoonIcon().frame(width: 48, height: 48)
            PadSettingsWords(store.sleepTitle, size: PadPanes.Size.button, colour: IronroadStyle.muted)
        }
        .padSettingsCard()
        VStack(alignment: .leading, spacing: 16) {
            PadSettingsLabel(SettingsCopy.aboutSleep)
            PadSettingsWords(store.sleepDetail)
            PadSettingsWords(SettingsCopy.sleepRestores)
            if let note = store.healthSourceNote { PadSettingsWords(note) }
            if store.sleepRecoveryEnabled {
                PadSystemSettingsLink()
                    .accessibilityIdentifier("phone.settings.sleep.health-access")
                    .padding(.vertical, -8)
            }
            if let error = store.errorMessage { PadSettingsWords(error, colour: IronroadStyle.decayText) }
            DataDeletionControl(.energy, settings: screen.settings, deleted: screen.refreshWorkoutProgress)
        }
        .padSettingsCard(fills: true)
    }
}

private struct PadSettingsMindfulness: View {
    @ObservedObject var store: PrayerAwardStore
    let screen: SettingsScreen

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                SkillIcon(skill: .prayer).frame(width: 48, height: 48)
                PadSettingsWords(SettingsCopy.mindfulnessDetail, size: PadPanes.Size.button)
            }
            if store.isEnabled {
                PadSettingsLine().padding(.top, 14)
                PadSettingsFact(name: SettingsCopy.today, value: SettingsPrayerSection.today(store.todayCreditedMinutes))
                    .accessibilityIdentifier("phone.settings.prayer.today")
                if let last = store.lastAward {
                    PadSettingsLine()
                    PadSettingsFact(name: SettingsCopy.lastRecorded, value: SettingsPrayerSection.award(last))
                        .accessibilityIdentifier("phone.settings.prayer.last")
                }
                if HealthKitSleepClient.isRecoveryEnabledInPreferences {
                    PadSettingsWords(SettingsCopy.asleepNotCredited, size: PadPanes.Size.caption, colour: IronroadStyle.muted)
                        .accessibilityIdentifier("phone.settings.prayer.sleep-note")
                }
            }
        }
        .padSettingsCard()
        VStack(alignment: .leading, spacing: 16) {
            PadSettingsLabel(SettingsCopy.howPrayerCounts)
            PadSettingsWords(SettingsCopy.prayerRule)
            if let error = store.lastError { PadSettingsWords(error, colour: IronroadStyle.decayText) }
            DataDeletionControl(.mindfulness, settings: screen.settings, deleted: screen.refreshWorkoutProgress)
        }
        .padSettingsCard(fills: true)
    }
}

private struct PadSettingsDecay: View {
    @ObservedObject var store: PhoneDecayPauseStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PadSettingsWords(SettingsDecayPauseSection.allowance(store.snapshot), size: PadPanes.Size.cardTitle,
                             colour: IronroadStyle.figure)
                .accessibilityIdentifier("phone.settings.decay.remaining")
            if let active = store.snapshot?.active {
                SettingsDecayPauseSection.pausedSince(active.startedAt)
                    .font(IronroadStyle.houseFont(size: PadPanes.Size.body))
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("phone.settings.decay.since")
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let presentation = store.presentation(at: context.date)
                    if let deadline = presentation.deadline {
                        PadSettingsWords(SettingsDecayPauseSection.status(presentation, deadline: deadline),
                                         colour: IronroadStyle.decayText)
                            .accessibilityIdentifier("phone.settings.decay.ends")
                    }
                }
            }
            if store.isLastKnown { PadSettingsWords(SettingsCopy.lastKnownPause, colour: IronroadStyle.muted) }
            if let error = store.errorMessage { PadSettingsWords(error, colour: IronroadStyle.decayText) }
        }
        .padSettingsCard(padding: 20)
        VStack(alignment: .leading, spacing: 16) {
            PadSettingsLabel(SettingsCopy.aboutDecay)
            PadSettingsWords(SettingsCopy.decayRule)
        }
        .padSettingsCard(fills: true)
    }
}

// MARK: - Every workout counts

private struct PadSettingsWorkouts: View {
    let screen: SettingsScreen
    @ObservedObject var store: CardioAwardStore
    @Bindable var entry: HeartRateEntry
    let layout: SettingsPadLayout

    var body: some View {
        EveryWorkoutCounts(health: store, hevy: screen.hevySwitch, log: screen.workoutHistory, isWide: layout.hasTwoColumns,
                           logsHere: screen.logsHere)
        PadSettingsLabel(WorkoutLogCopy.appleHealth).padding(.top, 14)
        if store.enabled {
            // One above the other where two would leave no room to type.
            let sideBySide = layout.hasTwoColumns
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 14)) : AnyLayout(VStackLayout(spacing: 14))
            sideBySide {
                PadHeartRateCard(
                    title: SettingsCopy.maximumHeartRate, standing: SettingsCardioSection.maximumDescription(store),
                    field: SettingsCopy.maximumField, reset: SettingsCopy.maximumReset,
                    isManual: store.maximumHeartRateSource == .manual, identifier: "phone.settings.cardio.maximum",
                    typed: $entry.maximum) { await store.setMaximumHeartRateOverride($0) }
                PadHeartRateCard(
                    title: SettingsCopy.restingHeartRate, standing: SettingsCardioSection.restingDescription(store),
                    field: SettingsCopy.restingField, reset: SettingsCopy.restingReset,
                    isManual: store.restingHeartRateSource == .manual, identifier: "phone.settings.cardio.resting",
                    typed: $entry.resting) { await store.setRestingHeartRateOverride($0) }
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 0) {
                if let last = store.lastRecordedAward {
                    PadSettingsFact(name: SettingsCopy.lastRecorded, value: SettingsCardioSection.award(last))
                        .accessibilityIdentifier("phone.settings.cardio.last")
                    if let detail = SettingsCardioSection.detail(for: last) {
                        PadSettingsWords(detail, size: PadPanes.Size.caption, colour: IronroadStyle.muted)
                            .padding(.bottom, 13)
                            .accessibilityIdentifier("phone.settings.cardio.last-detail")
                    }
                    PadSettingsLine()
                }
                if store.pendingWorkoutCount > 0 {
                    PadSettingsFact(name: SettingsCopy.waiting, value: "\(store.pendingWorkoutCount)",
                                    colour: IronroadStyle.muted)
                    PadSettingsLine()
                }
                PadSystemSettingsLink()
            }
            .padding(.vertical, -10)
            .padSettingsCard()
        }
        VStack(alignment: .leading, spacing: 16) {
            PadSettingsWords(store.state.detail)
            PadSettingsWords(SettingsCopy.howWorkoutsEarn)
            PadSettingsWords(SettingsCopy.howEffortIsMeasured)
            if let note = store.healthSourceNote { PadSettingsWords(note) }
            if let error = store.errorMessage { PadSettingsWords(error, colour: IronroadStyle.decayText) }
        }
        .padSettingsCard()
        VStack(alignment: .leading, spacing: 4) {
            DataDeletionControl(.healthWorkouts, settings: screen.settings, deleted: screen.refreshWorkoutProgress)
            if let hevy = screen.hevySwitch {
                HevyDataDeletion(hevy: hevy, settings: screen.settings, deleted: screen.refreshWorkoutProgress)
            }
            HiddenWorkoutsDeletion(settings: screen.settings)
        }
        .padSettingsCard()
    }
}

private struct PadHeartRateCard: View {
    let title: String
    let standing: String
    let field: String
    let reset: String
    let isManual: Bool
    let identifier: String
    @Binding var typed: String
    let apply: (Double?) async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PadSettingsLabel(title)
            PadSettingsWords(standing).accessibilityIdentifier(identifier)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                TextField("", text: $typed)
                    .keyboardType(.numberPad)
                    .submitLabel(.done)
                    .onSubmit(use)
                    .padSettingsField(hint: field, isEmpty: typed.isEmpty)
                    .accessibilityIdentifier("\(identifier)-entry")
                    .phoneKeyboardField("\(identifier)-entry")
                Button(SettingsCopy.use, action: use)
                    .buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .frame(width: 64)
                    .disabled(Double(typed) == nil)
                    .accessibilityIdentifier("\(identifier)-use")
            }
            if isManual {
                PadSettingsLink(words: reset) {
                    typed = ""
                    Task { await apply(nil) }
                }
                .accessibilityIdentifier("\(identifier)-reset")
                .padding(.vertical, -8)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padSettingsCard()
    }

    private func use() {
        guard let rate = Double(typed) else { return }
        Task { await apply(rate) }
    }
}

// MARK: - Notifications

private struct PadSettingsNotifications: View {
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
                    PadSystemSettingsLink(words: SettingsCopy.openSystemSettings)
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
                .toggleStyle(PadSettingsSwitchStyle())
                .frame(minHeight: 60)
            }
        }
    }
}

// MARK: - Workout diagnostics

private struct PadSettingsDiagnostics: View {
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var sync: PhoneWorkoutSyncStatusViewModel
    let layout: SettingsPadLayout
    private typealias Status = PhoneWorkoutSyncStatusView

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let state = PhoneReadStatusView.state(isLoading: skills.isLoading, failed: skills.errorMessage != nil,
                                                  updated: skills.lastSuccessfulUpdate)
            let isCurrent = !skills.isLoading && skills.errorMessage == nil && skills.lastSuccessfulUpdate != nil
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { updated.lineLimit(1); Spacer(minLength: 0); word(state, isCurrent) }
                VStack(alignment: .leading, spacing: 6) { updated; word(state, isCurrent) }
            }
            if let error = skills.errorMessage { PadSettingsWords(error) }
            if let error = skills.cacheErrorMessage { PadSettingsWords(error) }
        }
        .padSettingsCard(padding: 20)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                PadSettingsWords(Status.title, size: 22, colour: IronroadStyle.figure)
                if sync.isLastKnown { PadSettingsWords(Status.showingSaved) }
                if let snapshot = sync.snapshot {
                    ForEach(Status.standing(snapshot), id: \.words) { PadSettingsWords($0.words) }
                } else if sync.readFailure == nil {
                    PadSettingsWords(Status.nothingYet)
                }
                if let error = sync.errorMessage { PadSettingsWords(error) }
            }
            if sync.snapshot != nil || sync.lastSuccessfulUpdate != nil {
                VStack(spacing: 14) {
                    ForEach(tileRows, id: \.first?.name) { row in
                        HStack(spacing: 14) { ForEach(row, id: \.name) { tile($0.name, $0.time) } }
                    }
                }
            }
            if let snapshot = sync.snapshot {
                if Status.awaitsFirstImport(snapshot) { PadSettingsWords(Status.noImport) }
                ForEach(Status.backlog(snapshot), id: \.self) { PadSettingsWords($0) }
            }
            PadSettingsWords(Status.readState(isLoading: sync.isLoading, hasSnapshot: sync.snapshot != nil),
                             colour: IronroadStyle.muted)
            if let error = sync.cacheErrorMessage { PadSettingsWords(error) }
        }
        .padSettingsCard(padding: 20, fills: sync.snapshot != nil)
        .containerIdentifier("phone.workout.source-status")
        TrialRecordRow()
    }

    private var tileRows: [[Status.Contact]] {
        var tiles = sync.snapshot.map(Status.contacts) ?? []
        if let time = sync.lastSuccessfulUpdate { tiles.append(.init(name: Status.lastRead, time: time)) }
        let across = layout.hasTwoColumns ? 2 : 1
        return stride(from: 0, to: tiles.count, by: across).map { Array(tiles[$0..<min($0 + across, tiles.count)]) }
    }

    private var updated: some View {
        PadSettingsWords(skills.lastSuccessfulUpdate.map(PhoneReadStatusView.lastUpdated) ?? PhoneReadStatusView.nothingYet,
                         size: PadPanes.Size.button)
    }

    private func word(_ state: String, _ isCurrent: Bool) -> some View {
        PadSettingsWords(state, size: PadPanes.Size.button, colour: isCurrent ? IronroadStyle.progress : IronroadStyle.muted)
    }

    private func tile(_ name: String, _ time: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PadSettingsWords(name, colour: IronroadStyle.muted)
            IronroadStyle.numberText(Status.formatted(time), size: 28)
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 168, alignment: .leading)
        .padding(.horizontal, 18)
        .stoneSurface(Color(red: 0.17, green: 0.165, blue: 0.13), border: IronroadStyle.skillBevel.opacity(0.8),
                      cornerRadius: 5, seed: 4_123)
    }
}

// MARK: - What's new

private struct PadSettingsWhatsNew: View {
    let layout: SettingsPadLayout
    private static let dateWidth: CGFloat = 190
    /// The room a date and its label need, which the first notes share.
    private static let dateHeight: CGFloat = 58

    var body: some View {
        let releases = ReleaseLog.current.releases
        ScrollView {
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
        .scrollIndicators(.hidden)
        .contentMargins(.vertical, 8, for: .scrollContent)
        .frame(maxHeight: .infinity)
        .padSettingsStone()
        .clipShape(RoundedRectangle(cornerRadius: 7))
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
