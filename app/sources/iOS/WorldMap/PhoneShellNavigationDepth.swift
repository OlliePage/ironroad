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
    static let fourthPush = 5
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

/// A page inside a pushed one that has its own way back, so that there are not two arrows with two meanings.
struct PhonePanelOwnBackPreferenceKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension View {
    /// Hides the system's disclosure indicator, which a `List` row adds in its
    /// trailing margin outside any card the row draws (audit F43). A card that
    /// links somewhere draws its own chevron inside itself where it needs one
    /// (skill tiles do not: the tile is the cue). Outside a `List` the system
    /// draws none and this changes nothing, which is why it goes on every
    /// `NavigationLink` in `app/sources/iOS` rather than only on those a scan could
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
    @Environment(\.shellPaneDepth) private var paneDepth
    @Environment(\.dismiss) private var dismiss
    @State private var hasOwnBack = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOverlay && depth - paneDepth > PhoneShellNavigationDepth.root {
            VStack(spacing: 0) {
                if !hasOwnBack { PhonePanelBackRow { dismiss() } }
                // A page that does not fill the height stays centred below
                // Back, as it was inside the inset, rather than pulling Back
                // down to the middle of the panel.
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .onPreferenceChange(PhonePanelOwnBackPreferenceKey.self) { hasOwnBack = $0 }
            .containerBackground(.clear, for: .navigation)
            .toolbar(.hidden, for: .navigationBar)
        } else { content }
    }
}

/// The panel's own Back, above a pushed page and above a detail shown in place.
struct PhonePanelBackRow: View {
    let action: () -> Void

    var body: some View {
        HStack {
            Button(action: action) {
                Label("Back", systemImage: "chevron.left")
                    .font(IronroadStyle.gameFont(size: 18))
                    .frame(minWidth: 64, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(IronroadStyle.figure)
            .accessibilityIdentifier("phone.panel.back")
            .swipesBack(action)
            Spacer()
        }
        .padding(.horizontal, 12)
    }
}

extension View {
    /// Shows `item` in place of this page, inside the panel it was opened
    /// from: the panel's Back, the item's title, then `detail` from the top
    /// down. For a chest, an item or a pet, which lead nowhere further; a page
    /// that does belongs on the NavigationStack. The title keeps its own case:
    /// a drop's is the player's name for the workout.
    ///
    /// `hasOwnBack` is for a detail that puts Back and the title inside itself,
    /// as an iPad's chest has them inside its frame.
    func inFrameDetail<Item, Detail: View>(
        item: Binding<Item?>, identifier: String, title: @escaping (Item) -> String,
        hasOwnBack: Bool = false, @ViewBuilder detail: @escaping (Item) -> Detail
    ) -> some View {
        modifier(InFrameDetail(item: item, identifier: identifier, title: title, hasOwnBack: hasOwnBack, detail: detail))
    }
}

/// The page underneath stays mounted, so it keeps its scroll position and
/// whatever it was loading, but it is hidden as well as untouchable: the
/// panel's material is translucent, and the two would show through each other.
private struct InFrameDetail<Item, Detail: View>: ViewModifier {
    @Binding var item: Item?
    let identifier: String
    let title: (Item) -> String
    let hasOwnBack: Bool
    let detail: (Item) -> Detail

    func body(content: Content) -> some View {
        ZStack(alignment: .top) {
            content
                .opacity(item == nil ? 1 : 0)
                .allowsHitTesting(item == nil)
            if let shown = item {
                VStack(alignment: .leading, spacing: 4) {
                    if !hasOwnBack {
                        PhonePanelBackRow { item = nil }
                        Text(title(shown))
                            .font(IronroadStyle.gameFont(size: 20))
                            .foregroundStyle(IronroadStyle.figure)
                            .lineLimit(2).minimumScaleFactor(0.8)
                            .padding(.horizontal, 12)
                    }
                    detail(shown)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background { PhoneDestinationBackground() }
                .containerIdentifier(identifier)
                .preference(key: PhoneShellNavigationDepthPreferenceKey.self,
                            value: PhoneShellNavigationDepth.firstPush)
            }
        }
    }
}

/// The chevron a plain row draws for itself, since the system's is hidden
/// (`phoneLinkIndicatorHidden`). It takes the row's foreground colour.
struct PhoneLinkChevron: View {
    var compact = false

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: compact ? 9 : 12, weight: compact ? .bold : .black))
    }
}
