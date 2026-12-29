import Foundation

/// One row under "Run with".
public struct GhostOffer: Sendable, Equatable, Identifiable {
    public enum Row: Sendable, Hashable {
        case lastTime, usual, best, history, setPace, nobody
    }

    public let row: Row
    public let name: String
    public let detail: String
    /// Nil for History before one is picked, and for nobody.
    public let secondsPerKilometre: Double?
    /// The run it replays. Nil for a pace made of many runs or of none.
    public let item: RunHistoryItem?
    public var id: Row { row }
}

/// Who there is to race, from what has been run before. Nothing here ranks a
/// run itself: "Your best" comes from the medals' own order.
public enum GhostChoices {
    public static let usualRuns = 10

    /// In the order they are listed. `history` holds one kind of outing, indoors
    /// or out, the newest first. `picked` is the run chosen in History, which takes its row.
    public static func offers(from history: [RunHistoryItem], target: WorkoutTarget, activity: ActivityType, isIndoor: Bool = false, pace: Double,
                              picked: String? = nil, now: Date, calendar: Calendar) -> [GhostOffer] {
        var offers: [GhostOffer] = []
        if let last = history.first {
            offers.append(.init(row: .lastTime, name: RaceWords.lastTime,
                                detail: "\(RaceWords.recentDay(last.startedAt, now: now, calendar: calendar)), \(RaceWords.distance(last.distanceMetres, activity))",
                                secondsPerKilometre: last.secondsPerKilometre, item: last))
        }
        if let usual = usual(history) {
            offers.append(.init(row: .usual, name: RaceWords.usual, detail: RaceWords.last(min(history.count, usualRuns), activity: activity),
                                secondsPerKilometre: usual, item: nil))
        }
        // The only run there is would be both the last and the best.
        if history.count > 1, let kind = MedalKind(activity, isIndoor: isIndoor), let best = best(history, target: target, kind: kind) {
            offers.append(.init(row: .best, name: RaceWords.best(best.distance, kind: kind),
                                detail: RaceWords.day(best.item.startedAt, now: now, calendar: calendar),
                                secondsPerKilometre: best.item.secondsPerKilometre, item: best.item))
        }
        if history.count > 1 {
            if let item = history.first(where: { $0.id == picked }) {
                offers.append(.init(row: .history, name: RaceWords.day(item.startedAt, now: now, calendar: calendar), detail: RaceWords.run(item, activity),
                                    secondsPerKilometre: item.secondsPerKilometre, item: item))
            } else {
                offers.append(.init(row: .history, name: RaceWords.history, detail: "All \(RaceWords.count(history.count, activity: activity))",
                                    secondsPerKilometre: nil, item: nil))
            }
        }
        let ofPace = switch target {
        case .metres(let metres): RaceWords.finish(pace: pace, metres: metres, activity)
        case .seconds(let seconds): RaceWords.reach(pace: pace, seconds: seconds, activity)
        case .none: RaceWords.steps(of: JourneyKit.kit(for: activity).pace)
        }
        offers.append(.init(row: .setPace, name: RaceWords.setPace, detail: ofPace, secondsPerKilometre: pace, item: nil))
        offers.append(.init(row: .nobody, name: RaceWords.nobody, detail: RaceWords.alone(activity), secondsPerKilometre: nil, item: nil))
        return offers
    }

    /// What is chosen when the screen opens, and when a run that was picked has since been deleted.
    public static func first(of offers: [GhostOffer]) -> GhostOffer.Row { offers.contains { $0.row == .lastTime } ? .lastTime : .setPace }

    /// The pace "Set a pace" opens at: the one last set here, or your usual.
    public static func openingPace(lastSet: Double?, history: [RunHistoryItem], activity: ActivityType) -> Double {
        let kit = JourneyKit.kit(for: activity)
        if let lastSet, kit.pace.range.contains(lastSet) { return lastSet }
        return kit.pace.nearest(usual(history) ?? history.first?.secondsPerKilometre ?? 1_000 / kit.usualSpeed)
    }

