import Foundation

/// The levels of a run as its map needs them: where each skill stands, and which mountains to make room for on this lap.
/// It foretells, so it says what is likely and never what is paid.
public struct MapLevels: Equatable, Sendable {
    /// The level each skill has now.
    public let now: [Skill: Int]
    public let mountains: [LevelMountain]

    public init(now: [Skill: Int], mountains: [LevelMountain]) { (self.now, self.mountains) = (now, mountains) }

    /// Fewer metres than this foretell nothing, and the run then goes by an ordinary pace.
    static let enough = 200.0

    /// `from` and `to` are the ends of the lap in the run's own metres. The mountains' places count from `from`.
    public static func read(_ body: RunBody, from: Double, to: Double, at time: Date) -> MapLevels {
        var start = levelsAtStart(body), now = start
        let passed = body.race?.stones.passed ?? []
        for level in passed {
            now[level.skill] = max(now[level.skill] ?? 0, level.level)
            if level.atMetres < from { start[level.skill] = max(start[level.skill] ?? 0, level.level) }
        }
        let here = passed.filter { $0.atMetres >= from }.map { LevelPassed(skill: $0.skill, level: $0.level, atMetres: $0.atMetres - from) }
        // Once it is over there is nothing ahead, and only what was gained is drawn.
        let ahead = body.finishPressedAt == nil ? ahead(body, now: now, from: from, to: to, at: time) : []
        return MapLevels(now: now, mountains: LevelMountain.all(start: start, passed: here, ahead: ahead))
    }

    private static func levelsAtStart(_ body: RunBody) -> [Skill: Int] {
        var levels: [Skill: Int] = [:]
        for row in body.figures?.totalsBefore ?? [] {
            if let skill = Skill(rawValue: row.skill) { levels[skill] = SkillTotals.level(forTotal: total(row, skill)) }
        }
        return levels
    }

    private static func total(_ row: XPForecastScoringContextPayload.Totals, _ skill: Skill) -> Double {
        SkillTotals(skill: skill, earned: row.earned, granted: row.granted, decayed: row.decayed, muscleMemory: row.muscleMemory).total
    }

    /// The first and the last level that each skill is likely to gain before the lap ends.
    private static func ahead(_ body: RunBody, now: [Skill: Int], from: Double, to: Double, at time: Date) -> [LevelAhead] {
        let metres = body.metres ?? 0
        // The road's own next level is there whatever else can be told.
        var found = (body.race?.stones.ahead ?? []).filter { $0.atMetres <= to }
            .map { LevelAhead(skill: $0.skill, level: $0.level, atMetres: max(0, $0.atMetres - from)) }
        let usual = 1 / JourneyKit.kit(for: body.activity).usualSpeed
        let pace = metres >= enough ? body.clock.activeSeconds(at: time) / metres : usual
        let begun = min(max(from, metres), to)
        let before = begun > 0 ? RunPreview.xp(body, metres: begun, seconds: begun * pace) : [:]
        // What is done stays as it was done, and the rest goes at the pace of the last half minute, as on the line (`RunPreview`).
        let rest = metres >= enough ? body.pace.pace.map { $0 / 1_000 } ?? pace : pace
        let after = RunPreview.xp(body, metres: to, seconds: begun * pace + (to - begun) * rest)
        for row in body.figures?.totalsBefore ?? [] {
            guard let skill = Skill(rawValue: row.skill), let end = after[skill] else { continue }
            let own = total(row, skill), first = own + (before[skill] ?? 0), last = own + end
            let next = (now[skill] ?? SkillTotals.level(forTotal: own)) + 1, top = SkillTotals.level(forTotal: last)
            guard top >= next, last > first else { continue }
            let share = min(1, max(0, (Double(LevelCurve.xp(forLevel: next)) - first) / (last - first)))
            let place = begun + share * (to - begun) - from
            found.append(LevelAhead(skill: skill, level: next, atMetres: place))
            found.append(LevelAhead(skill: skill, level: top, atMetres: place))
        }
        return found
    }
}

/// The small things that stand on the map in front of everything else.
public enum MapMarks {
    /// Metres along at each dot: every kilometre, every five on a bicycle, and fewer where there would be a crowd.
    public static func dots(_ activity: ActivityType, upTo metres: Double) -> [Double] {
        guard metres.isFinite, metres > 0 else { return [] }
        let step = activity == .cycling ? 5_000.0 : 1_000
        for apart in [1.0, 2, 5, 10, 20, 50, 100] where metres / (step * apart) <= 12 {
            return stride(from: step * apart, to: metres - 1, by: step * apart).map { $0 }
        }
        return []
    }

    /// Where the badge of this size goes, beside a mark that is `reach` from its middle to its edge: whole on the page, and clear
    /// of what is written there if there is any such place.
    public static func badge(width: Double, height: Double, beside mark: PagePoint, reach: Double, in page: PageBox, avoiding others: [PageBox]) -> PageBox {
        let gap = reach + 8, edge = 8.0
        func box(_ left: Double, _ top: Double) -> PageBox { PageBox(left: left, top: top, right: left + width, bottom: top + height) }
        let level = mark.y - height / 2, over = mark.x - width / 2
        let right = box(mark.x + gap, level), left = box(mark.x - gap - width, level)
        let sides = mark.x < page.middle.x ? [right, left] : [left, right]
        let places = sides + [box(over, mark.y - gap - height), box(over, mark.y + gap)]
        let inner = page.grown(by: -edge)
        let whole = places.map { place -> PageBox in
            box(max(inner.left, min(place.left, inner.right - width)), max(inner.top, min(place.top, inner.bottom - height)))
        }
        let own = PageBox(left: mark.x - reach, top: mark.y - reach, right: mark.x + reach, bottom: mark.y + reach)
        let clear = whole.filter { $0.isApart(from: own) }
        return clear.first { place in others.allSatisfy { place.isApart(from: $0) } } ?? clear.first ?? whole[0]
    }
}
