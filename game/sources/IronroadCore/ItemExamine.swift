/// Authored inventory descriptions, separate from item effects and saved
/// state: the content file's `examine` column.
public enum ItemExamine {
    public static func text(for itemID: ItemID) -> String {
        ItemCatalog.details(of: itemID)?.examine ?? "Stored in your inventory."
    }
}
