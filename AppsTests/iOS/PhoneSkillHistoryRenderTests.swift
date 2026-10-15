@testable import Ironroad
import IronroadCore
import SwiftUI
import XCTest
import Vision

/// Production components with injected read models; no server or saved workout fixture.
@MainActor
final class PhoneSkillHistoryRenderTests: XCTestCase {
    func testStandingAndTwelveWeeksRenderAtSmallAndReferenceWidths() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for width: CGFloat in [323, 350] {
            for state in ["trained", "decaying", "paused", "new"] {
                let level = state == "new" ? 1 : 62
                let recovering = state == "decaying" || state == "paused"
                let total = state == "new" ? 0 : Double(LevelCurve.xp(forLevel: level))
                    + Double(LevelCurve.xp(forLevel: level + 1) - LevelCurve.xp(forLevel: level)) / 2
                let earned = recovering ? Double(LevelCurve.xp(forLevel: level + 3)) + 100 : total
                let snapshot = SkillSnapshot(skill: .chest, level: level, progress: state == "new" ? 0 : 0.5,
                    earnedXP: earned, grantedXP: 0, totalXP: total,
                    xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: Int(total)),
                    decayDaysRemaining: nil, hasPet: false, isLagging: false,
                    peakLevel: recovering ? level + 3 : level, decayedXP: earned - total,
                    decayStartsAt: state == "new" ? nil : now.addingTimeInterval(state == "trained" ? 172_800 : -86_400),
                    decayClockIsKnown: true)
                let weeks = SkillWeeklyXP.weekStarts(containing: now).enumerated().map {
                    WeeklyXPPayload(weekStart: $0.element, xp: state == "new" ? 0 : Double(($0.offset + 1) * 110))
                }
                let view = VStack(spacing: 12) {
                    PhoneSkillStandingRow(snapshot: snapshot, isPaused: state == "paused", now: now)
                    PhoneSkillTrainingHistory(weeklyXP: weeks)
                }.padding(12).frame(width: width).background(IronroadStyle.phoneWell)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let image = try XCTUnwrap(renderer.uiImage)
                XCTAssertEqual(image.size.width, width)
                let attachment = XCTAttachment(image: image)
                attachment.name = "PC8-skill-history-\(state)-\(Int(width))"
                attachment.lifetime = .keepAlways
                add(attachment)
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["en-US"]
                request.usesLanguageCorrection = false
                try VNImageRequestHandler(cgImage: XCTUnwrap(image.cgImage)).perform([request])
                let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ").lowercased()
                XCTAssertTrue(text.contains("training xp"), text)
                let expected = state == "paused" ? "paused" : state == "decaying" ? "decaying" : "safe"
                XCTAssertTrue(text.contains(expected), text)
                XCTAssertTrue(text.contains(recovering ? "active" : "none"), text)
                // Vision observed the pixel comma as a stop and Latin XP as
                // its Cyrillic lookalike. Keep every digit exact; only those
                // observed glyph readings vary. XPFormat/house scan pins display.
                let number = state == "new" ? #"(?<![0-9])0\s*(?:xp|хр)(?![a-z])"#
                    : #"(?<![0-9])1[,.]320\s*(?:xp|хр)(?![a-z])"#
                XCTAssertNotNil(text.range(of: number, options: .regularExpression), text)
            }
        }
    }
}

@MainActor
final class PhoneSkillStandingReadTests: XCTestCase {
    func testAcceptedStandingMetadataSurvivesGridAndOfflineCache() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let payload = SkillsPayload(skills: [.init(skill: "chest", displayName: "Chest", level: 12,
            earnedXP: 500, grantedXP: 25, totalXP: 400, xpToNextLevel: 100, progress: 0.5,
            decayed: 125, peakLevel: 15, decayStartsAt: date)], totalLevel: 26)
        let model = fixture.skills(api: ControlledWorkoutRead(payload))
        XCTAssertTrue(model.snapshots.allSatisfy { $0.peakLevel == nil && !$0.decayClockIsKnown })
        await model.refresh()
        for grid in [model, fixture.skills(api: ControlledWorkoutRead(payload))] {
            let snapshot = try XCTUnwrap(grid.snapshots.first { $0.skill == .chest })
            XCTAssertEqual(snapshot.peakLevel, 15)
            XCTAssertEqual(snapshot.decayedXP, 125)
            XCTAssertEqual(snapshot.decayStartsAt, date)
            XCTAssertTrue(snapshot.decayClockIsKnown)
        }
    }

    func testAcceptedOldServerReadKeepsStandingUnknown() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let model = fixture.skills(api: ControlledWorkoutRead(workoutSkillsFixture()))
        await model.refresh()
        let snapshot = try XCTUnwrap(model.snapshots.first { $0.skill == .chest })
        XCTAssertNil(snapshot.peakLevel)
        XCTAssertNil(snapshot.decayedXP)
        XCTAssertFalse(snapshot.decayClockIsKnown)
    }
}
