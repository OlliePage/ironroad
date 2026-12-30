import IronroadCore
import SwiftUI
import UIKit

struct SettingsScreen: View {
    @ObservedObject var settings: ConnectionSettings
    let energyStore: RecoveryEnergyStore?
    let cardioStore: CardioAwardStore?
    let prayerStore: PrayerAwardStore?
    let decayPauseStore: PhoneDecayPauseStore?
    let fadingSpeedStore: PhoneFadingSpeedStore?
    let lockScreenPanel: TrainPanelHost?
    let nearbyHeart: NearbyHeart?
    let hevySwitch: PhoneHevySwitchStore?
    let hevyConnection: PhoneHevyConnectionStore?
    let workoutHistory: PhoneAdventureLogViewModel?
    let friends: FriendsStore?
    let bodyMassStore: PhoneBodyMassStore?
    let bodyMassHealthSyncStore: BodyMassHealthSyncStore?
    let skillModel: SkillGridViewModel?
    let syncStatus: PhoneWorkoutSyncStatusViewModel?
    let refreshWorkoutProgress: () async -> Void
    @ObservedObject var notifications: PhoneNotificationCoordinator
    private let onClose: (() -> Void)?
    /// Where a full setup code takes the player once it has connected them.
    let onConnected: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// What is open and typed. The root screen holds it, so a window that
    /// turns or narrows keeps it; a proof or a test lets the screen hold its own.
    private let givenForm: SettingsForm?
    @State private var ownForm: SettingsForm
    private var form: SettingsForm { givenForm ?? ownForm }

    init(
        settings: ConnectionSettings,
        energyStore: RecoveryEnergyStore? = nil,
        notifications: PhoneNotificationCoordinator,
        bodyMassStore: PhoneBodyMassStore? = nil,
        bodyMassHealthSyncStore: BodyMassHealthSyncStore? = nil,
        skillModel: SkillGridViewModel? = nil,
        syncStatus: PhoneWorkoutSyncStatusViewModel? = nil,
        refreshWorkoutProgress: @escaping () async -> Void = {},
        onClose: (() -> Void)? = nil,
        onConnected: (() -> Void)? = nil,
        form: SettingsForm? = nil,
        cardioStore: CardioAwardStore? = nil,
        prayerStore: PrayerAwardStore? = nil,
        decayPauseStore: PhoneDecayPauseStore? = nil,
        fadingSpeedStore: PhoneFadingSpeedStore? = nil,
        lockScreenPanel: TrainPanelHost? = nil,
        nearbyHeart: NearbyHeart? = nil,
        hevySwitch: PhoneHevySwitchStore? = nil,
        hevyConnection: PhoneHevyConnectionStore? = nil,
        workoutHistory: PhoneAdventureLogViewModel? = nil,
        friends: FriendsStore? = nil
    ) {
        self.settings = settings
        self.energyStore = energyStore
        self.cardioStore = cardioStore
        self.prayerStore = prayerStore
        self.decayPauseStore = decayPauseStore
        self.fadingSpeedStore = fadingSpeedStore
        self.lockScreenPanel = lockScreenPanel
        self.nearbyHeart = nearbyHeart
        self.hevySwitch = hevySwitch
        self.hevyConnection = hevyConnection
        self.workoutHistory = workoutHistory
        self.friends = friends
        self.bodyMassStore = bodyMassStore
        self.bodyMassHealthSyncStore = bodyMassHealthSyncStore
        self.skillModel = skillModel
        self.syncStatus = syncStatus
        self.refreshWorkoutProgress = refreshWorkoutProgress
        self.notifications = notifications
        self.onClose = onClose
        self.onConnected = onConnected
        givenForm = form
        _ownForm = State(initialValue: form ?? SettingsForm(settings: settings))
    }

    /// An iPad asks again whenever the switches come to the front. Any the
    /// player has changed and not saved yet are left alone.
    func readAlerts() async {
        await notifications.refreshAuthorizationAndRegistration()
        if notifications.hasUnsavedPreferences { return }
        await notifications.loadPreferences()
    }

