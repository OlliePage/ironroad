import SwiftUI

/// The one thing an unconnected screen shows: a padlock, what is missing in
/// two words, and a button that opens Settings › Connection, where the setup
/// code goes. The game shows rather than tells, so there is no explanatory
/// text.
struct PhoneConnectPrompt: View {
    @Environment(\.openConnection) private var openConnection
    @Environment(\.signInHasEnded) private var signInHasEnded

    var body: some View {
        VStack(spacing: 12) {
            PixelIcon(rows: PhoneLogPixelArt.lock)
                .frame(width: 64, height: 64)
            Text(ConnectionCopy.promptTitle)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.cream)
            // The one case the player did not bring about themselves.
            if signInHasEnded {
                Text(ConnectionCopy.signInEnded(on: DeviceWords.kind))
                    .font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
            }
            Button(ConnectionCopy.promptAction) { openConnection() }
                .buttonStyle(CelebrationButtonStyle(kind: .primary))
                .accessibilityIdentifier("phone.connect-prompt.action")
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        // No identifier on the stack: without a container element it would
        // replace the button's own, and UI tests find the prompt by its button.
        .background(IronroadStyle.inset, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Home, for a player the server holds no weight for. The welcome asks for it,
/// but passes the question over when the server does not answer at that moment,
/// and until it is given every lift waits without a word.
struct PhoneWeightPrompt: View {
    @Environment(\.openBodyWeight) private var openBodyWeight

    var body: some View {
        VStack(spacing: 10) {
            Text(FirstRunCopy.weightLine)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.cream)
            Text(FirstRunCopy.weightWhy)
                .font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)
            Button(WorkoutLogCopy.giveYourWeight) { openBodyWeight() }
                .buttonStyle(CelebrationButtonStyle(kind: .primary))
                .accessibilityIdentifier("phone.weight-prompt.action")
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(IronroadStyle.inset, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct OpenConnectionKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

private struct OpenBodyWeightKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

private struct SignInHasEndedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The server has ended this player's sign-in (`ConnectionSettings`).
    var signInHasEnded: Bool {
        get { self[SignInHasEndedKey.self] }
        set { self[SignInHasEndedKey.self] = newValue }
    }

    /// Set by `PhoneRootScreen` to open Settings at Connection.
    var openConnection: @MainActor @Sendable () -> Void {
        get { self[OpenConnectionKey.self] }
        set { self[OpenConnectionKey.self] = newValue }
    }

    /// Set by `PhoneRootScreen` to open Settings at Body weight.
    var openBodyWeight: @MainActor @Sendable () -> Void {
        get { self[OpenBodyWeightKey.self] }
        set { self[OpenBodyWeightKey.self] = newValue }
    }
}
