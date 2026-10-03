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
    /// Every phone card that links somewhere draws its own chevron inside the
    /// card, so the system's disclosure indicator, which a `List` row adds in
    /// its trailing margin outside the card (audit F43), is always hidden.
    /// Outside a `List` the system draws none and this changes nothing, which
    /// is why it goes on every `NavigationLink` in `Apps/iOS` rather than only
    /// on those a scan could prove sit in a `List`; `ListLinkIndicatorScanTests`
    /// enforces that. The Workouts rows proved the API on the iOS 18 target.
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
                PhonePanelBackRow { dismiss() }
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

/// The panel's one Back control, shared by pushed pages and `InFrameDetail`
/// so every level inside the frame leaves the same way.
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
            Spacer()
        }
        .padding(.horizontal, 12)
    }
}

/// A detail opened from inside a panel stays inside it (audit 3 Oct 2026,
/// R6): the shell keeps its own header above, the panel's Back row and the
/// detail's title lead, and the page scrolls in the panel's own material
/// rather than in a system sheet. It follows the clue scroll's precedent
/// (`PhoneClueScrollParchment`): an overlay of the screen that opened it, so
/// the screen beneath keeps its scroll position and state.
///
/// Present it with `.inFrameDetail(item:…)` or `.inFrameDetail(isPresented:…)`
/// on the view whose area it should cover. A new `.sheet(` or
/// `.fullScreenCover(` in player code fails `PresentationScanTests`.
struct InFrameDetail<Content: View>: View {
    let title: String
    let identifier: String
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PhonePanelBackRow(action: close)
            Text(title.uppercased())
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                    .padding(.top, 6)
                    .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { PhoneDestinationBackground() }
        .preference(key: PhoneShellNavigationDepthPreferenceKey.self, value: PhoneShellNavigationDepth.firstPush)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .accessibilityIdentifier(identifier)
    }
}

extension View {
    /// Covers this view with an `InFrameDetail` while `item` is set; Back
    /// (or the escape gesture) clears it.
    func inFrameDetail<Item, Detail: View>(
        item: Binding<Item?>,
        identifier: String,
        title: @escaping (Item) -> String,
        @ViewBuilder detail: @escaping (Item) -> Detail
    ) -> some View {
        modifier(InFrameDetailPresenter(item: item, identifier: identifier, title: title, detail: detail))
    }

    func inFrameDetail<Detail: View>(
        isPresented: Binding<Bool>,
        identifier: String,
        title: String,
        @ViewBuilder detail: @escaping () -> Detail
    ) -> some View {
        inFrameDetail(
            item: Binding<Bool?>(
                get: { isPresented.wrappedValue ? true : nil },
                set: { isPresented.wrappedValue = $0 ?? false }
            ),
            identifier: identifier,
            title: { _ in title },
            detail: { _ in detail() }
        )
    }
}

/// The screen beneath stays mounted (its scroll position, loads and
/// navigation survive) but is hidden, untouchable and silent to VoiceOver
/// while the detail is up, so the panel's translucent material never shows
/// two pages at once.
private struct InFrameDetailPresenter<Item, Detail: View>: ViewModifier {
    @Binding var item: Item?
    let identifier: String
    let title: (Item) -> String
    let detail: (Item) -> Detail

    func body(content: Content) -> some View {
        let presented = item != nil
        ZStack {
            content
                .opacity(presented ? 0 : 1)
                .allowsHitTesting(!presented)
                .accessibilityHidden(presented)
            if let shown = item {
                InFrameDetail(title: title(shown), identifier: identifier, close: { item = nil }) {
                    detail(shown)
                }
            }
        }
    }
}

/// The chevron a phone card draws for itself, since the system's is hidden
/// (`phoneLinkIndicatorHidden`). It takes the card's foreground colour.
struct PhoneLinkChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .black))
            .accessibilityHidden(true)
    }
}
