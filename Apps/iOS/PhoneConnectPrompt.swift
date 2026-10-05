import SwiftUI

/// The one thing an unconnected screen shows: a padlock, what is missing in
/// two words, and a button that opens Settings › Connection, where the setup
/// code goes. The game shows rather than tells, so there is no explanatory
/// text.
struct PhoneConnectPrompt: View {
    @Environment(\.openConnection) private var openConnection

    var body: some View {
        VStack(spacing: 12) {
            PixelIcon(rows: PhoneLogPixelArt.lock)
                .frame(width: 64, height: 64)
            Text(ConnectionCopy.promptTitle)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.cream)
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

private struct OpenConnectionKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

extension EnvironmentValues {
    /// Set by `PhoneRootScreen` to open Settings at Connection.
    var openConnection: @MainActor @Sendable () -> Void {
        get { self[OpenConnectionKey.self] }
        set { self[OpenConnectionKey.self] = newValue }
    }
}
