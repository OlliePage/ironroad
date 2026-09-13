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
    func phoneShellNavigationDepth(_ depth: Int) -> some View {
        modifier(PhonePanelNavigation(depth: depth))
            .preference(key: PhoneShellNavigationDepthPreferenceKey.self, value: depth)
    }
}

/// Back belongs to the panel content, with the same material as its destination.
private struct PhonePanelNavigation: ViewModifier {
    let depth: Int
    @Environment(\.isPhoneShellOverlay) private var isOverlay
    @Environment(\.dismiss) private var dismiss

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOverlay && depth > PhoneShellNavigationDepth.root {
            content
                .containerBackground(.clear, for: .navigation)
                .toolbar(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .top, spacing: 0) {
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
                }
        } else { content }
    }
}
