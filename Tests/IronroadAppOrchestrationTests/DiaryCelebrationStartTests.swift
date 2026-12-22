import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Diary celebration: when a page began")
struct DiaryCelebrationStartTests {
    private let now = Date(timeIntervalSince1970: 1_792_000_000)

    @Test("A page that has not started yet is drawn at its first moment, whatever came before it")
    func notStarted() {
        #expect(DiaryCelebrationStart.elapsedMS(nil, on: "tier.barbell.easy", at: now) == 0)
        let before = DiaryCelebrationStart(pageID: "task.1.b-bench", date: now.addingTimeInterval(-9))
        #expect(DiaryCelebrationStart.elapsedMS(before, on: "tier.barbell.easy", at: now) == 0)
    }

    @Test("A page counts from its own start, and one the player left is long settled")
    func started() {
        let page = "tier.barbell.easy"
        #expect(DiaryCelebrationStart.elapsedMS(.init(pageID: page, date: now.addingTimeInterval(-1.5)), on: page, at: now) == 1_500)
        #expect(DiaryCelebrationStart.elapsedMS(.init(pageID: page, date: now.addingTimeInterval(1)), on: page, at: now) == 0)
        let settled = DiaryCelebrationStart.elapsedMS(.init(pageID: page, date: .distantPast), on: page, at: now)
        #expect(settled == DiaryCelebrationStart.settledMS)
        #expect(settled > Double(DiaryCelebrationHeroTimeline(isBig: true, chatCharacters: 200, secondLineCharacters: 200).settled))
    }
}
