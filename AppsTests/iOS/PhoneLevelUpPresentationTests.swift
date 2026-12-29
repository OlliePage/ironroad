import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneLevelUpPresentationTests: XCTestCase {
    /// Since 14 September a raised-level receipt opens complete: no paged
    /// parchment dialog and no level-count headline. Since 10 October it has
    /// no Power tile either. The congratulations are the separate banners
    /// and notification rows.
    func testSingleSkillReceiptOpensCompleteWithoutParchmentOrSummary() async throws {
        let outcome = try phoneLevelUpFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        let text = try renderedText(host, name: "level-up-single-skill-receipt")
        XCTAssertFalse(text.contains("tap here to continue") || text.contains("congratulations"), text)
        XCTAssertFalse(text.contains("level up!") || text.contains("stored workout result"),
                       "A raised-level receipt has no summary card: \(text)")
        XCTAssertTrue(text.contains("workout xp by skill"), text)
        XCTAssertFalse(text.contains("power level"), text)
        XCTAssertTrue(text.contains("workout details"), text)
        XCTAssertNotNil(text.range(of: "[vy]iew levels", options: .regularExpression), text)
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    func testMultipleSkillsReceiptShowsEveryFactImmediatelyWithoutPaging() async throws {
        try ReleaseCheck.leavesOut("reads the words of a workout's result")
        let outcome = try phoneLevelUpFixture(multiple: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        await api.holdNextSeen()
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, xpBySkillExpandedInitially: true))
        defer { host.close(); Task { await api.releaseSeen() } }
        await api.waitForSeenRequest()
        try await Task.sleep(for: .milliseconds(200))
        let facts = try renderedText(host, name: "level-up-multi-skill-receipt")
        XCTAssertFalse(facts.contains("1 of 2") || facts.contains("tap here to continue"), facts)
        XCTAssertFalse(facts.contains("levels gained") || facts.contains("skip"), facts)
        XCTAssertTrue(facts.contains("workout xp by skill"), facts)
        XCTAssertTrue(facts.contains("+276 xp") && facts.contains("+83 xp"), facts)
        XCTAssertTrue(facts.contains("workout details"), facts)
        XCTAssertFalse(facts.contains("power level"), facts)
        XCTAssertNotNil(facts.range(of: "[vy]iew levels", options: .regularExpression), facts)
        await api.releaseSeen()
    }

    /// Ollie, 10 Oct 2026: the result opens on the level-up cards. Power's
    /// change is announced by its own banner and notification row, never by
    /// a tile on the result.
    func testResultShowsTheLevelCardWithoutAPowerTile() async throws {
        try ReleaseCheck.leavesOut("reads the words of a workout's result")
        // Chest alone to level 60 lifts Power from 1 to 7.
        let outcome = try phoneLevelUpFixture(chestLevel: 60)
        XCTAssertEqual(outcome.progression?.fitnessLevelChange, WorkoutOutcomeFitnessLevelChange(before: 1, after: 7))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        let text = try renderedText(host, name: "level-up-no-power-tile")
            .replacingOccurrences(of: "\\s*→\\s*", with: " → ", options: .regularExpression)
        XCTAssertTrue(text.contains("chest") && text.contains("1 → 60"), text)
        XCTAssertFalse(text.contains("power level") || text.contains("1 → 7"), text)
        XCTAssertFalse(text.contains("congratulations"), text)
    }

    func testSignedCurrentStatsShowTheIncreasingSkillWithoutACelebrationPage() async throws {
        try ReleaseCheck.leavesOut("reads the words of a workout's result")
        let outcome = try phoneProgressionOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        let text = try renderedText(host, name: "signed-current-stats-receipt")
            .replacingOccurrences(of: "\\s*→\\s*", with: " → ", options: .regularExpression)
        XCTAssertFalse(text.contains("congratulations") || text.contains("tap here to continue"), text)
        XCTAssertTrue(text.contains("workout details"), text)
        XCTAssertTrue(text.contains("triceps") && text.contains("+2 levels"), text)
    }

    func testNonLevelWorkoutKeepsItsTimedFactsWithoutParchment() async throws {
        try ReleaseCheck.leavesOut("waits for a result's facts to come one by one")
        let outcome = try phoneLevelUpFixture(noLevel: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(150))
        let initial = try renderedText(host, name: "no-level-initial-timed-reveal")
        XCTAssertTrue(initial.contains("workout complete!") && initial.contains("skip"), initial)
        XCTAssertFalse(initial.contains("congratulations") || initial.contains("tap here to continue"), initial)
        try await Task.sleep(for: .milliseconds(2200))
        let final = try renderedText(host, name: "no-level-completed-timed-reveal")
        XCTAssertTrue(final.contains("workout xp by skill") && final.contains("view workout"), final)
        XCTAssertTrue(final.contains("+10 xp"), "With no level-ups the XP list starts open: \(final)")
        XCTAssertFalse(final.contains("skip") || final.contains("congratulations"), final)
    }
    private func renderedText(_ host: WorkoutViewHost, name: String) throws -> String {
        // Narrow OCR confusables in this bitmap font; exact production words
        // are separately asserted by PhoneLevelUpSequenceTests.
        try host.renderedText(test: self, name: name)
            .replacingOccurrences(of: "w'orkout", with: "workout")
            .replacingOccurrences(of: "adyanced", with: "advanced")
            .replacingOccurrences(of: "leyel", with: "level")
            .replacingOccurrences(of: "\u{0440}", with: "p")
    }
}

