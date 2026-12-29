import Foundation
import IronroadCore

/// The world's music, worked out from tones and noise as the forge's sounds
/// are: nothing is recorded, downloaded or borrowed.
///
/// All four layers are in D minor, at one pace and on one clock, so any mix of
/// them is a tune. They are 4, 8, 4 and 12 bars long, and the whole comes round
/// after 24 bars, 80 seconds. What runs past the end of a loop is written in at
/// its start, so a loop has no join to hear.
public enum WorldMusicScore {
    public static let rate = 22_050
    /// 72 beats a minute, which is a whole number of samples.
    static let samplesInABeat = 18_375
    static let samplesInABar = samplesInABeat * 4

    /// The loudest any sample of the layer gets. The four come to 1, so that
    /// all of them at their fullest still cannot crackle.
    static func peak(of layer: WorldMusicLayer) -> Double {
        switch layer {
        case .weight: 0.42
        case .drone: 0.22
        case .tempo: 0.25
        case .air: 0.11
        }
    }

    public static func all() -> [WorldMusicLayer: [Float]] {
        Dictionary(uniqueKeysWithValues: WorldMusicLayer.allCases.map { ($0, samples(of: $0)) })
    }

    static func samples(of layer: WorldMusicLayer) -> [Float] {
        let loop = switch layer {
        case .weight: weight()
        case .drone: drone()
        case .tempo: tempo()
        case .air: air()
        }
        return loop.finished(peak: peak(of: layer))
    }

    // Notes are MIDI numbers (62 is the D above middle C) and times are beats.

    /// A big drum on one and three, a stone struck now and then, and a low string.
    private static func weight() -> WorldMusicLoop {
        var loop = WorldMusicLoop(bars: 4)
        for bar in 0..<4 {
            var hits = [(beat: 0.0, power: 1.0), (beat: 2.0, power: 0.62), (beat: 3.5, power: 0.4)]
            if bar == 3 { hits.append((beat: 3.0, power: 0.5)) }
            for hit in hits {
                let beat = Double(bar * 4) + hit.beat
                loop.tone(190, at: beat, 0.8, 0.6 * hit.power, to: 62)
                loop.tone(395, at: beat, 0.35, 0.5 * hit.power, to: 290)
                loop.hiss(520, at: beat, 0.12, 0.9 * hit.power)
                loop.hiss(1_800, at: beat, 0.03, 0.3 * hit.power)
            }
        }
        for beat in [6.0, 14.0] {
            loop.tone(620, at: beat, 1.1, 0.16)
            loop.tone(620 * 2.32, at: beat, 0.7, 0.1)
            loop.tone(620 * 3.86, at: beat, 0.4, 0.06)
        }
        for (bar, note) in [38, 38, 41, 33].enumerated() { loop.pluck(note, at: Double(bar * 4), 2.8, 0.42) }
        return loop
    }

    /// D and A held under everything, each swelling in its own time, and one slow voice above.
    private static func drone() -> WorldMusicLoop {
        var loop = WorldMusicLoop(bars: 8)
        for (note, loudness, swells, start) in [(38, 0.5, 1.0, 0.0), (45, 0.36, 2.0, 1.6), (50, 0.2, 3.0, 3.1)] {
            // Two a hair apart, which is what makes a held note seem alive.
            loop.hum(WorldMusicLoop.pitch(note) * 0.9994, loudness / 2, swells: swells, from: start)
            loop.hum(WorldMusicLoop.pitch(note) * 1.0006, loudness / 2, swells: swells, from: start + 0.9)
        }
        for (part, note) in [57, 60, 55, 57].enumerated() { loop.pad(note, at: Double(part * 8), beats: 8, 0.17) }
        return loop
    }

