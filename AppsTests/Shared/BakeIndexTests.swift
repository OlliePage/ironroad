import Foundation
import IronroadCore
import Testing

@testable import Ironroad

@Suite("BakeIndex bake-id matching (M3, M4)")
struct BakeIndexMatchingTests {
    private static let liveKey = String(repeating: "a", count: 64)
    private static let otherKey = String(repeating: "b", count: 64)
    private static let bodyFP = String(repeating: "1", count: 64)
    private static let clipsFP = String(repeating: "2", count: 64)
    private static let journeyProfileSHA = String(repeating: "3", count: 64)
    private static let equipmentProfileSHA = String(repeating: "4", count: 64)
    private static let weaponFP = String(repeating: "5", count: 64)
    private static let campFPs: [String: String] = [
        "pack_worn": String(repeating: "6", count: 64),
        "pack_ground": String(repeating: "7", count: 64),
        "fire": String(repeating: "8", count: 64),
        "bedroll": String(repeating: "9", count: 64)
    ]

    /// A fixture index with one real entry per profile, both dressed with
    /// the same worn weapon, so a match must key on profile id (and the
    /// bake id itself) rather than picking whichever entry comes first.
    private static func fixtureIndex() -> (index: BakeIndex, journeyBakeID: String, equipmentBakeID: String) {
        let wornFPs = AppearanceKey.slotOrder.compactMap { $0 == "weapon" ? weaponFP : nil }
        let campFPsOrdered = BakeID.campPropOrder.compactMap { campFPs[$0] }

        let journeyBakeID = BakeID.bakeID(
            key: liveKey, profileSHA256: journeyProfileSHA, bodyFingerprint: bodyFP,
            clipsFingerprint: clipsFP, wornFingerprints: wornFPs, campFingerprints: campFPsOrdered
        )
        let equipmentBakeID = BakeID.bakeID(
            key: liveKey, profileSHA256: equipmentProfileSHA, bodyFingerprint: bodyFP,
            clipsFingerprint: clipsFP, wornFingerprints: wornFPs, campFingerprints: campFPsOrdered
        )

        let journeyEntry = BakeIndex.Entry(
            appearanceKey: liveKey, profileID: "journey", bodyFingerprint: bodyFP,
            clipsFingerprint: clipsFP, wornFingerprints: ["weapon": weaponFP],
            campFingerprints: campFPs, profileSHA256: journeyProfileSHA
        )
        let equipmentEntry = BakeIndex.Entry(
            appearanceKey: liveKey, profileID: "equipment", bodyFingerprint: bodyFP,
            clipsFingerprint: clipsFP, wornFingerprints: ["weapon": weaponFP],
            campFingerprints: campFPs, profileSHA256: equipmentProfileSHA
        )

        let index = BakeIndex(
            schema: 1,
            defaultBakeID: journeyBakeID,
            bakes: [journeyBakeID: journeyEntry, equipmentBakeID: equipmentEntry]
        )
        return (index, journeyBakeID, equipmentBakeID)
    }

    @Test("Matches the journey entry for the journey profile")
    func matchesJourneyEntry() {
        let fixture = Self.fixtureIndex()
        #expect(fixture.index.matchingBakeID(forKey: Self.liveKey, profileID: "journey") == fixture.journeyBakeID)
    }

    @Test("Matches the equipment entry for the equipment profile, not the journey one")
    func matchesEquipmentEntry() {
        let fixture = Self.fixtureIndex()
        #expect(fixture.index.matchingBakeID(forKey: Self.liveKey, profileID: "equipment") == fixture.equipmentBakeID)
        #expect(fixture.index.matchingBakeID(forKey: Self.liveKey, profileID: "equipment") != fixture.journeyBakeID)
    }

    @Test("A live key that does not recompute either entry's bake id matches neither profile")
    func nonMatchingKeyMatchesNothing() {
        let fixture = Self.fixtureIndex()
        #expect(fixture.index.matchingBakeID(forKey: Self.otherKey, profileID: "journey") == nil)
        #expect(fixture.index.matchingBakeID(forKey: Self.otherKey, profileID: "equipment") == nil)
    }

    @Test("A profile id with no entries matches nothing, even with the right key")
    func unknownProfileMatchesNothing() {
        let fixture = Self.fixtureIndex()
        #expect(fixture.index.matchingBakeID(forKey: Self.liveKey, profileID: "no_such_profile") == nil)
    }
}

@Suite("BundledBakeStore index decoding (M7)")
struct BundledBakeStoreDecodingTests {
    @Test("No index.json (nil data) is not an error: falls back to an empty index silently")
    func nilDataIsNotAnError() {
        var reportedErrors = 0
        let store = BundledBakeStore(
            bundle: .main, indexData: nil, onIndexDecodeError: { _ in reportedErrors += 1 }
        )
        #expect(store.index.bakes.isEmpty)
        #expect(reportedErrors == 0)
    }

    @Test("A full index fixture with one entry per profile decodes correctly")
    func decodesFullIndexFixture() {
        let json = """
        {"schema": 1, "default_bake_id": "bake-journey",
         "bakes": {
           "bake-journey": {"appearance_key": "k", "profile_id": "journey",
             "body_fingerprint": "b", "clips_fingerprint": "c",
             "worn_fingerprints": {"weapon": "w"},
             "camp_fingerprints": {"pack_worn": "1", "pack_ground": "2", "fire": "3", "bedroll": "4"},
             "profile_sha256": "p1"},
           "bake-equipment": {"appearance_key": "k", "profile_id": "equipment",
             "body_fingerprint": "b", "clips_fingerprint": "c",
             "worn_fingerprints": {"weapon": "w"},
             "camp_fingerprints": {"pack_worn": "1", "pack_ground": "2", "fire": "3", "bedroll": "4"},
             "profile_sha256": "p2"}
         }}
        """
        var reportedErrors = 0
        let store = BundledBakeStore(
            bundle: .main, indexData: Data(json.utf8), onIndexDecodeError: { _ in reportedErrors += 1 }
        )
        #expect(reportedErrors == 0)
        #expect(store.index.bakes.count == 2)
        #expect(store.index.bakes["bake-journey"]?.profileID == "journey")
        #expect(store.index.bakes["bake-equipment"]?.profileID == "equipment")
        #expect(store.defaultBakeID == "bake-journey")
    }

    @Test("A malformed index.json (a required key missing) is reported, not silently swallowed")
    func malformedIndexIsReported() {
        // "profile_id" is missing from this entry.
        let json = """
        {"schema": 1, "default_bake_id": null,
         "bakes": {"bake-1": {"appearance_key": "k",
           "body_fingerprint": "b", "clips_fingerprint": "c",
           "worn_fingerprints": {}, "camp_fingerprints": {}, "profile_sha256": "p"}}}
        """
        var reportedError: Error?
        let store = BundledBakeStore(
            bundle: .main, indexData: Data(json.utf8), onIndexDecodeError: { reportedError = $0 }
        )
        #expect(reportedError != nil)
        #expect(store.index.bakes.isEmpty, "falls back to an empty index rather than crashing")
    }
}
