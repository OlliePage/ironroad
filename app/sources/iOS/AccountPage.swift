import IronroadCore
import SwiftUI
import UIKit

/// Settings › Connectors › Apple account. Apple's button is all that most
/// players see. Setup codes, addresses and keys are folded away, which has
/// nothing to do with room.
struct AccountPage: View {
    @ObservedObject var settings: ConnectionSettings
    @Bindable var form: SettingsForm
    /// Where a full setup code takes the player once it has connected them.
    let onConnected: () -> Void
    /// An iPad's page stays open: its first line then says what it is connected to.
    let onSaved: () -> Void
    @Environment(\.openWelcome) private var openWelcome
    @Environment(\.joinAsNewPlayer) private var joinAsNewPlayer

    var body: some View {
        let isSignedIn = settings.isSignedIn && form.endedWorld == nil
        ConnectorIntro(connector: .apple, words: isSignedIn ? SettingsCopy.accountIntro : form.status,
                       identifier: isSignedIn ? "phone.settings.signed-in" : "phone.settings.connection.status")
        if let world = form.worldToSignInTo { signInCard(world) }
        if settings.isSignedIn { SettingsSignedIn(hasEnded: form.endedWorld != nil, signIn: form.signIn) }
        if let world = form.selectedBundledWorld { worldCard(world) }
        if form.offersDeveloperSettings { developerCard }
        if form.showsSetupCode {
            setupCodeCard
            if let pending = form.pendingReplacement { replacementCard(pending) }
        }
    }

    private func finish(_ answer: SettingsForm.Answer) {
        // Whatever the answer, the player is on this page by their own hand.
        form.chosen = .connection
        switch answer {
        case .connected(canWrite: true): onConnected()
        case .asksToReplace:
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        case .connected, .refused: break
        }
    }

    private func signInCard(_ world: ServerWorld) -> some View {
        SettingsSignIn(world: world, signIn: form.signIn) { finish(.connected(canWrite: true)) }
    }

    // MARK: The setup code

