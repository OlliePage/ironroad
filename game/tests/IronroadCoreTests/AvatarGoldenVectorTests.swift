import Foundation
import Testing

@testable import IronroadCore

/// Checks the Swift determinism port (`game/sources/IronroadCore/Avatar/`)
/// against `game/tests/Fixtures/avatar/golden-vectors.json`, exported straight
/// from the Python reference implementation by
/// `tools/character/scripts/export_golden_vectors.py`. A drift between the
/// two languages -- the whole reason S3 exists -- fails here.
@Suite("Avatar golden vectors")
struct AvatarGoldenVectorTests {
    // ------------------------------------------------------------------
    // SHA256: independent of the fixture, pinned against Python's hashlib.
    // ------------------------------------------------------------------

    @Test("SHA-256 of the empty string")
    func sha256Empty() {
        #expect(
            SHA256.hexDigest([])
                == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    @Test("SHA-256 of \"abc\"")
    func sha256Abc() {
        #expect(
            SHA256.hexDigest(Array("abc".utf8))
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    @Test("SHA-256 of a 1000-byte input")
    func sha2561000Bytes() {
        let bytes = (0..<1000).map { UInt8($0 % 256) }
        #expect(
            SHA256.hexDigest(bytes)
                == "a8af099bf2e878609558dbf69d8f88f4a31040a8cf84b549a0cfa912f12ffc3f"
        )
    }

    // ------------------------------------------------------------------
    // The Appendix A canonical string, pinned from tools/character/README.md
    // independently of the fixture (belt and braces on top of the fixture
    // case with the same label below).
    // ------------------------------------------------------------------

    @Test("Appendix A canonical JSON matches the frozen byte string")
    func appendixACanonicalString() {
        let channels = AvatarChannels(
            massUpper: 474, massLower: 167, lean: 525,
            bearing: 295, weathering: 704, prayer: 1000
        )
        let canonical = AppearanceKey.canonicalJSON(channels: channels, worn: [:], aura: 4)
        #expect(
            canonical == "{\"aura\":4,\"channels\":[450,150,525,275,700,1000],"
                + "\"key_schema\":1,\"worn\":[null,null,null,null,null,null,"
                + "null,null,null,null,null]}"
        )
        #expect(
            SHA256.hexDigest(Array(canonical.utf8))
                == "75b94b50f889a0afc05f851b0c466cefdbfc2d9d12f8ed306f380ca1cf171095"
        )
    }

    // ------------------------------------------------------------------
    // The fixture itself.
    // ------------------------------------------------------------------

    @Test("channels_from_levels vectors")
    func channelsVectors() throws {
        let fixture = try Self.loadFixture()
        #expect(!fixture.channels.isEmpty)
        for testCase in fixture.channels {
            var levels: [Skill: Int] = [:]
            for (skillID, level) in testCase.levels {
                let skill = try #require(Skill(rawValue: skillID), "\(testCase.label)")
                levels[skill] = level
            }
            let got = AvatarChannels(levels: levels)
            #expect(got.massUpper == testCase.channels.massUpper, "\(testCase.label)")
            #expect(got.massLower == testCase.channels.massLower, "\(testCase.label)")
            #expect(got.lean == testCase.channels.lean, "\(testCase.label)")
            #expect(got.bearing == testCase.channels.bearing, "\(testCase.label)")
            #expect(got.weathering == testCase.channels.weathering, "\(testCase.label)")
            #expect(got.prayer == testCase.channels.prayer, "\(testCase.label)")
        }
    }

    @Test("display() vectors")
    func displayVectors() throws {
        let fixture = try Self.loadFixture()
        #expect(!fixture.display.isEmpty)
        for testCase in fixture.display {
            #expect(AvatarChannels.display(testCase.channel) == testCase.display, "\(testCase.channel)")
        }
    }

    @Test("auraTier() vectors")
    func auraTierVectors() throws {
        let fixture = try Self.loadFixture()
        #expect(!fixture.auraTier.isEmpty)
        for testCase in fixture.auraTier {
            #expect(
                AvatarChannels.auraTier(prayerLevel: testCase.prayerLevel) == testCase.tier,
                "\(testCase.prayerLevel)"
            )
        }
    }

    @Test("appearanceKey() vectors")
    func appearanceKeyVectors() throws {
        let fixture = try Self.loadFixture()
        #expect(!fixture.appearanceKey.isEmpty)
        for testCase in fixture.appearanceKey {
            let channels = AvatarChannels(
                massUpper: testCase.channels.massUpper,
                massLower: testCase.channels.massLower,
                lean: testCase.channels.lean,
                bearing: testCase.channels.bearing,
                weathering: testCase.channels.weathering,
                prayer: testCase.channels.prayer
            )
            let worn: [String: String?] = testCase.worn.mapValues { $0 }
            let canonical = AppearanceKey.canonicalJSON(
                channels: channels, worn: worn, aura: testCase.aura
            )
            #expect(canonical == testCase.canonical, "\(testCase.label)")
            let key = AppearanceKey.key(channels: channels, worn: worn, aura: testCase.aura)
            #expect(key == testCase.key, "\(testCase.label)")
        }
    }

    @Test("campState(idleDays:) vectors")
    func campStateVectors() throws {
        let fixture = try Self.loadFixture()
        #expect(!fixture.campState.isEmpty)
        for testCase in fixture.campState {
            let expected = try #require(CampState(rawValue: testCase.state), "\(testCase.idleDays)")
            #expect(CampState(idleDays: testCase.idleDays) == expected, "\(testCase.idleDays)")
        }
    }

    @Test("campTransitions(from:to:) vectors")
    func campTransitionsVectors() throws {
        let fixture = try Self.loadFixture()
        #expect(fixture.campTransitions.count == 36) // every ordered pair of six states
        for testCase in fixture.campTransitions {
            let from = try #require(CampState(rawValue: testCase.from))
            let to = try #require(CampState(rawValue: testCase.to))
            #expect(
                CampState.campTransitions(from: from, to: to) == testCase.clips,
                "\(testCase.from) -> \(testCase.to)"
            )
        }
    }

    @Test("bakeID() vectors")
    func bakeIDVectors() throws {
        let fixture = try Self.loadFixture()
        #expect(!fixture.bakeID.isEmpty)
        for testCase in fixture.bakeID {
            let got = BakeID.bakeID(
                key: testCase.key,
                profileSHA256: testCase.profileSHA256,
                bodyFingerprint: testCase.body,
                clipsFingerprint: testCase.clips,
                wornFingerprints: testCase.worn,
                campFingerprints: testCase.camp
            )
            #expect(got == testCase.bakeID, "\(testCase.label ?? "")")
        }
    }

    @Test("Slot order and camp prop order match the fixture's registry snapshot")
    func registryOrder() throws {
        let fixture = try Self.loadFixture()
        #expect(AppearanceKey.slotOrder == fixture.slotsInOrder)
        #expect(fixture.campPropsInOrder == ["pack_worn", "pack_ground", "fire", "bedroll"])
        #expect(fixture.campThresholds["standing"] == CampState.standing.thresholdDays)
        #expect(fixture.campThresholds["restless"] == CampState.restless.thresholdDays)
        #expect(fixture.campThresholds["seated"] == CampState.seated.thresholdDays)
        #expect(fixture.campThresholds["unpacked"] == CampState.unpacked.thresholdDays)
        #expect(fixture.campThresholds["fire"] == CampState.fire.thresholdDays)
        #expect(fixture.campThresholds["camped"] == CampState.camped.thresholdDays)
    }

    // ------------------------------------------------------------------

    private static func loadFixture() throws -> GoldenVectors {
        let url = try #require(
            Bundle.module.url(forResource: "golden-vectors", withExtension: "json")
        )
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(GoldenVectors.self, from: data)
    }
}

