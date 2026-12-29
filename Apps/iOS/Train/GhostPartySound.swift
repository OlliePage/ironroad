import AVFoundation
import IronroadCore

/// The winner's party in the player's hand and, with sounds on, in their ears: a
/// fanfare and a crowd, made as the forge's sounds are and heard over the player's music.
@MainActor
final class GhostPartyFeedback {
    private let haptics = ForgeHaptics()
    private var sound: GhostPartySound?

    func start(_ winner: GhostParty.Winner, joy: Double, sounds: Bool) {
        haptics.start()
        guard sounds, sound == nil, winner != .nobody else { return }
        sound = GhostPartySound(winner, joy: joy)
    }

    func play(_ cue: GhostParty.Cue, joy: Double) {
        switch cue {
        case .pass:
            haptics.play(ForgeFeel(intensity: 0.6, sharpness: 0.5))
            sound?.pass()
        case .arrive:
            haptics.play(ForgeFeel(intensity: 1, sharpness: 0.1))
            haptics.play(ForgeFeel(intensity: 0.8, sharpness: 0.1, duration: 0.5, delay: 0.05, shape: .fade))
            // It lands with a thud after each of its first jumps.
            for jump in 1...(joy >= 0.5 ? 3 : 1) { haptics.play(ForgeFeel(intensity: 0.4 + 0.6 * joy, sharpness: 0.2, delay: 0.44 + 0.62 * Double(jump - 1))) }
            sound?.arrive()
        }
    }

    func stop() {
        haptics.shutdown()
        sound?.stop()
        sound = nil
    }
}

@MainActor
private final class GhostPartySound {
    private let engine = AVAudioEngine(), cheers = AVAudioPlayerNode(), passes = AVAudioPlayerNode()
    private var cheer: AVAudioPCMBuffer?, whoosh: AVAudioPCMBuffer?
    /// The winner was home before its fanfare was made.
    private var isDue = false

    init(_ winner: GhostParty.Winner, joy: Double) {
        for node in [cheers, passes] {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: ForgeSoundPlayer.format)
        }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
        Task { [weak self] in
            let whoosh = await Task.detached(priority: .userInitiated) { ForgeSynth.goesPast() }.value
            self?.whoosh = ForgeSoundPlayer.buffer(whoosh)
            let cheer = await Task.detached(priority: .userInitiated) { ForgeSynth.party(isGhost: winner == .ghost, joy: joy) }.value
            self?.cheer = ForgeSoundPlayer.buffer(cheer)
            if self?.isDue == true { self?.arrive() }
        }
    }

    func pass() { play(whoosh, on: passes) }

    func arrive() {
        isDue = cheer == nil
        play(cheer, on: cheers)
    }

    private func play(_ buffer: AVAudioPCMBuffer?, on node: AVAudioPlayerNode) {
        guard engine.isRunning, let buffer else { return }
        node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        node.play()
    }

    func stop() {
        isDue = false
        cheers.stop()
        passes.stop()
        engine.stop()
    }
}

extension ForgeSynth {
    /// Somebody quick going by.
    static func goesPast() -> [Float] { make(0.4) { $0.hiss(300, to: 1_900, 0.36, 0.3, attack: 0.18) } }

    /// The fanfare, and the crowd under it. The ghost has a tune of its own, and so have you.
    static func party(isGhost: Bool, joy: Double) -> [Float] {
        make(3.4 + 2.6 * joy) { sound in
            let ghosts: [(pitch: Double, at: Double, length: Double)] = [
                (440, 0, 0.13), (440, 0.15, 0.13), (440, 0.30, 0.13), (587.3, 0.45, 0.42), (493.9, 0.90, 0.2), (587.3, 1.12, 0.2), (740, 1.34, 1.1),
            ]
            let yours: [(pitch: Double, at: Double, length: Double)] = [
                (523.3, 0, 0.16), (659.3, 0.18, 0.16), (784, 0.36, 0.16), (1_046.5, 0.54, 0.5), (784, 1.06, 0.2), (1_046.5, 1.28, 1.1),
            ]
            for note in isGhost ? ghosts : yours {
                for (part, loudness) in [(1.0, 0.11), (0.75, 0.07), (0.5, 0.08)] { sound.blow(note.pitch * part, note.length, loudness, at: note.at) }
            }
            sound.crowd(3.3 + 2.6 * joy, 0.10 + 0.16 * joy, people: 5 + Int(13 * joy))
        }
    }

    /// Brass: every overtone, there almost at once, and held.
    private mutating func blow(_ pitch: Double, _ length: Double, _ loudness: Double, at start: Double) {
        let first = Int(start * Self.rate), count = Int(length * Self.rate)
        for index in 0..<count where first + index < samples.count {
            let second = Double(index) / Self.rate
            let held = min(1, second / 0.03) * min(1, (length - second) / 0.07)
            let phase = 2 * Double.pi * pitch * second + 0.12 * sin(2 * Double.pi * 5.5 * second)
            var value = 0.0
            for overtone in 1...5 { value += sin(phase * Double(overtone)) / Double(overtone) }
            samples[first + index] += Float(value * held * loudness)
        }
    }

    /// From 0 to 1.
    private mutating func chance() -> Double {
        noise = noise &* 1_664_525 &+ 1_013_904_223
        return Double(noise) / 4_294_967_296
    }

    /// A roar that comes and goes, voices over it, and hands.
    private mutating func crowd(_ length: Double, _ loudness: Double, people: Int) {
        let count = min(samples.count, Int(length * Self.rate))
        // The two places where many open mouths are loudest.
        for (centre, share) in [(720.0, 1.0), (1_850, 0.45)] {
            let tune = 2 * sin(Double.pi * centre / Self.rate)
            var low = 0.0, band = 0.0
            for index in 0..<count {
                let second = Double(index) / Self.rate, input = chance() * 2 - 1
                low += tune * band
                band += tune * (input - low - 0.55 * band)
                let swell = min(1, second / 0.45) * min(1, (length - second) / 1.1) * (0.78 + 0.22 * sin(second * 5.1) * sin(second * 1.7))
                samples[index] += Float(band * swell * loudness * share)
            }
        }
        for _ in 0..<people {
            let start = chance() * length * 0.6, pitch = 300 + 420 * chance(), long = 0.35 + 0.5 * chance()
            shout(pitch, long, loudness * 0.22, at: start)
        }
        for _ in 0..<Int(length * Double(people) * 2.5) { clap(at: chance() * length * 0.92, loudness * (0.25 + 0.5 * chance())) }
    }

    /// "Whey": up, and down again.
    private mutating func shout(_ pitch: Double, _ length: Double, _ loudness: Double, at start: Double) {
        let first = Int(start * Self.rate), count = Int(length * Self.rate)
        var phase = 0.0
        for index in 0..<count where first + index < samples.count {
            let part = Double(index) / Double(count), bow = sin(Double.pi * part)
            phase += 2 * Double.pi * pitch * (0.85 + 0.3 * bow) / Self.rate
            samples[first + index] += Float((sin(phase) + 0.5 * sin(2 * phase) + 0.25 * sin(3 * phase)) * bow * loudness)
        }
    }

    private mutating func clap(at start: Double, _ loudness: Double) {
        let first = Int(start * Self.rate), count = Int(0.014 * Self.rate)
        for index in 0..<count where first + index < samples.count {
            samples[first + index] += Float((chance() * 2 - 1) * loudness * (1 - Double(index) / Double(count)))
        }
    }
}
