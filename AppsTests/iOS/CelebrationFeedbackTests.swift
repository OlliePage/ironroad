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

    private func make(soundOn: Bool) throws -> (CelebrationFeedback, Haptics, Sounds) {
        let defaults = try #require(UserDefaults(suiteName: "CelebrationFeedbackTests." + UUID().uuidString))
        defaults.set(soundOn, forKey: "diaryCelebrationSoundsEnabled")
        let haptics = Haptics(), sounds = Sounds()
        return (CelebrationFeedback(haptics: haptics, sounds: sounds, defaults: defaults), haptics, sounds)
    }

    @Test("Sound off by default: haptic only")
    func silent() throws {
        let (feedback, haptics, sounds) = try make(soundOn: false)
        feedback.celebrate(.large)
        #expect(haptics.played == [CelebrationHaptics.beats(for: .large)])
        #expect(sounds.played.isEmpty)
    }

    @Test("Sound on: medium plays its cue")
    func withSound() throws {
        let (feedback, _, sounds) = try make(soundOn: true)
        feedback.celebrate(.medium)
        #expect(sounds.played == [1057])
    }
}
