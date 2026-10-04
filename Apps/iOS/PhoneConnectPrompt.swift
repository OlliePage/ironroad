import IronroadCore
import SwiftUI

/// The one thing an unconnected screen shows (spec §3): a padlock, what is
/// missing in two words, and a button that opens the welcome at its Connect
/// plate. The game shows rather than tells, so there is no explanatory text.
struct PhoneConnectPrompt: View {
    @Environment(\.openConnectWelcome) private var openConnectWelcome

    var body: some View {
        VStack(spacing: 12) {
            PixelIcon(rows: PhoneLogPixelArt.lock)
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            Text(FirstRunCopy.promptTitle)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.cream)
                .accessibilityAddTraits(.isHeader)
            Button(FirstRunCopy.promptAction) { openConnectWelcome() }
                .buttonStyle(CelebrationButtonStyle(kind: .primary))
                .accessibilityIdentifier("phone.connect-prompt.action")
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(IronroadStyle.inset, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.connect-prompt")
    }
}
