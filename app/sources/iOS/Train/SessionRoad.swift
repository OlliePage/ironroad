import IronroadCore
import SwiftUI

private struct WorkoutMomentKey: EnvironmentKey {
    static let defaultValue: Double? = nil
}

extension EnvironmentValues {
    /// Set only while a board is photographed: every movement of the workout
    /// stands as it is this many seconds after it began.
    var workoutMoment: Double? {
        get { self[WorkoutMomentKey.self] }
        set { self[WorkoutMomentKey.self] = newValue }
    }
}

/// Draws by the seconds since a set was logged, and only while they matter.
struct HitTimeline<Content: View>: View {
    let hit: LiveWorkoutStore.Hit?
    @ViewBuilder let content: (Double?) -> Content
    @Environment(\.workoutMoment) private var still

    var body: some View {
        TimelineView(.animation(paused: hit == nil || still != nil)) { timeline in
            content(hit.map { still ?? timeline.date.timeIntervalSince($0.at) })
        }
    }
}

/// What has just come up under the player's finger, in the place of what they
/// tapped or as the rest ran out, takes no tap until it stands still.
struct TapsOnceStill: ViewModifier {
    @State private var isStill = false
    @Environment(\.workoutMoment) private var moment

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(moment.map { $0 >= SetHitMotion.still } ?? isStill)
            .task {
                try? await Task.sleep(for: .seconds(SetHitMotion.still))
                isStill = true
            }
    }
}

/// Where a plate of XP starts and where it lands.
enum HitPlace: Hashable { case row, panel, total }

struct HitPlaceKey: PreferenceKey {
    static let defaultValue: [HitPlace: Anchor<CGRect>] = [:]
    static func reduce(value: inout [HitPlace: Anchor<CGRect>], nextValue: () -> [HitPlace: Anchor<CGRect>]) {
        value.merge(nextValue()) { first, _ in first }
    }
}

/// Last time's XP, this workout's, and the road between nothing and the end.
struct WorkoutTotals: View {
    let workout: LiveWorkout
    let road: LiveWorkoutScorer.Road?
    /// The set whose XP is on its way: until it lands everything here stands
    /// as it did before it.
    let hit: LiveWorkoutStore.Hit?
    let hasLanded: Bool
    let sizes: SetTableSizes
    @Environment(\.workoutMoment) private var moment

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                if let last = workout.lastXP {
                    IronroadStyle.numberText(WorkoutLogCopy.lastTotal(XPFormat.whole(last)), size: sizes.last)
                        .font(IronroadStyle.gameFont(size: sizes.last))
                        .foregroundStyle(IronroadStyle.muted)
                        // The big figures stand on a lower line than the face's own.
                        .offset(y: sizes.total * 0.065)
                }
                // What the two figures leave, and nothing they need.
                Color.clear.frame(height: 1).frame(maxWidth: .infinity).layoutPriority(-1)
                    .overlay(alignment: .bottom) { HeartInTotals(sizes: sizes).padding(.horizontal, -8).padding(.bottom, -5) }
                total
            }
            .frame(height: sizes.total, alignment: .bottom)
            SessionRoad(total: walked, last: workout.lastXP,
                        road: hit != nil && !hasLanded ? hit?.road : road, sizes: sizes)
                .padding(.top, sizes.roadGaps.above)
        }
    }

    /// How far along the road is drawn. It goes on once the plate has landed.
    private var walked: Double {
        guard let hit else { return workout.shownXP }
        guard let moment else { return hasLanded ? workout.shownXP : hit.total }
        return hit.total + hit.gain * SetHitMotion.road(moment)
    }

    private var total: some View {
        HitTimeline(hit: hit) { time in
            let shown = if let hit, let time { SetHitMotion.total(hit.total, gain: hit.gain, at: time) } else { workout.shownXP }
            IronroadStyle.numberText("\(XPFormat.whole(shown)) XP", size: sizes.total)
                .font(IronroadStyle.gameFont(size: sizes.total))
                .foregroundStyle(IronroadStyle.figure)
                .fixedSize()
                .scaleEffect(time.map(SetHitMotion.swell) ?? 1, anchor: UnitPoint(x: 1, y: 0.6))
        }
        .offset(y: 0.7)
        .accessibilityIdentifier("train.total")
        .anchorPreference(key: HitPlaceKey.self, value: .bounds) { [.total: $0] }
    }
}

/// The workout as one thin line: how much of it is done, where last time ended,
/// and the first two levels on the way, whose rings turn green as they are passed.
struct SessionRoad: View {
    let total: Double
    let last: Double?
    let road: LiveWorkoutScorer.Road?
    let sizes: SetTableSizes

