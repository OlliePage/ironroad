import SwiftUI

/// The stone two-way switch at the top of a phone list screen for picking
/// between two views without navigating away — "Workouts | Lifts" on the Log
/// tab (`PhoneAdventureLogScreen.logTabSwitch`), "Board | Achievements" on
/// the Notice Board tab (`PhoneNoticeBoardScreen`). One shared view so a
/// second switch reads as the same stone tile control, not a new one.
struct StoneTwoWaySwitch<Tab: Hashable>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    var font: Font = .system(size: 10, weight: .heavy)
    let label: (Tab) -> String
    let identifier: (Tab) -> String
    var seedBase: UInt64 = 2_900
    /// Called on every tap, including a tap on the tab already selected, so
    /// a screen can treat tapping its own tab as "go back to this tab's
    /// top" (Challenges › Achievements, Ollie 28 Sep 2026).
    var onTap: (Tab) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { index, tab in
                Button {
                    selection = tab
                    onTap(tab)
                } label: {
                    Text(label(tab))
                        .font(font)
                        .tracking(0.4)
                        .foregroundStyle(selection == tab ? IronroadStyle.figure : IronroadStyle.muted)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .stoneSurface(
                            selection == tab ? IronroadStyle.phoneSelectedTile : IronroadStyle.phoneRail,
                            border: IronroadStyle.phoneBronze.opacity(selection == tab ? 1 : 0.55),
                            cornerRadius: 3,
                            seed: seedBase &+ UInt64(index)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier(tab))
            }
        }
    }
}
