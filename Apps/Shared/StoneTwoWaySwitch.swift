import SwiftUI

/// The shared stone section switch for choosing content without navigating
/// away — "Workouts | Lifts | Collections" on the Log
/// tab (`PhoneAdventureLogScreen.logTabSwitch`), "Board | Achievements" on
/// the Notice Board tab (`PhoneNoticeBoardScreen`). One shared view so a
/// second switch reads as the same stone tile control, not a new one.
struct StoneTwoWaySwitch<Tab: Hashable>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    /// The house label face (app audit PC1); the Log's tabs were the last
    /// system-font words on Collections.
    var font: Font = IronroadStyle.font(.label, size: 14)
    let label: (Tab) -> String
    let identifier: (Tab) -> String
    var seedBase: UInt64 = 2_900
    /// A finger's height where the switch stands beside an iPad's title.
    var tileHeight: CGFloat = 32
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
                        .frame(maxWidth: .infinity, minHeight: tileHeight)
                        .stoneSurface(
                            selection == tab ? IronroadStyle.phoneSelectedTile : IronroadStyle.phoneRail,
                            border: IronroadStyle.phoneBronze.opacity(selection == tab ? 1 : 0.55),
                            cornerRadius: 3,
                            seed: seedBase &+ UInt64(index)
                        )
                }
                .buttonStyle(.plain)
                #if os(iOS)
                .hoverEffect(.highlight)
                #endif
                .accessibilityIdentifier(identifier(tab))
            }
        }
    }
}
