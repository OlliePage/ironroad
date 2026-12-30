/// A brief word at halfway and each change of lead. The gap belongs to Rook, never to the personal ghost.
public struct RoadRook: Sendable {
    let join: String
    let wrist: String
    let passed: String
    let fell: String

    public static func forFigure(_ figure: JourneyKit.Figure) -> Self? {
        switch figure {
        case .runner: .running
        case .walker: .walking
        case .bicycle: .cycling
        case .boat: nil
        }
    }

    public func speech(_ rival: RowRivalInstant, onWrist: Bool = false) -> String? {
        if rival.passedFor != nil, rival.gap > 0 { return passed }
        if rival.fellFor != nil, rival.gap < 0 { return fell }
        guard rival.joinedFor < RowRivalInstant.momentSeconds else { return nil }
        return onWrist ? wrist : join
    }

    public static func gap(_ metres: Double) -> String {
        let whole = metres.rounded()
        guard whole != 0 else { return "level" }
        let distance = DiaryFormat.count(abs(whole)) + " m"
        return distance + (whole < 0 ? " ahead" : " behind")
    }
}

extension RunBody {
    /// Step estimates and manually entered totals cannot establish a crossing.
    /// A machine must be paired to this workout, including when it is resumed.
    var measuresRoadRace: Bool {
        guard [.running, .walking, .cycling].contains(activity), typedMetres == nil else { return false }
        switch distanceSource {
        case .gps, .watch: return true
        case .machine: return machine != nil
        case .steps, .typed: return false
        }
    }
}

extension RowRivalResult {
    public var roadFinish: String {
        let margin = abs(gapSeconds)
        if margin < 0.05 { return "Rook wins the tie" }
        let lead = youWon ? "You beat Rook" : "Rook won"
        if margin < 1 { return lead + " by under 1 s" }
        return lead + " by " + (margin < 60 ? "\(Int(margin.rounded())) s" : RaceWords.time(margin))
    }
}
