import Foundation
import IronroadCore
@testable import IronroadAppOrchestration
import Testing

@Suite("Random event presentation")
struct RandomEventPresentationTests {
    @Test("The permanent board remains selectable between visits without taking over achievements")
    func visitorAvailability() {
        var state = ChallengesPresentation()
        #expect(!state.hasVisitor)
        state.select(.visitor)
        #expect(state.showsVisitor)
        state.select(.achievements)
        state.updateVisitor(42)
        #expect(state.hasVisitor)
        #expect(!state.showsVisitor)
        state.select(.visitor)
        #expect(state.showsVisitor)
        state.updateVisitor(42)
        #expect(state.showsVisitor)
        state.updateVisitor(nil)
        #expect(!state.hasVisitor)
        #expect(state.showsVisitor)
    }

    @Test("A replacement visit does not inherit the previous visitor selection")
    func visitorReplacement() {
        var state = ChallengesPresentation()
        state.updateVisitor(42)
        state.select(.visitor)
        state.updateVisitor(43)
        #expect(state.visitorID == 43)
        #expect(state.selectedSection == .achievements)
    }

    @Test("A visitor who comes while the bare board is open is shown there")
    func arrivalOnTheOpenBoard() {
        var state = ChallengesPresentation()
        state.select(.visitor)
        state.updateVisitor(42)
        #expect(state.hasVisitor)
        #expect(state.showsVisitor)
    }

    @Test("A pending observation cannot reach a reward by continuing or skipping")
    func pendingProofCannotReveal() {
        for stage in RandomEventPresentationStage.allCases {
            let next = stage.next(verified: false, hasCosmetic: true)
            #expect(![.stamp, .casket, .opening, .lamp, .cosmetic, .farewell].contains(next))
        }
    }

    @Test("The guaranteed lamp precedes the optional keepsake")
    func rewardBranches() {
        #expect(RandomEventPresentationStage.casket.next(verified: true, hasCosmetic: false) == .opening)
        #expect(RandomEventPresentationStage.opening.next(verified: true, hasCosmetic: true) == .lamp)
        #expect(RandomEventPresentationStage.lamp.next(verified: true, hasCosmetic: true) == .cosmetic)
        #expect(RandomEventPresentationStage.lamp.next(verified: true, hasCosmetic: false) == .farewell)
        #expect(RandomEventPresentationStage.cosmetic.next(verified: true, hasCosmetic: true) == .farewell)
        #expect(RandomEventPresentationStage.farewell.next(verified: true, hasCosmetic: true) == .finished)
    }

    @Test("Arrival waits for a safe foreground destination")
    func defersInterruptions() {
        #expect(RandomEventPresentationPolicy.mayArrive(isActive: true, hasBlockingPresentation: false, destination: .skills))
        #expect(!RandomEventPresentationPolicy.mayArrive(isActive: false, hasBlockingPresentation: false, destination: .home))
        #expect(!RandomEventPresentationPolicy.mayArrive(isActive: true, hasBlockingPresentation: true, destination: .skills))
        for destination in [ShellDestination.settings, .friends, .adventureLog, .inventory, .wornEquipment] {
            #expect(!RandomEventPresentationPolicy.mayArrive(isActive: true, hasBlockingPresentation: false, destination: destination))
        }
    }

    @Test("Overflow stays visible while only the progress bar is capped")
    func progressDoesNotDiscardEvidence() {
        let board = RandomEventBoardProgress(bestMetres: 8_400, targetMetres: 8_000)
        #expect(board.fraction == 1)
        #expect(board.bestKilometres == "8.4")
        #expect(RandomEventBoardProgress(bestMetres: 5_200, targetMetres: 8_000).fraction == 0.65)
        #expect(RandomEventBoardProgress(bestMetres: 7_100, targetMetres: 8_000).fraction == 0.8875)
        #expect(RandomEventBoardProgress(bestMetres: -1, targetMetres: 0).fraction == 0)
    }

    @Test("Encounter copy excludes forbidden whole words and exercise names")
    func vocabulary() throws {
        let forbidden = try NSRegularExpression(pattern: "\\b(set|sets|rep|reps|session|workout|training|daily|weekly)\\b", options: .caseInsensitive)
        for text in RandomEventPresentationCopy.all {
            #expect(forbidden.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil)
        }
    }
}


