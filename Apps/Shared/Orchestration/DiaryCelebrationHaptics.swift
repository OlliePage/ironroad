import Foundation

/// One Core Haptics event, timed against the same clock as the fireworks
/// (DESIGN.md §4: "Build each pattern once from a small table ... so a
/// burst and its tap share one timestamp"). Values are copied from the
/// approved prototype's own beat functions (`beatsTask`/`beatsTier`/
/// `beatsDiary`/`beatsReduced` in `prototype.html`), not re-derived, so the
/// native build and the design's own reference stay numerically identical.
/// Since the 28 Sep pacing change their times come from
/// `DiaryCelebrationHeroTimeline`/`DiaryCelebrationTaskTimeline`.
public struct DiaryCelebrationHapticBeat: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case transient
        /// A held event; `durationMS` mirrors the willow swell and the
        /// finale's fading rumble.
        case continuous(durationMS: Int)
    }

    public let atMS: Int
    public let intensity: Double
    public let sharpness: Double
    public let kind: Kind

    public init(atMS: Int, intensity: Double, sharpness: Double, kind: Kind = .transient) {
        self.atMS = atMS
        self.intensity = intensity
        self.sharpness = sharpness
        self.kind = kind
    }
}

public enum DiaryCelebrationHaptics {

    /// Single task, or a session page: `rowIndex` is 0-based, `pageCount`
    /// is the session's total pages (1 for a single task). `startMS` is the
    /// pop from the row's box (`DiaryCelebrationTaskTimeline.pop`), which the
    /// flutter lands on.
    public static func taskBeats(rowIndex: Int, pageCount: Int, isLastOfSession: Bool,
                                 startMS: Int = 0) -> [DiaryCelebrationHapticBeat] {
        guard pageCount > 1 else {
            // "Flutter on the row's tick: three transients 60 ms apart at
            // 0.4 / 0.7" (DESIGN.md §4).
            return [0, 60, 120].map { .init(atMS: startMS + $0, intensity: 0.4, sharpness: 0.7) }
        }
        let n = 2 + rowIndex + 1 // 3, 4, 5 for pages 1, 2, 3
        let topIntensity = min(0.85, 0.35 + 0.1 * Double(n))
        var beats: [DiaryCelebrationHapticBeat] = (0..<n).map { tap in
            let fraction = n > 1 ? Double(tap) / Double(n - 1) : 0
            return .init(atMS: startMS + tap * 55, intensity: 0.35 + fraction * (topIntensity - 0.35), sharpness: 0.6)
        }
        if isLastOfSession {
            beats.append(.init(atMS: startMS + 150 + 55 * n, intensity: 0.7, sharpness: 0.5))
        }
        return beats
    }

    /// A tier completing (DESIGN.md §3 "Tier complete" and §4), on the
    /// paced timeline: the thud as the coin lands, a strong success as the
    /// segment turns green with the first burst, a tap on each later burst
    /// (a crackle ripple on the crackle), and a light tap as the reward
    /// chest arrives.
    public static func tierBeats(_ timeline: DiaryCelebrationHeroTimeline = .init(isBig: false, chatCharacters: 80))
    -> [DiaryCelebrationHapticBeat] {
        let bursts = timeline.bursts
        var beats: [DiaryCelebrationHapticBeat] = [
            .init(atMS: timeline.crestLands, intensity: 0.8, sharpness: 0.2),
            .init(atMS: timeline.complete, intensity: 1.0, sharpness: 0.5),
            .init(atMS: timeline.complete + 90, intensity: 0.7, sharpness: 0.9)
        ]
        for (index, at) in bursts.enumerated().dropFirst() {
            if index == 3 {
                beats.append(.init(atMS: at, intensity: 0.6, sharpness: 0.6))
                for offset in [60, 110, 160] { beats.append(.init(atMS: at + offset, intensity: 0.3, sharpness: 1.0)) }
            } else {
                beats.append(.init(atMS: at, intensity: 0.5, sharpness: 0.6))
            }
        }
        beats.append(.init(atMS: timeline.reward, intensity: 0.4, sharpness: 0.4))
        return beats.sorted { $0.atMS < $1.atMS }
    }