    /// The rows whose part of the app is not running are left out.
    var list: SettingsList {
        var missing: Set<SettingsRow> = []
        if bodyMassStore == nil { missing.insert(.page(.bodyWeight)) }
        if friends == nil { missing.insert(.page(.name)) }
        if decayPauseStore == nil { missing.insert(.pause) }
        if fadingSpeedStore == nil || skillModel == nil { missing.insert(.page(.fadingSpeed)) }
        return SettingsList(missing: missing, showsVibration: UIDevice.current.userInterfaceIdiom == .phone,
                            showsLockScreenPanel: lockScreenPanel?.isOffered == true)
    }

    var body: some View {
        NavigationStack(path: Bindable(form).phonePath) {
            ScrollView {
                SettingsRows(screen: self, form: form, list: list)
                    .padding(.vertical, 4)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background { PhoneDestinationBackground() }
            .toolbar(.hidden, for: .navigationBar)
            .containerBackground(.clear, for: .navigation)
            .navigationDestination(for: SettingsPage.self) { page($0) }
            .accessibilityIdentifier("phone.settings.screen")
            .task(id: settings.configurationVersion) { await readAlerts() }
        }
        .tint(IronroadStyle.figure)
        .transaction { $0.animation = nil }
    }

    /// The iPhone's pages. Each but the pages in Connectors has a layout of its own on iPad.
    @ViewBuilder
    private func page(_ page: SettingsPage) -> some View {
        switch page {
        case .bodyWeight:
            if let bodyMassStore {
                PhoneBodyMassScreen(store: bodyMassStore, healthSync: bodyMassHealthSyncStore,
                                    refresh: refreshWorkoutProgress, entry: form.weight, settings: settings)
            }
        case .name:
            if let friends { cards(page) { FriendNameForm(store: friends) } }
        case .fadingSpeed:
            if let fadingSpeedStore, let skillModel {
                cards(page) { FadingSpeedChoices(store: fadingSpeedStore, skills: skillModel) }
                    .task { await fadingSpeedStore.refresh() }
            }
        case .notifications: notificationPage
        case .privacy: cards(page) { PrivacyWords(size: 18).padding(14).settingsSurface() }
        case .whatsNew: whatsNewPage
        #if DEBUG
        case .avatarLab: AvatarRuntimeProofScreen()
        #endif
        default:
            cards(page) {
                connectorPage(page, form: form, isWide: false, onConnected: { if let onConnected { onConnected() } else { closeScreen() } },
                              onSaved: closeScreen)
            }
        }
    }

    private func cards<Content: View>(_ page: SettingsPage, @ViewBuilder content: @escaping () -> Content) -> some View {
        PhoneSettingsPage(title: page.title, identifier: "phone.settings.\(page.rawValue).screen", isList: false,
                          depth: page.path.count + 1, content: content)
    }

    private var whatsNewPage: some View {
        PhoneSettingsPage(title: SettingsPage.whatsNew.title, identifier: "phone.settings.whats-new.screen") {
            if ReleaseLog.current.releases.isEmpty {
                Section {
                    Text(SettingsCopy.nothingReleased + ".")
                        .foregroundStyle(IronroadStyle.muted)
                }.listRowBackground(IronroadStyle.inset)
            } else {
                // Newest first: the log's own order, unchanged.
                ForEach(ReleaseLog.current.releases) { release in
                    Section {
                        ForEach(release.notes, id: \.self) { note in
                            IronroadStyle.wordsText(note, size: 17).foregroundStyle(IronroadStyle.cream)
                        }
                    } header: {
                        IronroadStyle.numberText(whatsNewSectionHeader(for: release), size: 17)
                    }
                    .listRowBackground(IronroadStyle.inset)
                }
            }
        }
    }

    private func whatsNewSectionHeader(for release: ReleaseLog.Release) -> String {
        guard let label = release.label, !label.isEmpty else { return release.displayDate }
        return "\(release.displayDate) · \(label)"
    }

    private var notificationPage: some View {
        PhoneSettingsPage(title: SettingsPage.notifications.title, identifier: "phone.settings.notifications.screen") {
                Section {
                    LabeledContent(SettingsCopy.applePermission) {
                        Text(notifications.authorizationState.displayName)
                            .foregroundStyle(notificationStatusColour)
                    }

                    LabeledContent("This \(DeviceWords.kind)") {
                        Text(notifications.registrationState.displayName)
                            .lineLimit(2, reservesSpace: true)
                            .foregroundStyle(IronroadStyle.cream)
                    }

                    if notifications.authorizationState == .notDetermined {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(
                                SettingsCopy.whyNotifications
                            )
                            .font(IronroadStyle.font(.body))
                            .foregroundStyle(IronroadStyle.muted)

                            Button(SettingsCopy.enableNotifications) {
                                Task {
                                    await notifications.requestPermissionFromUser()
                                }
                            }
                            .settingsRowButton()
                            .accessibilityIdentifier("phone.settings.notifications.enable")
                        }
                    }

                    if notifications.authorizationState.needsSystemSettings {
                        Button(SettingsCopy.openSystemSettings) {
                            guard let url = URL(
                                string: UIApplication.openSettingsURLString
                            ) else { return }
                            openURL(url)
                        }
                        .settingsRowButton(.quiet)
                        .accessibilityIdentifier("phone.settings.notifications.system")
                    }

                    if notifications.registrationState.offersRetry(authorization: notifications.authorizationState) {
                        Button(SettingsCopy.retryRegistration) {
                            Task { await notifications.retryRegistration() }
                        }
                        .settingsRowButton(.quiet)
                        .accessibilityIdentifier("phone.settings.notifications.retry")
                    }

                    ForEach(NotificationPreference.allCases, id: \.self) { preference in
                        Toggle(
                            preference.displayName,
                            isOn: Binding(
                                get: { notifications.isEnabled(preference) },
                                set: { notifications.set(preference, enabled: $0) }
                            )
                        )
                        .toggleStyle(SettingsSwitchStyle())
                        .disabled(notifications.preferenceRevision == nil)
                    }

                    Button(SettingsCopy.saveNotifications) {
                        Task { await notifications.savePreferences() }
                    }
                    .disabled(
                        notifications.preferenceRevision == nil
                            || notifications.isLoadingPreferences
                    )
                    .settingsRowButton()
                    .accessibilityIdentifier("phone.settings.notifications.save")
                } header: {
                    Text(SettingsCopy.workoutAlerts).font(IronroadStyle.gameFont(size: 17))
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(SettingsCopy.notificationsRule)
                        if let note = Self.deliveryNote(notifications.authorizationState) { Text(note) }
                        if let message = notifications.registrationMessage {
                            Text(message)
                                .foregroundStyle(IronroadStyle.lagging)
                        }
                        if let message = notifications.preferenceMessage {
                            Text(message)
                                .foregroundStyle(
                                    notifications.hasPreferenceConflict
                                        ? IronroadStyle.levelUp
                                        : IronroadStyle.muted
                                )
                        }
                    }
                }
                .listRowBackground(IronroadStyle.inset)
        }
    }

    /// What Apple's own answer means for the alerts chosen above.
    static func deliveryNote(_ state: PhoneNotificationAuthorizationState) -> String? {
        switch state {
        case .provisional: SettingsCopy.deliveredQuietly
        case .ephemeral: SettingsCopy.deliveredForNow
        case .denied: SettingsCopy.notificationsDenied
        case .notDetermined, .authorized: nil
        }
    }

    private func closeScreen() {
        if let onClose { onClose() } else { dismiss() }
    }

    private var notificationStatusColour: Color { Self.colour(of: notifications.authorizationState) }

    static func colour(of state: PhoneNotificationAuthorizationState) -> Color {
        switch state {
        case .authorized: IronroadStyle.progress
        case .provisional, .ephemeral: IronroadStyle.levelUp
        case .notDetermined: IronroadStyle.muted
        case .denied: IronroadStyle.decayText
        }
    }

}