    var comparisonEnd: Double? = nil

    /// Where a level's ring has its centre.
    static func ring(at xp: Double, end: Double, across width: CGFloat, sizes: SetTableSizes) -> CGFloat {
        let farthest = sizes.marker / 2 - sizes.ringPast
        return min(width - farthest, max(farthest, width * xp / end))
    }

    /// The scorer supplies at most two milestones in XP order. Keep their
    /// centres as close as possible to the true positions on a short split bar.
    /// The fill, tick and earned state still use the exact XP values.
    private func markerCentre(_ level: LiveWorkoutScorer.Level, end: Double, width: CGFloat) -> CGFloat {
        func centre(_ marker: LiveWorkoutScorer.Level) -> CGFloat {
            Self.ring(at: marker.at, end: end, across: width, sizes: sizes)
        }
        guard comparisonEnd != nil, let pair = road?.levels, pair.count == 2 else {
            return centre(level)
        }
        let left = centre(pair[0]), right = centre(pair[1])
        let inset = sizes.marker / 2 - sizes.ringPast
        let gap = min(sizes.marker + 4, max(0, width - 2 * inset))
        guard right - left < gap else { return centre(level) }
        let first = min(width - inset - gap, max(inset, (left + right - gap) / 2))
        return level == pair[0] ? first : first + gap
    }

    var body: some View {
        GeometryReader { proxy in
            let end = comparisonEnd ?? road?.end ?? 0
            let place = { (xp: Double) in end > 0 ? proxy.size.width * min(1, max(0, xp / end)) : 0 }
            ZStack(alignment: .leading) {
                // Its own height, or the rings would stretch it to theirs.
                Capsule().fill(TrainPalette.roadGround).frame(height: sizes.road)
                Capsule().fill(IronroadStyle.figure).frame(width: place(total), height: sizes.road)
                ForEach(end > 0 ? road?.levels ?? [] : [], id: \.ring) { level in
                    SkillIcon(skill: level.skill)
                        .frame(width: sizes.markerIcon, height: sizes.markerIcon)
                        .frame(width: sizes.marker, height: sizes.marker)
                        .background(IronroadStyle.background, in: Circle())
                        .overlay {
                            Circle().strokeBorder(total >= level.at ? TrainPalette.good : TrainPalette.edge, lineWidth: sizes.markerEdge)
                        }
                        .offset(x: markerCentre(level, end: end, width: proxy.size.width) - sizes.marker / 2)
                }
                // Over the rings, or one that stands there would hide it.
                if let last, end > 0 {
                    IronroadStyle.cream
                        .frame(width: sizes.tick.width, height: sizes.tick.height)
                        .offset(x: min(place(last), proxy.size.width - sizes.tick.width))
                }
            }
            .frame(height: sizes.road)
        }
        .frame(height: sizes.road)
        .containerIdentifier("train.road")
    }
}

private extension LiveWorkoutScorer.Level {
    /// The same ring wherever it stands, so it slides when the road's end moves.
    var ring: String { "\(skill.rawValue)-\(level)" }
}

/// The small plate that carries a set's XP from its row straight up to the total, or what the set cost it, in amber.
struct HitPlate: View {
    let hit: LiveWorkoutStore.Hit
    let row: CGRect
    let total: CGRect
    let sizes: SetTableSizes

    var body: some View {
        HitTimeline(hit: hit) { time in
            let rise = row.midY - total.midY
            if let time, abs(hit.gain) >= 0.5, let plate = SetHitMotion.plate(time, rise: rise) {
                IronroadStyle.numberText(XPFormat.signed(hit.gain), size: sizes.plateText)
                    .font(IronroadStyle.gameFont(size: sizes.plateText))
                    .foregroundStyle(hit.gain < 0 ? TrainPalette.rest : IronroadStyle.figure)
                    .shadow(color: Color(hex: 0x1A120C), radius: 0, x: 2, y: 2)
                    .padding(.horizontal, sizes.platePadding)
                    .frame(height: sizes.plate)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: sizes.plateCorner)
                        shape.fill(Color(hex: 0x3D2F18)).overlay { shape.strokeBorder(Color(hex: 0xC89A4A), lineWidth: 2) }
                            .shadow(color: .black.opacity(0.6), radius: 6, y: 4)
                    }
                    .fixedSize()
                    .opacity(plate.opacity)
                    .position(x: row.maxX - sizes.plateInset, y: row.midY - plate.rise)
            }
        }
        .allowsHitTesting(false)
    }
}
