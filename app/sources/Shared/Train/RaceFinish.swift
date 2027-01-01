import Foundation
import IronroadCore

/// What a finish says of the race, on the iPhone, the iPad and the Watch: who
/// won and by how much, where the run stands, and the page that is due.
struct RaceFinish: Equatable {
    /// "Your ghost won by 0:41.", "Ghost 3, you 1." Empty with nobody raced.
    let race: [String]
    let isLost: Bool
    /// "5th of 10 at 6 km.", "Down from gold last time." It is for a run with no medal.
    let place: [String]
    /// Who won, in words of its own. Nil with nobody raced.
    let page: Page?

    /// The page that a wrist puts in front of the XP. An ordinary win has the line alone.
    var pageOfItsOwn: Page? { page?.end.moment == nil ? nil : page }
    /// Every line of them, where that page has not said who won.
    func notes(hasMedal: Bool) -> [String] { (pageOfItsOwn == nil ? race : []) + (hasMedal ? [] : place) }

    struct Page: Equatable {
        let end: RaceEnd
        let words: GhostPage
    }
}

extension RaceFinish {
    /// Of a race by heart rate, which has no place among other rides and no medal.
    init(_ end: RaceEnd, of body: RunBody, at now: Date) {
        self.init(race: GhostWords.lines(end, body.activity), isLost: end.result.ghostWon, place: [],
                  page: .init(end: end, words: GhostPage(end, activity: body.activity, ran: nil, now: now, calendar: .current)))
    }

    /// The ride set off as a race by heart rate, and nobody can say who won. Nil where it was none.
    init?(unjudged body: RunBody, at now: Date) {
        guard body.heartRider != nil else { return nil }
        // One that stopped before its time is the ghost's however short it was, so what it lacked was a heart.
        let active = body.clock.activeSeconds(at: body.end(at: now)), isWhole = body.plannedSeconds.map { active + 0.5 >= $0 } ?? true
        let isShort = isWhole && active < HeartTrace.leastSeconds
        self.init(race: [], isLost: false, place: [isShort ? HeartWords.tooShort : HeartWords.tooLittle], page: nil)
    }
}

extension RunsToRace {
    func finish(of body: RunBody, at now: Date) -> RaceFinish {
        let end = end(of: body, at: now), stands = standing(of: body, at: now), kind = MedalKind(body.activity, isIndoor: body.isIndoor)
        let staysAhead = body.race?.isMeasured == true && body.race?.race.used?.kind == .justAhead ? [GhostWords.stayedAhead] : []
        var place: [String] = []
        if let stands, let kind {
            place = [MedalWords.place(stands, kind: kind), MedalWords.down(stands)].compactMap { $0 }.map { $0 + "." }
        }
        let page = end.map { end in
            RaceFinish.Page(end: end, words: GhostPage(end, activity: body.activity, ran: day(of: end.result.ghost), now: now, calendar: .current))
        }
        return RaceFinish(race: end.map { GhostWords.lines($0, body.activity) } ?? staysAhead, isLost: end?.result.ghostWon == true, place: place, page: page)
    }
}
