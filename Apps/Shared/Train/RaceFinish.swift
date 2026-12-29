import Foundation
import IronroadCore

/// What a finish says of the race, on the iPhone, the iPad and the Watch: who
/// won and by how much, where the run stands, and the page that is due.
struct RaceFinish: Equatable {
    /// "Your ghost won by 0:41. Ghost 3, you 1." Nil with nobody raced.
    let line: String?
    let isLost: Bool
    /// "5th of 10 at 6 km. Down from gold last time." It is for a run with no medal.
    let place: String?
    /// The winner's page. Nil for an ordinary win, which has the line alone.
    let page: Page?

    struct Page: Equatable {
        let end: RaceEnd
        let words: GhostPage
    }
}

extension RunsToRace {
    func finish(of body: RunBody, at now: Date) -> RaceFinish {
        let end = end(of: body, at: now), stands = standing(of: body, at: now), kind = MedalKind(body.activity, isIndoor: body.isIndoor)
        let staysAhead = body.race?.isMeasured == true && body.race?.race.used?.kind == .justAhead ? GhostWords.stayedAhead : nil
        var place: String?
        if let stands, let kind {
            place = [MedalWords.place(stands, kind: kind) + ".", MedalWords.down(stands).map { $0 + "." }].compactMap { $0 }.joined(separator: " ")
        }
        let page = end.flatMap { end in
            end.moment.map { _ in
                RaceFinish.Page(end: end, words: GhostPage(end, activity: body.activity, ran: day(of: end.result.ghost), now: now, calendar: .current))
            }
        }
        return RaceFinish(line: end.map { GhostWords.line($0, body.activity) } ?? staysAhead, isLost: end?.result.ghostWon == true, place: place, page: page)
    }
}
