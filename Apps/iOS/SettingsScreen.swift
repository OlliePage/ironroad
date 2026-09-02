import SwiftUI

struct SettingsScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @Environment(\.dismiss) private var dismiss
    @State private var serverURLString: String
    @State private var readKey: String

    init(settings: ConnectionSettings) {
        self.settings = settings
        _serverURLString = State(initialValue: settings.serverURLString)
        _readKey = State(initialValue: settings.readKey)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        PixelIcon(rows: InterfacePixelArt.gear)
                            .frame(width: 34, height: 34)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(settings.configuration == nil ? "NOT CONFIGURED" : "READY TO READ")
                                .font(FitnessXPStyle.gameFont(size: 18))
                                .foregroundStyle(
                                    settings.configuration == nil
                                        ? FitnessXPStyle.levelUp
                                        : FitnessXPStyle.progress
                                )
                            Text("Your workouts reach the server through Hevy's webhook.")
                                .font(.system(size: 12))
                                .foregroundStyle(FitnessXPStyle.muted)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(FitnessXPStyle.frame)

                Section {
                    TextField("https://fitness-xp.fly.dev", text: $serverURLString)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .foregroundStyle(FitnessXPStyle.cream)

                    SecureField("Access key", text: $readKey)
                        .textContentType(.password)
                        .foregroundStyle(FitnessXPStyle.cream)
                } header: {
                    Text("Server")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(
                            "The access key is sent only to your HTTPS server. "
                                + "It is stored in this device's Keychain and securely copied to your paired watch."
                        )
                        Text("The phone never contacts Hevy or downloads workouts from Hevy.")
                        if let error = settings.persistenceErrorMessage {
                            Text(error)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .listRowBackground(FitnessXPStyle.well)
            }
            .scrollContentBackground(.hidden)
            .background(FitnessXPStyle.background)
            .tint(FitnessXPStyle.figure)
            .navigationTitle("Settings")
            .toolbarBackground(FitnessXPStyle.phoneRail, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if settings.save(
                            serverURLString: serverURLString,
                            readKey: readKey
                        ) {
                            dismiss()
                        }
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }
}
