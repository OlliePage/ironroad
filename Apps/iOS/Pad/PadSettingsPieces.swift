import SwiftUI
import UIKit

// What the panes of Settings are made of.

extension View {
    /// A stone card on the dark of the pane. The one that `fills` takes
    /// whatever height the others leave.
    func padSettingsCard(padding: CGFloat = 16, fills: Bool = false) -> some View {
        frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
            .padding(padding)
            .padSettingsStone()
    }

    func padSettingsStone() -> some View {
        stoneSurface(IronroadStyle.phoneRail.opacity(0.93), border: IronroadStyle.phoneBevelDark,
                     cornerRadius: 7, seed: 4_120)
    }

    /// The dark box a player types into. `hint` is what an empty one says: a
    /// field's own placeholder is too dark for this ground, and is cut short
    /// where this one draws itself smaller.
    func padSettingsField(hint: String = "", isEmpty: Bool = false) -> some View {
        font(IronroadStyle.houseFont(size: PadPanes.Size.button))
            .foregroundStyle(IronroadStyle.cream)
            .overlay(alignment: .leading) {
                if isEmpty {
                    IronroadStyle.numberText(hint, size: PadPanes.Size.button)
                        .foregroundStyle(IronroadStyle.header)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(IronroadStyle.inset, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.phoneBronze, lineWidth: 1)
                .allowsHitTesting(false))
    }
}

/// Running words in the house face, which wrap and are never cut short.
struct PadSettingsWords: View {
    let words: String
    let size: CGFloat
    let colour: Color
    /// Between lines: looser for an article than for a list of short notes.
    let leading: CGFloat

    init(_ words: String, size: CGFloat = PadPanes.Size.body, colour: Color = IronroadStyle.cream, leading: CGFloat = 8) {
        self.words = words
        self.size = size
        self.colour = colour
        self.leading = size >= PadPanes.Size.body ? leading : 4
    }

    var body: some View {
        IronroadStyle.numberText(words, size: size)
            .foregroundStyle(colour)
            .lineSpacing(leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The small capitals over a card.
struct PadSettingsLabel: View {
    let words: String
    init(_ words: String) { self.words = words }

    var body: some View {
        IronroadStyle.numberText(words.uppercased(), size: PadPanes.Size.caption)
            .tracking(1)
            .foregroundStyle(IronroadStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct PadSettingsLine: View {
    var body: some View { Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.35)).frame(height: 1) }
}

/// A name and what it stands at, one line apart from the next.
struct PadSettingsFact: View {
    let name: String
    let value: String
    var colour = IronroadStyle.cream

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            PadSettingsWords(name)
            Spacer(minLength: 0)
            PadSettingsWords(value, colour: colour).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 13)
    }
}

/// The page's one main button, in bronze, or a quieter one in stone.
struct PadSettingsButtonStyle: ButtonStyle {
    enum Weight { case main, quiet }
    var weight = Weight.main
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.houseFont(size: PadPanes.Size.button))
            .foregroundStyle(weight == .main ? IronroadStyle.figure : IronroadStyle.cream)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .stoneSurface(weight == .main ? IronroadStyle.phoneSelectedTile : IronroadStyle.frame,
                          border: weight == .main ? Color(hex: 0xA67C45) : IronroadStyle.skillBevel,
                          cornerRadius: 5, seed: 4_121)
            .contentShape(Rectangle())
            .brightness(configuration.isPressed ? 0.08 : 0)
            .opacity(isEnabled ? 1 : 0.55)
            .padHover(cornerRadius: 5)
    }
}

/// Underlined words that open something outside the game.
struct PadSettingsLink: View {
    let words: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            IronroadStyle.numberText(words, size: PadPanes.Size.body).underline()
                .foregroundStyle(IronroadStyle.header)
                .padding(.trailing, 8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 5)
    }
}

/// The house switch: bronze in the list, green for a Health source inside its own page.
struct PadSettingsSwitchStyle: ToggleStyle {
    var tint = IronroadStyle.phoneBronze
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        HStack(spacing: 13) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            Button { configuration.isOn.toggle() } label: {
                Capsule().fill(isOn ? tint : IronroadStyle.inset)
                    .overlay(Capsule().strokeBorder(isOn ? (tint == IronroadStyle.phoneBronze ? PadPanes.outline : tint)
                                                         : IronroadStyle.skillBevel, lineWidth: 1))
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(isOn ? IronroadStyle.cream : IronroadStyle.header)
                            .frame(width: 24, height: 24).padding(4)
                    }
                    .frame(width: 54, height: 32)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.5)
            .padHover(cornerRadius: 22)
        }
    }
}

