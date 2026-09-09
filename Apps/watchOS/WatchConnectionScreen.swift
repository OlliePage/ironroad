import Foundation
import IronroadCore
import SwiftUI

@MainActor
final class WatchConnectionDraft: ObservableObject {
    @Published var serverURL: String { didSet { retireProbe() } }
    @Published var readKey: String { didSet { retireProbe() } }
    @Published var notificationKey: String { didSet { retireProbe() } }
    @Published var setupCode = ""
    @Published private(set) var message: String?
    @Published private(set) var isTesting = false
    private let settings: ConnectionSettings
    private let openedIdentity: ReadRequestIdentity
    private let probe: @Sendable (URL, String) async throws -> SkillsPayload
    private var probeGeneration = 0

    init(settings: ConnectionSettings,
         probe: @escaping @Sendable (URL, String) async throws -> SkillsPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).skills()
         }) {
        self.settings = settings
        openedIdentity = .current(settings)
        serverURL = settings.serverURLString
        readKey = settings.readKey
        notificationKey = settings.notificationWriteKey
        self.probe = probe
    }

    func applySetupCode() {
        guard isCurrentDraft else { return }
        guard setupCode.utf8.count <= 8_192 else {
            message = "That Watch setup code is too long."
            return
        }
        do {
            let decoded = try SetupCode.decode(setupCode)
            guard decoded.appWriteKey.isEmpty else {
                message = "Use a Watch setup code containing only read and alerts access."
                setupCode = ""
                return
            }
            guard ConnectionSettings.validatedHTTPSURL(from: decoded.urlString) != nil else {
                message = "Enter a valid HTTPS server address."
                return
            }
            serverURL = decoded.urlString
            readKey = decoded.readKey
            notificationKey = decoded.notificationWriteKey
            setupCode = ""
            message = "Watch settings are ready to save."
        } catch {
            message = (error as? SetupCode.DecodingError)?.description
                ?? "That Watch setup code could not be read."
        }
    }

    func save() -> Bool {
        guard isCurrentDraft else { return false }
        retireProbe()
        let saved = settings.saveWatchConnection(serverURLString: serverURL,
            readKey: readKey, notificationWriteKey: notificationKey)
        message = saved ? nil : settings.persistenceErrorMessage
        return saved
    }

    func usePhone() -> Bool {
        guard isCurrentDraft else { return false }
        retireProbe()
        let saved = settings.usePhoneConnection()
        message = saved ? nil : settings.persistenceErrorMessage
        return saved
    }

    func testConnection() async {
        guard !Task.isCancelled, isCurrentDraft else { return }
        retireProbe()
        guard let url = ConnectionSettings.validatedHTTPSURL(from: serverURL) else {
            message = "Enter a valid HTTPS server address."
            return
        }
        let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { message = "Enter the access key."; return }
        let owner = probeGeneration
        isTesting = true
        defer { if owner == probeGeneration { isTesting = false } }
        do {
            let payload = try await probe(url, key)
            guard acceptsProbe(owner) else { return }
            try ReadPayloadValidation.skills(payload)
            message = "Connected to Ironroad. Save to use this connection."
        } catch {
            guard acceptsProbe(owner) else { return }
            message = WatchReadFailure(error).message
        }
    }

    func retireProbe() {
        probeGeneration &+= 1
        isTesting = false
        message = nil
    }

    private var isCurrentDraft: Bool {
        guard openedIdentity == .current(settings) else {
            message = "The connection changed. Reopen Connection to edit its current settings."
            return false
        }
        return true
    }

    private func acceptsProbe(_ owner: Int) -> Bool {
        !Task.isCancelled && owner == probeGeneration && openedIdentity == .current(settings)
    }
}

struct WatchConnectionScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @StateObject private var draft: WatchConnectionDraft
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var testing: Task<Void, Never>?

    init(settings: ConnectionSettings, draft: WatchConnectionDraft? = nil,
         onSaved: @escaping () -> Void = {}) {
        self.settings = settings
        self.onSaved = onSaved
        _draft = StateObject(wrappedValue: draft ?? WatchConnectionDraft(settings: settings))
    }

    var body: some View {
        WatchDestinationScaffold(title: "CONNECTION", subtitle: "IRONROAD",
                                 iconRows: InterfacePixelArt.gear, seed: 3_710,
                                 usesWorkoutStyle: true, headerAssetName: "NavSettings") {
            formContent
        }
        .navigationTitle("Connection")
        .tint(WatchWorkoutStyle.gold)
        .accessibilityIdentifier("watch.connection.screen")
        .onDisappear { testing?.cancel(); testing = nil; draft.retireProbe() }
    }

    @ViewBuilder
    private var formContent: some View {
        WatchWorkoutPanel(title: "THIS WATCH", seed: 3_711) {
            Text("Connect this Watch directly to Ironroad.")
            WatchWorkoutField(title: "SERVER") {
                TextField("HTTPS server address", text: $draft.serverURL)
                    .textContentType(.URL)
                    .accessibilityIdentifier("watch.connection.url")
            }
            WatchWorkoutField(title: "ACCESS KEY") {
                SecureField("Access key", text: $draft.readKey)
                    .privacySensitive()
                    .accessibilityIdentifier("watch.connection.read-key")
            }
            WatchWorkoutField(title: "ALERTS KEY · OPTIONAL") {
                SecureField("Alerts key (optional)", text: $draft.notificationKey)
                    .privacySensitive()
                    .accessibilityIdentifier("watch.connection.notification-key")
            }
            Text("The alerts key enables notifications and keeps your read status up to date.")
                .foregroundStyle(IronroadStyle.muted)
            Button(draft.isTesting ? "Testing…" : "Test connection") {
                testing?.cancel()
                testing = Task { await draft.testConnection() }
            }
            .buttonStyle(WatchWorkoutButtonStyle())
            .disabled(draft.isTesting)
            .accessibilityIdentifier("watch.connection.test")
            Button("Save on this Watch") {
                if draft.save() { finish() }
            }
            .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
            .accessibilityIdentifier("watch.connection.save")
        }

        if let message = draft.message {
            WatchWorkoutPanel(title: "CONNECTION STATUS", seed: 3_712) {
                Text(message)
                    .accessibilityIdentifier("watch.connection.message")
            }
        }

        WatchWorkoutPanel(title: "SETUP CODE · OPTIONAL", seed: 3_713) {
            WatchWorkoutField(title: "WATCH SETUP CODE") {
                SecureField("Watch setup code", text: $draft.setupCode)
                    .privacySensitive()
                    .accessibilityIdentifier("watch.connection.setup-code")
            }
            Button("Use setup code") { draft.applySetupCode() }
                .buttonStyle(WatchWorkoutButtonStyle())
                .disabled(draft.setupCode.isEmpty)
                .accessibilityIdentifier("watch.connection.apply-code")
        }

        WatchWorkoutPanel(title: "IPHONE · OPTIONAL", seed: 3_714) {
            Text(settings.watchConnectionSource == .local
                 ? "Saved on this Watch" : "Following iPhone settings")
            Button("Use iPhone settings") {
                if draft.usePhone() { finish() }
            }
            .buttonStyle(WatchWorkoutButtonStyle())
            .disabled(!settings.canUsePhoneConnection)
            .accessibilityIdentifier("watch.connection.use-phone")
            if !settings.canUsePhoneConnection {
                Text("No companion settings are available. You can connect this Watch above.")
                    .foregroundStyle(IronroadStyle.muted)
            }
        }
    }

    private func finish() {
        testing?.cancel()
        testing = nil
        onSaved()
        dismiss()
    }
}
