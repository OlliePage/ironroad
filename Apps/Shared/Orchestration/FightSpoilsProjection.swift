import IronroadCore

/// What a win's SPOILS screen actually shows.
///
/// `FightSession.outcome` is the phone's own locally-computed fight log:
/// `DropRoll` is deliberately unchanged (Ollie, 24 Sep: coins retired, "we
/// use kinetics here"), so that log — and the replay fingerprint hashed from
/// it — still names a coins stack exactly as it always did, to keep matching
/// the server's own copy for every already-installed client (see
/// `DropRoll.swift`). Nothing past the server's submit step credits or shows
/// a coin drop to the player any more (`SQLiteFightStore.submit`), but the
/// phone never asks the server what its own local log contained — it reads
/// `session.outcome` straight from the fight it just played. This is the one
/// place that raw log reaches the screen, so it is the one place that has to
/// filter it.
public enum FightSpoilsProjection {
    /// A win's drops, with any coins stack removed. Every other stack, and
    /// its order, is unchanged.
    public static func visible(_ drops: [ItemStack]) -> [ItemStack] {
        drops.filter { $0.itemID != ItemCatalog.coins }
    }
}
