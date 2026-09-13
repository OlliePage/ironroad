import IronroadCore
import SwiftUI
import UIKit

struct SettingsScreen: View {
    @ObservedObject var settings: ConnectionSettings
    private let energyStore: RecoveryEnergyStore?
    private let bodyMassStore: PhoneBodyMassStore?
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
    /// The three keys, hidden by default. They are still three keys and
    /// still separately scoped; nobody should have to look at them.
    @State private var showsIndividualKeys = false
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
        skillModel: SkillGridViewModel? = nil,
        syncStatus: PhoneWorkoutSyncStatusViewModel? = nil,
        refreshWorkoutProgress: @escaping () async -> Void = {},
        onClose: (() -> Void)? = nil
    ) {
        self.settings = settings
        self.energyStore = energyStore
        self.bodyMassStore = bodyMassStore
        self.skillModel = skillModel
        self.syncStatus = syncStatus
        self.refreshWorkoutProgress = refreshWorkoutProgress
        self.notifications = notifications
        self.onClose = onClose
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
            setupCodeMessage = "Filled in \(ServerWorld.world(matching: credentials.urlString)?.name ?? "your server"). Tap Done to connect."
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
            Form {
                if let bodyMassStore {
                    Section {
                        NavigationLink("Body weight") {
                            PhoneBodyMassScreen(store: bodyMassStore, refresh: refreshWorkoutProgress)
                                .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                        }
                        .accessibilityIdentifier("phone.settings.body-mass")
                    }
                    .listRowBackground(IronroadStyle.well)
                }
                Section {
                    HStack(spacing: 12) {
                        PixelIcon(rows: InterfacePixelArt.gear)
                            .frame(width: 34, height: 34)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(connectionTitle)
                                .font(IronroadStyle.gameFont(size: 18))
                                .foregroundStyle(
                                    settings.configuration == nil
                                        ? IronroadStyle.levelUp
                                        : IronroadStyle.progress
                                )
                            Text("Your workouts appear here after you finish them in Hevy.")
                                .font(.system(size: 12))
                                .foregroundStyle(IronroadStyle.muted)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(IronroadStyle.frame)

                Section {
                    Picker("World", selection: $selectedWorldID) {
                        ForEach(ServerWorld.all) { world in
                            Text(world.name).tag(world.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("phone.settings.world")
                    .onChange(of: selectedWorldID) { _, newValue in
                        guard !isApplyingSetupCode else {
                            isApplyingSetupCode = false
                            return
                        }
                        guard let world = ServerWorld.world(withID: newValue) else { return }
                        selectWorld(world)
                    }

                    Text(selectedWorld.summary)
                        .font(.footnote)
                        .foregroundStyle(IronroadStyle.muted)

                    // Picking a world is the whole of setup on a build that
                    // carries its owner's keys: the address and all three
                    // keys arrive with the choice, and Done connects
                    // (Ollie, 2026-09-07). Said out loud, because fields
                    // that fill themselves are otherwise unnerving.
                    if BundledWorlds.isAvailable {
                        Label(
                            "This build carries your keys. Pick a server and tap Done.",
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(IronroadStyle.progress)
                        .accessibilityIdentifier("phone.settings.stored-keys")
                    }

                    // The placeholder must never be the address the owner is
                    // meant to type. It was, and on a real phone it rendered
                    // in link blue, so an empty field was indistinguishable
                    // from a filled one and Done refused a form that looked
                    // complete (2026-09-06).
                    TextField("https://example.com", text: $serverURLString)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("phone.settings.server-url")

                    if let error = settings.persistenceErrorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.footnote)
                            .accessibilityIdentifier("phone.settings.error")
                    }

                    // Folded away, not removed. A setup code fills these
                    // in, and the only reasons to open this are rotating one
                    // key on its own and reading an error about a specific
                    // one.
                    // An explicit button rather than a DisclosureGroup: the
                    // group's header did not reliably toggle under UI test,
                    // and a control whose only job is to show four fields
                    // should not be the subtle part of the screen.
                    Button {
                        showsIndividualKeys.toggle()
                    } label: {
                        HStack {
                            Text(showsIndividualKeys ? "Hide the keys" : "Enter the keys myself")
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
                        HStack {
                            TextField("Paste a setup code", text: $setupCode)
                                .textContentType(.none)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .foregroundStyle(IronroadStyle.cream)
                                .accessibilityIdentifier("phone.settings.setup-code")
                                .submitLabel(.done)
                                // Return applies it. One less control to
                                // find, and the button below can sit under
                                // the keyboard where it is hard to reach.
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

                        SecureField("Access key", text: $readKey)
                            .textContentType(.password)
                            .foregroundStyle(IronroadStyle.cream)
                            .accessibilityIdentifier("phone.settings.read-key")

                        SecureField("App write key", text: $appWriteKey)
                            .textContentType(.password)
                            .foregroundStyle(IronroadStyle.cream)
                            .accessibilityIdentifier("phone.settings.app-write-key")

                        SecureField("Notification write key", text: $notificationWriteKey)
                            .textContentType(.password)
                            .foregroundStyle(IronroadStyle.cream)
                            .accessibilityIdentifier("phone.settings.notification-write-key")
                    }
                } header: {
                    Text("Server")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(
                            "Choosing a server fills in its address and keys from the ones stored in this build, so there is nothing to type."
                        )
                        Text(
                            bodyMassStore == nil
                                ? "The keys stay separate underneath: the watch receives the read and notification keys and never the app write key, which finalizes Energy-adjusted XP from this iPhone alone."
                                : "The app write key lets this iPhone record weight. It is not sent to your watch."
                        )
                        Text(
                            "Everything is stored in this device's Keychain. A setup code is worth exactly as much as the keys inside it, so treat it the same way."
                        )
                        Text("The phone never contacts Hevy or downloads workouts from Hevy.")
                    }
                }
                .listRowBackground(IronroadStyle.well)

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
                                "Enable alerts to see a stored workout summary or level-up after the server finishes scoring a workout. Ironroad will ask Apple only when you tap below."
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
                    Text("Workout notifications")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(
                            "These six switches filter what the server sends. They do not override Apple's notification permission or Focus settings."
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
                .listRowBackground(IronroadStyle.well)

                if let skillModel, let syncStatus {
                    Section {
                        NavigationLink("Workout diagnostics") {
                            ScrollView {
                                PhoneWorkoutDiagnostics(skills: skillModel, syncStatus: syncStatus).padding(12)
                            }
                            .navigationTitle("Workout diagnostics")
                            .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                        }
                        .accessibilityIdentifier("phone.settings.workout-diagnostics")
                    }.listRowBackground(IronroadStyle.well)
                }
                if let energyStore { SettingsEnergySection(energyStore: energyStore) }
                Section {
                    LabeledContent("Version", value: AppBuildInfo.current.versionLabel)
                    LabeledContent("Build source", value: AppBuildInfo.current.sourceLabel)
                } header: {
                    Text("Ironroad")
                }
                .listRowBackground(IronroadStyle.well)
                .accessibilityIdentifier("phone.settings.app-version")
            }
            .transaction { $0.animation = nil }
            .scrollContentBackground(.hidden)
            .background { PhoneDestinationBackground() }
            .containerBackground(.clear, for: .navigation)
            .tint(IronroadStyle.figure)
            .navigationTitle(onClose == nil ? "Settings" : "")
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        closeScreen()
                    }
                    .accessibilityLabel("Close Settings")
                    .accessibilityIdentifier("phone.settings.close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if settings.save(
                            serverURLString: serverURLString,
                            readKey: readKey,
                            appWriteKey: appWriteKey,
                            notificationWriteKey: notificationWriteKey
                        ) {
                            // Remember only what was accepted, and only after
                            // it was: a refused save must not leave a bad
                            // address remembered against a world. Failing to
                            // remember is an inconvenience and never a reason
                            // to hold the sheet open, so the result is
                            // deliberately ignored.
                            settings.remember(
                                ServerWorldCredentials(
                                    urlString: serverURLString,
                                    readKey: readKey,
                                    appWriteKey: appWriteKey,
                                    notificationWriteKey: notificationWriteKey
                                ),
                                for: selectedWorld
                            )
                            closeScreen()
                        }
                    }
                    .fontWeight(.bold)
                    .accessibilityLabel("Save Settings")
                    .accessibilityIdentifier("phone.settings.save")
                }
            }
            .accessibilityIdentifier("phone.settings.screen")
            .task {
                await notifications.refreshAuthorizationAndRegistration()
                await notifications.loadPreferences()
            }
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
        guard settings.configuration != nil else { return "NOT CONFIGURED" }
        return settings.writeConfiguration == nil
            || settings.notificationWriteConfiguration == nil
            ? "READY TO READ"
            : "FULLY CONNECTED"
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
                    Text("Energy")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(energyStore.sleepState.detail).lineLimit(3, reservesSpace: true)
                        Text(
                            "Sleep is restorative, not a skill: it awards no XP or streak. A fully synchronized pre-workout Energy balance can adjust workout XP."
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