    /// A plucked line that never stops walking, with a shaker.
    private static func tempo() -> WorldMusicLoop {
        var loop = WorldMusicLoop(bars: 4)
        let bars = [[62, 57, 65, 57, 67, 57, 65, 57], [62, 57, 65, 57, 72, 57, 69, 67],
                    [62, 57, 65, 57, 67, 57, 65, 57], [60, 55, 65, 55, 67, 65, 60, 57]]
        for (bar, notes) in bars.enumerated() {
            let start = Double(bar * 4)
            for (step, note) in notes.enumerated() {
                let loudness = step % 4 == 0 ? 0.30 : step % 2 == 0 ? 0.22 : 0.15
                loop.pluck(note, at: start + Double(step) / 2, 0.85, loudness)
            }
            for step in 0..<8 {
                let isBetween = step % 2 == 1
                loop.shake(at: start + Double(step) / 2, isBetween ? 0.07 : 0.045, isBetween ? 0.2 : 0.1)
            }
            loop.tone(240, at: start + 3.75, 0.1, 0.16, to: 150)
        }
        return loop
    }

    /// A flute with more rests than notes, and the wind.
    private static func air() -> WorldMusicLoop {
        var loop = WorldMusicLoop(bars: 12)
        let notes: [(beat: Double, beats: Double, note: Int)] = [
            (0, 3, 69), (3, 1, 72), (4, 4, 74),
            (16, 1.5, 72), (17.5, 0.5, 69), (18, 4, 67),
            (28, 2, 65), (30, 1, 67), (31, 5, 69),
            (40, 2, 74), (42, 1, 72), (43, 3, 69),
        ]
        for played in notes { loop.breath(played.note, at: played.beat, beats: played.beats, 0.5) }
        loop.wind(0.06)
        return loop
    }
}

/// A length of sound with its end joined to its start.
private struct WorldMusicLoop {
    private static let rate = Double(WorldMusicScore.rate)
    private var samples: [Double]
    private var seed: UInt32 = 9

    init(bars: Int) { samples = Array(repeating: 0, count: bars * WorldMusicScore.samplesInABar) }

    static func pitch(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }

    func finished(peak: Double) -> [Float] {
        var top = 0.0
        for sample in samples { top = max(top, abs(sample)) }
        let scale = peak / top
        return samples.map { Float($0 * scale) }
    }

    private func place(_ beat: Double) -> Int { Int(beat * Double(WorldMusicScore.samplesInABeat)) }

    private mutating func add(_ value: Double, at index: Int) { samples[index % samples.count] += value }

    /// The same noise every time, so that the music is too.
    private mutating func noise() -> Double {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Double(seed) / 2_147_483_648 - 1
    }

    /// A struck tone: there at once, then dying away.
    mutating func tone(_ pitch: Double, at beat: Double, _ seconds: Double, _ loudness: Double, to end: Double? = nil) {
        let count = Int(seconds * Self.rate), first = place(beat), rise = 0.004 * Self.rate
        let slide = pow((end ?? pitch) / pitch, 1 / Double(count)), fade = pow(0.001, 1 / Double(count))
        var phase = 0.0, pitch = pitch, level = loudness
        for index in 0..<count {
            add(sin(phase) * level * min(1, Double(index) / rise), at: first + index)
            phase += 2 * .pi * pitch / Self.rate
            pitch *= slide
            level *= fade
        }
    }

    /// A string: the higher a part of it, the sooner it dies.
    mutating func pluck(_ note: Int, at beat: Double, _ seconds: Double, _ loudness: Double) {
        let pitch = Self.pitch(note)
        for (index, share) in [1, 0.5, 0.33, 0.2, 0.12].enumerated() {
            tone(pitch * Double(index + 1), at: beat, seconds / (1 + 0.55 * Double(index)), loudness * share)
        }
    }

    /// Struck noise through one narrow filter. Above some 3,000 the filter runs away; `shake` is for that.
    mutating func hiss(_ pitch: Double, at beat: Double, _ seconds: Double, _ loudness: Double) {
        let count = Int(seconds * Self.rate), first = place(beat), rise = 0.003 * Self.rate
        let fade = pow(0.001, 1 / Double(count)), tune = 2 * sin(.pi * pitch / Self.rate)
        var low = 0.0, band = 0.0, level = loudness
        for index in 0..<count {
            low += tune * band
            band += tune * (noise() - low - 1.2 * band)
            add(band * level * min(1, Double(index) / rise), at: first + index)
            level *= fade
        }
    }