extension RandomEventPresentationTests {
    @Test func eachChallengeDisplaysItsOwnCountableUnit() {
        let cases: [(RandomEventTemplateID, Int, Int, Int, String)] = [
            (.distanceOuting, 8_500, 8_000, 0, "8.5 / 8 km"),
            (.pacedDistance, 7_500, 10_000, 0, "7.5 / 10 km"),
            (.mindfulSitting, 12, 20, 0, "12 / 20 minutes"),
            (.conditioningOuting, 10, 30, 0, "10 / 30 minutes"),
            (.flexibilityOuting, 5, 15, 0, "5 / 15 minutes"),
            (.effortsOnSkill, 3, 5, 0, "3 / 5 efforts"),
            (.effortsAcrossGroup, 2, 3, 0, "2 / 3 efforts"),
            (.coreHold, 40, 60, 0, "40 / 60 seconds"),
            (.strengthGoal, 575, 800, 5, "57.5 / 80 kg · 5 times")
        ]
        for (template, progress, target, repetitions, expected) in cases {
            let display = RandomEventChallengeProgress(templateID: template, progress: progress,
                target: target, repetitions: repetitions)
            #expect(display.label == expected)
            #expect(display.fraction == min(1, Double(progress) / Double(target)))
        }
        let unknown = RandomEventChallengeProgress(templateID: .strengthGoal, progress: nil, target: 800)
        #expect(unknown.label == "Progress not yet recorded")
        #expect(unknown.fraction == 0)
        let invalid = RandomEventChallengeProgress(templateID: .effortsOnSkill, progress: -10, target: 0)
        #expect(invalid.fraction == 0)
    }

    @Test func oldOrAcknowledgedDeparturesCannotReplayAndReceiptRetentionIsBounded() {
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        func visit(departsAt: Date, completed: Bool = false) -> RandomEventPayload {
            .init(id: 42, visitorID: .quarryman, templateID: .effortsOnSkill,
                params: .init(skill: .chest, target: 5), conditionText: "Make five efforts",
                pitch: .atLevel, targetLevel: 20, lampGrade: .lesser, cosmeticAlreadyOwned: false,
                arrivedAt: instant.addingTimeInterval(-1_000), departsAt: departsAt,
                completedAt: completed ? instant : nil, reward: [], rewardWorkoutID: nil)
        }
        let departure = instant.addingTimeInterval(-100)
        #expect(RandomEventFarewellPolicy.shouldPresent(visit(departsAt: departure), at: instant, seen: [:]))
        #expect(!RandomEventFarewellPolicy.shouldPresent(visit(departsAt: departure), at: instant, seen: ["42": departure]))
        #expect(!RandomEventFarewellPolicy.shouldPresent(visit(departsAt: departure, completed: true), at: instant, seen: [:]))
        #expect(!RandomEventFarewellPolicy.shouldPresent(visit(departsAt: instant.addingTimeInterval(1)), at: instant, seen: [:]))
        #expect(!RandomEventFarewellPolicy.shouldPresent(visit(departsAt: instant.addingTimeInterval(-604_801)), at: instant, seen: [:]))
        var receipts = Dictionary(uniqueKeysWithValues: (1...100).map { (String($0), instant.addingTimeInterval(Double($0 - 101))) })
        receipts["101"] = instant.addingTimeInterval(20)
        receipts["102"] = instant.addingTimeInterval(-604_801)
        let kept = RandomEventFarewellPolicy.retained(receipts, at: instant)
        #expect(kept.count == 64)
        #expect(kept["1"] == nil)
        #expect(kept["100"] != nil)
        #expect(kept["101"] == nil)
        #expect(kept["102"] == nil)
    }
}

