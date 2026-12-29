import AudioToolbox
import SwiftUI

@MainActor protocol HapticBeatPlaying { func play(_ beats: [DiaryCelebrationHapticBeat]) }
@MainActor protocol SystemSoundPlaying { func play(_ id: UInt32) }
@MainActor protocol CelebrationFeedbackPlaying { func celebrate(_ size: CelebrationSize) }

/// The haptic, and optional sound, that marks a confirmed reward
/// (celebrations spec, phase 1). It reuses the diary's Core Haptics player
/// and its opt-in sound switch rather than adding a second of either.
@MainActor
final class CelebrationFeedback: CelebrationFeedbackPlaying {
    static let shared = CelebrationFeedback(
        haptics: DiaryHapticPlayerAdapter(), sounds: SystemSoundPlayer(), defaults: .standard)

    private let haptics: HapticBeatPlaying
    private let sounds: SystemSoundPlaying
    private let defaults: UserDefaults

    init(haptics: HapticBeatPlaying, sounds: SystemSoundPlaying, defaults: UserDefaults) {
        self.haptics = haptics
        self.sounds = sounds
        self.defaults = defaults
    }

    /// A level lost: its own dull blow, and with Sound on its own low sound.
    func levelLost(sound: () -> Void = { LevelLostSpeaker.shared.play() }) {
        haptics.play(CelebrationHaptics.levelLost)
        if defaults.bool(forKey: AppSoundPreferenceStore.enabledKey) { sound() }
    }

    func celebrate(_ size: CelebrationSize) {
        haptics.play(CelebrationHaptics.beats(for: size))
        guard defaults.bool(forKey: AppSoundPreferenceStore.enabledKey),
              let id = CelebrationHaptics.systemSoundID(for: size) else { return }
        sounds.play(id)
    }
}

/// One engine, started when the player has none. The player clears its
/// engine when the system stops it, so the next celebration starts a new one.
@MainActor
private final class DiaryHapticPlayerAdapter: HapticBeatPlaying {
    private let player = DiaryCelebrationHapticPlayer()
    func play(_ beats: [DiaryCelebrationHapticBeat]) {
        player.start()
        player.play(beats)
    }
}

@MainActor
private final class SystemSoundPlayer: SystemSoundPlaying {
    func play(_ id: UInt32) { AudioServicesPlaySystemSound(SystemSoundID(id)) }
}

private struct CelebrationFeedbackKey: EnvironmentKey {
    // SwiftUI reads environment defaults on the main actor.
    static var defaultValue: CelebrationFeedbackPlaying { MainActor.assumeIsolated { CelebrationFeedback.shared } }
}

extension EnvironmentValues {
    var celebrationFeedback: CelebrationFeedbackPlaying {
        get { self[CelebrationFeedbackKey.self] }
        set { self[CelebrationFeedbackKey.self] = newValue }
    }
}
