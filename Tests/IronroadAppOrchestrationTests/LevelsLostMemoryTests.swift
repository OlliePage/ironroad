import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Levels lost: told once")
struct LevelsLostMemoryTests {
    private static let today = 21_000
    private let now = Date(timeIntervalSince1970: Double(today) * 86_400 + 43_200)

    private func memory() throws -> LevelsLostMemory {
        LevelsLostMemory(defaults: try #require(UserDefaults(suiteName: "LevelsLostMemoryTests." + UUID().uuidString)))
    }

    /// Chest at 60, having lost a level on each of `days`, counted back from today.
    private func payload(daysAgo days: [Int]) -> SkillsPayload {
        SkillsPayload(skills: [.init(skill: "chest", displayName: "Chest", level: 60, earnedXP: 0, grantedXP: 0, totalXP: 0,
                                     xpToNextLevel: nil, progress: 0)], totalLevel: 60,
                      levelFalls: days.enumerated().map { index, ago in
                          LevelFall(skill: .chest, day: Self.today - ago, level: 60 + days.count - index, lastTrainedAt: now.addingTimeInterval(-30 * 86_400))
                      })
    }

    @Test("Each fall is told once, and a later one by itself")
    func once() throws {
        let memory = try memory()
        memory.begin(scope: "ollie", lastSeen: now, now: now)
        let first = payload(daysAgo: [0])
        let page = try #require(memory.untold(in: first, scope: "ollie", now: now))
        memory.told(page, in: first, scope: "ollie")
        #expect(memory.untold(in: first, scope: "ollie", now: now) == nil)
        memory.begin(scope: "ollie", lastSeen: nil, now: now)
        #expect(memory.untold(in: first, scope: "ollie", now: now) == nil)

        let falls = try #require(first.levelFalls) + [LevelFall(skill: .chest, day: Self.today + 1, level: 60, lastTrainedAt: now)]
        let later = SkillsPayload(skills: first.skills, totalLevel: 59, levelFalls: falls)
        #expect(memory.untold(in: later, scope: "ollie", now: now)?.fallIDs == ["chest.\(Self.today + 1).60"])
    }

    @Test("After days away it tells what fell since this device last had the levels, and nothing older")
    func sinceLastSeen() throws {
        let memory = try memory()
        memory.begin(scope: "ollie", lastSeen: now.addingTimeInterval(-5 * 86_400), now: now)
        #expect(memory.untold(in: payload(daysAgo: [9, 6, 3, 1]), scope: "ollie", now: now)?.levels == 2)
    }

    @Test("A device new to the player tells only what falls from today")
    func newDevice() throws {
        let memory = try memory()
        memory.begin(scope: "ollie", lastSeen: nil, now: now)
        #expect(memory.untold(in: payload(daysAgo: [3, 1]), scope: "ollie", now: now) == nil)
        #expect(memory.untold(in: payload(daysAgo: [3, 0]), scope: "ollie", now: now)?.levels == 1)
    }

    @Test("Two players on one device are told apart")
    func twoPlayers() throws {
        let memory = try memory(), fell = payload(daysAgo: [0])
        memory.begin(scope: "ollie", lastSeen: now, now: now)
        memory.told(try #require(memory.untold(in: fell, scope: "ollie", now: now)), in: fell, scope: "ollie")
        #expect(memory.untold(in: fell, scope: "friend", now: now) == nil, "Nobody is told before they are known here.")
        memory.begin(scope: "friend", lastSeen: now, now: now)
        #expect(memory.untold(in: fell, scope: "friend", now: now) != nil)
    }

    @Test("Its sound is a whole file, is heard, and never clips")
    func sound() {
        let samples = LevelLostSound.samples(), file = LevelLostSound.wave()
        #expect(file.count == 44 + samples.count * 2)
        #expect(file.prefix(4) == Data("RIFF".utf8))
        let loudest = samples.map { abs($0) }.max() ?? 0
        #expect(loudest > 0.4 && loudest < 1)
        #expect(abs(samples.last ?? 1) < 0.01)
    }
}
