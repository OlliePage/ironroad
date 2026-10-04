import SwiftUI

/// Semantic depth within one retained phone-shell destination tree.
///
/// Every depth stays inside the attached, full-height overlay.
/// Names keep the view call sites tied to navigation structure rather
/// than scattering depth literals through individual screens.
enum PhoneShellNavigationDepth {
    static let root = 1
    static let firstPush = 2
    static let secondPush = 3
    static let thirdPush = 4
}

enum PhoneShellRetainedDestinationLayout {
    static let activeZIndex = 1.0
    static let inactiveZIndex = 0.0
}

/// Reports the deepest destination currently presented by one NavigationStack.
///
/// A stack with no pushed destination contributes the root depth. During a
/// push, every mounted destination can contribute, so reduction keeps the
/// deepest value. Popping removes that contribution and returns to the next
/// shallower value automatically.
struct PhoneShellNavigationDepthPreferenceKey: PreferenceKey {
    static let defaultValue = PhoneShellNavigationDepth.root

    static func reduce(value: inout Int, nextValue: () -> Int) {
        value = max(value, nextValue())
    }
}

extension View {
    /// Hides the system's disclosure indicator, which a `List` row adds in its
    /// trailing margin outside any card the row draws (audit F43). A card that
    /// links somewhere draws its own chevron inside itself where it needs one
    /// (skill tiles do not: the tile is the cue). Outside a `List` the system
    /// draws none and this changes nothing, which is why it goes on every
    /// `NavigationLink` in `Apps/iOS` rather than only on those a scan could
    /// prove sit in a `List`; `ListLinkIndicatorScanTests` enforces that. Plain
    /// rows with no card of their own draw `PhoneLinkChevron`.
    func phoneLinkIndicatorHidden() -> some View {
        navigationLinkIndicatorVisibility(.hidden)
    }

    func phoneShellNavigationDepth(_ depth: Int) -> some View {
        modifier(PhonePanelNavigation(depth: depth))
            .preference(key: PhoneShellNavigationDepthPreferenceKey.self, value: depth)
    }
}

/// Back belongs to the panel content, with the same material as its destination.
///
/// It is a header row above the page, not a top safe-area inset: scroll views
/// extend under an inset, and the panel material is translucent, so rows used
/// to scroll visibly beneath the button. Stacking it keeps the page's scroll
/// area, and so its clipping edge, below Back without an opaque band that
/// would differ from the panel.
private struct PhonePanelNavigation: ViewModifier {
    let depth: Int
    @Environment(\.isPhoneShellOverlay) private var isOverlay
    @Environment(\.dismiss) private var dismiss

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOverlay && depth > PhoneShellNavigationDepth.root {
            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Label("Back", systemImage: "chevron.left")
                            .font(IronroadStyle.gameFont(size: 18))
                            .frame(minWidth: 64, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("phone.panel.back")
                    Spacer()
                }
                .padding(.horizontal, 12)
                // A page that does not fill the height stays centred below
                // Back, as it was inside the inset, rather than pulling Back
                // down to the middle of the panel.
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .containerBackground(.clear, for: .navigation)
            .toolbar(.hidden, for: .navigationBar)
        } else { content }
    }
}

/// The chevron a plain row draws for itself, since the system's is hidden
/// (`phoneLinkIndicatorHidden`). It takes the row's foreground colour.
struct PhoneLinkChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .black))
            .accessibilityHidden(true)
    }
}