/// Two or three choices side by side, one lit.
struct PadSettingsSegments: View {
    let choices: [(id: String, name: String)]
    @Binding var chosen: String

    var body: some View {
        HStack(spacing: 8) {
            ForEach(choices, id: \.id) { choice in
                let isChosen = choice.id == chosen
                Button { chosen = choice.id } label: {
                    Text(choice.name).font(IronroadStyle.houseFont(size: PadPanes.Size.button))
                        .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .stoneSurface(isChosen ? IronroadStyle.phoneSelectedTile : IronroadStyle.well,
                                      border: isChosen ? Color(hex: 0xA67C45) : IronroadStyle.phoneBevelDark,
                                      cornerRadius: 5, seed: 4_122)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
            }
        }
    }
}

/// What stands open beside the list: its title, and its cards in a scroll of
/// their own. It is as tall as its cards, but always tall enough to meet the
/// row it was opened from.
struct PadSettingsPane<Content: View>: View {
    let title: String
    let layout: SettingsPadLayout
    /// Down to the foot of the row this was opened from.
    let least: CGFloat
    let most: CGFloat
    /// Fills the page's height whatever it holds.
    var fills = false
    /// False for a page whose card scrolls inside itself.
    var scrolls = true
    var refresh: (() async -> Void)?
    @ViewBuilder let content: () -> Content

    @State private var contentHeight: CGFloat = 0
    @State private var frame = CGRect.zero
    @State private var keyboardTop: CGFloat?
    @State private var focusedField: String?

    private static var titleHeight: CGFloat { 34 }
    private static var gap: CGFloat { 14 }
    private var chrome: CGFloat { Self.titleHeight + Self.gap + 2 * layout.panePadding }
    private var height: CGFloat {
        fills || !scrolls ? most : min(most, max(least, contentHeight + chrome))
    }
    private var keyboardRoom: CGFloat { max(0, frame.maxY - (keyboardTop ?? .infinity)) }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            IronroadStyle.numberText(title.uppercased(), size: PadPanes.Size.cardTitle)
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(height: Self.titleHeight)
            if scrolls { scroller } else {
                content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.bottom, layout.panePadding)
            }
        }
        .padding([.top, .horizontal], layout.panePadding)
        .padWorkPane(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: PadPanes.cornerRadius))
        .frame(height: max(0, height))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) {
            keyboardTop = Self.keyboardTop($0)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardTop = nil
        }
    }

    @ViewBuilder
    private var scroller: some View {
        ScrollViewReader { scroll in
            let view = ScrollView {
                VStack(alignment: .leading, spacing: Self.gap) { content() }
                    .frame(minHeight: max(0, min(most, fills ? most : least) - chrome), alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, layout.panePadding + keyboardRoom, for: .scrollContent)
            .onPreferenceChange(PhoneSettingsFocusedField.self) { focusedField = $0 }
            .onChange(of: focusedField) { reveal(in: scroll) }
            .onChange(of: keyboardRoom) { reveal(in: scroll) }
            if let refresh { view.refreshable { await refresh() } } else { view.scrollBounceBehavior(.basedOnSize) }
        }
    }

    /// The shell stands still when the keyboard opens, so the field being
    /// typed in is brought clear of it here.
    private func reveal(in scroll: ScrollViewProxy) {
        guard let focusedField, keyboardRoom > 0 else { return }
        scroll.scrollTo(focusedField, anchor: .center)
    }

    /// The top of a docked keyboard. A floating one takes no room.
    private static func keyboardTop(_ note: Notification) -> CGFloat? {
        guard let window = UIApplication.shared.ironroadWindow, let frame = note.keyboardFrameInWindow else { return nil }
        return frame.height > 0 && frame.maxY >= window.bounds.maxY - 1 ? frame.minY : nil
    }
}

@MainActor
private extension UIApplication {
    var ironroadWindow: UIWindow? { connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }
}

@MainActor
extension Notification {
    /// Where the keyboard will stand, in the window's own terms: iOS says it in
    /// the screen's, and an iPad's window need not fill the screen.
    var keyboardFrameInWindow: CGRect? {
        guard let onScreen = userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let window = UIApplication.shared.ironroadWindow else { return nil }
        return window.convert(onScreen, from: ((object as? UIScreen) ?? window.screen).coordinateSpace)
    }
}
