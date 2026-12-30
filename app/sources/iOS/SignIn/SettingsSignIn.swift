import IronroadCore
import SwiftUI

/// Apple's button in Settings, with what the last tap came to.
struct SettingsSignIn: View {
    let world: ServerWorld
    @ObservedObject var signIn: PhoneSignIn
    let onSignedIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(signIn.farewell, id: \.self) {
                PadSettingsWords($0).accessibilityIdentifier("phone.settings.account-deleted")
            }
            if let question = signIn.question {
                PadSettingsWords(question.title, size: PadPanes.Size.button, colour: IronroadStyle.figure)
                ForEach(question.lines, id: \.self) { PadSettingsWords($0) }
                HStack(spacing: 10) {
                    Button(question.action) { if signIn.replace() == .signedIn { onSignedIn() } }
                        .buttonStyle(SettingsButtonStyle())
                        .accessibilityIdentifier("phone.settings.sign-in.confirm-replacement")
                    Button(SettingsCopy.cancel) { Task { await signIn.keepCurrentConnection() } }
                        .buttonStyle(SettingsButtonStyle(weight: .quiet))
                        .accessibilityIdentifier("phone.settings.sign-in.cancel-replacement")
                }
            } else {
                if let words = signIn.waitingWords(for: world) {
                    PadSettingsWords(ConnectionCopy.signInWaiting)
                    PadSettingsWords(words.joined(separator: " ").uppercased(), size: PadPanes.Size.button,
                                     colour: IronroadStyle.figure)
                        .accessibilityIdentifier("phone.settings.sign-in.words")
                }
                SettingsAppleButton(world: world, signIn: signIn, onSignedIn: onSignedIn)
                if world == .dev { PadSettingsWords(ConnectionCopy.signInTestWorld, size: PadPanes.Size.small, colour: IronroadStyle.muted) }
                PadSettingsWords(FirstRunCopy.signInLine, size: PadPanes.Size.small, colour: IronroadStyle.muted)
            }
            if let problem = signIn.problem {
                PadSettingsWords(problem, colour: IronroadStyle.decayText)
                    .accessibilityIdentifier("phone.settings.sign-in.problem")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsAppleButton: View {
    let world: ServerWorld
    @ObservedObject var signIn: PhoneSignIn
    let onSignedIn: () -> Void

    var body: some View {
        AppleSignInButton(identifier: "phone.settings.sign-in") {
            Task { if await signIn.signIn(to: world) == .signedIn { onSignedIn() } }
        }
        .frame(maxWidth: 375).frame(height: 50)
        .opacity(signIn.isAsking ? 0.5 : 1)
        .disabled(signIn.isAsking)
    }
}

/// The ways out for a player who is signed in. Their keys are never shown.
struct SettingsSignedIn: View {
    /// The server ended this sign-in, and the page says so above.
    let hasEnded: Bool
    @ObservedObject var signIn: PhoneSignIn

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if signIn.asksToDelete {
                PadSettingsWords(ConnectionCopy.deleteTitle, size: PadPanes.Size.button, colour: IronroadStyle.figure)
                PadSettingsWords(ConnectionCopy.deleteHint)
                HStack(spacing: 10) {
                    Button(ConnectionCopy.deleteAction) { Task { await signIn.deleteAccount() } }
                        .buttonStyle(SettingsButtonStyle())
                        .accessibilityIdentifier("phone.settings.delete-account.confirm")
                    Button(SettingsCopy.cancel) { signIn.asksToDelete = false }
                        .buttonStyle(SettingsButtonStyle(weight: .quiet))
                        .accessibilityIdentifier("phone.settings.delete-account.cancel")
                }
                .disabled(signIn.isAsking)
            } else if signIn.asksToSignOut {
                PadSettingsWords(ConnectionCopy.signOutTitle(on: DeviceWords.kind), size: PadPanes.Size.button,
                                 colour: IronroadStyle.figure)
                PadSettingsWords(ConnectionCopy.signOutHint)
                HStack(spacing: 10) {
                    Button(ConnectionCopy.signOut) { Task { await signIn.signOut() } }
                        .buttonStyle(SettingsButtonStyle())
                        .accessibilityIdentifier("phone.settings.sign-out.confirm")
                    Button(SettingsCopy.cancel) { signIn.asksToSignOut = false }
                        .buttonStyle(SettingsButtonStyle(weight: .quiet))
                        .accessibilityIdentifier("phone.settings.sign-out.cancel")
                }
            } else {
                HStack(spacing: 10) {
                    Button(ConnectionCopy.signOut) { signIn.asksToSignOut = true }
                        .buttonStyle(SettingsButtonStyle(weight: .quiet))
                        .accessibilityIdentifier("phone.settings.sign-out")
                    if signIn.canDelete, !hasEnded {
                        Button(ConnectionCopy.deleteAccount) { signIn.asksToDelete = true }
                            .buttonStyle(SettingsButtonStyle(weight: .quiet))
                            .accessibilityIdentifier("phone.settings.delete-account")
                    }
                }
                .task(id: hasEnded) { await signIn.findOutWhetherDeletable() }
            }
            if !hasEnded, let problem = signIn.problem {
                PadSettingsWords(problem, colour: IronroadStyle.decayText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
