import IronroadCore
import SwiftUI

/// Apple's button on the iPad's connection page, with what the last tap came to.
struct PadSignIn: View {
    let world: ServerWorld
    @ObservedObject var signIn: PhoneSignIn
    let onSignedIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if signIn.isWaitingToReplace {
                PadSettingsWords(ConnectionCopy.replaceTitle, size: PadPanes.Size.button, colour: IronroadStyle.figure)
                PadSettingsWords(ConnectionCopy.signInReplaceHint(on: DeviceWords.kind))
                HStack(spacing: 10) {
                    Button(ConnectionCopy.replaceAction) { if signIn.replace() == .signedIn { onSignedIn() } }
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

struct PadSignedIn: View {
    /// The server ended this sign-in, and the page says so above.
    let hasEnded: Bool
    @ObservedObject var signIn: PhoneSignIn

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !hasEnded {
                PadSettingsWords(ConnectionCopy.signedIn)
                    .accessibilityIdentifier("phone.settings.signed-in")
            }
            if signIn.asksToSignOut {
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
                Button(ConnectionCopy.signOut) { signIn.asksToSignOut = true }
                    .buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .accessibilityIdentifier("phone.settings.sign-out")
            }
            if !hasEnded, let problem = signIn.problem {
                PadSettingsWords(problem, colour: IronroadStyle.decayText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