/// The setup code and the keys are typed into these on iPhone and iPad alike.
/// Plain fields: iOS offers to fill or invent a password in any other kind.
struct SetupCodeField: View {
    @Binding var setupCode: String
    var placeholder = ConnectionCopy.setupCodeField

    var body: some View {
        TextField(placeholder, text: $setupCode)
            .textContentType(.none)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .foregroundStyle(IronroadStyle.cream)
            .accessibilityIdentifier("phone.settings.setup-code")
    }
}

/// The placeholder must never be the address the owner is meant to type. It
/// was, and on a real phone it rendered in link blue, so an empty field was
/// indistinguishable from a filled one and Done refused a form that looked
/// complete (2026-09-06).
struct ServerAddressField: View {
    @Binding var address: String

    var body: some View {
        TextField("https://example.com", text: $address)
            .textContentType(.URL)
            .keyboardType(.URL)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .foregroundStyle(IronroadStyle.cream)
            .accessibilityIdentifier("phone.settings.server-url")
    }
}

struct AccessKeyFields: View {
    @Binding var readKey: String
    @Binding var appWriteKey: String
    @Binding var notificationWriteKey: String
    /// The iPad draws each in a box of its own; a list on iPhone gives each a row.
    var boxed = false

    var body: some View {
        TextField("Access key", text: $readKey)
            .accessKey("phone.settings.read-key", boxed: boxed)
        TextField("App write key", text: $appWriteKey)
            .accessKey("phone.settings.app-write-key", boxed: boxed)
        TextField("Notification write key", text: $notificationWriteKey)
            .accessKey("phone.settings.notification-write-key", boxed: boxed)
    }
}

