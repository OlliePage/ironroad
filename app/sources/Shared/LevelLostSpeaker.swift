import AVFoundation

/// Plays a level lost, on iPhone, iPad and Watch. It mixes with the player's
/// own music and follows the silent switch.
@MainActor
final class LevelLostSpeaker {
    static let shared = LevelLostSpeaker()
    private var player: AVAudioPlayer?

    func play() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        player = player ?? (try? AVAudioPlayer(data: LevelLostSound.wave(), fileTypeHint: AVFileType.wav.rawValue))
        player?.currentTime = 0
        player?.play()
    }
}