/// The server's record of ended visits, as the board shows it.
extension RandomEventPresentationTests {
    @Test func theBoardShowsTheServersRecordAndCountsNothingItself() throws {
        let page = RandomEventRecordPage(try APIJSONCoding.decode([RandomEventVisitorRecord].self, from: Data("""
            [{"visitorID": "roadwarden", "met": 2, "failed": 3, "visits": [
                {"id": 41, "visitorID": "roadwarden", "isMet": false, "templateID": "paced_distance", "conditionText": "Cover 5 km", "reached": 5200,
                 "reachedMinutes": 31, "lampGrade": 2, "arrivedAt": "2026-12-01T10:00:00Z", "endedAt": "2026-12-15T10:00:00Z",
                 "params": {"skill": "endurance", "skills": [], "target": 5000, "limitMinutes": 25, "reps": 0}},
                {"id": 12, "visitorID": "roadwarden", "isMet": false, "templateID": "distance_outing", "conditionText": "Cover 5 km",
                 "lampGrade": 0, "arrivedAt": "2026-10-01T10:00:00Z", "endedAt": "2026-10-15T10:00:00Z",
                 "params": {"skill": "endurance", "skills": [], "target": 5000, "limitMinutes": 0, "reps": 0}}]},
             {"visitorID": "ironbelly", "met": 0, "failed": 1, "visits": [
                {"id": 30, "visitorID": "ironbelly", "isMet": false, "templateID": "core_hold", "conditionText": "Hold for a minute", "reached": 0,
                 "lampGrade": 1, "arrivedAt": "2026-11-01T10:00:00Z", "endedAt": "2026-11-15T10:00:00Z",
                 "params": {"skill": "core", "skills": [], "target": 60, "limitMinutes": 0, "reps": 0}}]}]
            """.utf8)))
        #expect(page.tallies.map(\.words) == ["Met 2 of 5", "Met 0 of 1"])
        #expect(page.tallies.first?.line == "Your record: met 2 of 5")
        #expect(page.visits.map(\.id) == [41, 30, 12])
        // Too slow is told in minutes, nothing done is a nought, and what nobody knows has no figure.
        #expect(page.visits.map(\.howFar) == ["31 / 25 minutes", "0 / 60 seconds", nil])
        #expect(page.visits.allSatisfy { $0.mark == "Failed" })
        #expect(RandomEventRecordPage([RandomEventVisitorRecord]()).isEmpty)
    }
}

/// The Watch's one notice of the visitor who is here.
extension RandomEventPresentationTests {
    @Test func theWatchSaysWhoIsHereOrThatARewardWaits() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func visit(_ visitorID: RandomEventVisitorID, progress: Int? = nil, finished: Double? = nil, seen: Bool = false) -> RandomEventPayload {
            .init(id: 7, visitorID: visitorID, templateID: visitorID == .quarryman ? .effortsOnSkill : .distanceOuting,
                params: .init(skill: .endurance, target: 5), conditionText: "What they ask", pitch: .atLevel, targetLevel: 20,
                lampGrade: .standard, cosmeticAlreadyOwned: false, arrivedAt: now.addingTimeInterval(-86_400),
                departsAt: now.addingTimeInterval(2.5 * 86_400), completedAt: finished.map { now.addingTimeInterval(-$0) },
                reward: [.init(itemID: "lamp_standard", quantity: 1)], rewardWorkoutID: finished == nil ? nil : "w",
                progress: progress, seenAt: seen ? now : nil)
        }
        func glance(_ active: RandomEventPayload?, _ completed: [RandomEventPayload] = [], departed: [RandomEventPayload] = [],
                    roadwarden: Bool = true, at instant: Date? = nil) -> RandomEventGlance? {
            RandomEventGlance(.init(enabled: roadwarden, active: active, completed: completed, departed: departed,
                                    liftingEnabled: true), at: instant ?? now)
        }
        let here = glance(visit(.roadwarden))
        #expect(here?.name == "The Roadwarden" && here?.words == "What they ask" && here?.status == "Leaves in 3 days")
        // The iPhone keeps his count, so the Watch claims none.
        #expect(here?.progress == nil && here?.lamp == "lamp_standard")
        #expect(glance(visit(.quarryman, progress: 3))?.progress?.label == "3 / 5 efforts")
        #expect(glance(visit(.roadwarden), roadwarden: false) == nil)