    /// Whoever was chosen, ready to run. Nil for nobody. With no track it keeps to its average.
    public static func ghost(for offer: GhostOffer, track: ActivityTrackPayload?, activity: ActivityType) -> Ghost? {
        let kit = JourneyKit.kit(for: activity)
        let kind: GhostKind
        switch offer.row {
        case .lastTime: kind = .lastTime
        case .usual: kind = .usual
        case .best: kind = .best
        case .history:
            guard let item = offer.item else { return nil }
            kind = .past(id: item.id)
        case .setPace: return offer.secondsPerKilometre.map { .pace($0, kit: kit) }
        case .nobody: return nil
        }
        guard let item = offer.item else {
            return offer.secondsPerKilometre.map {
                Ghost(kind: kind, name: offer.name, raceSeconds: $0, distanceMetres: 1_000, headStartMetres: kit.headStartMetres)
            }
        }
        return Ghost(kind: kind, name: offer.name, track: track?.metres ?? [], raceSeconds: track?.raceSeconds ?? item.raceSeconds,
                     distanceMetres: track?.distanceMetres ?? item.distanceMetres, headStartMetres: kit.headStartMetres, runID: item.id)
    }

    /// For the finish: how far you were ahead of the last run of this kind when
    /// today's race ended, whoever you raced. Nil with no earlier run.
    public static func againstLastTime(_ last: RunHistoryItem?, track: ActivityTrackPayload?, metres: Double, raceSeconds: Double) -> Double? {
        guard let last, last.raceSeconds > 0, last.distanceMetres > 0 else { return nil }
        let ghost = Ghost(kind: .lastTime, name: RaceWords.lastTime, track: track?.metres ?? [], raceSeconds: track?.raceSeconds ?? last.raceSeconds,
                          distanceMetres: track?.distanceMetres ?? last.distanceMetres, headStartMetres: 0)
        return metres - ghost.metres(atRaceSeconds: raceSeconds, you: metres)
    }

    /// The last ten runs' whole time over their whole distance, in seconds a kilometre. Nil before there are two.
    public static func usual(_ history: [RunHistoryItem]) -> Double? {
        let runs = history.prefix(usualRuns)
        guard runs.count > 1 else { return nil }
        return runs.reduce(0) { $0 + $1.raceSeconds } / runs.reduce(0) { $0 + $1.distanceMetres } * 1_000
    }

    /// The medals at the distance that is set, or that the time stands for, or at the nearest that has any. Nil before the first run.
    public static func medals(from history: [RunHistoryItem], target: WorkoutTarget, kind: MedalKind) -> MedalOffer? {
        ranks(history, kind).offer(for: target, usualPace: usual(history))
    }

    /// The medals that newer runs took, by the ID of the run that had them.
    public static func lost(in history: [RunHistoryItem], kind: MedalKind) -> [String: MedalLost] { ranks(history, kind).lost }

    /// Where a run that has just ended stands among those before it, which need not have the new one yet. Nil for one with a medal.
    public static func standing(metres: Double, raceSeconds: Double, startedAt: Date, among history: [RunHistoryItem], kind: MedalKind) -> MedalStanding? {
        let new = "just ended"
        let item = RunHistoryItem(id: new, recordID: nil, title: "", startedAt: startedAt, activeSeconds: raceSeconds, raceSeconds: raceSeconds,
                                  distanceMetres: metres, hasTrack: false, source: "", workoutID: new)
        return ranks(history.filter { abs($0.startedAt.timeIntervalSince(startedAt)) >= 1 } + [item], kind).standing(ofWorkout: new)
    }

    private static func ranks(_ history: [RunHistoryItem], _ kind: MedalKind) -> Medals {
        Medals(history.map {
            MedalEffort(id: $0.id, workoutID: $0.workoutID ?? $0.id, startedAt: $0.startedAt, raceSeconds: $0.raceSeconds, metres: $0.distanceMetres)
        }, kind: kind)
    }

