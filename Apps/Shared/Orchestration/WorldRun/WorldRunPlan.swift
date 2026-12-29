import Foundation

/// Fifteen minutes of the world at its heaviest, played by a real iPhone or
/// iPad and judged by `WorldRunLimits` (`qa-live-render-budget`).
///
/// Every round is the same three parts, so whatever the last one does worse
/// than the first is heat, or something never let go of. Each part opens its
/// place afresh, as the app does when a fight is over.
struct WorldRunPlan: Sendable, Equatable {
    enum Place: String, Codable, Sendable { case road, fight }

    /// The two lights that cost the most: the longest shadows by day, and by
    /// night the moon's shadows, the fires and the rain together.
    enum Light: String, Codable, Sendable { case noon, night }

    /// Why a part is played.
    enum Purpose: String, Codable, Sendable { case fifteenMinutes, comingBack, lowPower, waiting }

    struct Part: Sendable, Hashable {
        let number: Int
        let round: Int
        let place: Place
        let light: Light
        let purpose: Purpose
        /// Nil for one that goes on until somebody does something.
        let seconds: Double?
    }

    let rounds: Int
    let roadSeconds: Double
    let fightSeconds: Double

    static let full = WorldRunPlan(rounds: 5, roadSeconds: 65, fightSeconds: 50)
    /// To see that the run itself works. Its result never counts.
    static let short = WorldRunPlan(rounds: 1, roadSeconds: 12, fightSeconds: 8)

    var minutes: Double { Double(rounds) * (2 * roadSeconds + fightSeconds) / 60 }

    /// The fifteen minutes.
    var parts: [Part] { (1...rounds).flatMap { round(.fifteenMinutes, $0, from: ($0 - 1) * 3) } }
    /// One more round the same, with Low Power Mode on.
    var lowPower: [Part] { round(.lowPower, 1, from: rounds * 3 + 2) }

    /// The road goes on while the run waits for somebody.
    func waiting(_ purpose: Purpose) -> Part {
        Part(number: rounds * 3 + (purpose == .comingBack ? 1 : 0), round: 0, place: .road, light: .noon, purpose: purpose, seconds: nil)
    }

    private func round(_ purpose: Purpose, _ round: Int, from number: Int) -> [Part] {
        [(Place.road, Light.noon), (.fight, .noon), (.road, .night)].enumerated().map { index, part in
            Part(
                number: number + index, round: round, place: part.0, light: part.1, purpose: purpose,
                seconds: part.0 == .road ? roadSeconds : fightSeconds)
        }
    }

    // MARK: The road

    /// From the gate by day and to the boss by night, so that every scene of
    /// the road is met in each round, the fullest among them.
    static func firstStop(_ light: Light, of last: Int, legs: Int) -> Int {
        light == .noon ? 0 : max(0, last - legs)
    }

    /// The next stop, or back to where this part began.
    static func stop(after stop: Int, first: Int, last: Int) -> Int { stop < last ? stop + 1 : first }

    /// How many legs a part of the road has time for, at nine seconds each.
    var legs: Int { max(1, Int(roadSeconds / 9)) }
}
