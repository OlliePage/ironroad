import Foundation
import IronroadCore

/// The Phase 1 candidate scorer for source-agnostic activity XP
/// (`docs/superpowers/plans/2026-09-22-activity-scoring-phase1-calibration.md`,
/// task T3), built exactly to the 22 September decisions in
/// `docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md`.
///
/// This is offline calibration only: nothing here is referenced by the
/// server or the apps, `ScoringVersion.current` is untouched, and every
/// number Ollie has not yet signed off lives in `Constants`, never inline.
/// `Evidence` is deliberately source-agnostic — a Hevy row and the same
/// activity from Apple Health that carry the same measurements score
/// identically, because `Source` is recorded for the receipt and never read
/// by `score(_:constants:)`.
public enum ActivityCandidate {

    /// The registry activities. `unknown` carries whatever raw label the
    /// evidence arrived with, kept rather than discarded so `.unsupported`
    /// can name it — the same reasoning `LiftingXP.SetKind.unrecognised`
    /// gives for keeping an unmapped label visible instead of dropping it.
    public enum ActivityType: Sendable, Equatable, Hashable {
        case rowing
        case running
        case walking
        case hiking
        case swimming
        case cycling
        case elliptical
        case stairClimbing
        /// HIIT / interval training generally: bursts and recoveries, not a
        /// specific sport.
        case intervals
        case crossTraining
        case mixedCardio
        case jumpRope
        case tennis
        case badminton
        case golf
        case pilates
        case yoga
        case unknown(String)
    }

    /// Where the evidence came from. Informational only — decision D1's
    /// point that a Hevy row and the same activity recorded in Health earn
    /// the same is enforced by never branching on this in `score`.
    public enum Source: Sendable, Equatable {
        case hevy
        case health
    }

    /// One activity's measurements, in whatever mix the source actually
    /// supplied. Every field is independently optional because "missing"
    /// and "zero" are different facts — a nil `distanceMetres` means the
    /// source never measured distance; a zero would mean it measured no
    /// distance travelled, which `validate` treats as a contradiction when
    /// paired with active time.
    public struct Evidence: Sendable, Equatable {
        public let activity: ActivityType
        public let source: Source
        public let activeSeconds: Double?
        public let elapsedSeconds: Double?
        public let distanceMetres: Double?
        public let averageWatts: Double?
        /// Consulted only on the heart-rate fallback path (rule 5) — never
        /// alongside a performance measurement, per decision D1.
        public let heartRateSegments: [CardioXP.HeartRateSegment]?
        public let heartRateReference: CardioXP.HeartRateReference?

        public init(
            activity: ActivityType,
            source: Source,
            activeSeconds: Double? = nil,
            elapsedSeconds: Double? = nil,
            distanceMetres: Double? = nil,
            averageWatts: Double? = nil,
            heartRateSegments: [CardioXP.HeartRateSegment]? = nil,
            heartRateReference: CardioXP.HeartRateReference? = nil
        ) {
            self.activity = activity
            self.source = source
            self.activeSeconds = activeSeconds
            self.elapsedSeconds = elapsedSeconds
            self.distanceMetres = distanceMetres
            self.averageWatts = averageWatts
            self.heartRateSegments = heartRateSegments
            self.heartRateReference = heartRateReference
        }
    }

    /// Which of the contract's paths actually paid, kept in the result for
    /// the same reason `CardioXP.SessionAward.path` is: the fastest way to
    /// see which rule fired without re-deriving it from the evidence.
    public enum Method: String, Sendable, Equatable {
        case performanceDistance
        case performancePower
        case heartRateFallback
        case durationEstimate
        case flexibilityMinutes
        case unsupported
        case insufficientEvidence
        case invalid
    }

    public struct Result: Sendable, Equatable {
        public let method: Method
        /// Unrounded. Rounding is an append-boundary decision for a later
        /// phase, not this one.
        public let baseXP: Double
        /// Base XP per skill, after decision 17's muscle shares and the
        /// running "other cardio skill" share are applied. Empty on every
        /// non-scoring method.
        public let skillShares: [Skill: Double]
        public let explanation: String
        /// The clamped speed or power factor, where a performance path
        /// applied; nil for every other method, including power (which
        /// folds its own clamped factor into `baseXP` without a single
        /// "speed" figure to report).
        public let speedFactor: Double?

        public init(method: Method, baseXP: Double, skillShares: [Skill: Double], explanation: String, speedFactor: Double?) {
            self.method = method
            self.baseXP = baseXP
            self.skillShares = skillShares
            self.explanation = explanation
            self.speedFactor = speedFactor
        }
    }

    /// Failures from building `Constants`, not from scoring `Evidence` —
    /// `score(_:constants:)` never throws, because an unscoreable record is
    /// data (`.invalid`, `.unsupported`, `.insufficientEvidence`), not a
    /// programmer error. Only `Constants.anchorB()` and `workingSetBaseXP()`
    /// throw, because they call the real `LiftingXP`/`ScoringVersion` and a
    /// missing strength term there would be a real inconsistency to surface.
    public enum ConstantsError: Swift.Error, Sendable, Equatable {
        /// `ScoringVersion.v5.strengthExponent` was nil. Decision 39's
        /// working set is undefined without it; this should never happen
        /// while v5 carries the square-root strength term, so it existing at
        /// all means v5 changed under this code.
        case missingStrengthExponent
    }
}
