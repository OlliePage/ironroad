import IronroadCore
import SwiftUI
import UIKit

/// Connecting on iPad. Apple's button is all that most players see. Setup codes,
/// addresses and keys are folded away, which has nothing to do with room.
struct PadSettingsConnection: View {
    @ObservedObject var settings: ConnectionSettings
    @Bindable var form: SettingsForm
    let layout: SettingsPadLayout
    let onConnected: (() -> Void)?
    @Environment(\.joinAsNewPlayer) private var joinAsNewPlayer

    var body: some View {
        PadSettingsWords(form.status, size: PadPanes.Size.button)
            .accessibilityIdentifier("phone.settings.connection.status")
            .padding(.vertical, 8)
            .padSettingsCard()
        if let linked = form.linked { linkedCard(linked) }
        if let world = form.worldToSignInTo { signInCard(world).padSettingsCard(padding: 20) }
        if settings.isSignedIn {
            PadSignedIn(hasEnded: form.endedWorld != nil, signIn: form.signIn).padSettingsCard(padding: 20)
        }
        if let world = form.selectedBundledWorld { worldCard(world) }
        developerCard
        if form.showsDeveloperSettings {
            setupCodeCard
            if let pending = form.typedReplacement {
                replacementCard(pending) {
                    finish(form.apply(pending.code, replacingConfigurationVersion: pending.configurationVersion))
                } cancel: {
                    form.pendingReplacement = nil
                }
            }
        }
    }

    private func finish(_ answer: SettingsForm.Answer) {
        // Whatever the answer, the player is on this page by their own hand.
        form.chosen = .connection
        switch answer {
        case .connected(canWrite: true): onConnected?()
        case .asksToReplace:
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        case .connected, .refused: break
        }
    }

    private func signInCard(_ world: ServerWorld) -> some View {
        PadSignIn(world: world, signIn: form.signIn) { finish(.connected(canWrite: true)) }
    }

    // MARK: What a link brought

    @ViewBuilder private func linkedCard(_ linked: SettingsForm.Linked) -> some View {
        if let pending = form.linkedReplacement {
            replacementCard(pending) {
                finish(form.applyLinked(replacingConfigurationVersion: pending.configurationVersion))
            } cancel: {
                form.forgetLink()
            }
        } else {
            Button(linked.world == .production ? ConnectionCopy.connectProduction : ConnectionCopy.connectTest) {
                finish(form.applyLinked())
            }
            .buttonStyle(SettingsButtonStyle(weight: .quiet))
            .accessibilityIdentifier("phone.settings.link-connect")
            .padSettingsCard(padding: 20)
        }
    }

    // MARK: The setup code

    private var setupCodeCard: some View {
        // A narrow pane has no room for the two side by side.
        let isNarrow = layout.paneWidth < 420
        let pair = isNarrow ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(alignment: .leading, spacing: 16) {
            PadSettingsLabel(ConnectionCopy.setupCodeHeader)
            pair {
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
                .frame(width: isNarrow ? nil : 120)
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
        .padSettingsCard(padding: 20)
        // A code dragged over from another window is a paste by another road.
        .dropDestination(for: String.self) { dropped, _ in
            guard let code = dropped.first else { return false }
            finish(form.apply(code))
            return true
        }
    }

    private func replacementCard(_ pending: SettingsForm.PendingReplacement, replace: @escaping () -> Void,
                                 cancel: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            PadSettingsWords(ConnectionCopy.replaceTitle, size: PadPanes.Size.button, colour: IronroadStyle.figure)
            PadSettingsWords(pending.canWrite ? ConnectionCopy.replaceHint : ConnectionCopy.readOnlyCode)
            HStack(spacing: 10) {
                Button(ConnectionCopy.replaceAction, action: replace)
                    .buttonStyle(SettingsButtonStyle())
                    .accessibilityIdentifier("phone.settings.setup-code.confirm-replacement")
                Button(SettingsCopy.cancel, action: cancel)
                    .buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .accessibilityIdentifier("phone.settings.setup-code.cancel-replacement")
            }
        }
        .padSettingsCard(padding: 20)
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
        .padSettingsCard(padding: 20)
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
                // The page stays open: its first line now says what it is connected to.
                Button(SettingsCopy.saveConnection) {
                    form.chosen = .connection
                    _ = form.save()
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
            }
        }
        .padding(.vertical, -4)
        .padSettingsCard()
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
