// Generated from tools/world/ironroad_world/contract.py (world contract 1.0.0).
// Registry order is contract (§10): append only, never reorder. The parity
// fixture's registry block is compared against these values in
// WorldGeneratorParityTests, so a hand edit here fails a test.

extension WorldRegistry {
    /// The character contract's fifteen skill ids, §2.1 order.
    public static let skillIDs: [String] = ["chest", "back", "shoulders", "biceps", "triceps", "forearms", "quads", "hamstrings", "glutes", "calves", "core", "endurance", "conditioning", "flexibility", "prayer"]

    /// §2.3 and Appendix E: the fields the generator reads.
    public static let biomes: [WorldBiome] = [
        WorldBiome(
            ordinal: 0, id: "lowland_moor", affinity: [], floorPermille: 1000,
            heads: ["Moor", "Grey", "Low", "Sedge", "Peat", "Long"],
            tails: ["Gate", "Cairn", "Ford", "Hollow", "Rise", "Ditch"]
        ),
        WorldBiome(
            ordinal: 1, id: "basalt_quarry", affinity: ["chest", "back", "shoulders", "quads", "glutes"], floorPermille: 350,
            heads: ["Basalt", "Black", "Split", "Cold", "Hewn", "Slag"],
            tails: ["Face", "Cut", "Tip", "Step", "Shelf", "Pit"]
        ),
        WorldBiome(
            ordinal: 2, id: "pine_scarp", affinity: ["quads", "calves", "hamstrings"], floorPermille: 350,
            heads: ["Pine", "High", "Scarp", "Needle", "Ridge", "Far"],
            tails: ["Path", "Ledge", "Turn", "Stair", "Crag", "Watch"]
        ),
        WorldBiome(
            ordinal: 3, id: "flooded_causeway", affinity: ["endurance", "conditioning"], floorPermille: 350,
            heads: ["Drowned", "Reed", "Still", "Salt", "Grey", "Low"],
            tails: ["Causeway", "Ford", "Shallows", "Stake", "Weir", "Mere"]
        ),
        WorldBiome(
            ordinal: 4, id: "shingle_coast", affinity: ["endurance", "conditioning"], floorPermille: 350,
            heads: ["Shingle", "Salt", "Wind", "Gull", "Wrack", "Cold"],
            tails: ["Strand", "Head", "Point", "Stair", "Reach", "Skerry"]
        ),
        WorldBiome(
            ordinal: 5, id: "still_grove", affinity: ["prayer", "flexibility"], floorPermille: 350,
            heads: ["Still", "Green", "Quiet", "Moss", "Deep", "Old"],
            tails: ["Grove", "Shrine", "Well", "Bower", "Stone", "Yew"]
        ),
        WorldBiome(
            ordinal: 6, id: "forge_road", affinity: ["chest", "triceps", "shoulders", "forearms"], floorPermille: 350,
            heads: ["Iron", "Ember", "Cinder", "Black", "Hammer", "Bell"],
            tails: ["Road", "Yard", "Gate", "Chimney", "Trough", "Mile"]
        ),
        WorldBiome(
            ordinal: 7, id: "high_fell", affinity: ["core", "flexibility", "endurance"], floorPermille: 350,
            heads: ["High", "Fell", "Wind", "Bare", "Thin", "Wide"],
            tails: ["Top", "Saddle", "Tarn", "Edge", "Track", "Cairn"]
        ),
    ]

    /// §2.4.
    public static let weatherStates: [String] = ["clear", "overcast", "drizzle", "rain", "mist", "wind"]

    /// §2.8.
    public static let bosses: [WorldBoss] = [
        WorldBoss(ordinal: 0, id: "anvil", name: "The Anvil", tier: 1, lean: "max_hit"),
        WorldBoss(ordinal: 1, id: "warden", name: "The Drowned Warden", tier: 1, lean: "defence"),
        WorldBoss(ordinal: 2, id: "ash_king", name: "The Ash King", tier: 2, lean: "accuracy"),
        WorldBoss(ordinal: 3, id: "cairn_wight", name: "The Cairn Wight", tier: 2, lean: "defence"),
        WorldBoss(ordinal: 4, id: "reeve", name: "The Iron Reeve", tier: 3, lean: "max_hit"),
        WorldBoss(ordinal: 5, id: "pale_hart", name: "The Pale Hart", tier: 3, lean: "accuracy"),
        WorldBoss(ordinal: 6, id: "moss_witch", name: "The Moss Witch", tier: 1, lean: "accuracy"),
        WorldBoss(ordinal: 7, id: "quarry_king", name: "The Quarry King", tier: 2, lean: "max_hit"),
        WorldBoss(ordinal: 8, id: "drowned_abbot", name: "The Drowned Abbot", tier: 3, lean: "defence"),
    ]

