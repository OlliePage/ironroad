import IronroadCore
import SwiftUI
import UIKit

/// The player's own Hevy in Settings › Connection. Nothing is drawn where there
/// is nothing to give a key to: for the owner, whose key the server has, and on
/// a server that takes none.
struct PhoneHevyConnectionSection: View {
    @ObservedObject var store: PhoneHevyConnectionStore

    var body: some View {
        if let state = store.state {
            Section {
                Text(HevyConnectionWords.status(state, since: store.payload?.connectedAt))
                    .font(IronroadStyle.font(.body))
                    .accessibilityIdentifier("phone.settings.hevy-key.status")
                if store.asksToRemove {
                    Text(HevyConnectionCopy.removeTitle).font(IronroadStyle.font(.body))
                    Text(HevyConnectionCopy.removeHint).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.muted)
                    Button(HevyConnectionCopy.remove) { Task { await store.remove() } }
                        .settingsRowButton()
                        .accessibilityIdentifier("phone.settings.hevy-key.remove.confirm")
                    Button(SettingsCopy.cancel) { store.asksToRemove = false }
                        .settingsRowButton(.quiet)
                        .accessibilityIdentifier("phone.settings.hevy-key.remove.cancel")
                } else {
                    HevyKeyEntry(store: store, state: state) { key, connect in
                        Link(HevyConnectionCopy.openPage, destination: FirstRunServices.hevyKeyPage)
                            .settingsRowButton(.quiet)
                            .accessibilityIdentifier("phone.settings.hevy-key.open")
                        HStack {
                            HevyKeyField(key: key, placeholder: HevyConnectionCopy.field, connect: connect)
                                .phoneKeyboardField("phone.settings.hevy-key")
                            Button(SettingsCopy.paste) {
                                connect(UIPasteboard.general.string ?? "")
                            }
                            .settingsRowButton(width: 96)
                            .disabled(store.isBusy)
                            .accessibilityIdentifier("phone.settings.hevy-key.paste")
                        }
                        if !key.wrappedValue.isEmpty {
                            Button(HevyConnectionCopy.connect) { connect(key.wrappedValue) }
                                .settingsRowButton(.quiet)
                                .disabled(store.isBusy)
                                .accessibilityIdentifier("phone.settings.hevy-key.connect")
                        }
                    } replace: { open in
                        Button(HevyConnectionCopy.replace, action: open)
                            .settingsRowButton(.quiet)
                            .accessibilityIdentifier("phone.settings.hevy-key.replace")
                    }
                    if state != .notConnected {
                        Button(HevyConnectionCopy.remove) { store.asksToRemove = true }
                            .settingsRowButton(.quiet)
                            .disabled(store.isBusy)
                            .accessibilityIdentifier("phone.settings.hevy-key.remove")
                    }
                }
                if store.isBusy {
                    Text(HevyConnectionCopy.connecting).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.muted)
                } else if let problem = store.problem {
                    Text(problem).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.decayText)
                        .accessibilityIdentifier("phone.settings.hevy-key.problem")
                }
            } header: {
                Text(HevyConnectionCopy.title).font(IronroadStyle.gameFont(size: 17))
            }
            .listRowBackground(IronroadStyle.inset)
        }
    }
}

/// The same card on iPad.
struct PadHevyConnection: View {
    @ObservedObject var store: PhoneHevyConnectionStore