// Controlled current-v2 receipts, with explicit known level thresholds. These
// fixtures do not stand in for the configured real-workout acceptance.
func phoneLevelUpFixture(multiple: Bool = false, noLevel: Bool = false,
                         id: String = phoneEventID(201), chestLevel: Int? = nil, petWins: [Skill] = []) throws -> WorkoutOutcomePayload {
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
        seenAt: nil, progression: .init(asOf: date, skills: rows), petWins: petWins).validated()
}

/// Deterministic inbox receipts with recorded transitions, including jumps.
func phoneInboxTileFixture(_ levels: [Skill: (Int, Int)], id: String = phoneEventID(901),
                          legacy: Bool = false, validates: Bool = true) throws -> WorkoutOutcomePayload {
    let base = try phoneLevelUpFixture(id: id)
    let rows = Skill.allCases.map { skill in
        let (before, after) = levels[skill] ?? (1, 1)
        return WorkoutOutcomeSkillProgression(skill: skill,
            totalXPBefore: Double(LevelCurve.xp(forLevel: before)),
            totalXPAfter: Double(LevelCurve.xp(forLevel: after)), levelBefore: before, levelAfter: after)
    }
    let awards = rows.filter { $0.totalXPAfter > $0.totalXPBefore }.map {
        WorkoutOutcomeSkillAward(skill: $0.skill, xpAwarded: $0.totalXPAfter - $0.totalXPBefore,
            totalXPBefore: $0.totalXPBefore, totalXPAfter: $0.totalXPAfter,
            levelBefore: $0.levelBefore, levelAfter: $0.levelAfter)
    }
    let result = WorkoutOutcomePayload(schemaVersion: legacy ? 1 : 2, id: id, source: base.source,
        sourceWorkoutID: base.sourceWorkoutID, workoutID: base.workoutID, workoutTitle: base.workoutTitle,
        occurredAt: base.occurredAt, finalizedAt: base.finalizedAt, energyXP: base.energyXP,
        totalXP: awards.reduce(0) { $0 + $1.xpAwarded },
        totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore },
        totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter }, skillAwards: awards, reward: nil,
        presentation: base.presentation, seenAt: nil,
        progression: legacy ? nil : .init(asOf: base.finalizedAt, skills: rows))
    return validates ? try result.validated() : result
}
