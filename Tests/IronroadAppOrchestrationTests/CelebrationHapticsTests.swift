import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Celebration haptics")
struct CelebrationHapticsTests {
    @Test("Small is one light tap")
    func small() {
        #expect(CelebrationHaptics.beats(for: .small, reduceMotion: false) == [.init(atMS: 0, intensity: 0.4, sharpness: 0.6)])
    }

    @Test("Medium is a rising pair")
    func medium() {
        #expect(CelebrationHaptics.beats(for: .medium, reduceMotion: false) == [
            .init(atMS: 0, intensity: 0.6, sharpness: 0.5),
            .init(atMS: 120, intensity: 0.9, sharpness: 0.4),
        ])
    }

    @Test("Large builds, hits, then rumbles")
    func large() {
        let beats = CelebrationHaptics.beats(for: .large, reduceMotion: false)
        #expect(beats.count == 7)
        #expect(beats.prefix(5).map(\.atMS) == [0, 70, 140, 210, 280])
        #expect(beats[0].intensity == 0.3 && beats[4].intensity == 0.8)
        #expect(beats[5] == .init(atMS: 420, intensity: 1.0, sharpness: 0.3))
        #expect(beats[6] == .init(atMS: 440, intensity: 0.4, sharpness: 0.2, kind: .continuous(durationMS: 1400)))
    }

    @Test("Reduce Motion is one success tap at every size", arguments: CelebrationSize.allCases)
    func reduced(size: CelebrationSize) {
        #expect(CelebrationHaptics.beats(for: size, reduceMotion: true) == [.init(atMS: 0, intensity: 0.7, sharpness: 0.5)])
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
}