    var body: some View {
        if let state = store.state {
            VStack(alignment: .leading, spacing: 14) {
                PadSettingsLabel(HevyConnectionCopy.title)
                PadSettingsWords(HevyConnectionWords.status(state, since: store.payload?.connectedAt))
                    .accessibilityIdentifier("phone.settings.hevy-key.status")
                if store.asksToRemove { removal } else { entry(state) }
                if store.isBusy {
                    PadSettingsWords(HevyConnectionCopy.connecting, colour: IronroadStyle.muted)
                } else if let problem = store.problem {
                    PadSettingsWords(problem, colour: IronroadStyle.decayText)
                        .accessibilityIdentifier("phone.settings.hevy-key.problem")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padSettingsCard(padding: 20)
        }
    }

    @ViewBuilder private var removal: some View {
        PadSettingsWords(HevyConnectionCopy.removeTitle, size: PadPanes.Size.button, colour: IronroadStyle.figure)
        PadSettingsWords(HevyConnectionCopy.removeHint)
        HStack(spacing: 10) {
            Button(HevyConnectionCopy.remove) { Task { await store.remove() } }
                .buttonStyle(SettingsButtonStyle())
                .accessibilityIdentifier("phone.settings.hevy-key.remove.confirm")
            Button(SettingsCopy.cancel) { store.asksToRemove = false }
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.settings.hevy-key.remove.cancel")
        }
    }

    @ViewBuilder private func entry(_ state: HevyConnectionPayload.State) -> some View {
        HevyKeyEntry(store: store, state: state) { key, connect in
            Link(HevyConnectionCopy.openPage, destination: FirstRunServices.hevyKeyPage)
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.settings.hevy-key.open")
            HStack(spacing: 10) {
                HevyKeyField(key: key, placeholder: "", connect: connect)
                    .padSettingsField(hint: HevyConnectionCopy.field, isEmpty: key.wrappedValue.isEmpty)
                    .phoneKeyboardField("phone.settings.hevy-key")
                Button(SettingsCopy.paste) {
                    connect(UIPasteboard.general.string ?? "")
                }
                .buttonStyle(SettingsButtonStyle())
                .frame(width: 120)
                .disabled(store.isBusy)
                .accessibilityIdentifier("phone.settings.hevy-key.paste")
            }
            if !key.wrappedValue.isEmpty {
                Button(HevyConnectionCopy.connect) { connect(key.wrappedValue) }
                    .buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .disabled(store.isBusy)
                    .accessibilityIdentifier("phone.settings.hevy-key.connect")
            }
        } replace: { open in
            Button(HevyConnectionCopy.replace, action: open)
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.settings.hevy-key.replace")
        }
        if state != .notConnected {
            Button(HevyConnectionCopy.remove) { store.asksToRemove = true }
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .disabled(store.isBusy)
                .accessibilityIdentifier("phone.settings.hevy-key.remove")
        }
    }
}

private enum HevyConnectionWords {
    static func status(_ state: HevyConnectionPayload.State, since date: Date?) -> String {
        switch state {
        case .connected: HevyConnectionCopy.connected(since: date)
        case .refused: HevyConnectionCopy.refused
        case .notConnected, .server: HevyConnectionCopy.none
        }
    }
}

/// Holds what is typed only until it is sent, and shows the box at once where
/// a key is wanted, or behind "Use another key" where one works.
private struct HevyKeyEntry<Fields: View, Replace: View>: View {
    @ObservedObject var store: PhoneHevyConnectionStore
    let state: HevyConnectionPayload.State
    @ViewBuilder let fields: (Binding<String>, @escaping (String) -> Void) -> Fields
    @ViewBuilder let replace: (@escaping () -> Void) -> Replace
    @State private var key = ""
    @State private var replaces = false

    var body: some View {
        if state != .connected || replaces { fields($key, connect) } else { replace { replaces = true } }
    }

    private func connect(_ given: String) {
        let sent = given.trimmingCharacters(in: .whitespacesAndNewlines)
        key = ""
        guard !sent.isEmpty else { return store.saysNothingToPaste() }
        Task { if case .connected = await store.connect(key: sent) { replaces = false } }
    }
}

/// The key can be read while it is typed: over a password field iOS lays its own
/// "Use Strong Password?" sheet.
private struct HevyKeyField: View {
    @Binding var key: String
    let placeholder: String
    let connect: (String) -> Void

    var body: some View {
        TextField(placeholder, text: $key)
            .textContentType(.none)
            .privacySensitive()
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .foregroundStyle(IronroadStyle.cream)
            .submitLabel(.go)
            .onSubmit { connect(key) }
            .accessibilityIdentifier("phone.settings.hevy-key")
    }
}
