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
    func phoneFoldSurface(seed: UInt64) -> some View {
        padding(12)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark,
                          cornerRadius: 3, seed: seed, shadow: true)
    }
}

struct PhoneFoldSection<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    let seed: UInt64
    let toggleIdentifier: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(title)
                        .font(IronroadStyle.gameFont(size: 18))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 4)
                    PhoneFoldChevron(isOpen: isExpanded,
                                     colour: isExpanded ? IronroadStyle.figure : IronroadStyle.header)
                }
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(toggleIdentifier)

            if isExpanded {
                content()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneFoldSurface(seed: seed)
    }
}
