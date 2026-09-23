import Foundation

/// The colour role a view paints one state in. The app maps each role to one
/// `IronroadStyle` colour (`IronroadStyle.colour(for:)`), so the tone a model
/// names is the colour the screen shows.
public enum CueTone: String, Sendable, CaseIterable {
    case progress
    case levelUp
    case lagging
    case decay
    case decayText
    case cream
    case muted
    case subdued
    case fightStamina
    case fightChi
    case fightGuard
}

/// A way of drawing a state that still reads with the colour taken away.
/// Opacity is deliberately not one: dimming is a change of colour.
public enum CuePattern: String, Sendable, CaseIterable {
    case solidOutline
    case dashedOutline
    case filled
    case hollow
    case struckThrough
}

/// One state of a colour-coded element: the colour it is painted in, and
/// everything drawn besides that colour.
public struct StateCue: Sendable, Hashable {
    public let tone: CueTone
    /// An SF Symbol or pixel-art name drawn with this state.
    public let glyph: String?
    /// Words or numbers drawn with this state.
    public let text: String?
    public let pattern: CuePattern?

    public init(tone: CueTone, glyph: String? = nil, text: String? = nil, pattern: CuePattern? = nil) {
        self.tone = tone
        self.glyph = glyph
        self.text = text
        self.pattern = pattern
    }

    /// What someone who cannot tell the tones apart still sees.
    public var withoutColour: Shape { Shape(glyph: glyph, text: text, pattern: pattern) }

    public struct Shape: Sendable, Hashable {
        public let glyph: String?
        public let text: String?
        public let pattern: CuePattern?
    }
}

/// "State is never communicated by colour alone"
/// (docs/product/2026-09-02-energy-and-sleep-recovery.md, requirement 12), as
/// a check: two states of one element painted in different tones must still
/// differ once the colour is removed.
public enum ColourIndependence {
    public struct Violation: Sendable, Equatable, CustomStringConvertible {
        public let element: String
        public let first: String
        public let second: String

        public var description: String {
            "\(element): \"\(first)\" and \"\(second)\" differ only in colour"
        }
    }

    public static func violations(element: String, states: [(name: String, cue: StateCue)]) -> [Violation] {
        var found: [Violation] = []
        for (index, first) in states.enumerated() {
            for second in states[(index + 1)...]
            where first.cue.tone != second.cue.tone && first.cue.withoutColour == second.cue.withoutColour {
                found.append(Violation(element: element, first: first.name, second: second.name))
            }
        }
        return found
    }
}
