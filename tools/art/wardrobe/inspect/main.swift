// Build on macOS with the app's EquippedPortrait.swift, PhysiqueRaster.swift and IronroadCore.
// inspect <PortraitGear> <empty output directory> cases|native|matrix|edges|fitting|pieces|controls
// The manifest records what was rendered. Visual approval belongs to the two reviewers.
import CoreGraphics
import Foundation
import ImageIO
import IronroadCore

typealias Kit = [WornSlot: ItemID]
typealias Levels = [Skill: Int]
enum Mode: String { case cases, native, matrix, edges, fitting, pieces, controls }
struct InspectionError: Error { let context: String }
func require(_ condition: Bool, _ context: String) throws {
    if !condition { throw InspectionError(context: context) }
}

struct Entry: Encodable {
    let file, pose: String
    let width, height: Int
    let detail, rival: Bool
    let levels: [String: Int]
    let equipment: [String: String]
    let showGear: Bool? // Only the edge series includes hidden gear.
    let blockedShield: String?
}

func levels(_ upper: Int, _ lower: Int? = nil) -> Levels {
    let legs: Set<Skill> = [.quads, .hamstrings, .glutes, .calves]
    return Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, legs.contains($0) ? lower ?? upper : upper) })
}

struct Inspection {
    let art: EquippedPortraitArt
    let output: URL
    let ladder = OutfitGrade.allCases.map { OutfitLadder.live.pieces(in: $0) }
    let slots = OutfitLadder.slots
    var manifest = [Entry]()
    var rows = [[String: String]]()
    var seen = [String: OwnBody]()

    mutating func pair(_ name: String, _ skills: Levels, _ kit: Kit, hidden: Bool = false) throws {
        let body = OwnBody(levels: skills, worn: kit)
        if let previous = seen[name] {
            try require(previous == body && !hidden, "Repeated filename for different inputs: " + name)
            return
        }
        try require(!name.contains("/") && kit.allSatisfy { ItemCatalog.item($0.value)?.slot == $0.key }, name)
        seen[name] = body
        let two = kit[.weapon].map(ItemCatalog.isTwoHanded) == true
        let pose = (two ? "two-" : "one-") + body.frontPortrait
        let width = two ? 640 : kit[.weapon] == nil ? 552 : 720
        var visible = kit
        if two { visible[.shield] = nil }
        for rival in [false, true] {
            let subject = PortraitSubject(traveller: body, rival: rival)
            let file = name + (rival ? "-rook.png" : "-player.png")
            try require(subject.rival == rival && subject.build == body.withoutClothing &&
                        subject.figure == pose && subject.worn == visible, "Subject mismatch: " + file)
            try autoreleasepool {
                let url = output.appendingPathComponent(file)
                guard let image = art.render(subject, detail: true, showGear: !hidden),
                      let encoder = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
                else { throw InspectionError(context: "Missing render: " + file) }
                try require(image.width == width && image.height == 805, "Wrong canvas: " + file)
                CGImageDestinationAddImage(encoder, image, nil)
                try require(CGImageDestinationFinalize(encoder), "PNG write failed: " + file)
                manifest.append(Entry(file: file, pose: subject.figure, width: image.width, height: image.height,
                    detail: true, rival: subject.rival,
                    levels: Dictionary(uniqueKeysWithValues: skills.map { ($0.key.rawValue, $0.value) }),
                    equipment: Dictionary(uniqueKeysWithValues: subject.worn.map { ($0.key.rawValue, $0.value.rawValue) }),
                    showGear: hidden ? false : nil, blockedShield: two ? kit[.shield]?.rawValue : nil))
            }
        }
    }

