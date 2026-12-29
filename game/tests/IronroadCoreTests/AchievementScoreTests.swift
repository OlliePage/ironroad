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

    @Test("A rank falls with the score, and one won back is not new")
    func fallenRank() {
        let first = AchievementScore.ranks[0], second = AchievementScore.ranks[1], third = AchievementScore.ranks[2]
        let fallen = AchievementScore.payload(points: third.points - 10, reached: 3, isNew: true)
        #expect(fallen.rankName == second.name && fallen.rankPoints == second.points && fallen.hasFallen)
        #expect(fallen.nextRankName == third.name && fallen.nextRankPoints == third.points && fallen.newRankID == nil)
        let wonBack = AchievementScore.payload(points: third.points, reached: 3)
        #expect(wonBack.rankName == third.name && !wonBack.hasFallen && wonBack.newRankID == nil)

        let none = AchievementScore.payload(points: 0)
        #expect(none.rankName == nil && none.nextRankName == first.name && !none.hasFallen)

        let top = AchievementScore.payload(points: 9_999)
        #expect(top.rank == top.rankCount && top.nextRankName == nil && top.nextRankPoints == nil)
    }

    /// The ranks were set against the list players have: with every task
    /// ticked the last rank is reached, and it takes Elite tasks to get there.
    @Test("The published tasks can reach every rank, and the last needs Elite ones")
    func theListReachesEveryRank() {
        let tasks = DiaryCatalogue.builtIn.tasks
        let all = tasks.reduce(0) { $0 + AchievementScore.points(for: $1) }
        let belowElite = tasks.filter { $0.tier != .elite }.reduce(0) { $0 + AchievementScore.points(for: $1) }
        #expect(AchievementScore.rank(at: all) == AchievementScore.ranks.count)
        #expect(AchievementScore.rank(at: belowElite) < AchievementScore.ranks.count)
    }

    @Test("Turning up is worth nothing, a long run of weeks half, and every feat in full")
    func turningUp() {
        let worth = Dictionary(uniqueKeysWithValues: DiaryCatalogue.builtIn.tasks.map { ($0.id, AchievementScore.points(for: $0)) })
        for id in ["barbell.easy.squat", "barbell.easy.five-lifts", "dumbbell.medium.four-one-side", "calisthenics.easy.pull-up",
                   "hills.easy.hike", "mobility.easy.yoga", "mobility.medium.yoga-pilates-stretching", "mobility.easy.two-weeks"] {
            #expect(worth[id] == 0, "\(id)")
        }
        #expect(worth["mobility.medium.six-weeks"] == 5 && worth["mobility.hard.twenty-six-weeks"] == 12)
        #expect(worth["mobility.elite.fifty-two-weeks"] == 25 && worth["calisthenics.hard.muscle-up"] == 25)
        #expect(worth.values.max() == 50)
    }

    @Test("A book from a server without points still opens, and the score survives what the phone does to a book")
    func payloads() throws {
        let old = Data(#"{"catalogueVersion":1,"diaries":[],"notices":[]}"#.utf8)
        #expect(try JSONDecoder().decode(DiariesPayload.self, from: old).score == nil)

        let score = AchievementScore.payload(points: 610, reached: 3, isNew: true)
        let book = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [], notices: []).scoring(score)
        #expect(book.removingNotices(["a"]).score == score)
        #expect(book.wantingOlderOutings().score == score)
        #expect(try JSONDecoder().decode(DiariesPayload.self, from: JSONEncoder().encode(book)) == book)
    }
}
