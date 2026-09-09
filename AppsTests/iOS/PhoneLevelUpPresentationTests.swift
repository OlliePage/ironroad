import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneLevelUpPresentationTests: XCTestCase {
    func testSingleSkillStartsWithParchmentCongratulations() async throws {
        let outcome = try phoneLevelUpFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        let text = try renderedText(host, name: "osrs-single-skill-intro")
        // Vision reads this bundled pixel font's v as y on some simulator
        // scales. The pure model test pins the exact production copy.
        XCTAssertNotNil(text.range(of: "congratulations, you just ad[vy]anced a chest level\\.", options: .regularExpression), text)
        XCTAssertTrue(text.contains("your chest level is now 2."), text)
        XCTAssertTrue(text.contains("tap here to continue"), text)
        XCTAssertFalse(text.contains("workout xp by skill"), text)
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    func testMultipleSkillsContinueToRecordedFactsWithReceiptHeld() async throws {
        let outcome = try phoneLevelUpFixture(multiple: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        await api.holdNextSeen()
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: false,
            levelUpSequence: sequence))
        defer { host.close(); Task { await api.releaseSeen() } }
        await api.waitForSeenRequest()
        try await Task.sleep(for: .milliseconds(200))
        let first = try renderedText(host, name: "osrs-multi-skill-first-page")
        XCTAssertNotNil(first.range(of: "ad[vy]anced a chest level\\.", options: .regularExpression), first)
        XCTAssertTrue(first.contains("your chest level is now 4."), first)
        XCTAssertTrue(first.contains("1 of 2"), first)
        XCTAssertFalse(first.contains("workout xp by skill"), first)

        sequence.advance(try XCTUnwrap(sequence.currentPage))
        try await Task.sleep(for: .milliseconds(150))
        let second = try renderedText(host, name: "osrs-multi-skill-second-page")
        XCTAssertNotNil(second.range(of: "ad[vy]anced a triceps level\\.", options: .regularExpression), second)
        XCTAssertTrue(second.contains("your triceps level is now 2."), second)
        XCTAssertTrue(second.contains("2 of 2"), second)
        sequence.advance(try XCTUnwrap(sequence.currentPage))
        try await Task.sleep(for: .milliseconds(150))
        let facts = try renderedText(host, name: "osrs-multi-skill-recorded-details")
        XCTAssertTrue(facts.contains("workout xp by skill"), facts)
        XCTAssertTrue(facts.contains("+276 xp") && facts.contains("+83 xp"), facts)
        XCTAssertTrue(facts.contains("stats at this update"), facts)
        XCTAssertNotNil(facts.range(of: "[vy]iew levels", options: .regularExpression), facts)
        XCTAssertFalse(facts.contains("tap here to continue"), facts)
        await api.releaseSeen()
    }

    func testReduceMotionSkipOpensAllFactsImmediately() async throws {
        let outcome = try phoneLevelUpFixture(multiple: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true,
            levelUpSequence: sequence))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        let intro = try renderedText(host, name: "osrs-reduce-motion-intro")
        XCTAssertTrue(intro.contains("skip") && intro.contains("tap here to continue"), intro)
        sequence.skip(try XCTUnwrap(sequence.currentPage))
        try await Task.sleep(for: .milliseconds(150))
        let facts = try renderedText(host, name: "osrs-reduce-motion-after-skip")
        XCTAssertTrue(facts.contains("workout xp by skill"), facts)
        XCTAssertFalse(facts.contains("skip") || facts.contains("tap here to continue"), facts)
    }

    func testSignedCurrentStatsCelebrateOnlyTheIncreasingSkill() async throws {
        let outcome = try phoneProgressionOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        let text = try renderedText(host, name: "osrs-signed-current-level-increase-only")
        XCTAssertNotNil(text.range(of: "ad[vy]anced a triceps level\\.", options: .regularExpression), text)
        XCTAssertTrue(text.contains("your triceps level is now 3."), text)
        XCTAssertFalse(text.contains("chest") || text.contains("+25"), text)
    }

    func testNonLevelWorkoutKeepsItsTimedFactsWithoutParchment() async throws {
        let outcome = try phoneLevelUpFixture(noLevel: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: false))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(150))
        let initial = try renderedText(host, name: "no-level-initial-timed-reveal")
        XCTAssertTrue(initial.contains("workout complete!") && initial.contains("skip"), initial)
        XCTAssertFalse(initial.contains("congratulations") || initial.contains("tap here to continue"), initial)
        try await Task.sleep(for: .milliseconds(2200))
        let final = try renderedText(host, name: "no-level-completed-timed-reveal")
        XCTAssertTrue(final.contains("+10 xp") && final.contains("view workout"), final)
        XCTAssertFalse(final.contains("skip") || final.contains("congratulations"), final)
    }
    private func renderedText(_ host: WorkoutViewHost, name: String) throws -> String {
        // Narrow OCR confusables in this bitmap font; exact production words
        // are separately asserted by PhoneLevelUpSequenceTests.
        try host.renderedText(test: self, name: name)
            .replacingOccurrences(of: "adyanced", with: "advanced")
            .replacingOccurrences(of: "leyel", with: "level")
            .replacingOccurrences(of: "\u{0440}", with: "p")
    }
}

