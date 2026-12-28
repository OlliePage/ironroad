import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("A guided stretch's pages")
struct StretchPresentationTests {
    private static let start = Date(timeIntervalSince1970: 1_798_355_000)

    /// At level 41, as on the board.
    private func reading(_ seconds: Double, _ change: (inout RunBody) -> Void = { _ in }) -> RunReading {
        var body = RunBody(runID: UUID(), activity: .stretching, isIndoor: true, plannedMetres: nil, startedAt: Self.start, distanceSource: .typed)
        body.stretches = StretchSession()
        body.figures = TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: ScoringVersion.v9.id, instant: Self.start, bodyMassKilograms: 80, energyMultiplier: 1, trainingMultiplier: nil,
            comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: [
                .init(skill: Skill.flexibility.rawValue, earned: Double(LevelCurve.xp(forLevel: 41) + 2_000), granted: 0, decayed: 0, muscleMemory: 0),
            ])
        change(&body)
        let now = Self.start.addingTimeInterval(seconds)
        var read = RunReading(body: body, now: now, signal: nil)
        if case .figures(let figures) = RunPreview.read(body, at: now) {
            read.worth = RunWorth(total: figures.total, bySkill: figures.bySkill, next: nil)
        }
        return read
    }

    @Test("A hold is told by its side, its time left, its own XP and what follows")
    func hold() throws {
        // Three holds of 45 and four times five to get into place, and 28 of the fourth.
        let page = try #require(StretchNumbers(reading(3 * 50 + 5 + 28)))
        #expect(page.hold.stretch == .hamstring && page.side == "Left side" && page.place == "4 of 8" && page.timeLeft == "0:17")
        #expect(page.under == .earned("+81") && page.isCounting && !page.isPaused)
        #expect(page.next.title == "Right side" && page.next.detail == "0:45")
        #expect(page.level?.level == 41 && page.level?.skill == .flexibility)
        #expect(page.rows.map(\.standing) == [.done, .done, .inHand, .toCome, .toCome])
        #expect(page.rows.map(\.detail) == ["0:45 each side", "0:45", "Left side", "0:45", "0:45 each side"])
    }

    @Test("Getting into place counts down, says what the last hold paid for a moment, and moves no figure")
    func gettingReady() throws {
        let body = reading(0).body, over = Self.start.addingTimeInterval(200)
        let page = try #require(StretchNumbers(reading(202)))
        #expect(page.timeLeft == "3" && page.under == .getIntoPlace && !page.isCounting && page.side == "Right side")
        #expect(page.next.title == "Downward dog")
        let later = try #require(StretchNumbers(reading(204)))
        #expect(later.level == page.level && later.timeLeft == "1")
        #expect(StretchNumbers.justPaid(body, at: over.addingTimeInterval(0.5))?.words == "+130 XP")
        #expect(StretchNumbers.justPaid(body, at: over.addingTimeInterval(1.6)) == nil)
        #expect(StretchNumbers.justPaid(body, at: Self.start.addingTimeInterval(1)) == nil)
    }

    @Test("Paused it stands as it was, and after the last hold comes Finish")
    func pausedAndLast() throws {
        let paused = try #require(StretchNumbers(reading(248) { $0.clock.pause(at: Self.start.addingTimeInterval(183)) }))
        #expect(paused.timeLeft == "0:17" && paused.under == .paused("Paused 1:05") && paused.isPaused)
        let last = try #require(StretchNumbers(reading(399)))
        #expect(last.place == "8 of 8" && last.next.title == "Finish" && last.next.detail == nil)
    }

    @Test("The finish has the time held and the time in all, one skill, and asks nothing")
    func finish() {
        let page = RunFinish(reading(400) { body in
            let over = body.followStretches(to: Self.start.addingTimeInterval(900))
            #expect(over)
            body.clock.pause(at: Self.start.addingTimeInterval(400))
            body.finishPressedAt = Self.start.addingTimeInterval(400)
        })
        #expect(page.name == "Stretching" && page.figures.map(\.words) == ["6:00", "6:40"] && page.figures.map(\.caption) == ["Held", "In all"])
        #expect(page.total == "1,038" && page.skills.map(\.skill) == [.flexibility] && page.skills.first?.level == 41)
        #expect(!page.asksHowFar && page.bothTimes == nil && page.canSave)
    }

    @Test("One in which nothing was held cannot be saved")
    func nothingHeld() {
        #expect(!RunFinish(reading(4) { $0.finishPressedAt = Self.start.addingTimeInterval(4) }).canSave)
    }

    @Test("Before START it says how many holds and how long")
    func beforeStart() {
        let session = StretchSession()
        #expect(StretchCopy.sum(holds: session.holds.count, seconds: session.plannedSeconds) == "8 holds, about 7 min")
        #expect(StretchCopy.after(session.holds[1]) == "Then right side" && StretchCopy.after(nil) == "That was the last one.")
    }
}