private extension View {
    @ViewBuilder
    func accessKey(_ id: String, boxed: Bool) -> some View {
        let field = textContentType(.none)
            .privacySensitive()
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .foregroundStyle(IronroadStyle.cream)
            .accessibilityIdentifier(id)
        if boxed { field.padSettingsField().phoneKeyboardField(id) } else { field.phoneKeyboardField(id) }
    }
}

/// A button in Settings, on iPhone and iPad: the page's main one in bronze, or a
/// quieter one in stone. Plain words in a list never looked like something to press.
struct SettingsButtonStyle: ButtonStyle {
    enum Weight { case main, quiet }
    var weight = Weight.main
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.houseFont(size: PadPanes.Size.button))
            .foregroundStyle(weight == .main ? IronroadStyle.figure : IronroadStyle.cream)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .stoneSurface(weight == .main ? IronroadStyle.phoneSelectedTile : IronroadStyle.frame,
                          border: weight == .main ? Color(hex: 0xA67C45) : IronroadStyle.skillBevel,
                          cornerRadius: 5, seed: 4_121)
            .contentShape(Rectangle())
            .brightness(configuration.isPressed ? 0.08 : 0)
            .opacity(isEnabled ? 1 : 0.55)
            .padHover(cornerRadius: 5)
    }
}

extension View {
    /// The same button as a row of an iPhone page. A `width` is for one that
    /// stands beside a field.
    func settingsRowButton(_ weight: SettingsButtonStyle.Weight = .main, width: CGFloat? = nil) -> some View {
        buttonStyle(SettingsButtonStyle(weight: weight))
            .frame(width: width)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
    }
}

/// Back and the page's name, on one line.
struct SettingsPageHead: View {
    let title: String
    let back: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: back) {
                Label("Back", systemImage: "chevron.left")
                    .font(IronroadStyle.gameFont(size: 18))
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.panel.back")
            .swipesBack(back)
            Text(title.uppercased()).font(IronroadStyle.gameFont(size: 24)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .foregroundStyle(IronroadStyle.figure)
    }
}

struct PhoneSettingsPage<Content: View>: View {
    let title: String
    let identifier: String
    /// False for a page of cards, which scrolls and is no list.
    var isList = true
    var depth = PhoneShellNavigationDepth.firstPush
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss
    @State private var keyboardFrame = CGRect.null
    @State private var viewportFrame = CGRect.zero
    @State private var focusedField: String?

