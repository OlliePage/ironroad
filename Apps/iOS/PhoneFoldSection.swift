import SwiftUI

// The fold Home's XP Forecast block uses once a plan exists: a stone rail
// with a dark bevel, a game-font title and a chevron that turns over when it
// opens. Ollie asked on 10 Oct 2026 for every dropdown on the workout result
// to share that one look rather than the system disclosure triangle.

struct PhoneFoldChevron: View {
    let isOpen: Bool
    let colour: Color

    var body: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 12, weight: .heavy))
            .foregroundStyle(colour)
            .rotationEffect(.degrees(isOpen ? 180 : 0))
    }
}

extension View {
    func phoneFoldSurface(seed: UInt64, sides: CGFloat = 12, vertical: CGFloat = 12, cornerRadius: CGFloat = 3) -> some View {
        padding(.horizontal, sides)
            .padding(.vertical, vertical)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark,
                          cornerRadius: cornerRadius, seed: seed, shadow: true)
    }
}

struct PhoneFoldSection<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    let seed: UInt64
    let toggleIdentifier: String
    @ViewBuilder let content: () -> Content
    @Environment(\.logLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: look.size(10, 4)) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(title)
                        .font(IronroadStyle.gameFont(size: 18))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 4)
                    PhoneFoldChevron(isOpen: isExpanded,
                                     colour: look.isPad ? IronroadStyle.cream
                                         : isExpanded ? IronroadStyle.figure : IronroadStyle.header)
                }
                .frame(minHeight: look.size(36, 46))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padHover(cornerRadius: 3)
            .accessibilityIdentifier(toggleIdentifier)

            if isExpanded {
                content().padding(.bottom, look.size(0, 14))
            }
        }
        // On iPad an open fold can stand beside a card, and is as tall.
        .frame(maxWidth: .infinity, maxHeight: look.isPad && isExpanded ? .infinity : nil, alignment: .topLeading)
        .phoneFoldSurface(seed: seed, sides: look.size(12, 16), vertical: look.size(12, 0), cornerRadius: look.size(3, 7))
    }
}
