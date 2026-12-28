import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// The question is the only warning a player gets, so its words are held here.
@Suite("Words for deleting one kind of data")
struct DataDeletionCopyTests {
    private static let london = TimeZone(identifier: "Europe/London")!
    /// 1 January 2027 at noon.
    private static let newYear = Date(timeIntervalSince1970: 1_798_804_800)

    private func answer(_ kind: PlayerDataKind, count: Int, routines: Int? = nil, days: Double = 0, after: Double = 1_200,
                        levels: [PlayerDataDeletionPayload.Level] = []) -> PlayerDataDeletionPayload {
        PlayerDataDeletionPayload(kind: kind, count: count, routines: routines, firstAt: Self.newYear.addingTimeInterval(-days * 86_400),
                                  lastAt: Self.newYear, xpBefore: 1_200, xpAfter: after, levels: levels, stamp: "s")
    }

    private func question(_ target: PlayerDataTarget, _ answer: PlayerDataDeletionPayload) -> [String] {
        DataDeletionCopy.question(target, answer, timeZone: Self.london)
    }

    @Test("It says how many, from when to when, what the XP and levels become, what stays, and that it is for good")
    func everythingIsSaid() {
        let hevy = answer(.hevy, count: 1_240, routines: 9, days: 31, after: 800,
                          levels: [.init(skill: "chest", before: 41, after: 12), .init(skill: "back", before: 40, after: 38)])
        let lines = question(.all(.hevy), hevy)
        #expect(lines.count == 5)
        #expect(lines[0] == "This deletes 1,240 workouts and 9 routines from Hevy, from 1 December 2026 to 1 January 2027.")
        #expect(lines[1] == "Your XP goes from 1,200 to 800.")
        #expect(lines[2].hasPrefix("Levels that change: ") && lines[2].contains("41 to 12") && lines[2].contains("40 to 38"))
        #expect(lines[3].contains("made in Ironroad stay"))
        #expect(lines[4] == "It cannot be undone.")
        #expect(DataDeletionCopy.confirm(hevy) == "Delete 1,240 workouts and 9 routines")
        #expect(DataDeletionCopy.keep(hevy) == "Keep them")
        #expect(DataDeletionCopy.done(hevy) == "Deleted 1,240 workouts and 9 routines.")
    }

    @Test("One of a thing on one day reads as one, and XP that stays says so")
    func one() {
        let weighIn = answer(.weight, count: 1)
        let lines = question(.weighIn("mass-1"), weighIn)
        #expect(lines == ["This deletes 1 weigh-in, of 1 January 2027.", "Your XP stays the same.",
                          "Your workouts are counted again without it.", "It cannot be undone."])
        #expect(DataDeletionCopy.confirm(weighIn) == "Delete 1 weigh-in" && DataDeletionCopy.keep(weighIn) == "Keep it")
        #expect(DataDeletionCopy.confirm(answer(.hevy, count: 0, routines: 1)) == "Delete 1 routine")
        #expect(DataDeletionCopy.confirm(answer(.hevy, count: 2, routines: 0)) == "Delete 2 workouts")
    }

    @Test("What may be Ironroad's own stays, and the question says how many and why")
    func unsure() {
        for (count, words) in [(1, "1 more came in the last 30 days and stays for now"), (12, "12 more came in the last 30 days and stay for now")] {
            let lines = question(.all(.healthWorkouts), PlayerDataDeletionPayload(
                kind: .healthWorkouts, count: 3, unsure: count, firstAt: Self.newYear, lastAt: Self.newYear, xpBefore: 1_200, xpAfter: 1_100,
                levels: [], stamp: "s"))
            #expect(lines.count == 5 && lines[3].hasPrefix(words) && lines[3].contains("Ironroad may have recorded"))
        }
    }

    @Test("Every kind has a question, says who keeps a copy where somebody does, and is in plain words", arguments: PlayerDataKind.allCases)
    func everyKind(kind: PlayerDataKind) {
        let lines = question(.all(kind), answer(kind, count: 2, routines: kind == .hevy ? 1 : nil))
        if [.weight, .healthWorkouts, .mindfulness].contains(kind) { #expect(lines.contains { $0.contains("Apple Health keeps its own copy") }) }
        if kind == .hevy { #expect(lines.contains { $0.contains("Hevy keeps its own copy") }) }
        let words = lines + [DataDeletionCopy.open(kind)] + PlayerDataRefusal.allCases.map(DataDeletionCopy.refused)
        #expect(words.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") && !$0.contains("server") })
    }
}
