import Foundation

/// What a player types for one set of an exercise, and so what the set's load
/// is made of. `LiftLoadKind` already means something else (how a weight in
/// the Log is worded).
public enum LiftEntryKind: String, Codable, CaseIterable, Sendable {
    case weighted, bodyweight, weightedBodyweight, assisted, timed, distance
}

/// The kilograms a set worked against. One rule for the server's scoring and
/// for the figure the phone shows while a set is still being typed.
public enum LiftLoad {
    /// Nil when there is no positive load to score. `entered` is what the
    /// player typed: the weight, the weight added, or the assistance.
    public static func kilograms(_ kind: LiftEntryKind, entered: Double?, bodyMass: Double) -> Double? {
        let load: Double
        switch kind {
        case .weighted:
            guard let entered else { return nil }
            load = entered
        case .bodyweight, .timed:
            // The body is the load. A weight typed on a hold is not part of it.
            load = bodyMass
        case .weightedBodyweight, .assisted:
            let entered = entered ?? 0
            guard entered.isFinite, entered >= 0 else { return nil }
            // Assistance at or beyond body mass leaves nothing. Zero would look
            // scored while paying nothing, and a negative load raised to the
            // fractional intensity exponent becomes NaN.
            load = kind == .assisted ? bodyMass - entered : bodyMass + entered
        case .distance:
            return nil
        }
        return load.isFinite && load > 0 ? load : nil
    }
}
