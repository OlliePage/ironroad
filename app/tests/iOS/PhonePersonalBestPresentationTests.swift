import IronroadCore
import SwiftUI
import UIKit
import XCTest
@testable import Ironroad

@MainActor
final class PhonePersonalBestPresentationTests: XCTestCase {
    private static let key = "personal-best-test-history"
    private static var best: WorkoutNewBestPayload {
        .init(key: "bench", name: "Bench press", skill: .chest, templateID: "bench",
              exerciseIndex: 0, setIndex: 0, weightKilograms: 100, repetitions: 5,
              previousEstimatedOneRepMaxKilograms: 110, estimatedOneRepMaxKilograms: 116.7)
    }
    private static var exercise: WorkoutExercisePayload {
        .init(index: 0, title: "Bench press", templateID: "bench", sets: [
            .init(index: 0, type: "normal", weightKilograms: 100, repetitions: 5,
                  distanceMetres: nil, durationSeconds: nil, rpe: nil,
                  attributions: [.init(skill: .chest, xp: 120)], isScored: true, message: nil)])
    }
    private static func detail(best: Bool) -> WorkoutDetailPayload {
        var value = WorkoutDetailPayload(id: "same-workout", title: "Bench day", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 1_800_000_000), attributions: [.init(skill: .chest, xp: 120)],
            exercises: [exercise], detailsAvailable: true, detailMessage: nil)
        value.newBests = best ? [Self.best] : nil
        return value
    }
    private static func summary(best: Bool) -> WorkoutSummaryPayload {
        var value = WorkoutSummaryPayload(id: "same-workout", title: "Bench day", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 1_800_000_000), exerciseCount: 1,
            attributions: [.init(skill: .chest, xp: 120)], detailsAvailable: true)
        value.hasNewBest = best
        return value
    }
    private func isolatedDefaults() throws -> (UserDefaults, String) {
        let name = "rosette-tests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return (defaults, name)
    }
    private func hasClaim(_ defaults: UserDefaults, account: String = "account-a") throws -> Bool {
        guard let data = defaults.data(forKey: Self.key) else { return false }
        var history = try JSONDecoder().decode(PersonalBestSheenHistory.self, from: data)
        return !history.claim(workoutID: "same-workout", hasNewBest: true, accountScope: account)
    }

    func testApprovedAssetAndStrictExerciseEvidence() throws {
        XCTAssertTrue(PhoneNewBestPresentation.approvedArtworkAvailable)
        let image = try XCTUnwrap(UIImage(named: "PersonalBestRosette"))
        XCTAssertEqual(image.cgImage?.width, 1254)
        XCTAssertEqual(image.cgImage?.height, 1254)
        XCTAssertEqual(PhoneNewBestPresentation.evidence(in: Self.detail(best: true), for: Self.exercise), Self.best)
        XCTAssertNil(PhoneNewBestPresentation.evidence(in: Self.detail(best: false), for: Self.exercise))
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.best)) as? [String: Any])
        for (field, value) in [("ruleVersion", 99), ("provenance", "partial"), ("exerciseIndex", 1),
                               ("setIndex", 99), ("templateID", "another-template"),
                               ("previousEstimatedOneRepMaxKilograms", 116.7), ("weightKilograms", 99)] as [(String, Any)] {
            var invalidFields = fields; invalidFields[field] = value
            let invalid = try JSONDecoder().decode(WorkoutNewBestPayload.self,
                from: JSONSerialization.data(withJSONObject: invalidFields))
            var detail = Self.detail(best: true); detail.newBests = [invalid]
            XCTAssertNil(PhoneNewBestPresentation.evidence(in: detail, for: Self.exercise), field)
        }
        fields.removeAll()
        XCTAssertEqual(Self.detail(best: true).totalXP, Self.detail(best: false).totalXP)
    }

    func testSheenStorePersistsOncePerAccountAndIgnoresNonBests() throws {
        let (defaults, _) = try isolatedDefaults()
        let first = PhonePersonalBestSheenStore(defaults: defaults, key: Self.key)
        XCTAssertFalse(first.claim(workoutID: "same-workout", hasNewBest: false, accountScope: "account-a"))
        XCTAssertFalse(first.claim(workoutID: "same-workout", hasNewBest: true, accountScope: ""))
        XCTAssertTrue(first.claim(workoutID: "same-workout", hasNewBest: true, accountScope: "account-a"))
        let restarted = PhonePersonalBestSheenStore(defaults: defaults, key: Self.key)
        XCTAssertFalse(restarted.claim(workoutID: "same-workout", hasNewBest: true, accountScope: "account-a"))
        XCTAssertTrue(restarted.claim(workoutID: "same-workout", hasNewBest: true, accountScope: "account-b"))
        XCTAssertTrue(try hasClaim(defaults))
        XCTAssertTrue(try hasClaim(defaults, account: "account-b"))
    }

    func testSheenStoreNeverWritesBackAPlayerWhoWasCleared() throws {
        let (defaults, name) = try isolatedDefaults()
        let store = PhonePersonalBestSheenStore(defaults: defaults, key: Self.key)
        XCTAssertTrue(store.claim(workoutID: "same-workout", hasNewBest: true, accountScope: "account-a"))
        let nowhere = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        XCTAssertTrue(PlayerTraces(folder: nowhere, defaults: defaults).clear("account-a"))
        XCTAssertTrue(store.claim(workoutID: "same-workout", hasNewBest: true, accountScope: "account-b"))
        XCTAssertFalse(try hasClaim(defaults))
        XCTAssertTrue(try hasClaim(defaults, account: "account-b"))
    }

    func testSheenTaskIdentityIncludesEvidenceAndAccount() {
        let before = PhonePersonalBestSheen(workoutID: "same-workout", hasNewBest: false, accountScope: "a")
        let arrived = PhonePersonalBestSheen(workoutID: "same-workout", hasNewBest: true, accountScope: "a")
        let switched = PhonePersonalBestSheen(workoutID: "same-workout", hasNewBest: true, accountScope: "b")
        XCTAssertNotEqual(before.taskIdentity, arrived.taskIdentity)
        XCTAssertNotEqual(arrived.taskIdentity, switched.taskIdentity)
    }

    func testDetailClearsAndRejectsLateOldAccountRosette() async throws {
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        let old = ControlledWorkoutRead(Self.detail(best: true))
        let current = ControlledWorkoutRead(Self.detail(best: false))
        let model = PhoneWorkoutDetailViewModel(workoutID: "same-workout", settings: fixture.settings,
            request: { _, key, _ in try await (key == "account-a" ? old : current).read() })
        await model.refresh()
        XCTAssertEqual(model.detail?.newBests, [Self.best])
        await old.holdNext()
        let late = Task { await model.refresh() }
        addTeardownBlock { late.cancel(); await old.releaseAll(); await late.value }
        try await old.waitForCalls(2)
        fixture.settings.readKey = "account-b"
        XCTAssertNil(model.detail, "An account change must synchronously remove the prior account's evidence")
        await model.refresh()
        XCTAssertNil(model.detail?.newBests)
        await old.release(2)
        await late.value
        XCTAssertNil(model.detail?.newBests, "Late old-account data must not restore its badge")
        XCTAssertEqual(model.detail?.totalXP, 120)
    }

    func testCancelledDetailAndDisconnectedAccountCannotRestoreOldRosette() async throws {
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        let api = ControlledWorkoutRead(Self.detail(best: true))
        let model = PhoneWorkoutDetailViewModel(workoutID: "same-workout", settings: fixture.settings,
            request: { _, _, _ in try await api.read() })
        await api.holdNext()
        let cancelled = Task { await model.refresh() }
        addTeardownBlock { cancelled.cancel(); await api.releaseAll(); await cancelled.value }
        try await api.waitForCalls(1)
        cancelled.cancel()
        await api.release(1)
        await cancelled.value
        XCTAssertNil(model.detail, "A cancelled read must not publish its old account's rosette")
        await model.refresh()
        XCTAssertEqual(model.detail?.newBests, [Self.best])
        fixture.settings.readKey = ""
        XCTAssertNil(model.detail, "Disconnect clears evidence synchronously, even before another refresh")
        XCTAssertFalse(model.isLoading)
    }

    func testLogColdReentryUsesOnlyItsAccountCacheAndRefreshesOnMount() async throws {
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        var row = Self.summary(best: true)
        row.bestSet = Self.best
        let api = ControlledWorkoutRead(WorkoutListPayload(workouts: [row]))
        let first = fixture.history(api: api)
        await first.refresh()
        XCTAssertEqual(first.workouts.first?.hasNewBest, true)
        let restarted = fixture.history(api: api)
        XCTAssertEqual(restarted.workouts.first?.hasNewBest, true, "Normal model construction restores the scoped cache")
        XCTAssertEqual(restarted.workouts.first?.bestSet, Self.best)
        await api.holdNext()
        addTeardownBlock { await api.releaseAll() }
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: restarted, managesLifecycle: true)
            .environment(\.scenePhase, .active))
        defer { host.close() }
        try await api.waitForCalls(2)
        let text = try await host.renderedText(test: self, name: "personal-best-hosted-Log-cold-reentry",
            until: { $0.contains("bench day") && $0.contains("120") })
        XCTAssertTrue(text.contains("bench day"), text)
        host.close()
        await api.release(2)
        fixture.settings.readKey = "account-b"
        XCTAssertTrue(restarted.workouts.isEmpty, "Another account cannot inherit a cached row or its best flag")
        fixture.settings.readKey = "account-a"
        XCTAssertEqual(restarted.workouts.first?.hasNewBest, true)
    }

    func testActualLogRowAndDetailUseApprovedArtAndKeepXP() async throws {
        try ReleaseCheck.leavesOut("reads where a best is marked")
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        var workout = Self.summary(best: true)
        workout.bestSet = Self.best
        let home = try WorkoutViewHost(PhoneHomeLatestWorkoutCard(workout: workout)
            .frame(width: 320).background(IronroadStyle.background))
        defer { home.close() }
        let homeText = try await home.renderedText(test: self, name: "personal-best-on-home",
            until: { $0.contains("bench press") && $0.contains("100") })
        XCTAssertTrue(homeText.contains("bench press") && homeText.contains("100") && homeText.contains("120"), homeText)
        home.close()
        let model = fixture.history(api: ControlledWorkoutRead(.init(workouts: [workout])))
        let log = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: model, managesLifecycle: true)
            .environment(\.scenePhase, .active))
        defer { log.close() }
        let rowText = try await log.renderedText(test: self, name: "personal-best-hosted-actual-Log-row",
            until: { $0.contains("bench press") && $0.contains("100") && $0.contains("120") })
        XCTAssertTrue(rowText.contains("bench day") && rowText.contains("120"), rowText)
        XCTAssertTrue(rowText.contains("bench press") && rowText.contains("100"), rowText)
        log.close()
        let detailPayload = Self.detail(best: true)
        let detail = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(summary: Self.summary(best: true), settings: fixture.settings,
                xpFinalizationRevision: 0, detailRequest: { _, _, _ in detailPayload })
        })
        defer { detail.close() }
        let text = try await detail.renderedText(test: self, name: "personal-best-hosted-actual-Log-detail",
            until: { $0.contains("new best") })
        XCTAssertTrue(text.contains("new best") && text.contains("110") && text.contains("116"), text)
        XCTAssertTrue(text.contains("120"), text)
        XCTAssertEqual(model.workouts.first?.totalXP, 120)
    }

    /// Seven exercises, so the sixth one's own row starts well below the first
    /// screen. Its second set, 100 kg for 5, set the best. A custom exercise is
    /// stored the same way except that none of its sets is scored.
    private static func longWorkout(best: Bool = true, scored: Bool = true) -> WorkoutDetailPayload {
        let lifts: [(String, Skill)] = [("Squat", .quads), ("Hip thrust", .glutes), ("Barbell row", .back),
            ("Hammer curl", .biceps), ("Cable fly", .chest), ("Bench press", .chest), ("Calf raise", .calves)]
        var exercises: [WorkoutExercisePayload] = []
        var totals: [Skill: Double] = [:]
        for (index, lift) in lifts.enumerated() {
            let isBest = index == 5
            let isScored = scored || !isBest
            let loads: [(Double, Double)] = isBest ? [(60, 8), (100, 5), (105, 1)] : [(40, 10)]
            var sets: [WorkoutSetPayload] = []
            for (position, load) in loads.enumerated() {
                let xp = Double(40 + index)
                if isScored { totals[lift.1, default: 0] += xp }
                sets.append(.init(index: position, type: "normal", weightKilograms: load.0, repetitions: load.1,
                    distanceMetres: nil, durationSeconds: nil, rpe: nil,
                    attributions: isScored ? [.init(skill: lift.1, xp: xp)] : [], isScored: isScored,
                    message: isScored ? nil : IngestCopy.customExerciseNotScored.message))
            }
            exercises.append(.init(index: index, title: lift.0, templateID: "template-\(index)", sets: sets))
        }
        let split = totals.sorted { $0.key.rawValue < $1.key.rawValue }
        var detail = WorkoutDetailPayload(id: "same-workout", title: "Full body", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 1_800_000_000),
            attributions: split.map { .init(skill: $0.key, xp: $0.value) },
            exercises: exercises, detailsAvailable: true, detailMessage: nil)
        guard best else { return detail }
        detail.newBests = [.init(key: "bench press", name: "Bench Press", skill: .chest, templateID: "template-5",
            exerciseIndex: 5, setIndex: 1, weightKilograms: 100, repetitions: 5,
            previousEstimatedOneRepMaxKilograms: 110, estimatedOneRepMaxKilograms: 116.7)]
        return detail
    }

    /// The Log showed a blue rosette, and the page behind it only said which
    /// lift in small print far down the exercise list; for a custom exercise it
    /// never said at all (TestFlight, October 2026).
    func testAWorkoutNamesItsBestLiftAndTheGainBeforeAnyScrolling() async throws {
        try ReleaseCheck.leavesOut("reads where a best is marked")
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        func firstScreen(_ detail: WorkoutDetailPayload, _ name: String) async throws -> String {
            let host = try WorkoutViewHost(ShellPage(content: PhoneWorkoutDetailScreen(
                summary: Self.summary(best: true), settings: fixture.settings, xpFinalizationRevision: 0,
                detailRequest: { _, _, _ in detail })))
            defer { host.close() }
            return try await host.renderedText(test: self, name: name, until: { $0.contains("xp gained") })
        }
        for (detail, name) in [(Self.longWorkout(), "personal-best-first-screen"),
                               (Self.longWorkout(scored: false), "personal-best-first-screen-custom-exercise")] {
            let text = try await firstScreen(detail, name)
            XCTAssertTrue(text.contains("new best") && text.contains("bench press"), text)
            XCTAssertTrue(text.contains("110") && text.contains("116"), text)
            XCTAssertNotNil(text.range(of: #"\+ ?6.?7"#, options: .regularExpression), text)
        }
        let without = try await firstScreen(Self.longWorkout(best: false), "personal-best-first-screen-without")
        XCTAssertTrue(without.contains("xp gained"), without)
        XCTAssertFalse(without.contains("new best") || without.contains("bench press"),
                       "The exercise's own row must be off this first screen, or the checks above prove nothing: \(without)")
    }

    /// Up to three bests show their set and estimate. Past that each takes one
    /// line, so a big day does not push the XP out of reach, and the heading
    /// says what the kilograms are.
    func testManyBestsTakeOneLineEachAndLeaveTheXPOnTheFirstScreen() async throws {
        try ReleaseCheck.leavesOut("reads where a best is marked")
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        func firstScreen(bests count: Int) async throws -> String {
            var workout = Self.longWorkout(best: false)
            workout.newBests = (0..<count).map { index in
                WorkoutNewBestPayload(key: "lift \(index)", name: "Lift", skill: .quads, templateID: "template-\(index)",
                    exerciseIndex: index, setIndex: 0, weightKilograms: 40, repetitions: 10,
                    previousEstimatedOneRepMaxKilograms: 50, estimatedOneRepMaxKilograms: 53.3)
            }
            let detail = workout
            let host = try WorkoutViewHost(ShellPage(content: PhoneWorkoutDetailScreen(
                summary: Self.summary(best: true), settings: fixture.settings, xpFinalizationRevision: 0,
                detailRequest: { _, _, _ in detail })))
            defer { host.close() }
            return try await host.renderedText(test: self, name: "personal-best-first-screen-\(count)-bests",
                until: { $0.contains("\(count) new bests") })
        }
        let three = try await firstScreen(bests: 3), four = try await firstScreen(bests: 4)
        // Every card names its estimate; the short rows leave that to the heading.
        func estimates(_ text: String) -> Int { text.components(separatedBy: "rep max").count - 1 }
        XCTAssertEqual(estimates(three), 3, three)
        XCTAssertEqual(estimates(four), 1, four)
        for title in ["squat", "hip thrust", "barbell row", "hammer curl", "xp gained"] {
            XCTAssertTrue(four.contains(title), "\(title): \(four)")
        }
    }

    func testTheExerciseAndTheExactSetCarryTheBest() async throws {
        try ReleaseCheck.leavesOut("reads where a best is marked")
        let detail = Self.longWorkout()
        let exercise = try XCTUnwrap(detail.exercises.first { $0.index == 5 })
        let host = try WorkoutViewHost(NavigationStack { PhoneExerciseDetailScreen(exercise: exercise, workout: detail) })
        defer { host.close() }
        let page = try await host.renderedPage(test: self, name: "personal-best-exercise-page",
            until: { $0.contains("xp gained") && $0.contains("105") })
        let image = page.image, lines = page.lines
        let text = lines.map(\.text).joined(separator: " | ")
        // Vision's boxes start at the bottom left: lower on screen is a smaller midY.
        func row(_ weight: String) throws -> CGRect {
            try XCTUnwrap(lines.filter { $0.text.replacingOccurrences(of: " ", with: "").contains(weight) }
                .map(\.box).min { $0.midY < $1.midY }, "\(weight): \(text)")
        }
        let first = try row("60kg"), best = try row("100kg"), last = try row("105kg")
        XCTAssertTrue(first.midY > best.midY && best.midY > last.midY, text)
        let marks = lines.filter { $0.text.contains("new best") }.map(\.box.midY)
        let xpHeading = try XCTUnwrap(lines.first { $0.text.contains("xp gained") }, text).box.midY
        XCTAssertEqual(marks.filter { $0 > xpHeading }.count, 1, "The page says it under its title: \(text)")
        let onSets = marks.filter { $0 < first.midY }
        XCTAssertEqual(onSets.count, 1, text)
        XCTAssertTrue(onSets.allSatisfy { $0 < best.midY && $0 > last.midY }, "100 kg for 5 made it, not its neighbours: \(text)")
        XCTAssertGreaterThan(try rosettePixels(in: image, beside: best), 60)
        XCTAssertEqual(try rosettePixels(in: image, beside: first), 0)
        XCTAssertEqual(try rosettePixels(in: image, beside: last), 0)

        for marked in [true, false] {
            let set = try WorkoutViewHost(NavigationStack {
                PhoneSetDetailScreen(set: exercise.sets[1], exerciseTitle: exercise.title,
                                     newBest: marked ? detail.presentableNewBest(forExercise: 5) : nil)
            })
            defer { set.close() }
            let page = try await set.renderedText(test: self, name: "personal-best-set-page-\(marked)",
                until: { $0.contains("set metrics") })
            XCTAssertTrue(page.contains("set metrics"), page)
            XCTAssertEqual(page.contains("new best"), marked, page)
            XCTAssertEqual(page.contains("116"), marked, page)
        }
    }

    func testASkillPageMarksTheExerciseThatSetTheBest() async throws {
        try ReleaseCheck.leavesOut("reads where a best is marked")
        let host = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutSkillSourcesScreen(detail: Self.longWorkout(), skill: .chest, depth: PhoneShellNavigationDepth.secondPush)
        })
        defer { host.close() }
        let page = try await host.renderedPage(test: self, name: "personal-best-skill-page",
            until: { $0.contains("bench press") && $0.contains("cable fly") })
        let image = page.image, lines = page.lines, text = page.text
        let best = try XCTUnwrap(lines.first { $0.text.contains("bench press") }, text).box
        let other = try XCTUnwrap(lines.first { $0.text.contains("cable fly") }, text).box
        XCTAssertGreaterThan(try rosettePixels(in: image, beside: best), 60, text)
        XCTAssertEqual(try rosettePixels(in: image, beside: other), 0, text)
    }

    func testTheLiftRecordMarksTheEntryThatSetTheBest() async throws {
        try ReleaseCheck.leavesOut("reads where a best is marked")
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        let set = LiftSessionSetPayload(mark: nil, loadKind: .load, weightKilograms: 100, repetitions: 5)
        let newer = Date(timeIntervalSince1970: 1_789_405_200), older = Date(timeIntervalSince1970: 1_701_266_400)
        let host = try WorkoutViewHost(NavigationStack {
            PhoneLiftRecordScreen(record: LiftHistoryReviewSamples.record, skill: .biceps,
                reviewHistory: .init(skill: .biceps, key: "drag curl", name: "Drag Curl", sessions: [
                    .init(workoutID: "newer", endedAt: newer, sets: [set], newBest: Self.best),
                    .init(workoutID: "older", endedAt: older, sets: [set]),
                ]))
        }.environmentObject(fixture.settings))
        defer { host.close() }
        let page = try await host.renderedPage(test: self, name: "personal-best-lift-record",
            until: { $0.contains("2026") && $0.contains("2023") })
        let lines = page.lines, text = page.text
        let marks = lines.filter { $0.text.contains("new best") }
        XCTAssertEqual(marks.count, 1, text)
        XCTAssertTrue(text.contains("110") && text.contains("116"), text)
        // The record's own first date is further up, so the lowest 2023 is the older entry.
        let newerEntry = try XCTUnwrap(lines.first { $0.text.contains("2026") }, text).box
        let olderEntry = try XCTUnwrap(lines.filter { $0.text.contains("2023") }.map(\.box).min { $0.midY < $1.midY }, text)
        XCTAssertTrue(marks.allSatisfy { $0.box.midY < newerEntry.midY && $0.box.midY > olderEntry.midY }, text)
    }

    func testTheLiftPageHasItsRecordsInPlaceOfItsOneBest() async throws {
        try ReleaseCheck.leavesOut("reads where a best is marked")
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        for (lift, has, hasNot) in [
            (LiftPageBoards.pushdown, ["records", "52 kg", "42.5 kg", "most reps", "360 kg", "reverse grip", "pushdown"], ["best e1rm", "second time"]),
            (LiftPageBoards.once, ["records start the second time"], ["best e1rm", "biggest set"]),
            (LiftHistoryReviewSamples.record, ["best e1rm", "27.9 kg"], ["records", "biggest set"]),
        ] {
            let host = try WorkoutViewHost(NavigationStack {
                PhoneLiftRecordScreen(record: lift, skill: lift.skill, reviewHistory: LiftPageBoards.history(of: lift))
            }.environmentObject(fixture.settings))
            defer { host.close() }
            let text = try await host.renderedText(test: self, name: "lift-page-\(lift.key)", until: { $0.contains("lifetime volume") })
                .replacingOccurrences(of: "\n", with: " ")
            for words in has { XCTAssertTrue(text.contains(words), "\(words): \(text)") }
            for words in hasNot { XCTAssertFalse(text.contains(words), "\(words): \(text)") }
        }
    }

    /// Pixels of the rosette's blue level with a line of text, across the whole
    /// screen. Nothing else drawn on these pages is blue.
    private func rosettePixels(in image: UIImage, beside line: CGRect) throws -> Int {
        let cg = try XCTUnwrap(image.cgImage)
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        let centre = Int((1 - line.midY) * CGFloat(height)), reach = Int(12 * image.scale)
        var found = 0
        for y in max(0, centre - reach)..<min(height, centre + reach) {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let red = Int(pixels[i]), green = Int(pixels[i + 1]), blue = Int(pixels[i + 2])
                if blue > 110, blue > red + 50, blue > green + 25 { found += 1 }
            }
        }
        return found
    }

    func testActualCachedRowGainsOneSheenThenDoesNotReplayAfterRemount() async throws {
        try ReleaseCheck.leavesOut("waits for a sheen to cross a row")
        let (defaults, _) = try isolatedDefaults()
        let store = PhonePersonalBestSheenStore(defaults: defaults, key: Self.key)
        let state = RosetteRowState()
        let host = try WorkoutViewHost(RosetteRowFixture(state: state, store: store))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(try hasClaim(defaults))
        let before = try captureRowFrame(host, name: "personal-best-before-evidence")
        state.workout = Self.summary(best: true)
        // The sheen lasts 1.1 seconds, and a busy Mac can miss any one moment of it.
        var sweep: [UIImage] = []
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(100))
            sweep.append(host.picture())
        }
        XCTAssertTrue(try hasClaim(defaults), "The actual modifier must react when an existing cached row gains evidence")
        try await Task.sleep(for: .milliseconds(1100))
        let finishedFrame = try captureRowFrame(host, name: "personal-best-sheen-finished")
        let moving = try sweep.first { image in
            let frame = try XCTUnwrap(image.pngData())
            return frame != before && frame != finishedFrame
        }
        XCTAssertNotNil(moving, "A new best must visibly sweep across the actual row")
        if let moving { host.attach(moving, to: self, name: "personal-best-sheen-active-after-evidence-arrives") }
        host.close()
        let restartedStore = PhonePersonalBestSheenStore(defaults: defaults, key: Self.key)
        let remount = try WorkoutViewHost(RosetteRowFixture(state: state, store: restartedStore))
        defer { remount.close() }
        try await Task.sleep(for: .milliseconds(550))
        let reentryFrame = try captureRowFrame(remount, name: "personal-best-no-repeat-on-remount")
        XCTAssertEqual(finishedFrame, reentryFrame, "Cold persistent-store reconstruction must not replay the sheen")
        XCTAssertTrue(try hasClaim(defaults))
    }

    func testMountedDetailRetiresVisibleSummaryEnergyAndResultAcrossLiveAccounts() async throws {
        for replacement in ["account-b", ""] {
            let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
            let outcome = try phoneOutcomeFixture()
            let workoutID = try XCTUnwrap(outcome.workoutID)
            let debit = RecoveryEnergyWorkoutDebit(workoutID: workoutID,
                occurredAt: Self.summary(best: false).endedAt, title: "Amber workout", cost: 22, formulaVersion: 1)
            let energy = RecoveryEnergyXPOutcomePayload(status: .applied, preWorkoutBalance: 0,
                tier: .exhausted, multiplier: .init(numerator: 1, denominator: 4), formulaVersion: 1,
                baseXP: 3948, awardedXP: 987, finalizationPolicy: .energyEvidence, evidenceSource: "cachedSnapshot")
            let summary = WorkoutSummaryPayload(id: workoutID, title: "Amber workout", startedAt: nil,
                endedAt: debit.occurredAt, exerciseCount: 0, attributions: [.init(skill: .chest, xp: 987)],
                detailsAvailable: true, recoveryEnergyDebit: debit, recoveryEnergyXP: energy)
            let original = WorkoutDetailPayload(id: workoutID, title: summary.title, startedAt: nil,
                endedAt: summary.endedAt, attributions: summary.attributions, exercises: [],
                detailsAvailable: true, detailMessage: nil)
            // Same ID, deliberately no Energy fields: it must never borrow A's summary.
            let other = ControlledWorkoutRead(WorkoutDetailPayload(id: workoutID, title: "Blue workout",
                startedAt: nil, endedAt: summary.endedAt, attributions: [.init(skill: .back, xp: 333)],
                exercises: [], detailsAvailable: true, detailMessage: nil))
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
            let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { .current(fixture.settings) })
            await inbox.refresh()
            let state = DetailScopeState()
            let host = try WorkoutViewHost(DetailScopeFixture(summary: summary, settings: fixture.settings,
                state: state, inbox: inbox, request: { _, key, _ in
                    if key == "account-a" { return original }
                    return try await other.read()
                }))
            defer { host.close() }
            let before = try await host.renderedText(test: self, name: "mounted-original-account-detail",
                until: { $0.contains("amber workout") && $0.contains("energy cost") })
            XCTAssertTrue(before.contains("amber workout") && before.contains("987") && before.contains("energy cost"), before)
            XCTAssertNotNil(before.range(of: "[vy]iew result", options: .regularExpression), before)
            // Observed parent reconstruction must not relabel the immutable A summary as B.
            fixture.settings.readKey = replacement
            inbox.connectionDidChange(.current(fixture.settings))
            if !replacement.isEmpty { await inbox.refresh() }
            let retired = try await host.renderedText(test: self, name: "mounted-retired-account-detail",
                until: { !$0.contains("amber workout") && !$0.contains("987") })
            XCTAssertFalse(retired.contains("amber workout") || retired.contains("987") || retired.contains("energy cost"), retired)
            XCTAssertNil(retired.range(of: "[vy]iew result", options: .regularExpression), retired)
            // Exercise the normal finalisation refresh trigger on the still-mounted destination.
            state.revision += 1
            try await Task.sleep(for: .milliseconds(200))
            let after = try host.renderedText(test: self, name: "retired-detail-after-refresh-trigger")
            XCTAssertFalse(after.contains("blue workout") || after.contains("amber workout") || after.contains("energy cost"), after)
            let reads = await other.calls
            XCTAssertEqual(reads, 0, "A retired destination must not start requests for a replacement account")
        }
    }

    @MainActor private final class DetailScopeState: ObservableObject {
        @Published var revision = 0
    }
    private struct DetailScopeFixture: View {
        let summary: WorkoutSummaryPayload
        @ObservedObject var settings: ConnectionSettings
        @ObservedObject var state: DetailScopeState
        let inbox: PhoneOutcomeInbox
        let request: @Sendable (URL, String, String) async throws -> WorkoutDetailPayload
        var body: some View {
            NavigationStack {
                PhoneWorkoutDetailScreen(summary: summary, settings: settings,
                    xpFinalizationRevision: state.revision, outcomeInbox: inbox, detailRequest: request)
            }
        }
    }

    private func captureRowFrame(_ host: WorkoutViewHost, name: String) throws -> Data {
        let image = host.picture()
        host.attach(image, to: self, name: name)
        return try XCTUnwrap(image.pngData())
    }

    /// What the shell leaves a pushed page: its panel, less the border, the
    /// title row and the padding. Anything drawn in here needs no scrolling.
    private struct ShellPage<Content: View>: View {
        let content: Content
        var body: some View {
            GeometryReader { proxy in
                let well = PhoneShellOverlayLayout.wellFrame(in: proxy.size, inFight: false)
                let page = well.height - 2 * PhoneShellOverlayLayout.verticalInset - 24 - 44 - 8
                NavigationStack { content }.frame(width: well.width, height: page)
            }
        }
    }

    @MainActor private final class RosetteRowState: ObservableObject {
        @Published var workout = PhonePersonalBestPresentationTests.summary(best: false)
    }
    private struct RosetteRowFixture: View {
        @ObservedObject var state: RosetteRowState
        let store: PhonePersonalBestSheenStore
        var body: some View {
            PhoneWorkoutRow(workout: state.workout, accountScope: "account-a", sheenStore: store)
                .padding().background(IronroadStyle.phoneRail)
        }
    }
}
