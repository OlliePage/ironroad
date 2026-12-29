/// The §9.5 bake id: SHA-256 of the appearance key and every fingerprint hex
/// string, concatenated with no separators. A direct port of
/// `ironroad_character.appearance.bake_id`.
public enum BakeID {
    /// The four §2.14 camp props, in the fixed order the contract's
    /// `camp_fps` argument uses. Copied from `contract.CAMP_PROPS`' `id`
    /// column in `tools/character/ironroad_character/contract.py`.
    public static let campPropOrder: [String] = ["pack_worn", "pack_ground", "fire", "bedroll"]

    /// `wornFingerprints` is the fingerprint of each non-null worn item's
    /// manifest, in §2.8 slot order (`AppearanceKey.slotOrder`);
    /// `campFingerprints` is the fingerprint of each §2.14 camp prop's
    /// manifest, in registry order. No separators are inserted between the
    /// concatenated hex strings, per §9.5.
    public static func bakeID(
        key: String,
        profileSHA256: String,
        bodyFingerprint: String,
        clipsFingerprint: String,
        wornFingerprints: [String],
        campFingerprints: [String]
    ) -> String {
        var payload = key
        payload += profileSHA256
        payload += bodyFingerprint
        payload += clipsFingerprint
        for fingerprint in wornFingerprints {
            payload += fingerprint
        }
        for fingerprint in campFingerprints {
            payload += fingerprint
        }
        // Python hashes this payload as `.encode("ascii")` (appearance.bake_id);
        // `.utf8` here produces identical bytes because every concatenated
        // piece is a lowercase hex string, which is pure ASCII.
        return SHA256.hexDigest(Array(payload.utf8))
    }
}
