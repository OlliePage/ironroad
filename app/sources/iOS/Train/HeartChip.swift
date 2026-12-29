import IronroadCore
import SwiftUI

/// The heart rate from the Watch on a workout's page. With none there is
/// nothing here, not even its place.
struct HeartChip: View {
    struct Look {
        var width: CGFloat?
        let height: CGFloat, heart: CGFloat, text: CGFloat, gap: CGFloat, corner: CGFloat
        var inset: CGFloat = 0
        var hasEdge = false

        /// At the top right of the road (board `RestRoadMid`).
        static let road = Look(height: 38, heart: 24, text: 27, gap: 7, corner: 19, inset: 13)
        /// Under +15, as wide as it is (boards `PadRestMid` and `PadRestTall`).
        static func pad(_ width: CGFloat, isWide: Bool) -> Look {
            Look(width: width, height: 96, heart: isWide ? 60 : 52, text: isWide ? 80 : 68, gap: isWide ? 12 : 10, corner: 18)
        }
        /// Between last time's XP and the total, and as much larger as they are (board `SetsHeart`).
        static func totals(_ sizes: SetTableSizes) -> Look {
            let scale = sizes.total / SetTableSizes.phone.total
            return Look(width: 78 * scale, height: 34 * scale, heart: 22 * scale, text: 25 * scale, gap: 6 * scale, corner: 17 * scale, hasEdge: true)
        }
    }

    let beside: WatchBeside
    let now: Date
    let look: Look

    var body: some View {
        switch beside.chip(at: now) {
        case nil: EmptyView()
        case .beats(let beats, let isBack):
            plate {
                heart
                Text(String(beats)).font(IronroadStyle.gameFont(size: look.text))
                    .foregroundStyle(isBack ? TrainPalette.good : IronroadStyle.cream)
                    .lineLimit(1)
                    .fixedSize()
                    // Its line is taller than the pill it stands in.
                    .frame(height: look.text * 0.8)
                    .accessibilityIdentifier("train.heart")
            }
            .allowsHitTesting(false)
        case .lost:
            Button(action: beside.askAgain) {
                plate {
                    heart.grayscale(1).brightness(0.2).opacity(0.7)
                    TurningArrows().stroke(IronroadStyle.cream, style: .init(lineWidth: look.heart * 0.1, lineCap: .round, lineJoin: .round))
                        .frame(width: look.heart * 0.68, height: look.heart * 0.68)
                }
                // A finger needs more than the pill.
                .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.heart.again")
        case .asking:
            plate {
                heart.grayscale(1).brightness(0.2).opacity(0.7)
                HStack(spacing: look.heart * 0.18) {
                    ForEach([1.0, 0.66, 0.33], id: \.self) { light in
                        Circle().fill(IronroadStyle.muted.opacity(light)).frame(width: look.heart * 0.23, height: look.heart * 0.23)
                    }
                }
            }
            .allowsHitTesting(false)
            .containerIdentifier("train.heart.asking")
        }
    }

    /// As large as it is drawn beside the figure, without the shrinking that makes the skills' icons all one size.
    private var heart: some View {
        SkillIcon(skill: .conditioning).scaleEffect(1 / Skill.conditioning.iconScale).frame(width: look.heart, height: look.heart)
    }

    private func plate(@ViewBuilder _ inside: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: look.corner)
        return HStack(spacing: look.gap, content: inside)
            .padding(.horizontal, look.inset)
            .frame(width: look.width, height: look.height)
            .background { shape.fill(TrainPalette.pill).overlay { if look.hasEdge { shape.strokeBorder(TrainPalette.edge, lineWidth: 1) } } }
    }
}

/// On the line of the totals, where there is room for it, once a second. The
/// line is laid out as if it were not there.
struct HeartInTotals: View {
    let sizes: SetTableSizes
    @Environment(\.watchBeside) private var beside
    @Environment(\.workoutInstant) private var still

    var body: some View {
        if let beside {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                ViewThatFits(in: .horizontal) {
                    HeartChip(beside: beside, now: still ?? timeline.date, look: .totals(sizes))
                    Color.clear.frame(width: 0, height: 0)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

/// Two arrows, each after the other.
private struct TurningArrows: Shape {
    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.midY), radius = min(rect.width, rect.height) / 2
        func point(_ degrees: Double, _ reach: Double) -> CGPoint {
            let angle = degrees * .pi / 180
            return CGPoint(x: centre.x + radius * reach * cos(angle), y: centre.y + radius * reach * sin(angle))
        }
        return Path { path in
            for start in [200.0, 20] {
                path.move(to: point(start, 1))
                path.addArc(center: centre, radius: radius, startAngle: .degrees(start), endAngle: .degrees(start + 130), clockwise: false)
                path.move(to: point(start + 100, 1.4))
                path.addLine(to: point(start + 134, 1))
                path.addLine(to: point(start + 92, 0.56))
            }
        }
    }
}
