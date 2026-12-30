import AVFoundation

/// The forge's sounds, made from tones and noise rather than recordings. They
/// mix with the player's music and follow the silent switch.
@MainActor
final class ForgeSoundPlayer {
    static let format = AVAudioFormat(standardFormatWithSampleRate: ForgeSynth.rate, channels: 1)!
    private let engine = AVAudioEngine()
    private let voices = (0..<12).map { _ in AVAudioPlayerNode() }
    private var buffers: [ForgeSound: AVAudioPCMBuffer] = [:]
    private var next = 0

    init() {
        let room = AVAudioUnitReverb()
        room.loadFactoryPreset(.mediumRoom)
        room.wetDryMix = 16
        engine.attach(room)
        engine.connect(room, to: engine.mainMixerNode, format: nil)
        let mixer = AVAudioMixerNode()
        engine.attach(mixer)
        engine.connect(mixer, to: room, format: nil)
        for voice in voices {
            engine.attach(voice)
            engine.connect(voice, to: mixer, format: Self.format)
        }
        Task { [weak self] in
            let made = await Task.detached(priority: .userInitiated) { ForgeSynth.all() }.value
            self?.buffers = made.compactMapValues(Self.buffer)
        }
    }

    func start() {
        guard !engine.isRunning else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
    }

    func play(_ sound: ForgeSound) {
        guard engine.isRunning, let buffer = buffers[sound] else { return }
        let voice = voices[next]
        next = (next + 1) % voices.count
        voice.scheduleBuffer(buffer, at: nil, options: .interrupts)
        voice.play()
    }

    func stop() {
        voices.forEach { $0.stop() }
        engine.pause()
    }

    static func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }
}

/// Every sound as samples, worked out once.
struct ForgeSynth: Sendable {
    static let rate = 44_100.0
    var samples: [Float]
    var noise: UInt32 = 9

    static func all() -> [ForgeSound: [Float]] {
        var made: [ForgeSound: [Float]] = [:]
        made[.tick] = make(0.05) { $0.tone(1_300, 0.03, 0.03) }
        made[.whoosh] = make(0.25) { $0.hiss(380, to: 1_500, 0.2, 0.12, attack: 0.12) }
        made[.shine] = make(1.4) { sound in
            for (index, pitch) in [523.0, 784, 1_047, 1_568].enumerated() { sound.tone(pitch, 1.1, 0.10, at: Double(index) * 0.07) }
        }
        made[.settled] = make(0.85) { $0.tone(784, 0.5, 0.07); $0.tone(1_175, 0.7, 0.06, at: 0.08) }
        for level in 0...3 {
            let power = 0.4 + Double(level) * 0.2
            made[.land(level)] = make(0.2) {
                $0.tone(190, 0.12, 0.35 * power, to: 70)
                $0.hiss(1_500, to: 500, 0.16, 0.22 * power)
            }
        }
        for level in 0...4 {
            let weight = Double(level) / 4
            let gain = 0.56 + 0.44 * weight
            made[.clang(level)] = make(1.45) { sound in
                // The hammer stops against the hot iron in a few milliseconds.
                // Vary the grain of the contact without changing the anvil.
                sound.noise = 9 + UInt32(level)
                sound.hiss(3_900, to: 1_800, 0.044, 0.94 * gain, attack: 0.0002)
                sound.hiss(2_100, to: 900, 0.11, 1.95 * gain, attack: 0.0003)
                sound.tone(756, 0.11, 0.42 * gain)
                sound.tone(284, 0.16, (0.21 + 0.13 * weight) * gain)
                sound.tone(164, 0.14, 0.19 * gain, at: 0.001)

                // The main resonances measured in a blacksmith’s hammer blows.
                // The first note fades into a rougher, higher ring.
                sound.tone(1_454, 0.68, 0.30 * gain)
                sound.tone(1_924, 0.31, 0.17 * gain)
                sound.tone(2_334, 0.15, 0.21 * gain)
                sound.tone(3_168, 0.65, 0.105 * gain)

                // The higher ring builds 50–75 ms after contact. Stagger it
                // between blows so it does not sound like a repeated bell.
                let onset = [0.050, 0.068, 0.056, 0.074, 0.062][level]
                sound.hiss(3_500, 0.48, 0.23 * gain, attack: 0.005)
                sound.hiss(4_032, 1.31, 0.029 * gain, attack: onset, damping: 0.038)
                sound.hiss(5_980, 1.20, 0.020 * gain, attack: onset, damping: 0.067)
                sound.tone(4_032, 1.35, 0.081 * gain, at: onset)
                sound.tone(4_000, 1.08, 0.055 * gain, at: 0.018)
                sound.tone(6_049, 1.28, 0.050 * gain, at: onset + 0.018)
            }
        }
        for step in 0..<14 {
            let pitch = 2_100 * pow(1.045, Double(step))
            made[.coin(step)] = make(0.35) {
                $0.tone(pitch, 0.32, 0.12)
                $0.tone(pitch * 1.51, 0.24, 0.08)
                $0.tone(pitch * 2.63, 0.12, 0.04)
            }
        }
        return made
    }

    static func make(_ seconds: Double, _ build: (inout ForgeSynth) -> Void) -> [Float] {
        var sound = ForgeSynth(samples: Array(repeating: 0, count: Int(seconds * rate)))
        build(&sound)
        // Rounded off at the top, so a full blow is loud without crackling.
        return sound.samples.map { tanh($0 * 0.75) }
    }

    /// A struck tone: there at once, then dying away.
    private mutating func tone(_ pitch: Double, _ length: Double, _ loudness: Double, to end: Double? = nil, at start: Double = 0) {
        let first = Int(start * Self.rate), count = Int(length * Self.rate)
        let slide = pow((end ?? pitch) / pitch, 1 / Double(count)), fade = pow(0.0001 / loudness, 1 / Double(count))
        var phase = 0.0, pitch = pitch, level = loudness
        for index in 0..<count where first + index < samples.count {
            samples[first + index] += Float(sin(phase) * level * min(1, Double(index) / 88))
            phase += 2 * .pi * pitch / Self.rate
            pitch *= slide
            level *= fade
        }
    }

    /// Noise through one narrow filter, which can slide.
    mutating func hiss(_ pitch: Double, to end: Double? = nil, _ length: Double, _ loudness: Double,
                       attack: Double = 0.002, damping: Double = 1.3) {
        let count = min(samples.count, Int(length * Self.rate)), rise = max(1, attack * Self.rate)
        let fade = pow(0.0001 / loudness, 1 / max(1, Double(count) - rise))
        var low = 0.0, band = 0.0, level = loudness
        for index in 0..<count {
            let p = Double(index) / Double(count), centre = pitch * pow((end ?? pitch) / pitch, p)
            noise = noise &* 1_664_525 &+ 1_013_904_223
            let input = Double(noise) / 2_147_483_648 - 1, tune = 2 * sin(.pi * min(centre, 7_000) / Self.rate)
            low += tune * band
            band += tune * (input - low - damping * band)
            let isRising = Double(index) < rise
            samples[index] += Float(band * (isRising ? loudness * Double(index) / rise : level))
            if !isRising { level *= fade }
        }
    }
}
