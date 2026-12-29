/// The §9.3 appearance key: canonical JSON of the displayed channels, the
/// worn items and the aura tier, then SHA-256 hex. A direct port of
/// `ironroad_character.appearance.appearance_key`, which itself calls
/// `mathutil.canonical_json` (`json.dumps(payload, sort_keys=True,
/// separators=(",", ":"), ensure_ascii=True)`) on a payload with exactly
/// four keys -- `aura`, `channels`, `key_schema`, `worn` -- which is already
/// their sorted order, so the field order below needs no runtime sort.
public enum AppearanceKey {
    /// The eleven §2.8 equipment slots, in the fixed order the contract's
    /// `worn` array uses. Copied from `contract.SLOTS`' `id` column in
    /// `tools/character/ironroad_character/contract.py`.
    public static let slotOrder: [String] = [
        "head", "cape", "neck", "ammunition", "weapon",
        "body", "shield", "legs", "hands", "feet", "ring"
    ]

    /// The canonical JSON byte string for one appearance-key payload, as
    /// UTF-8 (identical to ASCII here: every value is an integer, `null`, or
    /// an item id string, and `ensure_ascii` guarantees the Python side's
    /// output is ASCII too).
    ///
    /// `worn` maps a slot id (from `slotOrder`) to a worn item id; a slot
    /// absent from `worn` is treated as empty, mirroring Python's
    /// `worn.get(slot.id)`.
    public static func canonicalJSON(
        channels: AvatarChannels,
        worn: [String: String?],
        aura: Int,
        keySchema: Int = 1
    ) -> String {
        let displayedChannels = [
            AvatarChannels.display(channels.massUpper),
            AvatarChannels.display(channels.massLower),
            AvatarChannels.display(channels.lean),
            AvatarChannels.display(channels.bearing),
            AvatarChannels.display(channels.weathering),
            AvatarChannels.display(channels.prayer)
        ]
        let wornArray = slotOrder.map { slot in jsonValue(worn[slot] ?? nil) }

        var json = "{"
        json += "\"aura\":\(aura),"
        json += "\"channels\":[\(displayedChannels.map(String.init).joined(separator: ","))],"
        json += "\"key_schema\":\(keySchema),"
        json += "\"worn\":[\(wornArray.joined(separator: ","))]"
        json += "}"
        return json
    }

    /// SHA-256 hex of `canonicalJSON(...)`'s UTF-8 bytes.
    public static func key(
        channels: AvatarChannels,
        worn: [String: String?],
        aura: Int,
        keySchema: Int = 1
    ) -> String {
        let canonical = canonicalJSON(
            channels: channels, worn: worn, aura: aura, keySchema: keySchema
        )
        return SHA256.hexDigest(Array(canonical.utf8))
    }

    private static func jsonValue(_ value: String?) -> String {
        guard let value else { return "null" }
        return jsonString(value)
    }

    /// Minimal JSON string escaping matching `json.dumps(..., ensure_ascii=True)`:
    /// quote and backslash are escaped, the common control-character
    /// shorthands are used, every other control character or non-ASCII
    /// scalar becomes a `\uXXXX` escape (a surrogate pair above the BMP).
    /// Every worn item id in this codebase is plain ASCII, but this is the
    /// canonical-JSON primitive the appearance key's byte-identity with
    /// Python depends on, so it does not assume that.
    private static func jsonString(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"":
                result += "\\\""
            case "\\":
                result += "\\\\"
            case "\n":
                result += "\\n"
            case "\r":
                result += "\\r"
            case "\t":
                result += "\\t"
            case "\u{08}":
                result += "\\b"
            case "\u{0C}":
                result += "\\f"
            default:
                if scalar.value < 0x20 || scalar.value > 0x7E {
                    if scalar.value > 0xFFFF {
                        let v = scalar.value - 0x10000
                        let high = 0xD800 + (v >> 10)
                        let low = 0xDC00 + (v & 0x3FF)
                        result += "\\u" + hex4(high) + "\\u" + hex4(low)
                    } else {
                        result += "\\u" + hex4(scalar.value)
                    }
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        result += "\""
        return result
    }

    private static func hex4(_ value: UInt32) -> String {
        let hexDigits: [Character] = [
            "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "a", "b", "c", "d", "e", "f"
        ]
        var chars: [Character] = []
        for shift in stride(from: 12, through: 0, by: -4) {
            chars.append(hexDigits[Int((value >> UInt32(shift)) & 0xF)])
        }
        return String(chars)
    }
}
