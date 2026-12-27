import SwiftUI

/// What the iPad's result, forge and drop share: the panel in front of the
/// gate, its two buttons and the keys that press them.
struct PadMomentButtonStyle: ButtonStyle {
    enum Look { case main, quiet }

    var look = Look.main
    var width: CGFloat?
    var height: CGFloat = 46
    var size: CGFloat = PadPanes.Size.button
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(look == .main ? IronroadStyle.figure : IronroadStyle.cream)
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 18)
            .frame(minWidth: 78, maxWidth: width, minHeight: height)
            .stoneSurface(look == .main ? IronroadStyle.phoneSelectedTile : IronroadStyle.frame,
                          border: look == .main ? IronroadStyle.phoneBronze : IronroadStyle.phoneBronze.opacity(0.6),
                          cornerRadius: 4, seed: look == .main ? 9_641 : 9_642)
            .contentShape(Rectangle())
            .brightness(configuration.isPressed ? -0.06 : 0)
            .opacity(isEnabled ? 1 : 0.5)
            .padHover(cornerRadius: 4)
    }
}

extension View {
    /// Return and Space press what the screen is asking for.
    func padMainKeys(_ isOn: Bool = true, action: @escaping () -> Void) -> some View {
        background {
            if isOn {
                ZStack {
                    PadKey(.return, action: action)
                    PadKey(.space, action: action)
                }
            }
        }
    }

    /// Escape goes back, or closes.
    func padCloseKey(_ isOn: Bool = true, action: @escaping () -> Void) -> some View {
        background { if isOn { PadKey(.escape, action: action) } }
    }
}

/// A key with nothing to see or touch.
private struct PadKey: View {
    let key: KeyEquivalent
    let action: () -> Void
    @Environment(\.pageTakesKeys) private var takesKeys

    init(_ key: KeyEquivalent, action: @escaping () -> Void) {
        self.key = key
        self.action = action
    }

    var body: some View {
        if takesKeys {
            Button(action: action) { Color.clear.frame(width: 1, height: 1).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .keyboardShortcut(key, modifiers: [])
                .opacity(0)
                .allowsHitTesting(false)
        }
    }
}

/// The panel a moment is shown in, over the gate, with Close always at the same
/// corner of it.
struct PadMomentPanel<Trailing: View, Content: View>: View {
    var fill = Color(red: 0.078, green: 0.067, blue: 0.035).opacity(0.90)
    let close: () -> Void
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button("Close", action: close)
                    .buttonStyle(PadMomentButtonStyle(look: .quiet, width: 104))
                    .accessibilityIdentifier("pad.outcome.close")
                Spacer(minLength: 0)
                trailing()
            }
            .frame(height: WorkoutResultLayout.headerHeight)
            content()
                .padding(.bottom, WorkoutResultLayout.bottomInset)
        }
        .padding(.horizontal, WorkoutResultLayout.inset)
        .background(fill, in: RoundedRectangle(cornerRadius: PhoneShellOverlayLayout.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: PhoneShellOverlayLayout.cornerRadius)
                .strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth)
                .allowsHitTesting(false)
        }
        .modifier(PadRewardToast())
        .padCloseKey(action: close)
    }
}

/// A small heading over a group of rows.
struct PadMomentLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: PadPanes.Size.caption))
            .tracking(0.6)
            .foregroundStyle(IronroadStyle.muted)
    }
}
