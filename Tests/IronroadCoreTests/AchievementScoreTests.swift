import Foundation
import Testing

@testable import IronroadCore

@Suite("Achievement score")
struct AchievementScoreTests {
    @Test("A score reaches a rank at its mark, and the marks climb")
    func ranks() {
        let marks = AchievementScore.ranks.map(\.points)
        #expect(marks == marks.sorted() && Set(marks).count == marks.count && marks[0] > 0)
        #expect(Set(AchievementScore.ranks.map(\.name)).count == marks.count)
        #expect(AchievementScore.rank(at: 0) == 0)
        for (index, mark) in marks.enumerated() {
            #expect(AchievementScore.rank(at: mark - 1) == index)
            #expect(AchievementScore.rank(at: mark) == index + 1)
        }
    }

    @Test("A rank stands when the score has fallen under it, and the next one is still counted from the score")
    func keptRank() {
        let first = AchievementScore.ranks[0], second = AchievementScore.ranks[1], third = AchievementScore.ranks[2]
        let fallen = AchievementScore.payload(points: first.points - 5, kept: 2)
        #expect(fallen.rankName == second.name && fallen.rankPoints == second.points)
        #expect(fallen.nextRankName == third.name && fallen.nextRankPoints == third.points)

        let none = AchievementScore.payload(points: 0, kept: 0)
        #expect(none.rankName == nil && none.nextRankName == first.name)

        let top = AchievementScore.payload(points: 9_999, kept: 0)
        #expect(top.rank == top.rankCount && top.nextRankName == nil && top.nextRankPoints == nil)
    }

    /// The ranks were set against the list players have: with every task
    /// ticked the last rank is reached, and it takes Elite tasks to get there.
    @Test("The published tasks can reach every rank, and the last needs Elite ones")
    func theListReachesEveryRank() {
        let tasks = DiaryCatalogue.builtIn.tasks
        let all = tasks.reduce(0) { $0 + AchievementScore.points(for: $1.tier) }
        let belowElite = tasks.filter { $0.tier != .elite }.reduce(0) { $0 + AchievementScore.points(for: $1.tier) }
        #expect(AchievementScore.rank(at: all) == AchievementScore.ranks.count)
        #expect(AchievementScore.rank(at: belowElite) < AchievementScore.ranks.count)
    }

    @Test("A book from a server without points still opens, and the score survives what the phone does to a book")
    func payloads() throws {
        let old = Data(#"{"catalogueVersion":1,"diaries":[],"notices":[]}"#.utf8)
        #expect(try JSONDecoder().decode(DiariesPayload.self, from: old).score == nil)

        let score = AchievementScore.payload(points: 610, kept: 0, reachedWith: ["a"])
        let book = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [], notices: []).scoring(score)
        #expect(book.removingNotices(["a"]).score == score)
        #expect(book.wantingOlderOutings().score == score)
        #expect(try JSONDecoder().decode(DiariesPayload.self, from: JSONEncoder().encode(book)) == book)
    }
}
