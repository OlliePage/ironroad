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
///
/// Once the server has answered, its own list is shown instead. It rolls for
/// armour itself, which the phone's log cannot know of, and leaves out what the
/// log names and the bag was never given (`SQLiteFightStore.submit`).
public enum FightSpoilsProjection {
    /// What a win left: the server's list, or the phone's own log in a fight
    /// the server never heard of.
    public static func visible(_ played: [ItemStack], credited result: FightResultPayload?) -> [ItemStack] {
        if case .won(let credited)? = result?.outcome { return visible(credited) }
        return visible(played)
    }

    /// A win's drops, with any coins stack removed. Every other stack, and
    /// its order, is unchanged.
    public static func visible(_ drops: [ItemStack]) -> [ItemStack] {
        drops.filter { $0.itemID != ItemCatalog.coins }
    }
}
