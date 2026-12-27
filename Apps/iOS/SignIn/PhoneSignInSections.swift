import IronroadCore
import SwiftUI

/// Apple's button in Settings › Connection, with what the last tap came to.
struct PhoneSignInSection: View {
    let world: ServerWorld
    @ObservedObject var signIn: PhoneSignIn
    let onSignedIn: () -> Void
    @State private var problem: String?

    var body: some View {
        Section {
            if signIn.isWaitingToReplace {
                Text(ConnectionCopy.replaceTitle).font(IronroadStyle.font(.body))
                Text(ConnectionCopy.signInReplaceHint).font(IronroadStyle.font(.body))
                Button(ConnectionCopy.replaceAction) { show(signIn.replace()) }
                    .accessibilityIdentifier("phone.settings.sign-in.confirm-replacement")
                Button("Cancel") { Task { await signIn.keepCurrentConnection() } }
                    .accessibilityIdentifier("phone.settings.sign-in.cancel-replacement")
            } else {
                if let words = signIn.waitingWords(for: world) {
                    Text(ConnectionCopy.signInWaiting).font(IronroadStyle.font(.body))
                    Text(words.joined(separator: " ").uppercased())
                        .font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityIdentifier("phone.settings.sign-in.words")
                }
                AppleSignInButton(identifier: "phone.settings.sign-in") { ask() }
                    .frame(maxWidth: 375).frame(height: 50)
                    .opacity(signIn.isAsking ? 0.5 : 1)
                    .disabled(signIn.isAsking)
                if let problem {
                    Text(problem).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.decayText)
                        .accessibilityIdentifier("phone.settings.sign-in.problem")
                }
            }
        } footer: {
            Text(FirstRunCopy.signInLine)
        }
        .listRowBackground(IronroadStyle.inset)
        .onChange(of: world) { _, _ in problem = nil }
    }

    private func ask() {
        problem = nil
        Task { show(await signIn.signIn(to: world)) }
    }

    private func show(_ outcome: PhoneSignIn.Outcome) {
        switch outcome {
        case .signedIn: onSignedIn()
        case .failed(let message): problem = message
        // The words, or the question, are on the page already.
        case .waiting, .replacesSomebody, .cancelled: break
        }
    }
}

/// All that Settings says of a player who is signed in. Their keys are never
/// shown.
struct PhoneSignedInSection: View {
    /// The server ended this sign-in, and the page says so above.
    let hasEnded: Bool
    @ObservedObject var signIn: PhoneSignIn
    let onSignedOut: () -> Void
    @State private var asksFirst = false
    @State private var isLeaving = false
    @State private var problem: String?

    var body: some View {
        Section {
            if !hasEnded {
                Text(ConnectionCopy.signedIn).font(IronroadStyle.font(.body))
                    .accessibilityIdentifier("phone.settings.signed-in")
            }
            if asksFirst {
                Text(ConnectionCopy.signOutTitle).font(IronroadStyle.font(.body))
                Text(ConnectionCopy.signOutHint).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.muted)
                Button(ConnectionCopy.signOut) { leave() }
                    .disabled(isLeaving)
                    .accessibilityIdentifier("phone.settings.sign-out.confirm")
                Button("Cancel") { asksFirst = false }
                    .accessibilityIdentifier("phone.settings.sign-out.cancel")
            } else {
                Button(ConnectionCopy.signOut) { asksFirst = true }
                    .accessibilityIdentifier("phone.settings.sign-out")
            }
            if let problem {
                Text(problem).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.decayText)
            }
        }
        .listRowBackground(IronroadStyle.inset)
    }

    private func leave() {
        isLeaving = true
        Task {
            problem = await signIn.signOut()
            isLeaving = false
            if problem == nil { onSignedOut() }
        }
    }
}
