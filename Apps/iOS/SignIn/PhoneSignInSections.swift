import IronroadCore
import SwiftUI

/// Apple's button in Settings › Connection, with what the last tap came to.
struct PhoneSignInSection: View {
    let world: ServerWorld
    @ObservedObject var signIn: PhoneSignIn
    let onSignedIn: () -> Void

    var body: some View {
        Section {
            ForEach(signIn.farewell, id: \.self) {
                Text($0).font(IronroadStyle.font(.body)).accessibilityIdentifier("phone.settings.account-deleted")
            }
            if let question = signIn.question {
                Text(question.title).font(IronroadStyle.font(.body))
                ForEach(question.lines, id: \.self) { Text($0).font(IronroadStyle.font(.body)) }
                Button(question.action) { if signIn.replace() == .signedIn { onSignedIn() } }
                    .settingsRowButton()
                    .accessibilityIdentifier("phone.settings.sign-in.confirm-replacement")
                Button(SettingsCopy.cancel) { Task { await signIn.keepCurrentConnection() } }
                    .settingsRowButton(.quiet)
                    .accessibilityIdentifier("phone.settings.sign-in.cancel-replacement")
            } else {
                if let words = signIn.waitingWords(for: world) {
                    Text(ConnectionCopy.signInWaiting).font(IronroadStyle.font(.body))
                    Text(words.joined(separator: " ").uppercased())
                        .font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityIdentifier("phone.settings.sign-in.words")
                }
                SettingsAppleButton(world: world, signIn: signIn, onSignedIn: onSignedIn)
            }
            if let problem = signIn.problem {
                Text(problem).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.decayText)
                    .accessibilityIdentifier("phone.settings.sign-in.problem")
            }
        } footer: {
            Text(world == .dev ? ConnectionCopy.signInTestWorld : FirstRunCopy.signInLine)
        }
        .listRowBackground(IronroadStyle.inset)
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

/// All that Settings says of a player who is signed in. Their keys are never
/// shown.
struct PhoneSignedInSection: View {
    /// The server ended this sign-in, and the page says so above.
    let hasEnded: Bool
    @ObservedObject var signIn: PhoneSignIn

    var body: some View {
        Section {
            if !hasEnded {
                Text(ConnectionCopy.signedIn).font(IronroadStyle.font(.body))
                    .accessibilityIdentifier("phone.settings.signed-in")
            }
            if signIn.asksToDelete {
                Text(ConnectionCopy.deleteTitle).font(IronroadStyle.font(.body))
                Text(ConnectionCopy.deleteHint).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.muted)
                Button(ConnectionCopy.deleteAction) { Task { await signIn.deleteAccount() } }
                    .settingsRowButton()
                    .disabled(signIn.isAsking)
                    .accessibilityIdentifier("phone.settings.delete-account.confirm")
                Button(SettingsCopy.cancel) { signIn.asksToDelete = false }
                    .settingsRowButton(.quiet)
                    .disabled(signIn.isAsking)
                    .accessibilityIdentifier("phone.settings.delete-account.cancel")
            } else if signIn.asksToSignOut {
                Text(ConnectionCopy.signOutTitle(on: DeviceWords.kind)).font(IronroadStyle.font(.body))
                Text(ConnectionCopy.signOutHint).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.muted)
                Button(ConnectionCopy.signOut) { Task { await signIn.signOut() } }
                    .settingsRowButton()
                    .accessibilityIdentifier("phone.settings.sign-out.confirm")
                Button(SettingsCopy.cancel) { signIn.asksToSignOut = false }
                    .settingsRowButton(.quiet)
                    .accessibilityIdentifier("phone.settings.sign-out.cancel")
            } else {
                Button(ConnectionCopy.signOut) { signIn.asksToSignOut = true }
                    .settingsRowButton(.quiet)
                    .accessibilityIdentifier("phone.settings.sign-out")
                    .task(id: hasEnded) { await signIn.findOutWhetherDeletable() }
                if signIn.canDelete, !hasEnded {
                    Button(ConnectionCopy.deleteAccount) { signIn.asksToDelete = true }
                        .settingsRowButton(.quiet)
                        .accessibilityIdentifier("phone.settings.delete-account")
                }
            }
            // With a way back in above, that is where a problem is said.
            if !hasEnded, let problem = signIn.problem {
                Text(problem).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.decayText)
            }
        }
        .listRowBackground(IronroadStyle.inset)
    }
}
