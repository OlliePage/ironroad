import IronroadCore
import SwiftUI
import UIKit

struct SettingsScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var energyStore: RecoveryEnergyStore
    @ObservedObject var notifications: PhoneNotificationCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var serverURLString: String
    @State private var readKey: String
    @State private var appWriteKey: String
    @State private var notificationWriteKey: String
    /// Which world the fields describe. Seeded from the saved address so an
    /// existing profile opens on its own world instead of the first one.
    @State private var selectedWorldID: String

    init(
        settings: ConnectionSettings,
        energyStore: RecoveryEnergyStore,
        notifications: PhoneNotificationCoordinator
    ) {
        self.settings = settings
        self.energyStore = energyStore
        self.notifications = notifications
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

    var body: some View {
        NavigationStack {
            Form {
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
                            Text("Your workouts reach the server through Hevy's webhook.")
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
                        guard let world = ServerWorld.world(withID: newValue) else { return }
                        selectWorld(world)
                    }

                    Text(selectedWorld.summary)
                        .font(.footnote)
                        .foregroundStyle(IronroadStyle.muted)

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
                } header: {
                    Text("Server")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(
                            "The read key is stored in this device's Keychain and securely copied to your paired watch."
                        )
                        Text(
                            "The separate app write key finalizes Energy-adjusted XP. It stays in the iPhone's device-only Keychain and is never sent to the watch."
                        )
                        Text(
                            "The least-privilege notification write key is copied to your watch for registration and outcome receipts."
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
                        Text(energyStore.sleepState.detail)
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
            .scrollContentBackground(.hidden)
            .background(IronroadStyle.background)
            .tint(IronroadStyle.figure)
            .navigationTitle("Settings")
            .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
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
                            dismiss()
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
