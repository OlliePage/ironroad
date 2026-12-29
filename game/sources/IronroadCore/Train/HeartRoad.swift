import Foundation

/// How fast a heart goes along the road, in a race on a machine that says nothing
/// of how far it went. The metres are for the drawing alone: they are never
/// shown, saved, sent, paid or ranked, because nobody went that far.
public enum HeartRoad {
    /// Of the climb from rest to the maximum, in per cent. Up to the first you stand, so
    /// that sitting on the bike gets you nowhere. From the second on speed goes
    /// with the climb, and at the third it is the ordinary one.
    static let stands = 20.0, sets = 30.0, isUsual = 70.0

    /// Metres a second. It has no zones in it, because there one beat over a border
    /// would make you a quarter faster at once. It rises to the very top (decision 38).
    public static func speed(beats: Double, reference: CardioXP.HeartRateReference, constants: CardioXP.Constants, usual: Double) -> Double {
        var constants = constants
        constants.intensityBasis = .reserve
        guard let climb = try? CardioXP.intensityPercent(beatsPerMinute: beats, reference: reference, constants: constants), climb > stands else { return 0 }
        guard climb < sets else { return usual * min(climb, 100) / isUsual }
        return usual * sets / isUsual * (climb - stands) / (sets - stands)
    }
}
