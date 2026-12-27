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
    /// Where a full setup code takes the player once it has connected them.
    private let onConnected: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.openWelcome) private var openWelcome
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
    @State private var showsDeveloperSettings = false
    @FocusState private var isSetupCodeFocused: Bool
    private struct PendingReplacement {
        let code: String
        let configurationVersion: Int
        let canWrite: Bool
    }
    @State private var pendingReplacement: PendingReplacement?
    /// The three keys, hidden by default. They are still three keys and
    /// still separately scoped; nobody should have to look at them.
    @State private var showsIndividualKeys = false
    /// The fields were filled with a signed-in player's own keys, so neither
    /// they nor the address may be seen or changed.
    @State private var hidesFields = false
    /// Set for exactly one picker change: the one a setup code makes itself.
    /// Without it the picker's own handler refills the fields from what was
    /// remembered for that world -- which, for a world never saved before,
    /// is blank -- and erases the keys the code had just supplied. The UI
    /// test caught this: Done then refused a form that looked complete.
    @State private var isApplyingSetupCode = false
    /// Settings › Connection pushed on arrival: an unconnected screen's
    /// CONNECT button opens Settings here, straight at the setup code.
    @State private var showsConnection: Bool
    @StateObject private var signIn: PhoneSignIn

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
        opensConnection: Bool = false,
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
        self.onConnected = onConnected
        _showsConnection = State(initialValue: opensConnection)
        _signIn = StateObject(wrappedValue: PhoneSignIn(settings: settings, services: .forThisLaunch))
        let world = ServerWorld.world(matching: settings.serverURLString)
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
            _hidesFields = State(initialValue: AccountTag.isPersonal(settings.readKey))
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
        hidesFields = AccountTag.isPersonal(readKey)
    }

    /// One paste connects: the code is decoded and saved at once, through
    /// the same save and remember calls as "Save connection". The fields and
    /// the picker then show what was saved. A full code moves on to Home; a
    /// read-only one stays here to say what it cannot do.
    private func applySetupCode(_ pasted: String, replacingConfigurationVersion: Int? = nil) {
        switch SetupCodeConnector.connect(pasted, settings: settings,
                                         replacingConfigurationVersion: replacingConfigurationVersion) {
        case .connected(let summary, let canWrite):
            pendingReplacement = nil
            showSavedConnection()
            setupCodeFailed = false
            setupCodeMessage = canWrite ? summary : summary + " " + ConnectionCopy.readOnlyCode
            setupCode = ""
            if canWrite {
                if let onConnected { onConnected() } else { closeScreen() }
            }
        case .failed(let message):
            pendingReplacement = nil
            setupCodeFailed = true
            setupCodeMessage = message
        case .confirmationRequired(_, let canWrite):
            isSetupCodeFocused = false
            setupCodeMessage = nil
            pendingReplacement = .init(code: pasted, configurationVersion: settings.configurationVersion,
                                       canWrite: canWrite)
        }
    }

    private func showSavedConnection() {
        serverURLString = settings.serverURLString
        readKey = settings.readKey
        appWriteKey = settings.appWriteKey
        notificationWriteKey = settings.notificationWriteKey
        hidesFields = AccountTag.isPersonal(readKey)
        // Follow the address to its world, so the picker agrees with the
        // fields instead of contradicting them. The flag covers the one
        // change this makes, so the picker's handler does not refill
        // the fields that were just saved.
        if let world = ServerWorld.world(matching: serverURLString), world.id != selectedWorldID {
            isApplyingSetupCode = true
            selectedWorldID = world.id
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
                            SettingsEnergySection(energyStore: energyStore)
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
                            SettingsPrayerSection(store: prayerStore)
                            settingsDivider
                        }
                        if let decayPauseStore {
                            SettingsDecayPauseSection(store: decayPauseStore)
                                .task { await decayPauseStore.refresh() }
                            settingsDivider
                        }
                        settingsLink("Notifications", detail: "Choose your workout alerts", icon: "bell", id: "notifications") {
                            notificationPage
                        }
                        settingsDivider
                        CelebrationSoundsRow(settings: settings)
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
                        settingsDivider
                        Button { openWelcome() } label: {
                            settingsRow("See the welcome", detail: "What the game is about", icon: "play")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("phone.settings.welcome")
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
                        Text(AppBuildInfo.current.versionLabel).font(IronroadStyle.font(.body, size: 16))
                        Text("Build \(AppBuildInfo.current.sourceLabel)").font(IronroadStyle.font(.body, size: 14))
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
            .navigationDestination(isPresented: $showsConnection) { connectionPage }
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
        IronroadStyle.numberText(title, size: 18).foregroundStyle(IronroadStyle.header)
            .padding(.horizontal, 4)
    }

    private var settingsDivider: some View {
        Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.25)).frame(height: 1).padding(.horizontal, 12)
    }

    private func settingsLink<Destination: View>(_ title: String, detail: String,
        icon: String, id: String, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            settingsRow(title, detail: detail, icon: icon)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.settings.\(id)")
        .phoneLinkIndicatorHidden()
    }

    private func settingsRow(_ title: String, detail: String, icon: String) -> some View {
        HStack(spacing: 13) {
            SettingsPreferenceLabel(title: title, detail: detail, icon: icon)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }

    private var connectionPage: some View {
        PhoneSettingsPage(title: "Connection", identifier: "phone.settings.connection.screen") {
                Section {
                    Text(settings.isSignedIn && settings.configuration == nil
                        ? ConnectionCopy.signInEnded
                        : ConnectionPageLayout.statusLine(connectedURLString: settings.configuration?.url.absoluteString))
                        .font(IronroadStyle.font(.body))
                        .accessibilityIdentifier("phone.settings.connection.status")
                }
                .listRowBackground(IronroadStyle.inset)
                if settings.isSignedIn {
                    // The server ended it, so the way back is where they look first.
                    if settings.configuration == nil { signInSection(connectedWorld ?? .production) }
                    PhoneSignedInSection(hasEnded: settings.configuration == nil, signIn: signIn) { selectWorld(selectedWorld) }
                }
                Section {
                    HStack {
                        TextField(ConnectionCopy.setupCodeField, text: $setupCode)
                            .textContentType(.none)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .foregroundStyle(IronroadStyle.cream)
                            .accessibilityIdentifier("phone.settings.setup-code")
                            .focused($isSetupCodeFocused)
                            .id("phone.settings.setup-code")
                            .preference(key: PhoneSettingsFocusedField.self,
                                        value: isSetupCodeFocused ? "phone.settings.setup-code" : nil)
                            .onChange(of: setupCode) { _, _ in pendingReplacement = nil }
                            .submitLabel(.go)
                            // Return connects. One less control to find, and
                            // the button below can sit under the keyboard.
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
                        Button(ConnectionCopy.setupCodeConnect) {
                            applySetupCode(setupCode)
                        }
                        .accessibilityIdentifier("phone.settings.setup-code.apply")
                    }
                } header: {
                    Text(ConnectionCopy.setupCodeHeader).font(IronroadStyle.gameFont(size: 17))
                } footer: {
                    Text(ConnectionCopy.setupCodeHint)
                }
                .listRowBackground(IronroadStyle.inset)
                if let pending = pendingReplacement {
                    Section {
                        Text(ConnectionCopy.replaceTitle).font(IronroadStyle.font(.body))
                        Text(pending.canWrite ? ConnectionCopy.replaceHint : ConnectionCopy.readOnlyCode)
                            .font(IronroadStyle.font(.body))
                        Button(ConnectionCopy.replaceAction) {
                            applySetupCode(pending.code,
                                replacingConfigurationVersion: pending.configurationVersion)
                        }
                        .accessibilityIdentifier("phone.settings.setup-code.confirm-replacement")
                        Button("Cancel") { pendingReplacement = nil }
                            .accessibilityIdentifier("phone.settings.setup-code.cancel-replacement")
                    }
                    .listRowBackground(IronroadStyle.inset)
                }
                if let world = selectedBundledWorld {
                    Section {
                        if connectionLayout.showsWorldPicker {
                        Picker("World", selection: $selectedWorldID) {
                            ForEach(connectionLayout.worldChoices) { world in
                                Text(world == .production ? "Ironroad" : "Test world").tag(world.id)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("phone.settings.bundled-world")
                        }
                        Button(world == .production ? ConnectionCopy.connectProduction : ConnectionCopy.connectTest) {
                            connectBundledWorld(world)
                        }
                        .accessibilityIdentifier("phone.settings.bundled-connect")
                    }
                    .listRowBackground(IronroadStyle.inset)
                }
                Section {
                    Button {
                        showsDeveloperSettings.toggle()
                    } label: {
                        HStack {
                            Text("Developer settings")
                            Spacer()
                            PhoneLinkChevron().rotationEffect(.degrees(showsDeveloperSettings ? -90 : 90))
                        }
                    }
                    .accessibilityIdentifier("phone.settings.developer-disclosure")
                    if showsDeveloperSettings {
                        Picker("World", selection: $selectedWorldID) {
                            ForEach(ServerWorld.all) { world in
                                Text(world.name).tag(world.id)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("phone.settings.world")

                        Text(selectedWorld.summary)
                            .font(.footnote)
                            .foregroundStyle(IronroadStyle.muted)

                        // Picking a world is the whole of setup on a build that
                        // carries its owner's keys: the address and all three
                        // keys arrive with the choice, and Done connects
                        // (Ollie, 2026-09-07). Said out loud, because fields
                        // that fill themselves are otherwise unnerving.
                        if !connectionLayout.worldChoices.isEmpty {
                            Label(
                                "Access is included in this build.",
                                systemImage: "checkmark.circle.fill"
                            )
                            .font(IronroadStyle.font(.body))
                            .foregroundStyle(IronroadStyle.progress)
                            .accessibilityIdentifier("phone.settings.stored-keys")
                        }

                        // The placeholder must never be the address the owner is
                        // meant to type. It was, and on a real phone it rendered
                        // in link blue, so an empty field was indistinguishable
                        // from a filled one and Done refused a form that looked
                        // complete (2026-09-06).
                        if !hidesFields {
                            TextField("https://example.com", text: $serverURLString)
                                .textContentType(.URL)
                                .keyboardType(.URL)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .foregroundStyle(IronroadStyle.cream)
                                .accessibilityIdentifier("phone.settings.server-url")
                                .phoneKeyboardField("phone.settings.server-url")

                            // Folded away, not removed. A setup code above fills
                            // these in, and the only reasons to open this are
                            // rotating one key on its own and reading an error about
                            // a specific one.
                            // An explicit button rather than a DisclosureGroup: the
                            // group's header did not reliably toggle under UI test,
                            // and a control whose only job is to show four fields
                            // should not be the subtle part of the screen.
                            Button {
                                showsIndividualKeys.toggle()
                            } label: {
                                HStack {
                                    Text(showsIndividualKeys ? "Hide access details" : "Access details")
                                    Spacer()
                                    Image(
                                        systemName: showsIndividualKeys
                                            ? "chevron.up" : "chevron.down"
                                    )
                                    .foregroundStyle(IronroadStyle.muted)
                                }
                            }
                            .accessibilityIdentifier("phone.settings.keys-disclosure")

                            if showsIndividualKeys {
                                TextField("Access key", text: $readKey)
                                    .textContentType(.none)
                                    .privacySensitive()
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .foregroundStyle(IronroadStyle.cream)
                                    .accessibilityIdentifier("phone.settings.read-key")
                                    .phoneKeyboardField("phone.settings.read-key")

                                TextField("App write key", text: $appWriteKey)
                                    .textContentType(.none)
                                    .privacySensitive()
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .foregroundStyle(IronroadStyle.cream)
                                    .accessibilityIdentifier("phone.settings.app-write-key")
                                    .phoneKeyboardField("phone.settings.app-write-key")

                                TextField("Notification write key", text: $notificationWriteKey)
                                    .textContentType(.none)
                                    .privacySensitive()
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .foregroundStyle(IronroadStyle.cream)
                                    .accessibilityIdentifier("phone.settings.notification-write-key")
                                    .phoneKeyboardField("phone.settings.notification-write-key")
                            }
                        }
                    }
                } footer: {
                    if showsDeveloperSettings {
                        Text("Choose a world, then save to connect. Keys are stored securely on this device.")
                    }
                }
                .listRowBackground(IronroadStyle.inset)
            if showsDeveloperSettings {
                if !settings.isSignedIn || connectedWorld != selectedWorld { signInSection(selectedWorld) }
                Section {
                    // Where Save was pressed. By the address, it went in out of
                    // sight while a key was being typed.
                    if let error = settings.persistenceErrorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(IronroadStyle.font(.body))
                            .accessibilityIdentifier("phone.settings.error")
                    }
                    Button("Save connection") { saveConnection() }
                        .font(IronroadStyle.gameFont(size: 20))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .accessibilityIdentifier("phone.settings.save")
                }.listRowBackground(IronroadStyle.inset)
            }
        }
        .onChange(of: selectedWorldID) { _, newValue in worldSelectionChanged(newValue) }
    }

    /// The world this phone is signed in to or connected to, whatever the
    /// picker shows.
    private var connectedWorld: ServerWorld? { ServerWorld.world(matching: settings.serverURLString) }

    private func signInSection(_ world: ServerWorld) -> some View {
        PhoneSignInSection(world: world, signIn: signIn) {
            showSavedConnection()
            if let onConnected { onConnected() } else { closeScreen() }
        }
    }

    private var connectionLayout: ConnectionPageLayout {
        .init(bundledWorlds: settings.availableBundledWorlds)
    }

    private var selectedBundledWorld: ServerWorld? {
        connectionLayout.worldChoices.first { $0.id == selectedWorldID }
            ?? connectionLayout.worldChoices.first
    }

    private func connectBundledWorld(_ world: ServerWorld) {
        do {
            // Use the same validation, save boundary and version-bound
            // replacement consent as paste. A picker change only previews.
            let code = try SetupCode.encode(settings.fields(for: world))
            applySetupCode(code)
        } catch {
            setupCodeFailed = true
            setupCodeMessage = ConnectionCopy.bundledConnectionUnreadable
        }
    }

    private func worldSelectionChanged(_ newValue: String) {
        guard !isApplyingSetupCode else {
            isApplyingSetupCode = false
            return
        }
        guard let world = ServerWorld.world(withID: newValue) else { return }
        pendingReplacement = nil
        selectWorld(world)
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
                            .font(IronroadStyle.font(.body))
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

                    if notifications.registrationState.offersRetry(authorization: notifications.authorizationState) {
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
        let credentials = settings.completing(ServerWorldCredentials(urlString: serverURLString,
            readKey: readKey, appWriteKey: appWriteKey, notificationWriteKey: notificationWriteKey))
        if settings.save(serverURLString: credentials.urlString, readKey: credentials.readKey,
                         appWriteKey: credentials.appWriteKey, notificationWriteKey: credentials.notificationWriteKey,
                         accountTag: credentials.accountTag, appleUserID: credentials.appleUserID) {
            settings.remember(credentials, for: selectedWorld)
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

/// The same label metrics as the neighbouring settings links and celebration toggle.
struct SettingsPreferenceLabel: View {
    let title: String
    let detail: String
    let icon: String
    var detailIdentifier: String? = nil

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 21, weight: .regular))
                .foregroundStyle(IronroadStyle.header).frame(width: 29)
            VStack(alignment: .leading, spacing: 4) {
                IronroadStyle.numberText(title, size: 21).foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if let detailIdentifier {
                        IronroadStyle.numberText(detail, size: 15).accessibilityIdentifier(detailIdentifier)
                    } else {
                        IronroadStyle.numberText(detail, size: 15)
                    }
                }
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SettingsEnergySection: View {
    @ObservedObject var energyStore: RecoveryEnergyStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(
                isOn: Binding(
                    get: { energyStore.sleepSwitchIsOn },
                    set: { enabled in energyStore.setSleepRecoveryEnabled(enabled) }
                )
            ) {
                SettingsPreferenceLabel(title: "Sleep recovery", detail: energyStore.sleepSwitchIsOn
                        ? "Apple Health & Energy"
                        : "When off, Iron Road counts a standard 8-hour night each morning.", icon: "moon")
            }
            .tint(IronroadStyle.phoneBronze)
            .disabled(!energyStore.sleepSettingIsLoaded || energyStore.sleepChangeIsPending)
            .accessibilityIdentifier("phone.settings.sleep.toggle")

            VStack(alignment: .leading, spacing: 6) {
                IronroadStyle.numberText(energyStore.sleepState.title, size: 14)
                DisclosureGroup("About sleep recovery") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(energyStore.sleepState.detail)
                        Text("Sleep restores Energy. It does not award skill XP.")
                    }
                    .padding(.top, 4)
                }
                .tint(IronroadStyle.header)
                if energyStore.sleepRecoveryEnabled {
                    Button {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        openURL(url)
                    } label: {
                        Text("Review Apple Health access").underline()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IronroadStyle.header)
                    .accessibilityIdentifier("phone.settings.sleep.health-access")
                }
                if let error = energyStore.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
            }
            .font(IronroadStyle.font(.body))
            .foregroundStyle(IronroadStyle.muted)
            .padding(.leading, 42)
        }
        .padding(.horizontal, 14).padding(.vertical, 15)
    }
}

/// One app-wide Sound choice, retaining the existing off-by-default setting.
/// The paired Watch receives it through the complete companion context.
struct CelebrationSoundsRow: View {
    @ObservedObject var settings: ConnectionSettings

    var body: some View {
        Toggle(isOn: Binding(get: { settings.soundsEnabled }, set: settings.setSoundsEnabled)) {
            HStack(spacing: 13) {
                Image(systemName: "sparkles").font(.system(size: 21, weight: .regular))
                    .foregroundStyle(IronroadStyle.header).frame(width: 29)
                VStack(alignment: .leading, spacing: 4) {
                    Text(DiaryCopy.celebrationSoundsSetting).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                    Text(DiaryCopy.celebrationSoundsSettingSubtitle).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.muted)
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
                    IconAsset(.heart)
                        .frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Recorded workouts")
                            .foregroundStyle(IronroadStyle.cream)
                        IronroadStyle.numberText(store.state.title, size: 14)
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
                .phoneKeyboardField("phone.settings.cardio.maximum-entry")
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
                .phoneKeyboardField("phone.settings.cardio.resting-entry")
                if store.restingHeartRateSource == .manual {
                    Button("Use Health's resting rate instead") {
                        restingEntry = ""
                        Task { await store.setRestingHeartRateOverride(nil) }
                    }
                    .accessibilityIdentifier("phone.settings.cardio.resting-reset")
                }
                if let last = store.lastRecordedAward {
                    LabeledContent("Last recorded") {
                        Text("\(last.skill.displayName) +\(XPFormat.whole(last.xp)) base XP")
                            .foregroundStyle(IronroadStyle.cream)
                    }
                    .accessibilityIdentifier("phone.settings.cardio.last")
                    if let detail = Self.detail(for: last) {
                        IronroadStyle.numberText(detail, size: 14)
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
                Text(store.state.detail).lineLimit(3...)
                Text(
                    "A workout recorded in Apple Health earns XP from its distance, power, heart rate or time, depending on the workout. Its page in your Log shows which."
                )
                Text(
                    "When heart rate is used, effort is measured on heart-rate reserve, as Fitness measures its zones: how far each reading sits between your resting and maximum heart rate. Bands two to five match the Apple Fitness app's zones two to five."
                )
                if let error = store.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }
        }
        .listRowBackground(IronroadStyle.well)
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
    @State private var keyboardFrame = CGRect.null
    @State private var viewportFrame = CGRect.zero
    @State private var focusedField: String?

    private var keyboardOverlap: CGFloat {
        guard !keyboardFrame.isNull, keyboardFrame.intersects(viewportFrame) else { return 0 }
        return max(0, viewportFrame.maxY - keyboardFrame.minY)
    }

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
                IronroadStyle.numberText(title.uppercased(), size: 21).lineLimit(2)
                Spacer(minLength: 0)
            }
            .foregroundStyle(IronroadStyle.figure)
            .padding(.horizontal, 14)
            ScrollViewReader { scroll in
                Form { content() }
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
        .tint(IronroadStyle.figure)
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: PhoneShellNavigationDepthPreferenceKey.self, value: PhoneShellNavigationDepth.firstPush)
        .containerIdentifier(identifier)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            keyboardFrame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .null
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardFrame = .null
        }
    }
}

private struct PhoneSettingsViewportFrame: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private struct PhoneSettingsFocusedField: PreferenceKey {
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

private extension View {
    func settingsSurface() -> some View {
        background(IronroadStyle.inset.opacity(0.88))
            .overlay { RoundedRectangle(cornerRadius: 3).stroke(IronroadStyle.phoneBronze.opacity(0.5), lineWidth: 1) }
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
