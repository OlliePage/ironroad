import Foundation
import Testing
@testable import IronroadCore

@Suite("Why a session paid more")
struct SessionBonusTests {
    private let end = Date(timeIntervalSince1970: 1_800_060_000)
    private let weekend = BonusWeekend(startsAt: Date(timeIntervalSince1970: 1_800_057_600))
    private let comeback = Comeback(gapStartedAt: Date(timeIntervalSince1970: 1_799_000_000))

    private func outcome(_ weekend: BonusWeekend?, _ comeback: Comeback?) -> WorkoutOutcomePayload {
        WorkoutOutcomePayload(
            id: "evt_0123456789abcdef0123456789abcdef", source: .hevy, sourceWorkoutID: "w", workoutID: "w",
            workoutTitle: "Workout", occurredAt: end, finalizedAt: end,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: 0, totalLevelBefore: Skill.allCases.count, totalLevelAfter: Skill.allCases.count, skillAwards: [], reward: nil,
            presentation: .init(
                contentVersion: 1, category: .workoutSummary, categoryIdentifier: .workoutSummary, title: "Workout scored",
                body: "+0 XP from Workout.", iconToken: .adventureLog, actionIdentifier: .viewWorkout, actionTitle: "View workout",
                route: .workoutOutcome),
            seenAt: nil, bonusWeekend: weekend, comeback: comeback)
    }

    private func summary(_ weekend: BonusWeekend?, _ comeback: Comeback?) -> WorkoutSummaryPayload {
        WorkoutSummaryPayload(id: "w", title: "Workout", startedAt: nil, endedAt: end, exerciseCount: 1, attributions: [],
                              detailsAvailable: true, bonusWeekend: weekend, comeback: comeback)
    }

    private func detail(_ weekend: BonusWeekend?, _ comeback: Comeback?, activity: ActivityReceiptPayload? = nil,
                        activities: [ActivityReceiptPayload]? = nil) -> WorkoutDetailPayload {
        WorkoutDetailPayload(id: "w", title: "Workout", startedAt: nil, endedAt: end, attributions: [], exercises: [],
                             detailsAvailable: true, detailMessage: nil, bonusWeekend: weekend, comeback: comeback,
                             activity: activity, activities: activities)
    }

    private func receipt(_ weekend: BonusWeekend?, _ comeback: Comeback?) -> ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: "activity-health-a", activity: .cycling, title: "Cycling", method: .performanceDistance, explanation: "",
            evidenceLabel: "Measured", speedFactor: nil, credited: [], sources: [], sourcesLine: "", revisions: [], question: nil,
            settled: true, finds: [], bonusWeekend: weekend, comeback: comeback)
    }

    @Test("A result, a Log entry, a workout's page and a receipt name the same bonuses, the weekend first", arguments: [
        (false, false, []), (true, false, ["Bonus weekend, 1.5× XP"]), (false, true, ["Comeback bonus, 2× XP"]),
        (true, true, ["Bonus weekend, 1.5× XP", "Comeback bonus, 2× XP"])
    ] as [(Bool, Bool, [String])])
    func everyPayloadNamesThemInOneOrder(hasWeekend: Bool, hasComeback: Bool, lines: [String]) {
        let weekend = hasWeekend ? weekend : nil, comeback = hasComeback ? comeback : nil
        let screens = [outcome(weekend, comeback).bonuses, summary(weekend, comeback).bonuses, detail(weekend, comeback).bonuses,
                       receipt(weekend, comeback).bonuses]
        for bonuses in screens { #expect(bonuses.map { "\($0.name), \($0.figure)" } == lines) }
    }

    /// The receipt further down the same page names them.
    @Test("An activity with a page of its own names each bonus once, and a row inside a workout names its own")
    func anActivitysPageLeavesThemToItsReceipt() {
        let ride = detail(weekend, comeback, activity: receipt(weekend, comeback))
        #expect(ride.bonuses.isEmpty)
        #expect(ride.activity?.bonuses.map(\.kind) == [.weekend, .comeback])
        // A Watch recording that came first took the gap, so the workout
        // around it was not doubled.
        let gym = detail(weekend, nil, activities: [receipt(weekend, comeback)])
        #expect(gym.bonuses.map(\.kind) == [.weekend])
        #expect(gym.activities?.map { $0.bonuses.map(\.kind) } == [[.weekend, .comeback]])
    }

    @Test("A comeback says what that session was paid, not what one pays now")
    func theComebacksFigureIsItsOwn() {
        let paid = Comeback(gapStartedAt: end, multiplier: 2.5)
        #expect(SessionBonus.earned(weekend: nil, comeback: paid).map(\.figure) == ["2.5× XP"])
    }

    /// Installed apps refuse a result that holds a key they do not know.
    @Test("The lines are worked out on the phone and never sent")
    func noPayloadCarriesTheLines() throws {
        let payloads: [any Encodable] = [outcome(weekend, comeback), summary(weekend, comeback), detail(weekend, comeback), receipt(weekend, comeback)]
        for payload in payloads {
            let sent = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any])
            #expect(sent["comeback"] != nil && sent["bonusWeekend"] != nil)
            #expect(sent["bonuses"] == nil)
        }
    }

    @Test("Every word of them is held to the app's display rules")
    func theirWordsAreRegistered() {
        let registered = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "sessionBonuses" }.map(\.text)
        #expect(registered == ["Bonus weekend", "1.5× XP", "Comeback bonus", "2× XP", "Includes a comeback bonus, 2× XP."])
        #expect(SessionBonus.Kind.allCases.allSatisfy { registered.contains($0.name) })
    }
}
