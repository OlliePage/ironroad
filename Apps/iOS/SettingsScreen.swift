import IronroadCore
import SwiftUI
import UIKit

struct SettingsScreen: View {
    @ObservedObject var settings: ConnectionSettings
    private let energyStore: RecoveryEnergyStore?
    private let cardioStore: CardioAwardStore?
    private let prayerStore: PrayerAwardStore?
    private let decayPauseStore: PhoneDecayPauseStore?
    private let bodyMassStore: PhoneBodyMassStore?
    private let bodyMassHealthSyncStore: BodyMassHealthSyncStore?
    private let skillModel: SkillGridViewModel?
    private let syncStatus: PhoneWorkoutSyncStatusViewModel?
    private let refreshWorkoutProgress: () async -> Void
    @ObservedObject var notifications: PhoneNotificationCoordinator
    private let onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var serverURLString: String
    @State private var readKey: String
    @State private var appWriteKey: String
    @State private var notificationWriteKey: String
    /// Which world the fields describe. Seeded from the saved address so an
    /// existing profile opens on its own world instead of the first one.
    @State private var selectedWorldID: String
    /// The one thing worth pasting. Everything below it is filled in from
    /// this, so the ordinary way to connect a phone is one paste and nothing
    /// else.
    @State private var setupCode = ""
    /// What the last paste did, said in one line under the field. Not an
    /// alert: a wrong code is an ordinary thing to do and should not need
    /// dismissing.
    @State private var setupCodeMessage: String?
    @State private var setupCodeFailed = false
    /// The address and the three keys, hidden by default under Developer
    /// settings. They are still three keys and still separately scoped;
    /// no player should have to look at them.
    @State private var showsDeveloperSettings = false
    /// Set for exactly one picker change: the one a setup code makes itself.
    /// Without it the picker's own handler refills the fields from what was
    /// remembered for that world -- which, for a world never saved before,
    /// is blank -- and erases the keys the code had just supplied. The UI
    /// test caught this: Done then refused a form that looked complete.
    @State private var isApplyingSetupCode = false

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
        cardioStore: CardioAwardStore? = nil,
        prayerStore: PrayerAwardStore? = nil,
        decayPauseStore: PhoneDecayPauseStore? = nil
    ) {
        self.settings = settings
        self.energyStore = energyStore
        self.cardioStore = cardioStore
        self.prayerStore = prayerStore
        self.decayPauseStore = decayPauseStore
        self.bodyMassStore = bodyMassStore
        self.bodyMassHealthSyncStore = bodyMassHealthSyncStore
        self.skillModel = skillModel
        self.syncStatus = syncStatus
        self.refreshWorkoutProgress = refreshWorkoutProgress
        self.notifications = notifications
        self.onClose = onClose
        // An unsaved phone opens on the real world, or on the first world
        // this build carries keys for when that is not the real one.
        let world = ServerWorld.world(matching: settings.serverURLString)
            ?? (settings.bundledWorlds.contains(.production) ? nil : settings.bundledWorlds.first)
            ?? ServerWorld.production
        _selectedWorldID = State(initialValue: world.id)

        // A phone that has never been configured opens on the real world with
        // its address already in the box, which is the point of the picker.
        // A phone that has been configured shows what it is actually
        // connected to, never a remembered value that differs from it.
        if settings.serverURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let fields = settings.fields(for: world)
            _serverURLString = State(initialValue: fields.urlString)
            _readKey = State(initialValue: fields.readKey)
            _appWriteKey = State(initialValue: fields.appWriteKey)
            _notificationWriteKey = State(initialValue: fields.notificationWriteKey)
        } else {
            _serverURLString = State(initialValue: settings.serverURLString)
            _readKey = State(initialValue: settings.readKey)
            _appWriteKey = State(initialValue: settings.appWriteKey)
            _notificationWriteKey = State(initialValue: settings.notificationWriteKey)
        }
    }

    private var selectedWorld: ServerWorld {
        ServerWorld.world(withID: selectedWorldID) ?? .production
    }

    /// Choosing a world fills the fields from what was remembered for it, or
    /// from its address with the keys blank. Nothing is connected until Done:
    /// this only changes what the boxes say.
    private func selectWorld(_ world: ServerWorld) {
        let fields = settings.fields(for: world)
        serverURLString = fields.urlString
        readKey = fields.readKey
        appWriteKey = fields.appWriteKey
        notificationWriteKey = fields.notificationWriteKey
    }

    /// Reads a pasted setup code into the fields. Nothing is saved here:
    /// Done still does that, so a code can be pasted, looked at, and
    /// abandoned exactly like a typed one.
    private func applySetupCode(_ pasted: String) {
        do {
            let credentials = try SetupCode.decode(pasted)
            serverURLString = credentials.urlString
            readKey = credentials.readKey
            appWriteKey = credentials.appWriteKey
            notificationWriteKey = credentials.notificationWriteKey
            // Follow the address to its world, so the picker agrees with the
            // fields instead of contradicting them. The flag covers the one
            // change this makes, so the picker's handler does not undo the
            // fill that just happened.
            if let world = ServerWorld.world(matching: credentials.urlString),
               world.id != selectedWorldID {
                isApplyingSetupCode = true
                selectedWorldID = world.id
            }
            setupCodeFailed = false
            setupCodeMessage = "Filled in \(ServerWorld.world(matching: credentials.urlString)?.name ?? "your server"). Save to connect."
            setupCode = ""
        } catch let error as SetupCode.DecodingError {
            setupCodeFailed = true
            setupCodeMessage = error.description
        } catch {
            setupCodeFailed = true
            setupCodeMessage = "That setup code could not be read."
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    settingsHeading("YOUR PREFERENCES")
                    VStack(spacing: 0) {
                        if let bodyMassStore {
                            settingsLink("Body weight", detail: "Measurements used for your training", icon: "scalemass", id: "body-mass") {
                                PhoneBodyMassScreen(store: bodyMassStore, healthSync: bodyMassHealthSyncStore,
                                                    refresh: refreshWorkoutProgress)
                            }
                            settingsDivider
                        }
                        if let energyStore {
                            settingsLink("Sleep recovery", detail: "Apple Health & Energy", icon: "moon", id: "sleep") {
                                PhoneSettingsPage(title: "Sleep recovery", identifier: "phone.settings.sleep.screen") {
                                    SettingsEnergySection(energyStore: energyStore)
                                }
                            }
                            settingsDivider
                        }
                        if let cardioStore {
                            settingsLink("Workouts from Health", detail: "Apple Health & cardio XP", icon: "heart", id: "cardio") {
                                PhoneSettingsPage(title: "Workouts from Health", identifier: "phone.settings.cardio.screen") {
                                    SettingsCardioSection(store: cardioStore)
                                }
                            }
                            settingsDivider
                        }
                        if let prayerStore {
                            settingsLink("Mindfulness from Health", detail: "Apple Health & Prayer XP", icon: "sparkles", id: "prayer") {
                                PhoneSettingsPage(title: "Mindfulness from Health", identifier: "phone.settings.prayer.screen") {
                                    SettingsPrayerSection(store: prayerStore)
                                }
                            }
                            settingsDivider
                        }
                        if let decayPauseStore {
                            settingsLink("Atrophy", detail: "Pause decay", icon: "pause.circle", id: "decay") {
                                PhoneSettingsPage(title: "Atrophy", identifier: "phone.settings.decay.screen") {
                                    SettingsDecayPauseSection(store: decayPauseStore)
                                        .task { await decayPauseStore.refresh() }
                                }
                            }
                            settingsDivider
                        }
                        settingsLink("Notifications", detail: "Choose your workout alerts", icon: "bell", id: "notifications") {
                            notificationPage
                        }
                        settingsDivider
                        CelebrationSoundsRow()
                    }
                    .settingsSurface()

                    settingsHeading("CONNECTION & SUPPORT")
                    VStack(spacing: 0) {
                        settingsLink("Connection", detail: connectionTitle, icon: "link", id: "connection") {
                            connectionPage
                        }
                        if let skillModel, let syncStatus {
                            settingsDivider
                            settingsLink("Workout diagnostics", detail: "Sync status & last update", icon: "waveform.path", id: "workout-diagnostics") {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 14) {
                                        Text("WORKOUT DIAGNOSTICS").font(IronroadStyle.gameFont(size: 22))
                                            .foregroundStyle(IronroadStyle.figure)
                                        PhoneWorkoutDiagnostics(skills: skillModel, syncStatus: syncStatus)
                                    }.padding(14)
                                }
                                .background { PhoneDestinationBackground() }
                                .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                                .accessibilityIdentifier("phone.settings.diagnostics.screen")
                            }
                        }
                        settingsDivider
                        settingsLink("What's new", detail: whatsNewDetail, icon: "newspaper", id: "whats-new") {
                            whatsNewPage
                        }
                    }
                    .settingsSurface()

                    #if DEBUG
                    settingsHeading("DEVELOPMENT")
                    settingsLink("Avatar lab — live 3D proof", detail: "Explore body shape, equipment and motion", icon: "person", id: "avatar-proof") {
                        AvatarRuntimeProofScreen()
                    }
                    #endif

                    VStack(alignment: .leading, spacing: 5) {
                        Text("IRONROAD").font(IronroadStyle.gameFont(size: 17))
                        Text(AppBuildInfo.current.versionLabel).font(.system(size: 12))
                        Text("Build \(AppBuildInfo.current.sourceLabel)").font(.system(size: 10, design: .monospaced))
                    }
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(.horizontal, 4)
                    .accessibilityIdentifier("phone.settings.app-version")
                }
                .padding(14)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background { PhoneDestinationBackground() }
            .toolbar(.hidden, for: .navigationBar)
            .accessibilityIdentifier("phone.settings.screen")
            .task {
                await notifications.refreshAuthorizationAndRegistration()
                await notifications.loadPreferences()
            }
        }
        .tint(IronroadStyle.figure)
        .transaction { $0.animation = nil }
    }

    private func settingsHeading(_ title: String) -> some View {
        Text(title).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.header)
            .padding(.horizontal, 4)
    }

    private var settingsDivider: some View {
        Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.25)).frame(height: 1).padding(.horizontal, 12)
    }

    private func settingsLink<Destination: View>(_ title: String, detail: String,
        icon: String, id: String, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 13) {
                Image(systemName: icon).font(.system(size: 21, weight: .regular))
                    .foregroundStyle(IronroadStyle.header).frame(width: 29).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                    Text(detail).font(.system(size: 11)).foregroundStyle(IronroadStyle.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .phoneLinkIndicatorHidden()
        .accessibilityIdentifier("phone.settings.\(id)")
    }

    /// What this build offers above the fold. Asked of the profile, so the
    /// preview profile a UI test meets never reports the owner's keys.
    private var connectionLayout: ConnectionPageLayout {
        ConnectionPageLayout(bundledWorlds: settings.bundledWorlds)
    }

    /// The page a player meets says what the phone is connected to and asks
    /// for one thing: a world by name on a build that carries keys, the
    /// setup code on one that does not (app audit F08, F09). The address,
    /// the three keys and every world without keys are folded under
    /// Developer settings.
    private var connectionPage: some View {
        let layout = connectionLayout
        return PhoneSettingsPage(title: "Connection", identifier: "phone.settings.connection.screen") {
                Section {
                    connectionStatus

                    if layout.leadsWithSetupCode {
                        setupCodeRows
                    } else {
                        if layout.showsWorldPicker {
                            worldPicker(layout.worldChoices)
                        }

                        Text(selectedWorld.summary)
                            .font(.footnote)
                            .foregroundStyle(IronroadStyle.muted)

                        // Picking a world is the whole of setup on a build
                        // that carries its owner's keys: the address and all
                        // three keys arrive with the choice, and Save
                        // connects (Ollie, 2026-09-07). Said out loud,
                        // because fields that fill themselves are otherwise
                        // unnerving.
                        Label(
                            "Access is included in this build.",
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(IronroadStyle.progress)
                        .accessibilityIdentifier("phone.settings.stored-keys")
                    }

                    if let error = settings.persistenceErrorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.footnote)
                            .accessibilityIdentifier("phone.settings.error")
                    }
                } header: {
                    Text("Your world").font(IronroadStyle.gameFont(size: 17))
                } footer: {
                    Text(layout.leadsWithSetupCode
                         ? "Paste the setup code you were given. It starts with IRONROAD1. Save to connect; it is stored securely on this iPhone."
                         : "Choose a world, then save to connect.")
                }
                .listRowBackground(IronroadStyle.inset)

                Section {
                    // Folded away, not removed. The only reasons to open this
                    // are pointing at another server, rotating one key on its
                    // own and reading an error about a specific one.
                    // An explicit button rather than a DisclosureGroup: the
                    // group's header did not reliably toggle under UI test,
                    // and a control whose only job is to show these fields
                    // should not be the subtle part of the screen. The
                    // identifier predates the developer section and is kept
                    // for the UI tests that open it.
                    Button {
                        showsDeveloperSettings.toggle()
                    } label: {
                        HStack {
                            Text(showsDeveloperSettings ? "Hide developer settings" : "Developer settings")
                            Spacer()
                            Image(
                                systemName: showsDeveloperSettings
                                    ? "chevron.up" : "chevron.down"
                            )
                            .foregroundStyle(IronroadStyle.muted)
                        }
                    }
                    .accessibilityIdentifier("phone.settings.keys-disclosure")

                    if showsDeveloperSettings {
                        if layout.leadsWithSetupCode {
                            worldPicker(ServerWorld.all)

                            Text(selectedWorld.summary)
                                .font(.footnote)
                                .foregroundStyle(IronroadStyle.muted)
                        } else {
                            setupCodeRows
                        }

                        // The placeholder must never be the address the owner
                        // is meant to type. It was, and on a real phone it
                        // rendered in link blue, so an empty field was
                        // indistinguishable from a filled one and Done refused
                        // a form that looked complete (2026-09-06).
                        TextField("https://example.com", text: $serverURLString)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .foregroundStyle(IronroadStyle.cream)
                            .accessibilityIdentifier("phone.settings.server-url")

                        accessKeyField("Access key", text: $readKey,
                                       identifier: "phone.settings.read-key")
                        accessKeyField("App write key", text: $appWriteKey,
                                       identifier: "phone.settings.app-write-key")
                        accessKeyField("Notification write key", text: $notificationWriteKey,
                                       identifier: "phone.settings.notification-write-key")
                    }
                } footer: {
                    if showsDeveloperSettings {
                        Text("For testing: the server address and its three keys, each stored securely on this iPhone.")
                    }
                }
                .listRowBackground(IronroadStyle.inset)
            Section {
                Button("Save connection") { saveConnection() }
                    .font(IronroadStyle.gameFont(size: 20))
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .accessibilityLabel("Save Settings")
                    .accessibilityIdentifier("phone.settings.save")
            }.listRowBackground(IronroadStyle.inset)
        }
        // On the page, not on the picker: the picker is often folded away
        // or absent, and a setup code still moves the selection. Were this
        // on the picker, the flag a code sets would outlive the change it
        // covers and swallow the next real choice.
        .onChange(of: selectedWorldID) { _, newValue in
            guard !isApplyingSetupCode else {
                isApplyingSetupCode = false
                return
            }
            guard let world = ServerWorld.world(withID: newValue) else { return }
            selectWorld(world)
        }
    }

    /// What is saved, not what the fields say: the fields are only a draft
    /// until Save.
    private var connectionStatus: some View {
        let connected = settings.configuration != nil
        return VStack(alignment: .leading, spacing: 4) {
            Label(
                ConnectionPageLayout.statusLine(
                    connectedURLString: connected ? settings.serverURLString : nil
                ),
                systemImage: connected ? "checkmark.circle.fill" : "circle.dashed"
            )
            .foregroundStyle(connected ? IronroadStyle.progress : IronroadStyle.muted)
            if connected, settings.writeConfiguration == nil {
                Text("This connection can show your progress but cannot change anything. A full setup code unlocks lamps, drops and Health XP.")
                    .font(.footnote)
                    .foregroundStyle(IronroadStyle.muted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("phone.settings.connection-status")
    }

    private func worldPicker(_ worlds: [ServerWorld]) -> some View {
        Picker("World", selection: $selectedWorldID) {
            ForEach(worlds) { world in
                Text(world.name).tag(world.id)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("phone.settings.world")
    }

    /// The one paste that fills in everything. First on a build without
    /// keys, never inside a fold (audit F09).
    @ViewBuilder
    private var setupCodeRows: some View {
        HStack {
            TextField("Paste a setup code", text: $setupCode)
                .textContentType(.none)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .foregroundStyle(IronroadStyle.cream)
                .accessibilityIdentifier("phone.settings.setup-code")
                .submitLabel(.done)
                // Return applies it. One less control to find, and the
                // button below can sit under the keyboard where it is hard
                // to reach.
                .onSubmit { applySetupCode(setupCode) }

            Button("Paste") {
                guard let pasted = UIPasteboard.general.string else {
                    setupCodeFailed = true
                    setupCodeMessage = "There is nothing on the clipboard."
                    return
                }
                applySetupCode(pasted)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("phone.settings.setup-code.paste")
        }

        if let message = setupCodeMessage {
            Label(
                message,
                systemImage: setupCodeFailed
                    ? "exclamationmark.triangle.fill"
                    : "checkmark.circle.fill"
            )
            .font(.footnote)
            .foregroundStyle(setupCodeFailed ? .red : IronroadStyle.progress)
            .accessibilityIdentifier("phone.settings.setup-code.message")
        }

        if !setupCode.isEmpty {
            Button("Use this code") {
                applySetupCode(setupCode)
            }
            .accessibilityIdentifier("phone.settings.setup-code.apply")
        }
    }

    /// An API key, not a password. A field marked as a password -- three of
    /// them in a row read to iOS as a sign-up form -- drew "Use Strong
    /// Password?" over the field and offered to replace the key with a
    /// generated one (audit F11). A plain field with no content type gets no
    /// AutoFill, no correction and no capitals. `AccessKeyFieldScanTests`
    /// fails if a password content type comes back to any Apps/ source.
    private func accessKeyField(_ title: String, text: Binding<String>,
                                identifier: String) -> some View {
        TextField(title, text: text)
            .textContentType(.none)
            .keyboardType(.asciiCapable)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .privacySensitive()
            .foregroundStyle(IronroadStyle.cream)
            .accessibilityIdentifier(identifier)
    }

    /// The latest release's display date, or a plain fallback for the
    /// unlikely case the bundled log is empty.
    private var whatsNewDetail: String {
        ReleaseLog.current.releases.first?.displayDate ?? "Nothing recorded yet"
    }

    private var whatsNewPage: some View {
        PhoneSettingsPage(title: "What's new", identifier: "phone.settings.whats-new.screen") {
            if ReleaseLog.current.releases.isEmpty {
                Section {
                    Text("Nothing recorded yet.")
                        .foregroundStyle(IronroadStyle.muted)
                }.listRowBackground(IronroadStyle.inset)
            } else {
                // Newest first: the log's own order, unchanged.
                ForEach(ReleaseLog.current.releases) { release in
                    Section {
                        ForEach(release.notes, id: \.self) { note in
                            Text(note).foregroundStyle(IronroadStyle.cream)
                        }
                    } header: {
                        Text(whatsNewSectionHeader(for: release)).font(IronroadStyle.gameFont(size: 17))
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
        PhoneSettingsPage(title: "Notifications", identifier: "phone.settings.notifications.screen") {
                Section {
                    LabeledContent("Apple permission") {
                        Text(notifications.authorizationState.displayName)
                            .foregroundStyle(notificationStatusColour)
                    }

                    LabeledContent("This iPhone") {
                        Text(notifications.registrationState.displayName)
                            .lineLimit(2, reservesSpace: true)
                            .foregroundStyle(IronroadStyle.cream)
                    }

                    if notifications.authorizationState == .notDetermined {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(
                                "Get an alert when your workout rewards are ready."
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(IronroadStyle.muted)

                            Button("Enable workout notifications") {
                                Task {
                                    await notifications.requestPermissionFromUser()
                                }
                            }
                            .accessibilityIdentifier("phone.settings.notifications.enable")
                        }
                    }

                    if notifications.authorizationState.needsSystemSettings {
                        Button("Open System Settings") {
                            guard let url = URL(
                                string: UIApplication.openSettingsURLString
                            ) else { return }
                            openURL(url)
                        }
                        .accessibilityIdentifier("phone.settings.notifications.system")
                    }

                    if notifications.registrationState == .retryRequired {
                        Button("Retry device registration") {
                            Task { await notifications.retryRegistration() }
                        }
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
                        .disabled(notifications.preferenceRevision == nil)
                    }

                    Button("Save notification preferences") {
                        Task { await notifications.savePreferences() }
                    }
                    .disabled(
                        notifications.preferenceRevision == nil
                            || notifications.isLoadingPreferences
                    )
                    .accessibilityIdentifier("phone.settings.notifications.save")
                } header: {
                    Text("Workout alerts").font(IronroadStyle.gameFont(size: 17))
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(
                            "Choose which alerts you receive. Apple permissions and Focus still apply."
                        )
                        if notifications.authorizationState == .provisional {
                            Text(
                                "Apple is delivering notifications quietly. Open System Settings to allow prominent alerts."
                            )
                        } else if notifications.authorizationState == .ephemeral {
                            Text(
                                "Apple granted temporary delivery. Open System Settings to review it."
                            )
                        } else if notifications.authorizationState == .denied {
                            Text(
                                "Notifications are denied. Ironroad will not ask again inside the app; change permission in System Settings."
                            )
                        }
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

    private func saveConnection() {
        if settings.save(serverURLString: serverURLString, readKey: readKey,
                         appWriteKey: appWriteKey, notificationWriteKey: notificationWriteKey) {
            settings.remember(ServerWorldCredentials(urlString: serverURLString,
                readKey: readKey, appWriteKey: appWriteKey,
                notificationWriteKey: notificationWriteKey), for: selectedWorld)
            closeScreen()
        }
    }

    private func closeScreen() {
        if let onClose { onClose() } else { dismiss() }
    }

    private var notificationStatusColour: Color {
        switch notifications.authorizationState {
        case .authorized: IronroadStyle.progress
        case .provisional, .ephemeral: IronroadStyle.levelUp
        case .notDetermined: IronroadStyle.muted
        case .denied: IronroadStyle.decayText
        }
    }

    private var connectionTitle: String {
        guard settings.configuration != nil else { return "Not connected" }
        return settings.writeConfiguration == nil
            || settings.notificationWriteConfiguration == nil
            ? "Read access ready"
            : "Connected"
    }
}

private struct SettingsEnergySection: View {
    @ObservedObject var energyStore: RecoveryEnergyStore
    @Environment(\.openURL) private var openURL

    var body: some View {
                Section {
                    Toggle(
                        isOn: Binding(
                            get: { energyStore.sleepRecoveryEnabled },
                            set: { enabled in
                                Task {
                                    await energyStore.setSleepRecoveryEnabled(enabled)
                                }
                            }
                        )
                    ) {
                        HStack(spacing: 10) {
                            RecoverySleepMoonIcon()
                                .frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sleep recovery")
                                    .foregroundStyle(IronroadStyle.cream)
                                Text(energyStore.sleepState.title)
                                    .font(.system(size: 11))
                                    .lineLimit(2, reservesSpace: true)
                                    .foregroundStyle(IronroadStyle.muted)
                            }
                        }
                    }
                    .tint(IronroadStyle.progress)

                    if energyStore.sleepRecoveryEnabled {
                        Button("Review Apple Health access") {
                            guard let url = URL(
                                string: UIApplication.openSettingsURLString
                            ) else { return }
                            openURL(url)
                        }
                    }
                } header: {
                    Text("Energy").font(IronroadStyle.gameFont(size: 17))
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(energyStore.sleepState.detail).lineLimit(3, reservesSpace: true)
                        Text(
                            "Sleep restores Energy. It does not award skill XP."
                        )
                        if let error = energyStore.errorMessage {
                            Text(error)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .listRowBackground(IronroadStyle.well)
    }
}

/// The diary celebration's own switch (nt-diary-celebration, DESIGN.md §4):
/// firework sounds, off by default, never a melody. Purely local — no
/// server round trip, unlike the notification preferences above it.
struct CelebrationSoundsRow: View {
    @AppStorage("diaryCelebrationSoundsEnabled") private var soundsEnabled = false

    var body: some View {
        Toggle(isOn: $soundsEnabled) {
            HStack(spacing: 13) {
                Image(systemName: "sparkles").font(.system(size: 21, weight: .regular))
                    .foregroundStyle(IronroadStyle.header).frame(width: 29).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(DiaryCopy.celebrationSoundsSetting).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                    Text(DiaryCopy.celebrationSoundsSettingSubtitle).font(.system(size: 11)).foregroundStyle(IronroadStyle.muted)
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 15)
        .tint(IronroadStyle.phoneBronze)
        .accessibilityIdentifier("phone.settings.celebration-sounds")
    }
}

struct SettingsCardioSection: View {
    @ObservedObject var store: CardioAwardStore
    @Environment(\.openURL) private var openURL
    /// A maximum typed but not yet applied. Applied only by "Use", so a
    /// half-typed number never changes the scoring.
    @State private var maximumEntry = ""
    /// A resting rate typed but not yet applied, for the same reason.
    @State private var restingEntry = ""

    var body: some View {
        Section {
            Toggle(
                isOn: Binding(
                    get: { store.enabled },
                    set: { enabled in
                        Task { await store.setEnabled(enabled) }
                    }
                )
            ) {
                HStack(spacing: 10) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(IronroadStyle.decayText)
                        .frame(width: 30, height: 30)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Recorded workouts")
                            .foregroundStyle(IronroadStyle.cream)
                        Text(store.state.title)
                            .font(.system(size: 11))
                            .lineLimit(2, reservesSpace: true)
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
            }
            .tint(IronroadStyle.progress)
            .accessibilityIdentifier("phone.settings.cardio.toggle")

            if store.enabled {
                LabeledContent("Maximum heart rate") {
                    Text(Self.maximumDescription(store))
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityIdentifier("phone.settings.cardio.maximum")
                HStack {
                    TextField("Set a maximum in bpm", text: $maximumEntry)
                        .keyboardType(.numberPad)
                        .foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("phone.settings.cardio.maximum-entry")
                    Button("Use") {
                        Task { await store.setMaximumHeartRateOverride(Double(maximumEntry)) }
                    }
                    .buttonStyle(.borderless)
                    .disabled(Double(maximumEntry) == nil)
                    .accessibilityIdentifier("phone.settings.cardio.maximum-use")
                }
                if store.maximumHeartRateSource == .manual {
                    Button("Use Health's figure instead") {
                        maximumEntry = ""
                        Task { await store.setMaximumHeartRateOverride(nil) }
                    }
                    .accessibilityIdentifier("phone.settings.cardio.maximum-reset")
                }
                LabeledContent("Resting heart rate") {
                    Text(Self.restingDescription(store))
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityIdentifier("phone.settings.cardio.resting")
                HStack {
                    TextField("Set a resting rate in bpm", text: $restingEntry)
                        .keyboardType(.numberPad)
                        .foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("phone.settings.cardio.resting-entry")
                    Button("Use") {
                        Task { await store.setRestingHeartRateOverride(Double(restingEntry)) }
                    }
                    .buttonStyle(.borderless)
                    .disabled(Double(restingEntry) == nil)
                    .accessibilityIdentifier("phone.settings.cardio.resting-use")
                }
                if store.restingHeartRateSource == .manual {
                    Button("Use Health's resting rate instead") {
                        restingEntry = ""
                        Task { await store.setRestingHeartRateOverride(nil) }
                    }
                    .accessibilityIdentifier("phone.settings.cardio.resting-reset")
                }
                if let last = store.lastRecordedAward {
                    LabeledContent("Last recorded") {
                        Text("\(last.skill.displayName) +\(Self.xp(last.xp)) base XP")
                            .foregroundStyle(IronroadStyle.cream)
                    }
                    .accessibilityIdentifier("phone.settings.cardio.last")
                    if let detail = Self.detail(for: last) {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(IronroadStyle.muted)
                            .accessibilityIdentifier("phone.settings.cardio.last-detail")
                    }
                }
                if store.pendingWorkoutCount > 0 {
                    LabeledContent("Waiting") {
                        Text("\(store.pendingWorkoutCount)")
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
                Button("Review Apple Health access") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    openURL(url)
                }
            }
        } header: {
            Text("Cardio").font(IronroadStyle.gameFont(size: 17))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(store.state.detail).lineLimit(3, reservesSpace: true)
                Text(
                    "A workout recorded in Apple Health earns Endurance or Conditioning XP, scored on this iPhone from its heart rate."
                )
                Text(
                    "Effort is measured on heart-rate reserve, as Fitness measures its zones: how far each reading sits between your resting and maximum heart rate. Bands two to five are Fitness's zones two to five."
                )
                if let error = store.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }
        }
        .listRowBackground(IronroadStyle.well)
    }

    private static func xp(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value.rounded())) ?? "\(Int(value.rounded()))"
    }

    private static func maximumDescription(_ store: CardioAwardStore) -> String {
        guard let maximum = store.maximumHeartRate else { return "Not read yet" }
        let figure = "\(Int(maximum.rounded())) bpm"
        guard let source = store.maximumHeartRateSource else { return figure }
        return "\(figure), \(source.title)"
    }

    private static func restingDescription(_ store: CardioAwardStore) -> String {
        guard let resting = store.restingHeartRate else { return "Not read yet" }
        let figure = "\(Int(resting.rounded())) bpm"
        guard let source = store.restingHeartRateSource else { return figure }
        return "\(figure), \(source.title)"
    }

    /// How the last award was reached: minutes that scored, points, the
    /// median against the maximum, and the minutes in each band, so the
    /// figure can be checked against what Fitness showed for the same
    /// workout.
    private static func detail(for award: CardioAwardRecordedSummary) -> String? {
        // The kilocalorie fallback has no bands, no median and zero points;
        // a "0 points" line under a real award would only mislead.
        guard let points = award.points, let minutes = award.scoredMinutes,
              award.medianIntensityPercent != nil
        else { return nil }
        var parts = [
            "\(Int(minutes.rounded())) min scored",
            "\(Int(points.rounded())) points"
        ]
        if let median = award.medianIntensityPercent, let maximum = award.maximumHeartRate {
            if award.intensityBasis == .reserve, let resting = award.restingHeartRate {
                parts.append(
                    "median \(Int(median.rounded()))% of reserve (rest \(Int(resting.rounded())), max \(Int(maximum.rounded())) bpm)"
                )
            } else {
                parts.append("median \(Int(median.rounded()))% of \(Int(maximum.rounded())) bpm")
            }
        }
        if let bands = award.bandMinutes {
            let minutesByBand = [bands.band1, bands.band2, bands.band3, bands.band4, bands.band5]
                .map { String(Int($0.rounded())) }
                .joined(separator: " / ")
            parts.append("bands 1 to 5: \(minutesByBand) min")
            if bands.belowBands >= 0.5 {
                parts.append("\(Int(bands.belowBands.rounded())) min below band 1")
            }
        }
        return parts.joined(separator: " · ")
    }
}

private struct PhoneWorkoutDiagnostics: View {
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var syncStatus: PhoneWorkoutSyncStatusViewModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PhoneReadStatusView(lastSuccessfulUpdate: skills.lastSuccessfulUpdate,
                isLoading: skills.isLoading, errorMessage: skills.errorMessage,
                cacheErrorMessage: skills.cacheErrorMessage)
            PhoneWorkoutSyncStatusView(viewModel: syncStatus)
        }
    }
}

struct PhoneSettingsPage<Content: View>: View {
    let title: String
    let identifier: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(IronroadStyle.gameFont(size: 18))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.panel.back")
                Text(title.uppercased()).font(IronroadStyle.gameFont(size: 21))
                Spacer(minLength: 0)
            }
            .foregroundStyle(IronroadStyle.figure)
            .padding(.horizontal, 14)
            Form { content() }
                .font(.system(size: 14))
                .foregroundStyle(IronroadStyle.cream)
                .listSectionSpacing(14)
                .scrollContentBackground(.hidden)
        }
        .background { PhoneDestinationBackground() }
        .tint(IronroadStyle.figure)
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: PhoneShellNavigationDepthPreferenceKey.self, value: PhoneShellNavigationDepth.firstPush)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

private extension View {
    func settingsSurface() -> some View {
        background(IronroadStyle.inset.opacity(0.88))
            .overlay { RoundedRectangle(cornerRadius: 3).stroke(IronroadStyle.phoneBronze.opacity(0.5), lineWidth: 1) }
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
