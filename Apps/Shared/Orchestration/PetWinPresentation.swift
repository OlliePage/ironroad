import IronroadCore

/// What is said when a workout has won a skill's pet. The banner, the pour, the
/// result's card and the Watch all have their words from here.
public enum PetWinPresentation {
    /// "Chest pet found", in the Pets page's own name for it.
    public static func title(_ skill: Skill) -> String { "\(PetCollection.name(of: skill)) found" }

    public static func note(pets: Int) -> String {
        "\(pets == 1 ? "It's" : "They're") in your Log, under Collections."
    }

    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "petWin") { Skill.allCases.map(title) + [note(pets: 1), note(pets: 2)] }
    }
}