// Controlled current-v2 receipts, with explicit known level thresholds. These
// fixtures do not stand in for the configured real-workout acceptance.
func phoneLevelUpFixture(multiple: Bool = false, noLevel: Bool = false,
                         id: String = phoneEventID(201), chestLevel: Int? = nil) throws -> WorkoutOutcomePayload {
    let date = Date(timeIntervalSince1970: 1_788_954_000)
    let finalChestLevel = chestLevel ?? (noLevel ? 1 : multiple ? 4 : 2)
    let rows = Skill.allCases.map { skill in
        WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: 0,
            totalXPAfter: skill == .chest ? Double(noLevel ? 10 : LevelCurve.xp(forLevel: finalChestLevel)) : (multiple && skill == .triceps ? 83 : 0),
            levelBefore: 1, levelAfter: skill == .chest ? finalChestLevel : (multiple && skill == .triceps ? 2 : 1))
    }
    let awards = rows.filter { $0.totalXPAfter > 0 }.map {
        WorkoutOutcomeSkillAward(skill: $0.skill, xpAwarded: $0.totalXPAfter,
            totalXPBefore: $0.totalXPBefore, totalXPAfter: $0.totalXPAfter,
            levelBefore: $0.levelBefore, levelAfter: $0.levelAfter)
    }
    return try WorkoutOutcomePayload(schemaVersion: 2, id: id, source: .hevy,
        sourceWorkoutID: "level-up-fixture", workoutID: "level-up-fixture", workoutTitle: "Bench Day",
        occurredAt: date.addingTimeInterval(-100), finalizedAt: date,
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: awards.reduce(0) { $0 + $1.xpAwarded }, totalLevelBefore: 15,
        totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter }, skillAwards: awards, reward: nil,
        presentation: .init(contentVersion: 1, category: noLevel ? .workoutSummary : .levelUp,
            categoryIdentifier: noLevel ? .workoutSummary : .levelUp,
            title: noLevel ? "Workout complete!" : multiple ? "4 levels gained!" : "Level up!", body: "Stored workout result.",
            iconToken: .skill(.chest), actionIdentifier: noLevel ? .viewWorkout : .viewLevels,
            actionTitle: noLevel ? "View workout" : "View levels", route: .workoutOutcome),
        seenAt: nil, progression: .init(asOf: date, skills: rows)).validated()
}

/// Drives the same guarded state transition as the visible Continue action,
/// after mounting. The configured UI test separately presses the real button.
@MainActor
func finishPhoneLevelUpIntro(_ sequence: PhoneLevelUpSequence) {
    while let page = sequence.currentPage { sequence.advance(page) }
}