    private var keyboardOverlap: CGFloat {
        guard !keyboardFrame.isNull, keyboardFrame.intersects(viewportFrame) else { return 0 }
        return max(0, viewportFrame.maxY - keyboardFrame.minY)
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsPageHead(title: title) { dismiss() }.padding(.horizontal, isList ? 12 : 2)
            ScrollViewReader { scroll in
                scroller
                    .task { await showFoot(scroll) }
                    .font(IronroadStyle.font(.body, size: 17))
                    .foregroundStyle(IronroadStyle.cream)
                    .listSectionSpacing(14)
                    .scrollContentBackground(.hidden)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        Color.clear.frame(height: keyboardOverlap).allowsHitTesting(false)
                    }
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: PhoneSettingsViewportFrame.self,
                                                   value: proxy.frame(in: .global))
                        }
                    }
                    .onPreferenceChange(PhoneSettingsViewportFrame.self) { viewportFrame = $0 }
                    .onPreferenceChange(PhoneSettingsFocusedField.self) { focusedField = $0 }
                    .onChange(of: focusedField) { _, field in
                        if let field { scroll.scrollTo(field, anchor: .top) }
                    }
                    // The list can pass the page's old end only once it has the
                    // keyboard's room below, and that comes before or after focus.
                    .onScrollGeometryChange(for: CGFloat.self, of: \.contentInsets.bottom) { room, newRoom in
                        if newRoom > room, let focusedField { scroll.scrollTo(focusedField, anchor: .top) }
                    }
            }
        }
        .background { PhoneDestinationBackground() }
        .containerBackground(.clear, for: .navigation)
        .tint(IronroadStyle.figure)
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: PhoneShellNavigationDepthPreferenceKey.self, value: depth)
        .containerIdentifier(identifier)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            keyboardFrame = note.keyboardFrameInWindow ?? .null
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardFrame = .null
        }
    }

    @ViewBuilder private var scroller: some View {
        if isList {
            Form {
                content()
                #if DEBUG
                if TrainFixture.showsFoot {
                    Color.clear.frame(height: 1).id("settings.foot")
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                #endif
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    content()
                    #if DEBUG
                    if TrainFixture.showsFoot { Color.clear.frame(height: 1).id("settings.foot") }
                    #endif
                }
                .padding(.top, 6).padding(.bottom, 14)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
    }

    /// For a photograph of the page's end, which `--ironroad-train-foot` asks for.
    private func showFoot(_ scroll: ScrollViewProxy) async {
        #if DEBUG
        guard TrainFixture.showsFoot else { return }
        try? await Task.sleep(for: .seconds(1))
        scroll.scrollTo("settings.foot", anchor: .bottom)
        #endif
    }
}

private struct PhoneSettingsViewportFrame: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

struct PhoneSettingsFocusedField: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) { value = nextValue() ?? value }
}

private struct PhoneKeyboardField: ViewModifier {
    let id: String
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content.focused($focused).id(id)
            .preference(key: PhoneSettingsFocusedField.self, value: focused ? id : nil)
    }
}

extension View {
    /// Scrolls the row to the top of its settings page while it is typed in,
    /// clear of the keyboard and of a "Done" button floating above it. It goes
    /// on the whole row: a Form never finds an id that is only on part of one.
    func phoneKeyboardField(_ id: String) -> some View { modifier(PhoneKeyboardField(id: id)) }
}

extension RecoveryEnergyStore {
    /// On an iPad, where the nights in its Health come from. Nil on an iPhone.
    var healthSourceNote: String? {
        guard sleepSwitchIsOn else { return HealthSourceNote.beforeTurningOn(device: DeviceWords.kind) }
        guard sleepState == .enabledNoData || sleepIsMissing else { return nil }
        return HealthSourceNote.nothingRecent(device: DeviceWords.kind, newest: nil, now: Date())
    }
}

extension CardioAwardStore {
    /// On an iPad, where the workouts in its Health come from. Nil on an iPhone.
    var healthSourceNote: String? {
        guard enabled else { return HealthSourceNote.beforeTurningOn(device: DeviceWords.kind) }
        guard state == .active || state == .enabledNoData else { return nil }
        return HealthSourceNote.nothingRecent(device: DeviceWords.kind, newest: lastRecordedAward?.occurredAt, now: Date())
    }
}
