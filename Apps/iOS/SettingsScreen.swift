import SwiftUI
import UIKit

struct SettingsScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var energyStore: RecoveryEnergyStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var serverURLString: String
    @State private var readKey: String
    @State private var appWriteKey: String
    @State private var notificationWriteKey: String

    init(settings: ConnectionSettings, energyStore: RecoveryEnergyStore) {
        self.settings = settings
        self.energyStore = energyStore
        _serverURLString = State(initialValue: settings.serverURLString)
        _readKey = State(initialValue: settings.readKey)
        _appWriteKey = State(initialValue: settings.appWriteKey)
        _notificationWriteKey = State(initialValue: settings.notificationWriteKey)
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
                    TextField("https://ironroad.fly.dev", text: $serverURLString)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .foregroundStyle(IronroadStyle.cream)

                    SecureField("Access key", text: $readKey)
                        .textContentType(.password)
                        .foregroundStyle(IronroadStyle.cream)

                    SecureField("App write key", text: $appWriteKey)
                        .textContentType(.password)
                        .foregroundStyle(IronroadStyle.cream)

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
                        if let error = settings.persistenceErrorMessage {
                            Text(error)
                                .foregroundStyle(.red)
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
                            dismiss()
                        }
                    }
                    .fontWeight(.bold)
                    .accessibilityLabel("Save Settings")
                    .accessibilityIdentifier("phone.settings.save")
                }
            }
            .accessibilityIdentifier("phone.settings.screen")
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