    /// One run at the distance set is the best there, though it takes two for a medal.
    private static func best(_ history: [RunHistoryItem], target: WorkoutTarget, kind: MedalKind) -> (distance: Double, item: RunHistoryItem)? {
        guard let best = ranks(history, kind).best(for: target, usualPace: usual(history)),
              let item = history.first(where: { $0.id == best.effort.id }) else { return nil }
        return (best.distance, item)
    }
}

extension RunHistoryItem {
    public var secondsPerKilometre: Double { raceSeconds / distanceMetres * 1_000 }
}

/// Every past run, in the three orders of the History panel.
public struct RunHistoryList: Sendable, Equatable {
    public enum Order: String, Sendable, CaseIterable { case newest, fastest, nearest }

    public struct Row: Sendable, Equatable, Identifiable {
        public let item: RunHistoryItem
        /// "Tuesday 22" under its month, or "22 December" where there are none.
        public let day: String
        public var id: String { item.id }
    }

    public struct Section: Sendable, Equatable, Identifiable {
        /// Nil for a list with no headings.
        public let heading: String?
        public let rows: [Row]
        public var id: String { heading ?? "" }
    }

    public let sections: [Section]

    /// `history` comes newest first, and so do equal runs in every order.
    public init(_ history: [RunHistoryItem], order: Order, plannedMetres: Double?, activity: ActivityType, isIndoor: Bool = false, now: Date, calendar: Calendar) {
        func dated(_ items: [RunHistoryItem]) -> [Row] { items.map { Row(item: $0, day: RaceWords.day($0.startedAt, now: now, calendar: calendar)) } }
        switch order {
        case .newest:
            var months: [(heading: String, rows: [Row])] = []
            for item in history {
                let heading = RaceWords.month(item.startedAt, now: now, calendar: calendar)
                let day = "\(RaceWords.weekday(item.startedAt, calendar: calendar)) \(calendar.component(.day, from: item.startedAt))"
                if months.last?.heading != heading { months.append((heading, [])) }
                months[months.count - 1].rows.append(Row(item: item, day: day))
            }
            sections = months.map { Section(heading: $0.heading, rows: $0.rows) }
        case .fastest:
            let kind = MedalKind(activity, isIndoor: isIndoor) ?? .running
            let set = plannedMetres.flatMap(kind.distance(of:))
            let groups = Dictionary(grouping: history) { kind.distance(of: $0.distanceMetres) }
            // The one set for today, then what you run most. Those too short to rank come last.
            let distances = groups.keys.sorted { one, other in
                func place(_ distance: Double?) -> (Int, Int, Double) {
                    guard let distance else { return (2, 0, 0) }
                    return (distance == set ? 0 : 1, -(groups[distance]?.count ?? 0), distance)
                }
                return place(one) < place(other)
            }
            sections = distances.map { distance in
                let runs = (groups[distance] ?? []).enumerated()
                    .sorted { ($0.element.secondsPerKilometre.rounded(), $0.offset) < ($1.element.secondsPerKilometre.rounded(), $1.offset) }
                return Section(heading: distance.map { MedalWords.distance($0, kind: kind) } ?? (kind == .rowing ? "Under 500 m" : "Under 1 km"), rows: dated(runs.map(\.element)))
            }
        case .nearest:
            let metres = plannedMetres ?? 0
            let runs = history.enumerated().sorted {
                // To the hundred metres that are shown, so that 6 km and 6.02 km are equally near.
                func away(_ run: RunHistoryItem) -> Double { abs((run.distanceMetres / 100).rounded() - (metres / 100).rounded()) }
                return (away($0.element), $0.offset) < (away($1.element), $1.offset)
            }
            sections = runs.isEmpty ? [] : [Section(heading: nil, rows: dated(runs.map(\.element)))]
        }
    }
}