    private var setupCodeCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            PadSettingsLabel(form.isAppReview ? FirstRunCopy.review : ConnectionCopy.setupCodeHeader)
            HStack(spacing: 10) {
                SetupCodeField(setupCode: $form.setupCode, placeholder: "")
                    .submitLabel(.go)
                    .onSubmit { finish(form.apply(form.setupCode)) }
                    .padSettingsField(hint: ConnectionCopy.setupCodeField, isEmpty: form.setupCode.isEmpty)
                    .phoneKeyboardField("phone.settings.setup-code")
                    .onChange(of: form.setupCode) { _, code in
                        form.pendingReplacement = nil
                        if !code.isEmpty { form.chosen = .connection }
                    }
                Button(SettingsCopy.paste) {
                    guard let pasted = UIPasteboard.general.string else {
                        form.say(failure: SettingsCopy.nothingToPaste)
                        return
                    }
                    finish(form.apply(pasted))
                }
                .buttonStyle(SettingsButtonStyle())
                .frame(width: 96)
                .accessibilityIdentifier("phone.settings.setup-code.paste")
            }
            if let message = form.setupCodeMessage {
                PadSettingsWords(message, colour: form.setupCodeFailed ? IronroadStyle.decayText : IronroadStyle.progress)
                    .accessibilityIdentifier("phone.settings.setup-code.message")
            }
            if !form.setupCode.isEmpty {
                Button(ConnectionCopy.setupCodeConnect) { finish(form.apply(form.setupCode)) }
                    .buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .accessibilityIdentifier("phone.settings.setup-code.apply")
            }
            PadSettingsWords(ConnectionCopy.setupCodeHint, size: PadPanes.Size.small, colour: IronroadStyle.muted)
        }
        .accountCard()
        // A code dragged over from another window is a paste by another road.
        .dropDestination(for: String.self) { dropped, _ in
            guard let code = dropped.first else { return false }
            finish(form.apply(code))
            return true
        }
    }

    private func replacementCard(_ pending: SettingsForm.PendingReplacement) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            PadSettingsWords(ConnectionCopy.replaceTitle, size: PadPanes.Size.button, colour: IronroadStyle.figure)
            PadSettingsWords(pending.canWrite ? ConnectionCopy.replaceHint : ConnectionCopy.readOnlyCode)
            HStack(spacing: 10) {
                Button(ConnectionCopy.replaceAction) {
                    finish(form.apply(pending.code, replacingConfigurationVersion: pending.configurationVersion))
                }
                .buttonStyle(SettingsButtonStyle())
                .accessibilityIdentifier("phone.settings.setup-code.confirm-replacement")
                Button(SettingsCopy.cancel) { form.pendingReplacement = nil }
                    .buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .accessibilityIdentifier("phone.settings.setup-code.cancel-replacement")
            }
        }
        .accountCard()
    }

    // MARK: A build that carries its owner's keys

    private var worldChoice: Binding<String> {
        Binding(get: { form.selectedWorldID }, set: {
            form.chosen = .connection
            form.selectWorld($0)
        })
    }

    private func worldCard(_ world: ServerWorld) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if form.connectionLayout.showsWorldPicker {
                PadSettingsSegments(
                    choices: form.connectionLayout.worldChoices.map {
                        ($0.id, $0 == .production ? SettingsCopy.productionWorld : SettingsCopy.testWorld)
                    }, chosen: worldChoice)
                    .accessibilityIdentifier("phone.settings.bundled-world")
            }
            Button(world == .production ? ConnectionCopy.connectProduction : ConnectionCopy.connectTest) {
                finish(form.applyBundled(world))
            }
            .buttonStyle(SettingsButtonStyle(weight: .quiet))
            .accessibilityIdentifier("phone.settings.bundled-connect")
        }
        .accountCard()
    }

    // MARK: Developer settings

    private var developerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            fold(SettingsCopy.developerSettings, isOpen: form.showsDeveloperSettings) {
                form.showsDeveloperSettings.toggle()
            }
            .accessibilityIdentifier("phone.settings.developer-disclosure")
            if form.showsDeveloperSettings {
                PadSettingsSegments(choices: ServerWorld.all.map { ($0.id, $0.name) }, chosen: worldChoice)
                    .accessibilityIdentifier("phone.settings.world")
                PadSettingsWords(form.selectedWorld.summary, size: PadPanes.Size.small, colour: IronroadStyle.muted)
                if !form.connectionLayout.worldChoices.isEmpty {
                    PadSettingsWords(SettingsCopy.accessIncluded, colour: IronroadStyle.progress)
                        .accessibilityIdentifier("phone.settings.stored-keys")
                }
                if !form.hidesFields { fields }
                PadSettingsWords(SettingsCopy.developerHint, size: PadPanes.Size.small, colour: IronroadStyle.muted)
                if let error = settings.persistenceErrorMessage {
                    PadSettingsWords(error, colour: IronroadStyle.decayText)
                        .accessibilityIdentifier("phone.settings.error")
                }
                Button(SettingsCopy.saveConnection) {
                    form.chosen = .connection
                    if form.save() { onSaved() }
                }
                .buttonStyle(SettingsButtonStyle())
                .accessibilityIdentifier("phone.settings.save")
                if let world = form.worldToJoinAsNew {
                    Button(ConnectionCopy.joinAsNew) { joinAsNewPlayer(world) }
                        .buttonStyle(SettingsButtonStyle(weight: .quiet))
                        .accessibilityIdentifier("phone.settings.join-as-new")
                    PadSettingsWords(ConnectionCopy.joinAsNewHint(on: DeviceWords.kind), size: PadPanes.Size.small,
                                     colour: IronroadStyle.muted)
                }
                Button(SettingsCopy.welcomeTitle) { openWelcome() }
                    .buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .accessibilityIdentifier("phone.settings.welcome")
            }
        }
        .padding(.vertical, -4)
        .accountCard()
    }

    @ViewBuilder private var fields: some View {
        ServerAddressField(address: $form.serverURLString)
            .padSettingsField()
            .phoneKeyboardField("phone.settings.server-url")
        fold(SettingsCopy.accessDetails(isOpen: form.showsIndividualKeys), isOpen: form.showsIndividualKeys) {
            form.showsIndividualKeys.toggle()
        }
        .accessibilityIdentifier("phone.settings.keys-disclosure")
        if form.showsIndividualKeys {
            AccessKeyFields(readKey: $form.readKey, appWriteKey: $form.appWriteKey,
                            notificationWriteKey: $form.notificationWriteKey, boxed: true)
        }
    }

    private func fold(_ title: String, isOpen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                PadSettingsWords(title, size: PadPanes.Size.button)
                Spacer(minLength: 0)
                PadSettingsChevron(turns: isOpen ? -90 : 90)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 5)
    }
}

private extension View {
    func accountCard() -> some View { frame(maxWidth: .infinity, alignment: .leading).padding(14).settingsSurface() }
}
