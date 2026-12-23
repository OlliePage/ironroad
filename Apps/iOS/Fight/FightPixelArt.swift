import IronroadCore

/// Placeholder pixel rows for the fight until painted art lands with the
/// rendering amendment. Letters are `PixelPalette` symbols; `.` is clear.
enum FightPixelArt {
    static let boot: [String] = [
        "............",
        "....kkk.....",
        "...kddk.....",
        "...kddk.....",
        "...kddk.....",
        "...kddk.....",
        "...kdddkk...",
        "..kddddddk..",
        "..kdddddddk.",
        ".kkkkkkkkkk.",
        ".ksssssssssk",
        "..kkkkkkkkk."
    ]

    static let shield: [String] = [
        "....kkkk....",
        "..kkssssskk.",
        ".kssssssssk.",
        ".kssbbbbssk.",
        ".kssbbbbssk.",
        ".kssssssssk.",
        ".kssssssssk.",
        "..kssssssk..",
        "..kkssssk...",
        "...kkssk....",
        "....kkk.....",
        ".....k......"
    ]

    static let breath: [String] = [
        "............",
        "..cc........",
        ".c..cc......",
        ".c....cc....",
        "..cc....cc..",
        "....cc....c.",
        "......cc..c.",
        ".........cc.",
        "..ccc.......",
        ".c...cc.....",
        "......cc....",
        "............"
    ]

    static let halo: [String] = [
        ".....y......",
        ".....y......",
        "....yyy.....",
        "..yyyYyyy...",
        ".yyyYYYyyy..",
        "yyYYYYYYYyy.",
        ".yyyYYYyyy..",
        "..yyyYyyy...",
        "....yyy.....",
        ".....y......",
        ".....y......",
        "............"
    ]

    static let bowl: [String] = [
        "............",
        "............",
        "....ooo.....",
        "...ooooo....",
        "..kkkkkkkk..",
        ".kwwwwwwwwk.",
        ".kwwwwwwwwk.",
        "..kwwwwwwk..",
        "...kwwwwk...",
        "....kkkk....",
        "............",
        "............"
    ]

    static let bottle: [String] = [
        ".....kk.....",
        ".....kk.....",
        "....kkkk....",
        "....k..k....",
        "...k....k...",
        "..k......k..",
        "..k.rrrr.k..",
        "..k.rrrr.k..",
        "..k.rrrr.k..",
        "...k....k...",
        "....kkkk....",
        "............"
    ]

    static let crush: [String] = [
        "...yy...", "...yy...", "..yyyy..", "..yyyy..",
        ".yyyyyy.", ".yyyyyy.", "yyyyyyyy", "........"
    ]

    static let pierce: [String] = [
        "...ww...", "..wwww..", ".wwwwww.", "...ww...",
        "...ww...", "...ww...", "...ww...", "........"
    ]

    static let slash: [String] = [
        "......ww", ".....ww.", "....ww..", "...ww...",
        "..ww....", ".ww.....", "ww......", "........"
    ]

    static let fire: [String] = [
        "....r...", "...rr...", "..rrr...", "..rror..",
        ".rroor..", ".rooor..", ".rrorr..", "..rrr..."
    ]

    /// A hulking figure, front-facing. Stands in for every species' art.
    static let enemySilhouette: [String] = [
        "......ssss......",
        ".....ssssss.....",
        ".....ssssss.....",
        "......ssss......",
        "....ssssssss....",
        "..ssssssssssss..",
        ".ssssssssssssss.",
        ".sss.ssssss.sss.",
        ".sss.ssssss.sss.",
        ".sss.ssssss.sss.",
        ".sss.ssssss.sss.",
        ".sss.ssssss.sss.",
        ".....ssssss.....",
        ".....ssssss.....",
        ".....ssssss.....",
        ".....ss..ss.....",
        ".....ss..ss.....",
        ".....ss..ss.....",
        ".....ss..ss.....",
        ".....ss..ss.....",
        "....sss..sss....",
        "....sss..sss....",
        "...ssss..ssss...",
        "................"
    ]

    static func rows(for card: Card) -> [String] {
        switch card.id {
        case .attack(let index):
            return index == 0 ? InterfacePixelArt.fist : boot
        case .block:
            return shield
        case .catchBreath:
            return breath
        case .eat:
            return bowl
        case .drink:
            return bottle
        case .prayer, .temper:
            return halo
        }
    }

    static func rows(for type: DamageType) -> [String] {
        switch type {
        case .crush: crush
        case .pierce: pierce
        case .slash: slash
        case .fire: fire
        }
    }
}

/// Accessibility identifiers, one place, so the UI test and the views agree.
enum FightIdentifiers {
    static func card(_ id: CardID) -> String {
        switch id {
        case .attack(let index): "phone.fight.card.attack-\(index)"
        case .block: "phone.fight.card.block"
        case .catchBreath: "phone.fight.card.catch-breath"
        case .eat(let item): "phone.fight.card.eat-\(item.rawValue)"
        case .drink(let item): "phone.fight.card.drink-\(item.rawValue)"
        case .prayer(let prayer): "phone.fight.card.prayer-\(prayer.rawValue)"
        case .temper(let trade): "phone.fight.card.temper-\(trade.rawValue)"
        }
    }

    static func prayer(_ id: PrayerID) -> String {
        "phone.fight.prayer.\(id.rawValue.replacingOccurrences(of: "_", with: "-"))"
    }
}
