/// Authored inventory descriptions, separate from item effects and saved state.
public enum ItemExamine {
    private static let authoredText: [ItemID: String] = [
        "wayfarer_boots": "The left boot has been repaired twice. The right refuses to discuss it.",
        "lamp_lesser": "On the underside, a maker's mark: ‘Tested in draughts.’",
        "bread": "Wrapped in a cloth someone would like back.",
        "tattered_cape": "The last owner mended it in blue. You can count where they ran out.",
        "roadwarden_boots": "A spare lace is tucked inside. Someone thought ahead."
    ]

    /// A fragment's own line, keyed by `FragmentSet.id`. The unlock rule that
    /// follows it is built from `FragmentSets.fragmentsToUnlock`, so the two
    /// can never disagree; a set without a line here still gets the rule.
    private static let fragmentFlavour: [String: String] = [
        FragmentSets.ironFrame.id: "A corner of a riveted tile frame.",
        FragmentSets.ashIcons.id: "A skill icon, sketched in ash.",
        FragmentSets.moorPalette.id: "A smear of moorland colour."
    ]

    static let fallback = "Stored in your inventory."

    public static func text(for itemID: ItemID) -> String {
        if let authored = authoredText[itemID] { return authored }
        if let set = FragmentSets.all.first(where: { $0.itemID == itemID }) { return fragmentText(for: set) }
        return fallback
    }

    /// "A corner of a riveted tile frame. Collect five to unlock Iron Frame."
    /// Copy avoids the word "set", which the speech rule reserves.
    static func fragmentText(for set: FragmentSet) -> String {
        let rule = "Collect \(numberWord(FragmentSets.fragmentsToUnlock)) to unlock \(set.name)."
        guard let flavour = fragmentFlavour[set.id] else { return rule }
        return flavour + " " + rule
    }

    private static func numberWord(_ number: Int) -> String {
        let words = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return words.indices.contains(number) ? words[number] : "\(number)"
    }
}
