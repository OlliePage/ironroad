import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Celebration haptics")
struct CelebrationHapticsTests {
    @Test("Small is one light tap")
    func small() {
        #expect(CelebrationHaptics.beats(for: .small) == [.init(atMS: 0, intensity: 0.4, sharpness: 0.6)])
    }

    @Test("Medium is a rising pair")
    func medium() {
        #expect(CelebrationHaptics.beats(for: .medium) == [
            .init(atMS: 0, intensity: 0.6, sharpness: 0.5),
            .init(atMS: 120, intensity: 0.9, sharpness: 0.4),
        ])
    }

    @Test("Large builds, hits, then rumbles")
    func large() {
        let beats = CelebrationHaptics.beats(for: .large)
        #expect(beats.count == 7)
        #expect(beats.prefix(5).map(\.atMS) == [0, 70, 140, 210, 280])
        #expect(beats[0].intensity == 0.3 && beats[4].intensity == 0.8)
        #expect(beats[5] == .init(atMS: 420, intensity: 1.0, sharpness: 0.3))
        #expect(beats[6] == .init(atMS: 440, intensity: 0.4, sharpness: 0.2, kind: .continuous(durationMS: 1400)))
    }

    @Test("Only medium and large make a sound")
    func sounds() {
        #expect(CelebrationHaptics.systemSoundID(for: .small) == nil)
        #expect(CelebrationHaptics.systemSoundID(for: .medium) == 1057)
        #expect(CelebrationHaptics.systemSoundID(for: .large) == 1025)
    }

    @Test("Lamp grades map to sizes")
    func lamps() {
        #expect(CelebrationSize.forLamp(.lesser) == .small)
        #expect(CelebrationSize.forLamp(.standard) == .small)
        #expect(CelebrationSize.forLamp(.greater) == .medium)
        #expect(CelebrationSize.forLamp(.radiant) == .large)
    }

    @Test("Of all the levels, only 99 is large")
    func levels() {
        #expect([2, 60, 98].allSatisfy { CelebrationSize.forLevel($0) == .medium })
        #expect(CelebrationSize.forLevel(99) == .large)
    }

    @Test("A rubbed lamp is as large as the lamp, or as the level it gave", arguments: [
        (LampGrade.lesser, 40, 40, CelebrationSize.small), (.lesser, 40, 41, .medium), (.lesser, 98, 99, .large),
        (.greater, 40, 40, .medium), (.greater, 40, 43, .medium), (.greater, 98, 99, .large),
        (.radiant, 40, 40, .large), (.radiant, 40, 41, .large),
    ])
    func rubs(grade: LampGrade, before: Int, after: Int, size: CelebrationSize) {
        #expect(CelebrationSize.forRub(rub(grade.itemID.rawValue, before: before, after: after)) == size)
    }

    @Test("Something that is not a lamp has no size as one")
    func notALamp() {
        #expect(CelebrationSize.forRub(rub("wood_axe", before: 98, after: 99)) == nil)
    }

    private func rub(_ itemID: String, before: Int, after: Int) -> LampSpendResponse {
        .init(requestID: "rub", itemID: itemID, skill: .chest, quantity: 1, xpByLamp: [12],
              levelBefore: before, levelAfter: after, bag: .init(stacks: [], worn: [], coins: 0), duplicate: false)
    }
}