        // One who left unmet: failed, how far it got, and what it cost. Then it is old news.
        let later = now.addingTimeInterval(3 * 86_400)
        let failed = glance(nil, departed: [visit(.quarryman, progress: 3)], at: later)
        #expect(failed?.name == "The Drystone Waller" && failed?.words == "Challenge failed")
        #expect(failed?.progress?.label == "3 / 5 efforts" && failed?.lamp == nil)
        #expect(failed?.status == "You lost: \(ItemCatalog.name(of: "lamp_standard"))")
        #expect(glance(visit(.roadwarden), at: later)?.words == "Challenge failed")
        #expect(glance(nil, departed: [visit(.quarryman, seen: true)], at: later) == nil)
        #expect(glance(nil, departed: [visit(.quarryman)], at: now.addingTimeInterval(6 * 86_400)) == nil)
        #expect(glance(visit(.quarryman, progress: 1), departed: [visit(.quarryman)])?.words == "What they ask")
        #expect(glance(nil) == nil)

        #expect(glance(nil, [visit(.stoker, finished: 3_600)])?.words == "Your reward awaits.")
        #expect(glance(nil, [visit(.stoker, finished: 3_600, seen: true)]) == nil)
        #expect(glance(nil, [visit(.stoker, finished: 4 * 86_400)]) == nil)
    }
}

extension RandomEventPresentationTests {
    @Test func theWatchAndRecordKeepTheNamedRivalAndServerResult() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var race = RookVisit(name: "Pip", race: .init(kind: .walking, metres: 500, seconds: 300))
        race.record(.init(kind: .walking, metres: 510, seconds: 301))
        func visit(_ rival: RookVisit, won: Bool = false) -> RandomEventPayload {
            .init(id: 7, visitorID: .rook, templateID: .rookMatch,
                  params: .init(target: rival.target), conditionText: rival.task,
                  pitch: .atLevel, targetLevel: 1, lampGrade: .standard, cosmeticAlreadyOwned: false,
                  arrivedAt: now.addingTimeInterval(-3600), departsAt: now.addingTimeInterval(3600),
                  completedAt: won ? now : nil, reward: [.init(itemID: "lamp_standard", quantity: 1)],
                  rewardWorkoutID: won ? "race" : nil, progress: rival.progress, rook: rival)
        }
        let active = RandomEventsPayload(enabled: true, active: visit(race), completed: [])
        let glance = try #require(RandomEventGlance(active, at: now))
        #expect(glance.name == "Pip")
        #expect(glance.words.contains(race.task))
        // Distance alone cannot make a race look won.
        #expect(glance.progress == nil && glance.rook?.resultLine == race.resultLine)
        #expect(glance.status.contains("Try again"))
        let later = now.addingTimeInterval(3700)
        let missed = try #require(RandomEventGlance(active, at: later))
        #expect(missed.status.contains(RandomEventPresentationCopy.missedLamp(.standard)))
        #expect(missed.status.contains(race.farewellLine))
        #expect(missed.lamp == nil)
        let past = try #require(RandomEventPastVisit(visit(race), at: later))
        let page = RandomEventRecordPage(RandomEventVisitorRecord.all(in: [past]))
        #expect(page.tallies.first?.name == "Pip")
        #expect(page.visits.first?.name == "Pip")
        #expect(page.visits.first?.howFar?.contains(race.resultLine) == true)

        race.record(.init(kind: .walking, metres: 510, seconds: 290))
        let won = RandomEventsPayload(enabled: false, active: nil, completed: [visit(race, won: true)])
        let reward = try #require(RandomEventGlance(won, at: now))
        #expect(reward.words.contains(race.winLine))
        #expect(reward.lamp == "lamp_standard" && reward.status == RandomEventPresentationCopy.casketOnPhone)
        let inn = RookVisit(name: "Pip", templateID: "bench", lift: "Bench press", rounds: (1...3).map { _ in
            .init(kilograms: 60, reps: 5, roll: 3, sides: 10, xp: 100)
        }, usual: 310, callback: "I scored 300 XP.")
        let offer = RandomEventsPayload(enabled: false, active: visit(inn), completed: [], liftingEnabled: true)
        let reply = try #require(RandomEventGlance(offer, at: now))
        #expect(reply.status.contains(RandomEventPresentationCopy.replyOnPhone))
        #expect(reply.status.contains(inn.stretchText))
    }
}