private struct GoldenVectors: Decodable {
    struct ChannelValues: Decodable {
        let massUpper: Int
        let massLower: Int
        let lean: Int
        let bearing: Int
        let weathering: Int
        let prayer: Int

        enum CodingKeys: String, CodingKey {
            case massUpper = "mass_upper"
            case massLower = "mass_lower"
            case lean, bearing, weathering, prayer
        }
    }

    struct ChannelsCase: Decodable {
        let label: String
        let levels: [String: Int]
        let channels: ChannelValues
    }

    struct DisplayCase: Decodable {
        let channel: Int
        let display: Int
    }

    struct AuraTierCase: Decodable {
        let prayerLevel: Int
        let tier: Int

        enum CodingKeys: String, CodingKey {
            case prayerLevel = "prayer_level"
            case tier
        }
    }

    struct AppearanceKeyCase: Decodable {
        let label: String
        let channels: ChannelValues
        let worn: [String: String]
        let aura: Int
        let canonical: String
        let key: String
    }

    struct CampStateCase: Decodable {
        let idleDays: Int
        let state: String

        enum CodingKeys: String, CodingKey {
            case idleDays = "idle_days"
            case state
        }
    }

    struct CampTransitionsCase: Decodable {
        let from: String
        let to: String
        let clips: [String]
    }

    struct BakeIDCase: Decodable {
        let label: String?
        let key: String
        let profileSHA256: String
        let body: String
        let clips: String
        let worn: [String]
        let camp: [String]
        let bakeID: String

        enum CodingKeys: String, CodingKey {
            case label, key, body, clips, worn, camp
            case profileSHA256 = "profile_sha256"
            case bakeID = "bake_id"
        }
    }

    let schema: Int
    let channels: [ChannelsCase]
    let display: [DisplayCase]
    let auraTier: [AuraTierCase]
    let appearanceKey: [AppearanceKeyCase]
    let campState: [CampStateCase]
    let campTransitions: [CampTransitionsCase]
    let bakeID: [BakeIDCase]
    let campThresholds: [String: Int]
    let slotsInOrder: [String]
    let campPropsInOrder: [String]

    enum CodingKeys: String, CodingKey {
        case schema, channels, display
        case auraTier = "aura_tier"
        case appearanceKey = "appearance_key"
        case campState = "camp_state"
        case campTransitions = "camp_transitions"
        case bakeID = "bake_id"
        case campThresholds = "camp_thresholds"
        case slotsInOrder = "slots_in_order"
        case campPropsInOrder = "camp_props_in_order"
    }
}