    /// Elite or a whole diary completing (DESIGN.md §3 "Elite and diary
    /// complete" and §4). The willow swell and the finale rumble are
    /// `.continuous`; everything else is a discrete transient.
    public static func eliteOrDiaryBeats(_ timeline: DiaryCelebrationHeroTimeline = .init(isBig: true, chatCharacters: 90))
    -> [DiaryCelebrationHapticBeat] {
        let bursts = timeline.bursts
        var beats: [DiaryCelebrationHapticBeat] = [
            .init(atMS: timeline.crestLands, intensity: 0.8, sharpness: 0.2)
        ]
        // Build-up while the segment fills: five transients rising 0.3 to 0.8.
        for offset in [0, 144, 272, 384, 480] {
            let fraction = Double(offset) / 480
            beats.append(.init(atMS: timeline.grow + offset, intensity: 0.3 + fraction * 0.5, sharpness: 0.5))
        }
        beats += [
            .init(atMS: timeline.complete, intensity: 1.0, sharpness: 0.2),
            .init(atMS: timeline.complete + 90, intensity: 1.0, sharpness: 0.6),
            .init(atMS: bursts[1], intensity: 0.6, sharpness: 0.6),
            .init(atMS: bursts[2], intensity: 0.6, sharpness: 0.6),
            .init(atMS: bursts[3], intensity: 0.4, sharpness: 0.5, kind: .continuous(durationMS: 640))
        ]
        for base in [bursts[4], bursts[5]] {
            beats.append(.init(atMS: base, intensity: 0.7, sharpness: 0.6))
            for offset in [50, 100, 150, 200] {
                beats.append(.init(atMS: base + offset, intensity: 0.3, sharpness: 1.0))
            }
        }
        beats += [
            .init(atMS: bursts[6], intensity: 0.6, sharpness: 0.6),
            .init(atMS: bursts[7], intensity: 0.6, sharpness: 0.6),
            .init(atMS: timeline.finale, intensity: 1.0, sharpness: 0.3),
            .init(atMS: timeline.finale, intensity: 0.6, sharpness: 0.3, kind: .continuous(durationMS: 1_400))
        ]
        // The rolling crackle: 13 taps scattered over the finale (excludes
        // the heavy hit at +0, already added above), fading 0.5 to 0.3.
        let crackleOffsets = [130, 220, 340, 420, 530, 620, 720, 830, 930, 1_040, 1_150, 1_280, 1_410]
        for (index, offset) in crackleOffsets.enumerated() {
            let fraction = Double(index) / Double(crackleOffsets.count - 1)
            beats.append(.init(atMS: timeline.finale + offset, intensity: 0.5 - fraction * 0.2, sharpness: 1.0))
        }
        beats.append(.init(atMS: timeline.reward, intensity: 0.4, sharpness: 0.4))
        return beats.sorted { $0.atMS < $1.atMS }
    }

    /// One catch-up burst, shared by every diary the page claims at once.
    public static func catchUpBeats() -> [DiaryCelebrationHapticBeat] {
        [.init(atMS: 0, intensity: 0.8, sharpness: 0.4), .init(atMS: 90, intensity: 0.6, sharpness: 0.7)]
    }

    /// "One 0.7 / 0.5 transient as the reward drops into the Inventory."
    public static func claimBeats() -> [DiaryCelebrationHapticBeat] {
        [.init(atMS: 0, intensity: 0.7, sharpness: 0.5)]
    }

    /// Reduce Motion: one success tap, nothing else (DESIGN.md §5). Native
    /// playback fires this through `UINotificationFeedbackGenerator.success`
    /// rather than a raw Core Haptics event; the beat still exists so the
    /// same cancel-on-skip machinery applies to it.
    public static func reduceMotionBeats() -> [DiaryCelebrationHapticBeat] {
        [.init(atMS: 0, intensity: 0.8, sharpness: 0.5)]
    }

    /// Opening the reward chest: a firm tap as the lid swings, then a light
    /// tap as each reward lands in its well (`landingsMS` from the tap).
    public static func chestOpenBeats(landingsMS: [Int]) -> [DiaryCelebrationHapticBeat] {
        [.init(atMS: 0, intensity: 0.7, sharpness: 0.5)]
            + landingsMS.map { .init(atMS: $0, intensity: 0.4, sharpness: 0.4) }
    }

    public static func beats(for intensity: DiaryCelebrationIntensity, rowIndex: Int = 0, pageCount: Int = 1,
                             isLastOfSession: Bool = false,
                             timeline: DiaryCelebrationHeroTimeline? = nil) -> [DiaryCelebrationHapticBeat] {
        switch intensity {
        case .task: taskBeats(rowIndex: rowIndex, pageCount: pageCount, isLastOfSession: isLastOfSession)
        case .tier: tierBeats(timeline ?? .init(isBig: false, chatCharacters: 80))
        case .eliteOrDiary: eliteOrDiaryBeats(timeline ?? .init(isBig: true, chatCharacters: 90))
        case .catchUp: catchUpBeats()
        }
    }

    /// Skipping cancels the rest of the pattern (DESIGN.md §4: "Skipping
    /// cancels the rest of the pattern"). A pure filter, so the queue and
    /// the haptic player can each prove it without a real engine running.
    public static func remaining(_ beats: [DiaryCelebrationHapticBeat], afterElapsedMS elapsed: Int)
    -> [DiaryCelebrationHapticBeat] {
        beats.filter { $0.atMS >= elapsed }
    }
}
