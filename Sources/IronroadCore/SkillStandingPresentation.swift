import Foundation

/// Read-only copy for canonical standing. Missing legacy metadata stays unknown.
public struct SkillStandingPresentation: Equatable, Sendable {
    public struct Box: Equatable, Sendable {
        public let value: String
        public let caption: String
    }
    public let peak: Box
    public let decay: Box
    public let memory: Box

    /// `best` is the highest level the skill has stood at. `peakLevel` is the rule's number, where double XP ends.
    public init(level: Int, best: Int?, peakLevel: Int?, decayedXP: Double?, decayStartsAt: Date?,
                decayClockIsKnown: Bool, isPaused: Bool, now: Date) {
        if let best, let peakLevel {
            let gap = max(0, best - level)
            peak = Box(value: CountFormat.whole(best),
                caption: gap == 0 ? "At peak" : "\(gap) \(gap == 1 ? "level" : "levels") below")
            memory = peakLevel > level ? Box(value: "Active", caption: "Double XP to \(peakLevel == best ? "peak" : CountFormat.whole(peakLevel))")
                : Box(value: "None", caption: "Nothing lost")
        } else {
            peak = Box(value: "—", caption: "Not available")
            memory = Box(value: "—", caption: "Not available")
        }
        if isPaused {
            decay = Box(value: "Paused", caption: "In Settings")
        } else if !decayClockIsKnown {
            decay = Box(value: "—", caption: "Not available")
        } else if let decayStartsAt {
            let remaining = decayStartsAt.timeIntervalSince(now)
            if remaining > 0, remaining.isFinite {
                let days = min(remaining / 86_400, Double(Int.max / 2)).rounded(.up)
                let count = Int(days)
                decay = Box(value: "Safe", caption: "\(CountFormat.whole(count)) \(count == 1 ? "day" : "days") until atrophy")
            } else {
                decay = Box(value: "In atrophy", caption: decayedXP.map { "\(XPFormat.whole($0)) XP lost" } ?? "XP lost unavailable")
            }
        } else {
            decay = Box(value: "Safe", caption: "No training yet")
        }
    }
}
