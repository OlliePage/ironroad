import AudioToolbox
import SwiftUI
import UIKit

@MainActor protocol HapticBeatPlaying { func play(_ beats: [DiaryCelebrationHapticBeat]) }
@MainActor protocol SystemSoundPlaying { func play(_ id: UInt32) }
@MainActor protocol CelebrationFeedbackPlaying { func celebrate(_ size: CelebrationSize) }

/// The haptic, and optional sound, that marks a confirmed reward
/// (celebrations spec, phase 1). It reuses the diary's Core Haptics player
/// and its opt-in sound switch rather than adding a second of either.
@MainActor
final class CelebrationFeedback: CelebrationFeedbackPlaying {
    static let shared = CelebrationFeedback(
        haptics: DiaryHapticPlayerAdapter(), sounds: SystemSoundPlayer(), defaults: .standard,
        reduceMotion: {
            UIAccessibility.isReduceMotionEnabled
                || UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory
        })

    private let haptics: HapticBeatPlaying
    private let sounds: SystemSoundPlaying
    private let defaults: UserDefaults
    private let reduceMotion: () -> Bool

    init(haptics: HapticBeatPlaying, sounds: SystemSoundPlaying, defaults: UserDefaults, reduceMotion: @escaping () -> Bool) {
        self.haptics = haptics
        self.sounds = sounds
        self.defaults = defaults
        self.reduceMotion = reduceMotion
    }

    func celebrate(_ size: CelebrationSize) {
        let reduced = reduceMotion()
        haptics.play(CelebrationHaptics.beats(for: size, reduceMotion: reduced))
        guard !reduced, defaults.bool(forKey: "diaryCelebrationSoundsEnabled"),
              let id = CelebrationHaptics.systemSoundID(for: size) else { return }
        sounds.play(id)
    }
}

/// A fresh engine per celebration: the diary player only creates one in
/// `start()`, and a stopped engine (audio interruption) would otherwise
/// leave every later reward on the coarse fallback.
@MainActor
private final class DiaryHapticPlayerAdapter: HapticBeatPlaying {
    private let player = DiaryCelebrationHapticPlayer()
    func play(_ beats: [DiaryCelebrationHapticBeat]) {
        player.shutdown()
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
