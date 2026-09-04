import Foundation

/// `fight(character, gear, prayers, bag, species, seed, choices) → log`,
/// the spec's pure function. Both the app and the server call this.
public enum FightEngine {
    public static func run(
        input: FightInput,
        choices: [FightChoice],
        rules: CombatRules = .default
    ) throws -> FightLog {
        var state = try FightState(input: input, rules: rules)
        for choice in choices {
            guard !state.isOver else { throw FightError.choicesAfterEnd }
            try state.apply(choice)
        }
        guard let outcome = state.outcome else { throw FightError.unfinished }
        return FightLog(input: input, choices: choices, events: state.events, outcome: outcome)
    }
}
