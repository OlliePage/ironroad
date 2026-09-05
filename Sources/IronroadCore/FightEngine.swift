import Foundation

/// `fight(character, gear, prayers, bag, species, seed, plays) → log`,
/// the spec's pure function. Both the app and the server call this.
public enum FightEngine {
    public static func run(
        input: FightInput,
        plays: [FightPlay],
        rules: CombatRules = .default
    ) throws -> FightLog {
        var state = try FightState(input: input, rules: rules)
        for play in plays {
            guard !state.isOver else { throw FightError.playsAfterEnd }
            try state.apply(play)
        }
        guard let outcome = state.outcome else { throw FightError.unfinished }
        return FightLog(input: input, plays: plays, events: state.events, outcome: outcome)
    }
}