    // Preserve the original continuity audit's rows, item choices and filenames.
    // Only the progression comparison applies requirements. Stress cases below
    // deliberately show high-level pieces on every reference physique.
    mutating func progression(_ mode: Mode) throws {
        for level in mode == .cases ? [5, 40, 99] : Array(1...99) {
            let skills = mode == .cases ? Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) }) : levels(level)
            let stage = OwnBody.stage(level: level)
            var eligible = Kit(), code = ""
            for (i, slot) in slots.enumerated() {
                if let grade = ladder.indices.last(where: { ladder[$0][i].requirement!.level <= level }) {
                    eligible[slot] = ladder[grade][i].id
                    code += String(grade + 1)
                }
            }
            let full = eligible.count == slots.count
            if !full { code = "" }
            let suit = full ? eligible : [:]
            var row = ["level": String(level), "stage": String(stage), "code": code]
            var kits: [(String, Kit)]
            if mode == .cases {
                let cowl: Kit = [.head: "abbey_cowl"]
                let vest = cowl.adding(.body, "leather_jerkin")
                let abbey = vest.adding(.hands, "abbey_handwraps")
                kits = [("cowl", cowl), ("vest", vest), ("abbey", abbey), ("axe", [.weapon: "wood_axe"]),
                        ("blue", abbey.adding(.weapon, "ironbound_barbell")), ("changed", abbey.adding(.feet, "wayfarer_boots"))]
            } else {
                kits = [("linen", [:]), ("armour", suit), ("barbell", suit.adding(.weapon, "ironbound_barbell")),
                        ("ring", [.ring: "lotus_band"]), ("lift", [.weapon: "ironbound_barbell"]),
                        ("hood", [.head: "leather_hood"]), ("first", eligible), ("jerkin", [.body: "leather_jerkin"]),
                        ("boots", [.feet: "wayfarer_boots"])]
                if level >= 5 { kits.append(("grips", [.hands: "leather_palm_guards"])) }
            }
            for (label, kit) in kits {
                var name = "\(level)-\(label)"
                if mode == .native {
                    let key = (label == "barbell" ? "two-" : "one-") + code
                    let shared = ["linen", "armour", "barbell"].contains(label) || (label == "first" && full)
                    name = "\(stage)-" + (shared ? (kit.isEmpty ? "plain" : key) : label)
                }
                try require(kit.values.allSatisfy { (ItemCatalog.item($0)?.requirement?.level ?? 1) <= level }, name)
                row[label] = name
                try pair(name, skills, kit)
            }
            rows.append(row)
        }
        try require(manifest.count == (mode == .cases ? 36 : 408), "Continuity audit coverage changed")
    }

    /// The comparison page can hold clothing fixed while changing the tool.
    /// A same-stage control isolates the wearer even when the weapon is hidden.
    mutating func controls() throws {
        for level in 1...99 {
            let stage = OwnBody.stage(level: level)
            var kit = Kit(), code = ""
            for (i, slot) in slots.enumerated() {
                if let grade = ladder.indices.last(where: { ladder[$0][i].requirement!.level <= level }) {
                    kit[slot] = ladder[grade][i].id
                    code += String(grade + 1)
                }
            }
            if kit.count < slots.count { kit = [:]; code = "" }
            var row = ["level": String(level), "stage": String(stage), "code": code]
            for (label, id) in [("axe", ItemID(rawValue: "wood_axe")), ("lift", ItemID(rawValue: "ironbound_barbell"))] {
                let name = String(stage) + "-" + label
                try pair(name, levels(level), [.weapon:id])
                let full = code.isEmpty ? name : name + "-" + code
                try pair(full, levels(level), kit.adding(.weapon, id))
                row[label] = name
                row[label+"Kit"] = full
                row[label+"Allowed"] = String(level >= (ItemCatalog.item(id)?.requirement?.level ?? 1))
                if level % 5 == 1 {
                    let dressed = Dictionary(uniqueKeysWithValues: zip(slots, ladder[stage % 4].map(\.id)))
                    try pair(name+"-bare", levels(level), [.weapon:id], hidden:true)
                    try pair(name+"-hidden", levels(level), dressed.adding(.weapon,id), hidden:true)
                }
            }
            rows.append(row)
        }
    }

    mutating func matrix() throws {
        let builds = [(1, 1), (20, 20), (40, 40), (60, 60), (80, 80), (99, 99), (20, 80), (80, 20)]
        var suits = [String: Kit]()
        for grade in ladder.indices.dropLast() {
            for mask in 0..<(1 << slots.count) {
                var kit = Kit(), code = ""
                for (i, slot) in slots.enumerated() {
                    let n = grade + ((mask >> i) & 1)
                    kit[slot] = ladder[n][i].id
                    code += String(n + 1)
                }
                suits[code] = kit
            }
        }
        try require(suits.count == 94 && Set(suits.values).count == 94, "Expected 94 different suits")
        for (code, kit) in suits.sorted(by: { $0.key < $1.key }) {
            for (upper, lower) in builds {
                let name = "\(code)-\(upper)-\(lower)"
                rows.append(["code": code, "upper": String(upper), "lower": String(lower), "one": name + "-one", "two": name + "-two"])
                try pair(name + "-one", levels(upper, lower), kit.adding(.weapon, "wood_axe"))
                try pair(name + "-two", levels(upper, lower), kit.adding(.weapon, "ironbound_barbell"))
            }
        }
        try require(manifest.count == 94 * 2 * 8 * 2, "Incomplete suit matrix")
    }

    mutating func fitting() throws {
        for (pose, tool) in [("one", ItemID(rawValue:"wood_axe")), ("two", ItemID(rawValue:"ironbound_barbell"))] {
            for (grade, pieces) in ladder.enumerated() {
                let key = pose + "-grade-" + String(grade+1)
                let kit = Dictionary(uniqueKeysWithValues:zip(slots, pieces.map(\.id))).adding(.weapon,tool)
                for slot in slots {
                    var parts=kit
                    parts[slot]=nil
                    try pair(key+"-without-"+slot.rawValue,levels(40),parts)
                    try pair("only-"+pose+"-"+String(grade+1)+"-"+slot.rawValue,levels(40),[slot:kit[slot]!, .weapon:tool])
                }
                try pair(key,levels(40),kit)
                try pair(key+"-legs",levels(40),[.legs:kit[.legs]!, .feet:kit[.feet]!, .weapon:tool])
                try pair(key+"-wayfarer",levels(40),[.legs:kit[.legs]!, .feet:"wayfarer_boots", .weapon:tool])
                try pair(key+"-early",levels(1),kit)
                try pair(key+"-peak",levels(99),kit)
            }
            for item in ItemCatalog.all where item.slot == .hands {
                let id = item.id
                try pair(pose+"-"+id.rawValue,levels(40),[.hands:id,.weapon:tool])
                if pose == "one" {
                    for other: ItemID in ["ash_spear", "quarry_blade"] {
                        try pair(other.rawValue+"-"+id.rawValue,levels(40),[.hands:id,.weapon:other])
                    }
                }
            }
            try pair(pose+"-outfit20",levels(40),[.head:"leather_hood",.body:"strongmans_harness",.legs:"leather_leggings",.hands:"leather_palm_guards",.feet:"wooden_heeled_boots",.weapon:tool])
        }
        for item in ItemCatalog.all where item.slot == .weapon {
            try pair("single-"+item.id.rawValue,levels(40),[.weapon:item.id])
        }
    }

    mutating func pieces() throws {
        let sets: [(String, Kit)] = [
            ("abbey", [.head:"abbey_cowl", .body:"abbey_robe", .legs:"abbey_robe_skirt", .hands:"abbey_handwraps", .feet:"rope_sandals"]),
            ("still", [.head:"still_hour_cowl", .body:"still_hour_robe", .legs:"still_hour_skirt", .hands:"still_hour_handwraps", .feet:"still_hour_slippers"]),
            ("wave", [.head:"tidewalker_hood", .body:"tidewalker_coat", .legs:"tidewalker_breeches", .hands:"tidewalker_gloves", .feet:"tidewalker_boots"]),
            ("trail", [.head:"fellrunners_cap", .body:"fellrunners_vest", .legs:"fellrunners_breeches", .hands:"fellrunners_gloves", .feet:"fellrunners_studs"]),
            ("23222", [.head:"ironbound_headguard", .body:"plate_cuirass", .legs:"quilted_knee_wraps", .hands:"knurled_gauntlets", .feet:"wooden_heeled_boots"]),
            ("23223", [.head:"ironbound_headguard", .body:"plate_cuirass", .legs:"quilted_knee_wraps", .hands:"knurled_gauntlets", .feet:"plate_sabatons"]),
            ("23111", [.head:"ironbound_headguard", .body:"plate_cuirass", .legs:"leather_leggings", .hands:"leather_palm_guards", .feet:"wayfarer_boots"]),
            ("silver", [.body:"silver_stag_cuirass", .legs:"plate_greaves", .feet:"plate_sabatons"]),
            ("gold", [.body:"golden_stag_cuirass", .legs:"blackiron_greaves", .feet:"blackiron_sabatons"]),
            ("mail", [.head:"chain_coif", .body:"chain_hauberk", .legs:"plate_greaves", .feet:"plate_sabatons"]),
            ("traveller", [.head:"chain_coif", .body:"chain_hauberk", .legs:"chain_leggings", .feet:"roadwarden_boots"]),
            ("road", [.body:"linen_vest", .hands:"linen_wrist_wraps", .legs:"heather_kilt", .feet:"hobnailed_boots"])
        ]
        for (key,kit) in sets {
            for (name, tool) in [("one", ItemID(rawValue: "wood_axe")), ("two", ItemID(rawValue: "ironbound_barbell"))] {
                for level in [1,40,99] {
                    try pair(name+"-"+String(level)+"-set-"+key,levels(level),kit.adding(.weapon,tool))
                }
            }
        }

        let trousers: [(ItemID, ItemID)] = [("chain_leggings", "tidewalker_boots"),
            ("still_hour_skirt", "roadwarden_boots"), ("abbey_robe_skirt", "rope_sandals")]
        for (legs, boots) in trousers {
            for (name, tool) in [("one", ItemID(rawValue: "wood_axe")), ("two", ItemID(rawValue: "ironbound_barbell"))] {
                try pair(name + "-mixed-" + legs.rawValue, levels(40),
                         [.legs: legs, .feet: boots, .weapon: tool])
            }
        }
        for item in ItemCatalog.all {
            guard let slot = item.slot, slot != .weapon else { continue }
            for level in [1, 40, 99] {
                for (name, tool) in [("one", ItemID(rawValue: "wood_axe")), ("two", ItemID(rawValue: "ironbound_barbell"))] {
                    if name == "two" && slot == .shield { continue }
                    try pair(name + "-" + String(level) + "-" + item.id.rawValue,
                             levels(level), [slot: item.id, .weapon: tool])
                }
            }
        }
    }

    mutating func edges() throws {
        let middle = levels(40)
        try pair("empty", middle, [:])
        for skill in Skill.lifting {
            try pair("empty-only-\(skill.rawValue)", [skill: 99], [:])
        }
        var transition = levels(50)
        for skill in [Skill.chest, .back, .shoulders] { transition[skill] = 51 }
        try pair("mixed-biceps-50", transition, [:])
        transition[.biceps] = 51
        try pair("mixed-biceps-51", transition, [:])
        for item in ItemCatalog.all {
            guard let slot = item.slot else { continue }
            let name = "single-" + item.id.rawValue
            let kit = [slot: item.id]
            try pair(name, middle, kit)
            if slot == .weapon {
                try pair(name + "-gauntlets", middle, kit.adding(.hands, "plate_gauntlets"))
            } else {
                try pair(name + "-axe", middle, kit.adding(.weapon, "wood_axe"))
                try pair(name + "-barbell", middle, kit.adding(.weapon, "ironbound_barbell"))
            }
        }
        let grips: [(String, ItemID)] = [("one", "wood_axe"), ("two", "ironbound_barbell")]
        for (pose, weapon) in grips {
            let held: Kit = [.weapon: weapon]
            try pair(pose + "-hidden", middle, held, hidden: true)
            for (grade, pieces) in ladder.enumerated() {
                let name = "\(pose)-grade-\(grade + 1)"
                let suit = Dictionary(uniqueKeysWithValues: zip(slots, pieces.map(\.id))).adding(.weapon, weapon)
                try pair(name, middle, suit)
                try pair(name + "-hidden", middle, suit, hidden: true)
                for (i, slot) in slots.enumerated() {
                    var partial = suit
                    partial[slot] = nil
                    try pair(name + "-without-" + slot.rawValue, middle, partial)
                    let next = (i + 1) % slots.count
                    let neighbour = grade + 1 < ladder.count ? grade + 1 : grade - 1
                    partial[slots[next]] = ladder[neighbour][next].id
                    try pair(name + "-mixed-without-" + slot.rawValue, middle, partial)
                }
                for item in ItemCatalog.all {
                    guard let slot = item.slot, [.ring, .neck, .cape, .shield].contains(slot),
                          slot != .shield || pose == "one" else { continue }
                    try pair(name + "-" + item.id.rawValue, middle, suit.adding(slot, item.id))
                }
                if grade == 0 {
                    try pair(name + "-distant", middle, suit.adding(.head, "blackiron_helm"))
                }
            }
            let vest = held.adding(.head, "abbey_cowl").adding(.body, "leather_jerkin")
            let abbey = vest.adding(.hands, "abbey_handwraps")
            for level in [5, 40, 99] {
                let name = "\(pose)-\(level)-"
                try pair(name + "vest", levels(level), vest)
                try pair(name + "abbey", levels(level), abbey)
                try pair(name + "boots", levels(level), abbey.adding(.feet, "wayfarer_boots"))
                try pair(name + "legs", levels(level), abbey.adding(.legs, "leather_leggings"))
            }
            for skill in Skill.lifting {
                for level in [6, 99] {
                    try pair("\(pose)-only-\(skill.rawValue)-\(level)", [skill: level], held)
                }
            }
            for level in 1...99 where level == 1 || level == 99 || level % 5 == 0 || level % 5 == 1 {
                try pair("\(pose)-balanced-\(level)", levels(level), held)
            }
            for (upper, lower) in [(1, 99), (99, 1), (20, 80), (80, 20)] {
                try pair("\(pose)-split-\(upper)-\(lower)", levels(upper, lower), abbey)
            }
        }
    }
}

