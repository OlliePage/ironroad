import IronroadCore
import Testing

@testable import Ironroad

/// M8: the appearance key and bake id computed from `PreviewSkillState`'s
/// levels must equal the golden vector for those exact levels --
/// `game/tests/Fixtures/avatar/golden-vectors.json`'s `"preview_skill_state_dressed"`
/// (`appearance_key`) and `"preview_skill_state_dressed_real_fingerprints"`
/// (`bake_id`) entries, pinned here rather than loaded at runtime (AppsTests
/// has no resource path onto the repo-level `game/tests/Fixtures/`, unlike the
/// SwiftPM `IronroadCoreTests` target). Both values were read directly out
/// of that committed, generated file, not invented.
@Suite("PreviewSkillState matches the golden vector")
struct PreviewSkillStateGoldenVectorTests {
    private static let expectedAppearanceKey =
        "f654a41f20e1b358e9343ebb1ce126eb21f1f345f8683814f1e384cf1aaa37e6"
    private static let expectedBakeID =
        "7d6429454ce52c1ce6eeba5803102b429b38996feac3303ef5877e51ad96cc9a"

    private static var previewLevels: [Skill: Int] {
        Dictionary(uniqueKeysWithValues: PreviewSkillState.skills.map { ($0.skill, $0.level) })
    }

    @Test("Appearance key from PreviewSkillState's levels, dressed in tunic_linen and spear_ash, matches the golden vector")
    func appearanceKeyMatchesGoldenVector() {
        let levels = Self.previewLevels
        let channels = AvatarChannels(levels: levels)
        let aura = AvatarChannels.auraTier(prayerLevel: levels[.prayer] ?? 1)
        let worn: [String: String?] = ["body": "tunic_linen", "weapon": "spear_ash"]

        let key = AppearanceKey.key(channels: channels, worn: worn, aura: aura)
        #expect(key == Self.expectedAppearanceKey)
    }

    @Test("Bake id from that appearance key and the real committed manifest fingerprints matches the golden vector")
    func bakeIDMatchesGoldenVector() {
        let levels = Self.previewLevels
        let channels = AvatarChannels(levels: levels)
        let aura = AvatarChannels.auraTier(prayerLevel: levels[.prayer] ?? 1)
        let worn: [String: String?] = ["body": "tunic_linen", "weapon": "spear_ash"]
        let key = AppearanceKey.key(channels: channels, worn: worn, aura: aura)

        // Fingerprints read from the committed design/assets/character/*/*.manifest.json
        // files by tools/character/scripts/export_golden_vectors.py; worn in
        // §2.8 slot order (weapon, slot 4, before body, slot 5).
        let bodyFingerprint = "0fe8327b2562dab9d66bdc05e1a37b1223e8165901bf4df494bae49db486ce40"
        let clipsFingerprint = "3baeec411896c4d98fca47db8bdfeb51a8ba9143297ab7a7881e9e58638e4640"
        let spearAshFingerprint = "47d61f2c5b2c57649c9ae7c747311f87c9b24d612a927e45772a4f48e3e9dcab"
        let tunicLinenFingerprint = "dd73d89287f366c9368556eebeca70d32abea664d108c5e49e1f7f55e5c76e2a"
        let campFingerprints = [
            "1e484656ce0206703a7ee3b0f180ef63b2df467be3ce040a032d6cf903035c01", // pack_worn
            "3e175d5666eb2910f758e16c939bc9710a767aba67cff6717106e66a84ca0069", // pack_ground
            "cf432877dcfb9eae406cf38b5eebfc0719a2cef7a32d7f0e06759e2927ebac78", // fire
            "3f7f7dd5d0c24a2e7f3c9a5119177441d2b07b4a0bbe9593e6ef0475b32d76ea" // bedroll
        ]
        // design/assets/character/profiles/journey.json did not exist when the
        // fixture was generated (plan A writes it); this is the fixed
        // placeholder sha the export script fell back to, recorded in the
        // fixture's "notes".
        let profileSHA256 = String(repeating: "0", count: 64)

        let bakeID = BakeID.bakeID(
            key: key,
            profileSHA256: profileSHA256,
            bodyFingerprint: bodyFingerprint,
            clipsFingerprint: clipsFingerprint,
            wornFingerprints: [spearAshFingerprint, tunicLinenFingerprint],
            campFingerprints: campFingerprints
        )
        #expect(bakeID == Self.expectedBakeID)
    }
}