    /// A shaker: each bit of noise less the one before it, which leaves nothing low.
    mutating func shake(at beat: Double, _ seconds: Double, _ loudness: Double) {
        let count = Int(seconds * Self.rate), first = place(beat), fade = pow(0.001, 1 / Double(count))
        var last = 0.0, level = loudness
        for index in 0..<count {
            let now = noise()
            add((now - last) * 0.5 * level * min(1, Double(index) / 60), at: first + index)
            last = now
            level *= fade
        }
    }

    /// A tone for the whole loop, bent the hair it takes to go round a whole number of times.
    mutating func hum(_ pitch: Double, _ loudness: Double, swells: Double, from start: Double) {
        let length = Double(samples.count), swell = 2 * .pi * swells / length
        for (index, share) in [1, 0.5, 0.36, 0.22].enumerated() {
            let turns = (pitch * Double(index + 1) * length / Self.rate).rounded()
            let step = 2 * .pi * turns / length, level = loudness * share
            for sample in samples.indices {
                let moment = Double(sample)
                let swelling: Double = 0.72 + 0.28 * sin(swell * moment + start)
                samples[sample] += level * swelling * sin(step * moment)
            }
        }
    }

    /// A soft held note that fades into the next.
    mutating func pad(_ note: Int, at beat: Double, beats: Double, _ loudness: Double) {
        let edge = 1.4 * Self.rate, count = place(beats) + Int(edge), first = place(beat)
        for bend in [0.9985, 1.0015] {
            let step = 2 * .pi * Self.pitch(note) * bend / Self.rate
            for index in 0..<count {
                let voice = Self.voice(step * Double(index), second: 0.3, third: 0.12)
                let level = Self.swell(index, of: count, up: edge, down: edge)
                add(voice * loudness * level, at: first + index)
            }
        }
    }

    /// A flute: it swells, wavers once it has settled, and has breath in it.
    mutating func breath(_ note: Int, at beat: Double, beats: Double, _ loudness: Double) {
        let pitch = Self.pitch(note), up = 0.16 * Self.rate, down = 0.35 * Self.rate
        let count = place(beats) + Int(down), first = place(beat)
        let tune = 2 * sin(.pi * pitch * 2 / Self.rate)
        var phase = 0.0, low = 0.0, band = 0.0
        for index in 0..<count {
            let seconds = Double(index) / Self.rate
            let settled: Double = min(1, seconds / 0.9)
            let waver: Double = 0.0035 * settled * sin(2 * Double.pi * 4.6 * seconds)
            low += tune * band
            band += tune * (noise() - low - 0.5 * band)
            let voice: Double = Self.voice(phase, second: 0.16, third: 0.07) + 0.035 * band
            let level = Self.swell(index, of: count, up: up, down: down)
            add(voice * loudness * level, at: first + index)
            phase += 2 * Double.pi * pitch * (1 + waver) / Self.rate
        }
    }

    /// Wind for the whole loop. Its last second is laid over its first.
    mutating func wind(_ loudness: Double) {
        let length = samples.count, overlap = WorldMusicScore.rate, second = Self.rate
        var low = 0.0, band = 0.0
        for index in 0..<(length + overlap) {
            let turn = 2 * Double.pi * Double(index % length) / Double(length)
            let pitch: Double = 520 + 260 * sin(2 * turn)
            let tune: Double = 2 * sin(Double.pi * pitch / second)
            low += tune * band
            band += tune * (noise() - low - 0.9 * band)
            let coming = Double(index) / second, going = Double(length + overlap - index) / second
            let gust: Double = 0.55 + 0.45 * sin(3 * turn)
            add(band * loudness * gust * min(1, min(coming, going)), at: index)
        }
    }

    /// A tone with a little of the two above it.
    private static func voice(_ phase: Double, second: Double, third: Double) -> Double {
        let above: Double = second * sin(2 * phase), higher: Double = third * sin(3 * phase)
        return sin(phase) + above + higher
    }

    /// How far a held note has come up, or gone down again, eased at both ends.
    private static func swell(_ index: Int, of count: Int, up: Double, down: Double) -> Double {
        let coming: Double = min(1, Double(index) / up), going: Double = min(1, Double(count - index) / down)
        let part = coming * going
        return part * part * (3 - 2 * part)
    }
}