extension Dictionary where Key == WornSlot, Value == ItemID {
    func adding(_ slot: WornSlot, _ item: ItemID) -> Self {
        var kit = self
        kit[slot] = item
        return kit
    }
}

let args = CommandLine.arguments
guard args.count == 4, let mode = Mode(rawValue: args[3]) else {
    throw InspectionError(context: "Usage: inspect <PortraitGear> <empty output directory> cases|native|matrix|edges|fitting|pieces|controls")
}
let output = URL(fileURLWithPath: args[2], isDirectory: true)
let manager = FileManager.default
if !manager.fileExists(atPath: output.path) { try manager.createDirectory(at: output, withIntermediateDirectories: false) }
try require(try manager.contentsOfDirectory(atPath: output.path).isEmpty, "Output must be empty")
let art = try EquippedPortraitArt(directory: URL(fileURLWithPath: args[1], isDirectory: true))
var inspection = Inspection(art: art, output: output)
switch mode {
case .cases, .native: try inspection.progression(mode)
case .matrix: try inspection.matrix()
case .edges: try inspection.edges()
case .pieces: try inspection.pieces()
case .controls: try inspection.controls()
case .fitting: try inspection.fitting()
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try encoder.encode(inspection.manifest).write(to: output.appendingPathComponent("manifest.json"))
try encoder.encode(inspection.rows).write(to: output.appendingPathComponent("rows.json"))
print("\(args[3]): \(inspection.manifest.count) renders")
