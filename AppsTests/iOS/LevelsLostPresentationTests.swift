import Foundation
import IronroadCore
import Testing

@testable import Ironroad

@MainActor
@Suite("Levels lost on this device")
struct LevelsLostPresentationTests {
    @Test("A read that names a level lost brings it once, and never again after the app is opened anew")
    func once() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "LevelsLostPresentationTests." + UUID().uuidString
        let memory = LevelsLostMemory(defaults: try #require(UserDefaults(suiteName: suite)))
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://levels-lost.example.test"
        settings.readKey = "account-a"
        let now = LevelFall.announcedFrom.addingTimeInterval(3 * 86_400 + 3_600)
        let fall = LevelFall(skill: .chest, day: Int(now.timeIntervalSince1970 / 86_400), level: 21,
                             lastTrainedAt: now.addingTimeInterval(-24 * 86_400), sessionsToWinBack: 2)
        let payload = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: 20, earnedXP: 500, grantedXP: 0, totalXP: 500, xpToNextLevel: 100, progress: 0.5)
        }, totalLevel: 20 * Skill.allCases.count, levelFalls: [fall])
        func model() -> SkillGridViewModel {
            SkillGridViewModel(settings: settings, cache: .skills(rootURL: root), now: { now }, levelsLostMemory: memory, request: { _, _ in payload })
        }

        let first = model()
        #expect(first.levelsLost == nil)
        await first.refresh()
        let lost = try #require(first.levelsLost)
        #expect(LevelsLostCopy.title(lost) == "CHEST FELL TO 20")
        first.told(of: lost)
        #expect(first.levelsLost == nil)
        await first.refresh()
        #expect(first.levelsLost == nil)

        let reopened = model()
        await reopened.refresh()
        #expect(reopened.levelsLost == nil)
    }
}
