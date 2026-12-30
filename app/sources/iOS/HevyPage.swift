import IronroadCore
import SwiftUI
import UIKit

/// Settings › Connectors › Hevy: the two steps that connect it, or the switch
/// once it is connected. The owner's Hevy, which the server reads with a key of
/// its own, has the switch and no key to give.
struct HevyPage: View {
    let screen: SettingsScreen
    @State private var hasAsked = false

    var body: some View {
        Following(screen.hevyConnection) { key in
            Following(screen.hevySwitch) { own in
                page(key: key, own: own)
            }
        }
        .task(id: screen.settings.configurationVersion) {
            await screen.hevyConnection?.refresh()
            await screen.hevySwitch?.refresh()
            hasAsked = true
        }
    }

    @ViewBuilder
    private func page(key: PhoneHevyConnectionStore?, own: PhoneHevySwitchStore?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            let isConnected = key?.state == .connected || (key?.state == nil && own?.isOn != nil)
            ConnectorIntro(connector: .hevy, words: intro(key, isConnected: isConnected), identifier: "phone.settings.hevy-key.status")
            if isConnected, let own { HevySwitchCard(store: own) }
            if let key, let state = key.state { HevyKeySteps(store: key, state: state) }
            if hasAsked, key?.state == nil, !isConnected {
                PadSettingsWords(HevyConnectionCopy.noSignal, colour: IronroadStyle.muted).padding(.horizontal, 4)
            }
            if let own, own.keepsHevys || (isConnected && own.isOn != nil) {
                HevyDataDeletion(hevy: own, settings: screen.settings, deleted: screen.refreshWorkoutProgress)
                    .padding(14).settingsSurface()
            }
        }
    }

    private func intro(_ key: PhoneHevyConnectionStore?, isConnected: Bool) -> String {
        if key?.state == .refused { return HevyConnectionCopy.refused }
        return isConnected ? HevyConnectionCopy.connected(since: key?.payload?.connectedAt) : HevyConnectionCopy.intro
    }
}

private struct HevySwitchCard: View {
    @ObservedObject var store: PhoneHevySwitchStore
    /// For as long as this page is open.
    @State private var cameBackOn = false

    private var detail: String {
        if store.isOn == false { return WorkoutLogCopy.hevyIsOff(since: store.offSince, now: Date()) }
        return cameBackOn ? WorkoutLogCopy.hevyCameBackOn : HevyConnectionCopy.offKeeps
    }

    var body: some View {
        if let isOn = store.isOn {
            SettingsCard {
                SettingsSwitchRow(title: HevyConnectionCopy.bringIn, detail: detail, symbol: "figure.run", problem: store.errorMessage,
                                  identifier: "phone.settings.hevy.toggle", height: 62,
                                  isOn: Binding(get: { store.isOn ?? isOn }, set: { on in
                                      Task { if await store.set(on) { cameBackOn = on } }
                                  }))
            }
        }
    }
}

/// Where the key goes. It holds what is typed only until it is sent, and shows
/// the steps at once where a key is wanted, or behind "Use another key" where
/// one works.
private struct HevyKeySteps: View {
    @ObservedObject var store: PhoneHevyConnectionStore
    let state: HevyConnectionPayload.State
    @State private var key = ""
    @State private var replaces = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.asksToRemove { removal } else {
                if state != .connected || replaces { steps } else {
                    Button(HevyConnectionCopy.replace) { replaces = true }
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
            if store.isBusy {
                PadSettingsWords(HevyConnectionCopy.connecting, colour: IronroadStyle.muted)
            } else if let problem = store.problem {
                PadSettingsWords(problem, colour: IronroadStyle.decayText)
                    .accessibilityIdentifier("phone.settings.hevy-key.problem")
            }
        }
    }

    @ViewBuilder private var steps: some View {
        step(1, HevyConnectionCopy.stepCopy)
        Link(HevyConnectionCopy.openPage, destination: FirstRunServices.hevyKeyPage)
            .buttonStyle(SettingsButtonStyle(weight: .quiet))
            .accessibilityIdentifier("phone.settings.hevy-key.open")
        step(2, HevyConnectionCopy.stepPaste).padding(.top, 6)
        HStack(spacing: 10) {
            // The key can be read while it is typed: over a password field iOS
            // lays its own "Use Strong Password?" sheet.
            TextField("", text: $key)
                .textContentType(.none)
                .privacySensitive()
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.go)
                .onSubmit { connect(key) }
                .accessibilityIdentifier("phone.settings.hevy-key")
                .padSettingsField(hint: HevyConnectionCopy.field, isEmpty: key.isEmpty)
                .phoneKeyboardField("phone.settings.hevy-key")
            Button(SettingsCopy.paste) { connect(UIPasteboard.general.string ?? "") }
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .frame(width: 96)
                .disabled(store.isBusy)
                .accessibilityIdentifier("phone.settings.hevy-key.paste")
        }
        Button(HevyConnectionCopy.connect) { connect(key) }
            .buttonStyle(SettingsButtonStyle())
            .disabled(store.isBusy || key.isEmpty)
            .accessibilityIdentifier("phone.settings.hevy-key.connect")
        PadSettingsWords(HevyConnectionCopy.onlyPro, size: 17, colour: IronroadStyle.muted).padding(.horizontal, 4)
    }

    private func step(_ number: Int, _ words: String) -> some View {
        HStack(spacing: 10) {
            IronroadStyle.numberText("\(number)", size: 18).foregroundStyle(Color(hex: 0x1A150D))
                .frame(width: 26, height: 26)
                .background(IronroadStyle.figure, in: Circle())
            PadSettingsWords(words, size: 20)
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder private var removal: some View {
        PadSettingsWords(HevyConnectionCopy.removeTitle, size: 20, colour: IronroadStyle.figure)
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

    private func connect(_ given: String) {
        let sent = given.trimmingCharacters(in: .whitespacesAndNewlines)
        key = ""
        guard !sent.isEmpty else { return store.saysNothingToPaste() }
        Task { if case .connected = await store.connect(key: sent) { replaces = false } }
    }
}
