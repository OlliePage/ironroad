/// The §9.5 bake id: SHA-256 of the appearance key and every fingerprint hex
/// string, concatenated with no separators. A direct port of
/// `ironroad_character.appearance.bake_id`.
public enum BakeID {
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
        return SHA256.hexDigest(Array(payload.utf8))
    }
}
