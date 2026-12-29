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
    /// False for a player who has no TRAIN yet.
    let logsHere: Bool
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
    @Environment(\.openWelcome) private var openWelcome
    @Environment(\.joinAsNewPlayer) private var joinAsNewPlayer
    @Environment(\.watchGrantKeeper) private var watchGrantKeeper
    @FocusState private var isSetupCodeFocused: Bool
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
        logsHere: Bool = true,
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
        self.logsHere = logsHere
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

    /// A full code moves on to Home; a read-only one stays here to say what it
    /// cannot do.
    private func finish(_ answer: SettingsForm.Answer) {
        switch answer {
        case .connected(let canWrite):
            guard canWrite else { return }
            if let onConnected { onConnected() } else { closeScreen() }
        case .refused: break
        case .asksToReplace: isSetupCodeFocused = false
        }
    }

    /// The rows whose part of the app is not running are left out.
    var list: SettingsList {
        var missing: Set<SettingsPage> = []
        if bodyMassStore == nil { missing.insert(.bodyWeight) }
        if friends == nil { missing.insert(.name) }
        if energyStore == nil { missing.insert(.sleep) }
        if cardioStore == nil { missing.insert(.everyWorkoutCounts) }
        if prayerStore == nil { missing.insert(.mindfulness) }
        if decayPauseStore == nil { missing.insert(.decay) }
        if fadingSpeedStore == nil || skillModel == nil { missing.insert(.fadingSpeed) }
        if skillModel == nil || syncStatus == nil { missing.insert(.diagnostics) }
        return SettingsList(missing: missing, showsVibration: UIDevice.current.userInterfaceIdiom == .phone, showsLockScreenPanel: lockScreenPanel?.isOffered == true,
                            showsPadHeart: nearbyHeart?.isOffered == true)
    }

    var body: some View {
        NavigationStack(path: Bindable(form).phonePath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    NotSentYetNotice(isPad: false)
                    ForEach(list.sections) { section in
                        settingsHeading(section.title)
                        VStack(spacing: 0) {
                            ForEach(section.rows, id: \.self) { row in
                                if row != section.rows.first { settingsDivider }
                                rowView(row)
                            }
                        }
                        .settingsSurface()
                    }

                    #if DEBUG
                    settingsHeading("DEVELOPMENT")
                    settingsLink(.avatarLab, detail: Self.avatarLabDetail)
                    #endif

                    VStack(alignment: .leading, spacing: 5) {
                        Text("IRONROAD").font(IronroadStyle.gameFont(size: 17))
                        Text(AppBuildInfo.current.releaseLabel).font(IronroadStyle.font(.body, size: 16))
                        Text(AppBuildInfo.current.buildLabel).font(IronroadStyle.font(.body, size: 14))
                        IronroadStyle.wordsText(SettingsCopy.fontCredit, size: 14)
                    }
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                    .onTapGesture { form.tapBuildNumber() }
                    .accessibilityIdentifier("phone.settings.app-version")
                    if let note = form.developerNote {
                        Text(note).font(IronroadStyle.font(.body, size: 14))
                            .foregroundStyle(IronroadStyle.muted).padding(.horizontal, 4)
                    }
                }
                .padding(14)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            #if DEBUG
            .modifier(ShowsHeartSwitch())
            #endif
            .background { PhoneDestinationBackground() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SettingsPage.self) { page($0) }
            .accessibilityIdentifier("phone.settings.screen")
            .task(id: settings.configurationVersion) { await readAlerts() }
        }
        .tint(IronroadStyle.figure)
        .transaction { $0.animation = nil }
    }

    #if DEBUG
    static let avatarLabDetail = "Explore body shape, equipment and motion"
    #endif

    @ViewBuilder
    private func rowView(_ row: SettingsRow) -> some View {
        switch row {
        case .page(.sleep): if let energyStore { SettingsEnergySection(energyStore: energyStore, settings: settings, refresh: refreshWorkoutProgress) }
        case .page(.mindfulness): if let prayerStore { SettingsPrayerSection(store: prayerStore, settings: settings, refresh: refreshWorkoutProgress) }
        case .page(.decay):
            if let decayPauseStore {
                SettingsDecayPauseSection(store: decayPauseStore)
                    .task { await decayPauseStore.refresh() }
            }
        case .page(.fadingSpeed):
            if let fadingSpeedStore {
                SettingsFadingSpeedRow(store: fadingSpeedStore) { settingsLink(.fadingSpeed, detail: $0) }
                    .task { await fadingSpeedStore.refresh() }
            }
        case .page(let page): settingsLink(page, detail: detail(of: page))
        case .sound:
            CelebrationSoundsRow(settings: settings)
            // Draws its own line above itself, and nothing at all without a Watch.
            if let watchGrantKeeper { SettingsWatchChangesRow(keeper: watchGrantKeeper) }
        case .vibration: VibrationRow()
        case .lockScreenPanel: if let lockScreenPanel { SettingsLockScreenPanelRow(panel: lockScreenPanel) }
        case .padHeart: if let nearbyHeart { SettingsNearbyHeartRow(heart: nearbyHeart) }
        case .welcome:
            Button { openWelcome() } label: {
                settingsRow(SettingsCopy.welcomeTitle, detail: SettingsCopy.welcomeDetail, icon: "play")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.settings.welcome")
        }
    }

    /// The line under a page's name in the list. The three switches write their own.
    func detail(of page: SettingsPage) -> String {
        switch page {
        case .bodyWeight: SettingsCopy.bodyWeightDetail
        case .name: friends?.friends?.name ?? SettingsCopy.nameDetail
        case .everyWorkoutCounts: logsHere ? SettingsCopy.workoutsDetail : WorkoutLogCopy.appleHealth
        case .notifications: SettingsCopy.notificationsDetail
        case .connection:
            SettingsCopy.connectionDetail(
                canRead: settings.configuration != nil,
                canWrite: settings.writeConfiguration != nil && settings.notificationWriteConfiguration != nil)
        case .privacy: PrivacyCopy.detail
        case .diagnostics: SettingsCopy.diagnosticsDetail
        case .whatsNew: ReleaseLog.current.releases.first?.displayDate ?? SettingsCopy.nothingReleased
        default: ""
        }
    }

    @ViewBuilder
    private func page(_ page: SettingsPage) -> some View {
        switch page {
        case .bodyWeight:
            if let bodyMassStore {
                PhoneBodyMassScreen(store: bodyMassStore, healthSync: bodyMassHealthSyncStore,
                                    refresh: refreshWorkoutProgress, entry: form.weight, settings: settings)
            }
        case .name:
            if let friends {
                PhoneSettingsPage(title: page.title, identifier: "phone.settings.player-name.screen", isTitleLarge: true) {
                    FriendNameForm(store: friends)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                .contentMargins(.horizontal, 18, for: .scrollContent)
            }
        case .everyWorkoutCounts:
            if let cardioStore {
                PhoneSettingsPage(title: page.title, identifier: "phone.settings.cardio.screen", isTitleLarge: true) {
                    EveryWorkoutCounts(health: cardioStore, hevy: hevySwitch, log: workoutHistory, logsHere: logsHere)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    SettingsCardioSection(store: cardioStore, entry: form.cardio)
                    Section {
                        // One row, because a List draws an empty one for a view with nothing to say.
                        VStack(alignment: .leading, spacing: 0) {
                            DataDeletionControl(.healthWorkouts, settings: settings, deleted: refreshWorkoutProgress)
                            HiddenWorkoutsDeletion(settings: settings)
                        }
                        if let hevySwitch { HevyDataDeletion(hevy: hevySwitch, settings: settings, deleted: refreshWorkoutProgress) }
                    }
                    .listRowBackground(IronroadStyle.inset)
                }
                .contentMargins(.horizontal, 18, for: .scrollContent)
            }
        case .fadingSpeed:
            if let fadingSpeedStore, let skillModel { PhoneFadingSpeedScreen(store: fadingSpeedStore, skills: skillModel) }
        case .notifications: notificationPage
        case .connection: connectionPage
        case .privacy:
            PhoneSettingsPage(title: page.title, identifier: "phone.settings.privacy.screen") {
                Section { PrivacyWords(size: 18).padding(.vertical, 6) }.listRowBackground(IronroadStyle.inset)
            }
        case .diagnostics:
            if let skillModel, let syncStatus {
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
        case .whatsNew: whatsNewPage
        #if DEBUG
        case .avatarLab: AvatarRuntimeProofScreen()
        #endif
        case .sleep, .mindfulness, .decay: EmptyView()
        }
    }

    private func settingsHeading(_ title: String) -> some View {
        IronroadStyle.numberText(title, size: 18).foregroundStyle(IronroadStyle.header)
            .padding(.horizontal, 4)
    }

    private var settingsDivider: some View {
        Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.25)).frame(height: 1).padding(.horizontal, 12)
    }

    private func settingsLink(_ page: SettingsPage, detail: String) -> some View {
        NavigationLink(value: page) {
            settingsRow(page.title, detail: detail, icon: page.symbol)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.settings.\(page.rawValue)")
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

    @ViewBuilder
    private var connectionPage: some View {
        @Bindable var form = form
        let setupCodeFailed = form.setupCodeFailed
        PhoneSettingsPage(title: SettingsPage.connection.title, identifier: "phone.settings.connection.screen") {
                Section {
                    Text(form.status)
                        .font(IronroadStyle.font(.body))
                        .accessibilityIdentifier("phone.settings.connection.status")
                        .task(id: settings.configurationVersion) { await hevyConnection?.refresh() }
                }
                .listRowBackground(IronroadStyle.inset)
                if let world = form.worldToSignInTo { signInSection(world) }
                if settings.isSignedIn { PhoneSignedInSection(hasEnded: form.endedWorld != nil, signIn: form.signIn) }
                if let hevyConnection { PhoneHevyConnectionSection(store: hevyConnection) }
                if let world = form.selectedBundledWorld {
                    Section {
                        if form.connectionLayout.showsWorldPicker {
                        Picker("World", selection: worldChoice) {
                            ForEach(form.connectionLayout.worldChoices) { world in
                                Text(world == .production ? SettingsCopy.productionWorld : SettingsCopy.testWorld).tag(world.id)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("phone.settings.bundled-world")
                        }
                        Button(world == .production ? ConnectionCopy.connectProduction : ConnectionCopy.connectTest) {
                            finish(form.applyBundled(world))
                        }
                        .settingsRowButton(.quiet)
                        .accessibilityIdentifier("phone.settings.bundled-connect")
                    }
                    .listRowBackground(IronroadStyle.inset)
                }
                if form.offersDeveloperSettings {
                Section {
                    Button {
                        form.showsDeveloperSettings.toggle()
                    } label: {
                        HStack {
                            Text(SettingsCopy.developerSettings)
                            Spacer()
                            PhoneLinkChevron().rotationEffect(.degrees(form.showsDeveloperSettings ? -90 : 90))
                        }
                    }
                    .settingsRowButton(.quiet)
                    .accessibilityIdentifier("phone.settings.developer-disclosure")
                    if form.showsDeveloperSettings {
                        Picker("World", selection: worldChoice) {
                            ForEach(ServerWorld.all) { world in
                                Text(world.name).tag(world.id)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("phone.settings.world")

                        Text(form.selectedWorld.summary)
                            .font(IronroadStyle.font(.body))
                            .foregroundStyle(IronroadStyle.muted)

                        // Picking a world is the whole of setup on a build that
                        // carries its owner's keys: the address and all three
                        // keys arrive with the choice, and Done connects
                        // (Ollie, 2026-09-07). Said out loud, because fields
                        // that fill themselves are otherwise unnerving.
                        if !form.connectionLayout.worldChoices.isEmpty {
                            Label(
                                SettingsCopy.accessIncluded,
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
                        if !form.hidesFields {
                            ServerAddressField(address: $form.serverURLString)
                                .phoneKeyboardField("phone.settings.server-url")

                            // Folded away, not removed. A setup code above fills
                            // these in, and the only reasons to open this are
                            // rotating one key on its own and reading an error about
                            // a specific one.
                            // An explicit button rather than a DisclosureGroup: the
                            // group's header did not reliably toggle under UI test,
                            // and a control whose only job is to show four fields
                            // should not be the subtle part of the screen.
                            let showsIndividualKeys = form.showsIndividualKeys
                            Button {
                                form.showsIndividualKeys.toggle()
                            } label: {
                                HStack {
                                    Text(SettingsCopy.accessDetails(isOpen: showsIndividualKeys))
                                    Spacer()
                                    PhoneLinkChevron().rotationEffect(.degrees(showsIndividualKeys ? -90 : 90))
                                }
                        }
                        .settingsRowButton(.quiet)
                        .accessibilityIdentifier("phone.settings.keys-disclosure")

                        if showsIndividualKeys {
                            AccessKeyFields(readKey: $form.readKey, appWriteKey: $form.appWriteKey,
                                            notificationWriteKey: $form.notificationWriteKey)
                        }
                        }
                    }
                } footer: {
                    if form.showsDeveloperSettings {
                        IronroadStyle.wordsText(SettingsCopy.developerHint, size: 17)
                    }
                }
                .listRowBackground(IronroadStyle.inset)
                }
            if form.showsSetupCode {
                Section {
                    HStack {
                        SetupCodeField(setupCode: $form.setupCode)
                            .focused($isSetupCodeFocused)
                            .onChange(of: form.setupCode) { _, _ in form.pendingReplacement = nil }
                            .submitLabel(.go)
                            // Return connects. One less control to find, and
                            // the button below can sit under the keyboard.
                            .onSubmit { finish(form.apply(form.setupCode)) }

                        Button(SettingsCopy.paste) {
                            guard let pasted = UIPasteboard.general.string else {
                                form.say(failure: SettingsCopy.nothingToPaste)
                                return
                            }
                            finish(form.apply(pasted))
                        }
                        .settingsRowButton(width: 96)
                        .accessibilityIdentifier("phone.settings.setup-code.paste")
                    }
                    // On the whole row, as in `phoneKeyboardField`: the page could not find
                    // the field alone, and left it under the keyboard.
                    .id("phone.settings.setup-code")
                    .preference(key: PhoneSettingsFocusedField.self,
                                value: isSetupCodeFocused ? "phone.settings.setup-code" : nil)

                    if let message = form.setupCodeMessage {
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

                    if !form.setupCode.isEmpty {
                        Button(ConnectionCopy.setupCodeConnect) {
                            finish(form.apply(form.setupCode))
                        }
                        .settingsRowButton(.quiet)
                        .accessibilityIdentifier("phone.settings.setup-code.apply")
                    }
                } header: {
                    Text(ConnectionCopy.setupCodeHeader).font(IronroadStyle.gameFont(size: 17))
                } footer: {
                    Text(ConnectionCopy.setupCodeHint)
                }
                .listRowBackground(IronroadStyle.inset)
                if let pending = form.pendingReplacement {
                    Section {
                        Text(ConnectionCopy.replaceTitle).font(IronroadStyle.font(.body))
                        Text(pending.canWrite ? ConnectionCopy.replaceHint : ConnectionCopy.readOnlyCode)
                            .font(IronroadStyle.font(.body))
                        Button(ConnectionCopy.replaceAction) {
                            finish(form.apply(pending.code,
                                replacingConfigurationVersion: pending.configurationVersion))
                        }
                        .settingsRowButton()
                        .accessibilityIdentifier("phone.settings.setup-code.confirm-replacement")
                        Button(SettingsCopy.cancel) { form.pendingReplacement = nil }
                            .settingsRowButton(.quiet)
                            .accessibilityIdentifier("phone.settings.setup-code.cancel-replacement")
                    }
                    .listRowBackground(IronroadStyle.inset)
                }
            }
            if form.showsDeveloperSettings {
                Section {
                    // Next to what it saves. Below the ways to sign in, it lay
                    // under the keyboard. The reason stands where Save was pressed:
                    // by the address, it went in out of sight while a key was
                    // being typed.
                    if let error = settings.persistenceErrorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(IronroadStyle.font(.body))
                            .accessibilityIdentifier("phone.settings.error")
                    }
                    Button(SettingsCopy.saveConnection) { if form.save() { closeScreen() } }
                        .settingsRowButton()
                        .accessibilityIdentifier("phone.settings.save")
                }.listRowBackground(IronroadStyle.inset)
                if let world = form.worldToJoinAsNew {
                    Section {
                        Button(ConnectionCopy.joinAsNew) { joinAsNewPlayer(world) }
                            .settingsRowButton(.quiet)
                            .accessibilityIdentifier("phone.settings.join-as-new")
                    } footer: {
                        Text(ConnectionCopy.joinAsNewHint(on: DeviceWords.kind))
                    }
                    .listRowBackground(IronroadStyle.inset)
                }
            }
        }
    }

    private func signInSection(_ world: ServerWorld) -> some View {
        PhoneSignInSection(world: world, signIn: form.signIn) { finish(.connected(canWrite: true)) }
    }

    private var worldChoice: Binding<String> {
        Binding(get: { form.selectedWorldID }, set: { form.selectWorld($0) })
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

/// The same label metrics as the neighbouring settings links and celebration toggle.
struct SettingsPreferenceLabel: View {
    let title: String
    let detail: String
    let icon: String
    var detailIdentifier: String? = nil
    var titleColour = IronroadStyle.cream
    var iconColour = IronroadStyle.header

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 21, weight: .regular))
                .foregroundStyle(iconColour).frame(width: 29)
            VStack(alignment: .leading, spacing: 4) {
                IronroadStyle.numberText(title, size: 21).foregroundStyle(titleColour)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if let detailIdentifier {
                        IronroadStyle.wordsText(detail, size: 15).accessibilityIdentifier(detailIdentifier)
                    } else {
                        IronroadStyle.wordsText(detail, size: 15)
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
    let settings: ConnectionSettings
    /// Run once the server has deleted something.
    let refresh: () async -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(
                isOn: Binding(
                    get: { energyStore.sleepSwitchIsOn },
                    set: { enabled in energyStore.setSleepRecoveryEnabled(enabled) }
                )
            ) {
                SettingsPreferenceLabel(title: SettingsPage.sleep.title, detail: energyStore.sleepSwitchDetail,
                                        icon: SettingsPage.sleep.symbol)
            }
            .tint(IronroadStyle.phoneBronze)
            .disabled(!energyStore.sleepSettingIsLoaded || energyStore.sleepChangeIsPending)
            .accessibilityIdentifier("phone.settings.sleep.toggle")

            VStack(alignment: .leading, spacing: 6) {
                IronroadStyle.numberText(energyStore.sleepTitle, size: 14)
                DisclosureGroup(SettingsCopy.aboutSleep) {
                    VStack(alignment: .leading, spacing: 6) {
                        IronroadStyle.wordsText(energyStore.sleepDetail, size: IronroadStyle.TypeStyle.body.size)
                        Text(SettingsCopy.sleepRestores)
                        if let note = energyStore.healthSourceNote { Text(note) }
                    }
                    .padding(.top, 4)
                }
                .tint(IronroadStyle.header)
                if energyStore.sleepRecoveryEnabled {
                    Button {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        openURL(url)
                    } label: {
                        Text(SettingsCopy.reviewHealthAccess).underline()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IronroadStyle.header)
                    .accessibilityIdentifier("phone.settings.sleep.health-access")
                }
                if let error = energyStore.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
                DataDeletionControl(.energy, settings: settings, deleted: refresh)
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
    @State private var ownEntry = HeartRateEntry()
    private let givenEntry: HeartRateEntry?

    init(store: CardioAwardStore, entry: HeartRateEntry? = nil) {
        self.store = store
        givenEntry = entry
    }

    var body: some View {
        @Bindable var entry = givenEntry ?? ownEntry
        Section {
            if store.enabled {
                LabeledContent(SettingsCopy.maximumHeartRate) {
                    IronroadStyle.wordsText(Self.maximumDescription(store), size: 17)
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityIdentifier("phone.settings.cardio.maximum")
                HStack {
                    TextField(SettingsCopy.maximumField, text: $entry.maximum)
                        .keyboardType(.numberPad)
                        .foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("phone.settings.cardio.maximum-entry")
                    Button(SettingsCopy.use) {
                        Task { await store.setMaximumHeartRateOverride(Double(entry.maximum)) }
                    }
                    .settingsRowButton(width: 80)
                    .disabled(Double(entry.maximum) == nil)
                    .accessibilityIdentifier("phone.settings.cardio.maximum-use")
                }
                .phoneKeyboardField("phone.settings.cardio.maximum-entry")
                if store.maximumHeartRateSource == .manual {
                    Button(SettingsCopy.maximumReset) {
                        entry.maximum = ""
                        Task { await store.setMaximumHeartRateOverride(nil) }
                    }
                    .settingsRowButton(.quiet)
                    .accessibilityIdentifier("phone.settings.cardio.maximum-reset")
                }
                LabeledContent(SettingsCopy.restingHeartRate) {
                    IronroadStyle.wordsText(Self.restingDescription(store), size: 17)
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityIdentifier("phone.settings.cardio.resting")
                HStack {
                    TextField(SettingsCopy.restingField, text: $entry.resting)
                        .keyboardType(.numberPad)
                        .foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("phone.settings.cardio.resting-entry")
                    Button(SettingsCopy.use) {
                        Task { await store.setRestingHeartRateOverride(Double(entry.resting)) }
                    }
                    .settingsRowButton(width: 80)
                    .disabled(Double(entry.resting) == nil)
                    .accessibilityIdentifier("phone.settings.cardio.resting-use")
                }
                .phoneKeyboardField("phone.settings.cardio.resting-entry")
                if store.restingHeartRateSource == .manual {
                    Button(SettingsCopy.restingReset) {
                        entry.resting = ""
                        Task { await store.setRestingHeartRateOverride(nil) }
                    }
                    .settingsRowButton(.quiet)
                    .accessibilityIdentifier("phone.settings.cardio.resting-reset")
                }
                if let last = store.lastRecordedAward {
                    LabeledContent(SettingsCopy.lastRecorded) {
                        Text(Self.award(last))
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
                    LabeledContent(SettingsCopy.waiting) {
                        Text("\(store.pendingWorkoutCount)")
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
                Button(SettingsCopy.reviewHealthAccess) {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    openURL(url)
                }
                .settingsRowButton(.quiet)
            }
        } header: {
            Text(WorkoutLogCopy.appleHealth).font(IronroadStyle.gameFont(size: 17))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                IronroadStyle.wordsText(store.state.detail, size: 17).lineLimit(3...)
                IronroadStyle.wordsText(SettingsCopy.howWorkoutsEarn, size: 17)
                IronroadStyle.wordsText(SettingsCopy.howEffortIsMeasured, size: 17)
                if let note = store.healthSourceNote { IronroadStyle.wordsText(note, size: 17) }
                if let error = store.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }
        }
        .listRowBackground(IronroadStyle.well)
    }

    static func award(_ last: CardioAwardRecordedSummary) -> String {
        "\(last.skill.displayName) +\(XPFormat.whole(last.xp)) base XP"
    }

    static func maximumDescription(_ store: CardioAwardStore) -> String {
        guard let maximum = store.maximumHeartRate else { return "Not read yet" }
        let figure = "\(Int(maximum.rounded())) bpm"
        guard let source = store.maximumHeartRateSource else { return figure }
        return "\(figure), \(source.title)"
    }

    static func restingDescription(_ store: CardioAwardStore) -> String {
        guard let resting = store.restingHeartRate else { return "Not read yet" }
        let figure = "\(Int(resting.rounded())) bpm"
        guard let source = store.restingHeartRateSource else { return figure }
        return "\(figure), \(source.title)"
    }

    /// How the last award was reached: minutes that scored, points, the
    /// median against the maximum, and the minutes in each band, so the
    /// figure can be checked against what Fitness showed for the same
    /// workout.
    static func detail(for award: CardioAwardRecordedSummary) -> String? {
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

struct PhoneWorkoutDiagnostics: View {
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var syncStatus: PhoneWorkoutSyncStatusViewModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PhoneReadStatusView(lastSuccessfulUpdate: skills.lastSuccessfulUpdate,
                isLoading: skills.isLoading, errorMessage: skills.errorMessage,
                cacheErrorMessage: skills.cacheErrorMessage)
            PhoneWorkoutSyncStatusView(viewModel: syncStatus)
            TrialRecordRow()
        }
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

struct PhoneSettingsPage<Content: View>: View {
    let title: String
    let identifier: String
    /// Centred over the page in the size of the boards, rather than beside Back.
    var isTitleLarge = false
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
                if !isTitleLarge { IronroadStyle.numberText(title.uppercased(), size: 21).lineLimit(2) }
                Spacer(minLength: 0)
            }
            .foregroundStyle(IronroadStyle.figure)
            .padding(.horizontal, 14)
            ScrollViewReader { scroll in
                Form {
                    if isTitleLarge {
                        // The board has 36 across the whole screen. Inside Settings there are 312 points,
                        // and one size less keeps the longest title on its one line.
                        IronroadStyle.numberText(title.uppercased(), size: 35)
                            .foregroundStyle(IronroadStyle.figure)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            // Below the list's own rounded corners, which cut its first and last letters.
                            .padding(.top, 20)
                            .padding(.bottom, 18)
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                    content()
                    #if DEBUG
                    if TrainFixture.showsFoot {
                        Color.clear.frame(height: 1).id("settings.foot")
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                    #endif
                }
                    .task { await showFoot(scroll) }
                    .font(IronroadStyle.font(.body, size: 17))
                    .foregroundStyle(IronroadStyle.cream)
                    .listSectionSpacing(14)
                    .contentMargins(.top, isTitleLarge ? 12 : nil, for: .scrollContent)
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
            keyboardFrame = note.keyboardFrameInWindow ?? .null
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardFrame = .null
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

extension View {
    func settingsSurface() -> some View {
        background(IronroadStyle.inset.opacity(0.88))
            .overlay { RoundedRectangle(cornerRadius: 3).stroke(IronroadStyle.phoneBronze.opacity(0.5), lineWidth: 1) }
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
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
