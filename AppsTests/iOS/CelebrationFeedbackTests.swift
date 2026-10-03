import Foundation
import Testing

@testable import Ironroad

@MainActor
@Suite("Celebration feedback")
struct CelebrationFeedbackTests {
    @MainActor final class Haptics: HapticBeatPlaying {
        var played: [[DiaryCelebrationHapticBeat]] = []
        func play(_ beats: [DiaryCelebrationHapticBeat]) { played.append(beats) }
    }
    @MainActor final class Sounds: SystemSoundPlaying {
        var played: [UInt32] = []
        func play(_ id: UInt32) { played.append(id) }
    }

    private func make(soundOn: Bool, reduceMotion: Bool) throws -> (CelebrationFeedback, Haptics, Sounds) {
        let defaults = try #require(UserDefaults(suiteName: "CelebrationFeedbackTests." + UUID().uuidString))
        defaults.set(soundOn, forKey: "diaryCelebrationSoundsEnabled")
        let haptics = Haptics(), sounds = Sounds()
        return (CelebrationFeedback(haptics: haptics, sounds: sounds, defaults: defaults, reduceMotion: { reduceMotion }), haptics, sounds)
    }

    @Test("Sound off by default: haptic only")
    func silent() throws {
        let (feedback, haptics, sounds) = try make(soundOn: false, reduceMotion: false)
        feedback.celebrate(.large)
        #expect(haptics.played == [CelebrationHaptics.beats(for: .large, reduceMotion: false)])
        #expect(sounds.played.isEmpty)
    }

    @Test("Sound on: medium plays its cue")
    func withSound() throws {
        let (feedback, _, sounds) = try make(soundOn: true, reduceMotion: false)
        feedback.celebrate(.medium)
        #expect(sounds.played == [1057])
    }

    @Test("Reduce Motion: one tap and no sound even with sound on")
    func reduced() throws {
        let (feedback, haptics, sounds) = try make(soundOn: true, reduceMotion: true)
        feedback.celebrate(.large)
        #expect(haptics.played == [CelebrationHaptics.beats(for: .large, reduceMotion: true)])
        #expect(sounds.played.isEmpty)
    }
}