    /// §4.5 step 21.
    public static let leans: [String] = ["max_hit", "accuracy", "defence"]

    /// §9.2: tails for every non-waypoint, non-boss kind.
    public static let kindTails: [String: [String]] = [
        "campfire": ["Hearth", "Rest", "Stones"],
        "merchant": ["Pedlar", "Stall", "Cart"],
        "treasure": ["Cache", "Hoard"],
        "event": ["Cairn", "Sign"],
    ]

    /// §4.4 step 16, indexed by `theta + 60` for `theta` in -60...60.
    static let sinE9Table: [Int64] = [
        -866025404, -857167301, -848048096, -838670568, -829037573, -819152044,
        -809016994, -798635510, -788010754, -777145961, -766044443, -754709580,
        -743144825, -731353702, -719339800, -707106781, -694658370, -681998360,
        -669130606, -656059029, -642787610, -629320391, -615661475, -601815023,
        -587785252, -573576436, -559192903, -544639035, -529919264, -515038075,
        -500000000, -484809620, -469471563, -453990500, -438371147, -422618262,
        -406736643, -390731128, -374606593, -358367950, -342020143, -325568154,
        -309016994, -292371705, -275637356, -258819045, -241921896, -224951054,
        -207911691, -190808995, -173648178, -156434465, -139173101, -121869343,
        -104528463, -87155743, -69756474, -52335956, -34899497, -17452406,
        0, 17452406, 34899497, 52335956, 69756474, 87155743,
        104528463, 121869343, 139173101, 156434465, 173648178, 190808995,
        207911691, 224951054, 241921896, 258819045, 275637356, 292371705,
        309016994, 325568154, 342020143, 358367950, 374606593, 390731128,
        406736643, 422618262, 438371147, 453990500, 469471563, 484809620,
        500000000, 515038075, 529919264, 544639035, 559192903, 573576436,
        587785252, 601815023, 615661475, 629320391, 642787610, 656059029,
        669130606, 681998360, 694658370, 707106781, 719339800, 731353702,
        743144825, 754709580, 766044443, 777145961, 788010754, 798635510,
        809016994, 819152044, 829037573, 838670568, 848048096, 857167301,
        866025404,
    ]
    static let cosE9Table: [Int64] = [
        500000000, 515038075, 529919264, 544639035, 559192903, 573576436,
        587785252, 601815023, 615661475, 629320391, 642787610, 656059029,
        669130606, 681998360, 694658370, 707106781, 719339800, 731353702,
        743144825, 754709580, 766044443, 777145961, 788010754, 798635510,
        809016994, 819152044, 829037573, 838670568, 848048096, 857167301,
        866025404, 874619707, 882947593, 891006524, 898794046, 906307787,
        913545458, 920504853, 927183855, 933580426, 939692621, 945518576,
        951056516, 956304756, 961261696, 965925826, 970295726, 974370065,
        978147601, 981627183, 984807753, 987688341, 990268069, 992546152,
        994521895, 996194698, 997564050, 998629535, 999390827, 999847695,
        1000000000, 999847695, 999390827, 998629535, 997564050, 996194698,
        994521895, 992546152, 990268069, 987688341, 984807753, 981627183,
        978147601, 974370065, 970295726, 965925826, 961261696, 956304756,
        951056516, 945518576, 939692621, 933580426, 927183855, 920504853,
        913545458, 906307787, 898794046, 891006524, 882947593, 874619707,
        866025404, 857167301, 848048096, 838670568, 829037573, 819152044,
        809016994, 798635510, 788010754, 777145961, 766044443, 754709580,
        743144825, 731353702, 719339800, 707106781, 694658370, 681998360,
        669130606, 656059029, 642787610, 629320391, 615661475, 601815023,
        587785252, 573576436, 559192903, 544639035, 529919264, 515038075,
        500000000,
    ]
}
