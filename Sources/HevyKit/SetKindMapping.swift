import FitnessXPCore

extension HevySetType {

    /// Hevy's set label translated into the scoring engine's vocabulary.
    ///
    /// The interesting case is the last one. Hevy's response schema declares
    /// no enum for set types, so a new label can arrive at any time without
    /// warning. It maps to `unrecognised`, carrying the raw string, which
    /// scores nothing and is reported back with the set's position.
    ///
    /// The set is neither dropped nor guessed at: it stays in the workout as a
    /// marked, unscored row naming exactly what is missing, so the fix is a
    /// small code change rather than an investigation. Guessing would be
    /// permanent — XP is append-only — and refusing the workout outright would
    /// lose a good session over one unfamiliar label.
    public var liftingSetKind: LiftingXP.SetKind {
        switch self {
        case .normal: .normal
        case .warmup: .warmup
        case .dropset: .dropSet
        case .failure: .failure
        case .unknown(let raw): .unrecognised(raw)
        }
    }
}
