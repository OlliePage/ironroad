import Foundation

extension RoadRook {
    static let cycling = RoadRook(join: "I preferred you on foot.", wrist: "Miss walking?",
                                  passed: "What gear was that?", fell: "Mind my back wheel.")
}

/// Separate the tyres on a narrow road while keeping the riders in race order.
/// The gaps and the distances on the chart still come from the race.
public struct PhoneBikeLanes {
    public let player: Double
    public let rook: Double
    public let ghost: Double?

    public static func scale(width: Double, pixels: Double) -> Double {
        // Leave eight points at both edges and between each pair of bicycle frames.
        min(0.76 * pixels, (width - 32) / (3 * JourneyKit.Figure.bicycle.size.width))
    }

    public init?(_ frame: JourneyFrame, instant: RaceInstant, figure: JourneyKit.Figure) {
        guard figure == .bicycle, !frame.isOnWrist, frame.size.width < 700,
              let rival = instant.rival else { return nil }
        let width = frame.size.width
        let bike = figure.size.width * Self.scale(width: width, pixels: frame.scale)
        let step = min(bike + 12, (width - bike - 16) / 2)
        // Each pass moves both riders half a place. Ease through level over
        // the last few metres so neither jumps from one side to the other.
        func offset(_ metres: Double) -> Double { step * tanh(metres / 1.5) }
        let lead = offset(rival.metres - instant.you)
        if let earlier = instant.ghost {
            let past = offset(earlier - instant.you)
            let between = offset(rival.metres - earlier)
            player = frame.yourMiddle - (lead + past) / 2
            rook = frame.yourMiddle + (lead + between) / 2
            ghost = frame.yourMiddle + (past - between) / 2
        } else {
            player = frame.yourMiddle
            rook = frame.yourMiddle + lead
            ghost = nil
        }
    }
}
