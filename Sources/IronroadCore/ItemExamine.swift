/// Authored inventory descriptions, separate from item effects and saved state.
public enum ItemExamine {
    private static let authoredText: [ItemID: String] = [
        "wayfarer_boots": "The left boot has been repaired twice. The right refuses to discuss it.",
        "lamp_lesser": "On the underside, a maker's mark: ‘Tested in draughts.’",
        "bread": "Wrapped in a cloth someone would like back.",
        "tattered_cape": "The last owner mended it in blue. You can count where they ran out.",
        "roadwarden_boots": "A spare lace is tucked inside. Someone thought ahead."
    ]

    public static func text(for itemID: ItemID) -> String {
        authoredText[itemID] ?? "Stored in your inventory."
    }
}
