import Foundation
import Observation

/// How far one visit to the lamp ritual has got. It is held apart from the
/// screen, so a rub already sent is still there when a change of layout draws
/// the ritual afresh.
@MainActor @Observable
final class LampRitualSession {
    var phase: LampRitualPhase = .choosing
    var quantity = 1
    var showsMore = false
    var revealBar: LampRitualBar?
    var levelsNeededSince = Date()
    var spendSettledAt = Date()
    /// Set the first time the screen appears, which is when a rub left
    /// unanswered by an earlier visit is looked for. After that the only
    /// pending rub is this one.
    var hasBegun = false
    /// This rub's light and result. Another rub starts another.
    @ObservationIgnored var clock = LampRitualClock()

    #if DEBUG
    /// What a picture asks of the ritual once its levels are in (`PadLampReview`).
    @ObservationIgnored var reviewWords: [String] = []
    /// Keeps the light burning for a picture of it.
    @ObservationIgnored var reviewHoldsLight = false
    /// Stands in for levels still being read, or that could not be.
    var reviewLevels: PadLampReview.Levels?
    #endif
}
