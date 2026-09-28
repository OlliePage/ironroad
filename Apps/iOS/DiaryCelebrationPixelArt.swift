import SwiftUI

/// The diary celebration's colours, taken from the approved prototype's
/// `:root` tokens and the literals in its CSS (design folder
/// `diary-celebration-design-0928/prototype.html`, nt-diary-celebration).
/// Every colour the celebration draws comes from here, so a later palette
/// change is one edit.
enum CelebrationPalette {
    static let page = Color(celebrationHex: 0x0B0905)
    static let bg = Color(celebrationHex: 0x141109)
    static let bronze = Color(celebrationHex: 0x8B6A35)
    static let stone = Color(celebrationHex: 0x4E4E4C)
    static let bevel = Color(celebrationHex: 0x7E6951)
    static let shade = Color(celebrationHex: 0x171109)
    static let gold = Color(celebrationHex: 0xFFE93F)
    static let cream = Color(celebrationHex: 0xF2E6C9)
    static let parchment = Color(celebrationHex: 0xF2E6C9)
    static let ink = Color(celebrationHex: 0x241F16)
    static let green = Color(celebrationHex: 0x2FA22F)
    static let greenHi = Color(celebrationHex: 0x4CE887)
    static let orange = Color(celebrationHex: 0xE08A1E)
    static let muted = Color(celebrationHex: 0xA89E7E)
    static let header = Color(celebrationHex: 0x8F8468)
    static let selected = Color(celebrationHex: 0x77502B)
    static let empty = Color(celebrationHex: 0x2A2620)
    static let seam = Color(celebrationHex: 0x0E0C08)

    static let dim = Color(celebrationHex: 0x060402)
    static let hint = Color(celebrationHex: 0x7D745C)
    static let heroKicker = Color(celebrationHex: 0xC9B98E)
    static let strike = Color(celebrationHex: 0xC9B98E)
    static let headlineShadow = Color(celebrationHex: 0x3A2A0A)
    static let diaryHeadline = Color(celebrationHex: 0xFFF3B0)
    static let diaryHeadlineShadow = Color(celebrationHex: 0x5A3A08)
    static let chatInnerLine = Color(celebrationHex: 0xC9B48A)
    static let chatLead = Color(celebrationHex: 0x8A2A0E)
    static let outerRing = Color(celebrationHex: 0x0A0805)
    static let card = Color(celebrationHex: 0x23201A)
    static let well = Color(celebrationHex: 0x2C2C2C)
    static let row = Color(celebrationHex: 0x2C2820)
    static let rowBorder = Color(celebrationHex: 0x3B3A31)
    static let rowCurrent = Color(celebrationHex: 0x3A2F1C)
    static let box = Color(celebrationHex: 0x141109)
    static let boxDoneBorder = Color(celebrationHex: 0x1A5C1A)
    static let segmentCurrentRing = Color(celebrationHex: 0x6B5A38)
    static let goldSeam = Color(celebrationHex: 0x8A6A1C)
    static let segmentEdge = Color(celebrationHex: 0xFFF3B0)
    static let pipPast = Color(celebrationHex: 0x8F7A40)
    static let error = Color(celebrationHex: 0xFF8A6B)
    static let core = Color(celebrationHex: 0xFFFBE6)
}

extension Color {
    init(celebrationHex hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - Pixel sprites

/// The prototype's `SPR` sprites, grids and palettes verbatim: one
/// character per pixel, `.` for transparent. Drawn one rect per pixel at an
/// integer scale with no smoothing (`PixelSpriteView`).
struct PixelSprite: Equatable {
    let palette: [Character: UInt32]
    let grid: [String]

    var width: Int { grid.map(\.count).max() ?? 0 }
    var height: Int { grid.count }

    /// Row-major colours, nil where transparent.
    var pixels: [[UInt32?]] {
        grid.map { row in
            let chars = Array(row)
            return (0..<width).map { index in
                guard index < chars.count, chars[index] != "." else { return nil }
                return palette[chars[index]]
            }
        }
    }

    static let barbell = PixelSprite(palette: ["k": 0x171109, "I": 0xECE7DA, "i": 0xA29E95, "d": 0x5F5C55, "b": 0xD4CEBF], grid: [
        "..kkk............kkk..",
        ".kIidk..........kIidk.",
        ".kIidk..........kIidk.",
        "kkIidkkkkkkkkkkkkIidkk",
        "bbIidbbbbbbbbbbbbIidbb",
        "kkIidkkkkkkkkkkkkIidkk",
        ".kIidk..........kIidk.",
        ".kIidk..........kIidk.",
        "..kkk............kkk.."])

    static let boot = PixelSprite(palette: ["k": 0x171109, "b": 0x8A6446, "B": 0xC08D5C, "s": 0x3B2C1C], grid: [
        "...kkkkk......",
        "...kbBbk......",
        "...kbBbk......",
        "...kbBbk......",
        "...kbBbk......",
        "...kbBbbk.....",
        "...kbBbbbkk...",
        "..kbbBbbbbbk..",
        "..kbbbbbbbbbk.",
        "..kbbbbbbbbbbk",
        "..kssssssssssk",
        "...kkkkkkkkkk."])

    static let shield = PixelSprite(palette: ["k": 0x171109, "L": 0xD9B77C, "D": 0x8B6A35, "y": 0xFFE93F], grid: [
        "kkkkkkkkkkkkkk",
        "kLLLLLLDDDDDDk",
        "kLLLLLLDDDDDDk",
        "kLLLLLkkDDDDDk",
        "kLLLLkyykDDDDk",
        "kLLLLkyykDDDDk",
        "kLLLLLkkDDDDDk",
        "kLLLLLLDDDDDDk",
        ".kLLLLLDDDDDk.",
        ".kLLLLLDDDDDk.",
        "..kLLLLDDDDk..",
        "...kLLLDDDk...",
        "....kLLDDk....",
        ".....kkkk....."])

    static let mountain = PixelSprite(palette: ["k": 0x171109, "w": 0xF2E6C9, "g": 0xA29E95, "d": 0x5F5C55], grid: [
        "........kk..........",
        ".......kwwk.........",
        "......kwwwwk........",
        ".....kwwgwwdk.......",
        "....kggggdddk..kk...",
        "...kgggggdddk.kwwk..",
        "..kggggggddddkgwddk.",
        ".kgggggggdddddggdddk",
        "kgggggggggddddgggddk",
        "kkkkkkkkkkkkkkkkkkkk"])

    static let lamp = PixelSprite(palette: ["k": 0x241F16, "G": 0xFFE93F, "g": 0xE0A82E, "d": 0x9A6A1C, "w": 0xFFFBE6,
                                            "o": 0xE08A1E, "y": 0xFFF3B0], grid: [
        "...................o..",
        "..................oyo.",
        "..................oyo.",
        "...................o..",
        ".........kk.......kk..",
        "........kGGk.....kgk..",
        "..kk...kkkkkk...kgk...",
        ".k..kkkGGGGGGkkkgk....",
        ".k.kGwGGGGGGGGGggk....",
        ".k.kGGGGGGGGGGgggk....",
        "..kkgGGGGGGGGgggdk....",
        "....kdggggggggddk.....",
        ".....kkddddddddk......",
        ".......kkkkkkkk.......",
        "......kgggggggggk.....",
        "......kkkkkkkkkkk....."])

    static let hood = PixelSprite(palette: ["k": 0x171109, "C": 0x7F93A8, "H": 0xA9BCCF, "c": 0x4F5E70, "s": 0x0E0C08], grid: [
        ".......kk.......",
        "......kHCk......",
        ".....kHCCck.....",
        "....kHCCCcck....",
        "...kHCCCCccck...",
        "..kHCkkkkkkcck..",
        ".kHCksssssskcck.",
        ".kHCksssssskcck.",
        "kHCCksssssskccck",
        "kHCCCkkkkkkcccck",
        "kHCCCCCCCcccccck",
        "kHCCCCCCCcccccck",
        "kkkkkkkkkkkkkkkk"])

    static let satchel = PixelSprite(palette: ["k": 0x171109, "B": 0xC08D5C, "b": 0x8A6446, "d": 0x5E412A, "y": 0xFFE93F], grid: [
        "....kkkkkk....",
        "...k......k...",
        "..k........k..",
        ".kkkkkkkkkkkk.",
        "kBBBBBBBBBBBBk",
        "kBbbbbbbbbbbbk",
        "kbbbbbkkkbbbbk",
        "kkkkkkkykkkkkk",
        "kdbbbbkkkbbbdk",
        "kdbbbbbbbbbbdk",
        "kdbbbbbbbbbbdk",
        "kddddddddddddk",
        ".kkkkkkkkkkkk."])

    /// The xbtn's 8 × 8 cross (the prototype's SVG path, traced to cells).
    static let cross = PixelSprite(palette: ["x": 0xF2E6C9], grid: [
        "xx....xx",
        "xxx..xxx",
        ".xxxxxx.",
        "..xxxx..",
        "..xxxx..",
        ".xxxxxx.",
        "xxx..xxx",
        "xx....xx"])

    /// The tick box's 9 × 9 tick (the prototype's `TICK_SVG`).
    static let tick = PixelSprite(palette: ["x": 0xF2E6C9], grid: [
        ".........",
        ".........",
        ".......x.",
        "......xx.",
        ".x...xx..",
        ".xx.xx...",
        "..xxx....",
        "...x.....",
        "........."])

    /// The diary glyph stamped in a crest. The prototype maps its eight
    /// sample diaries to five sprites (barbell, dumbbell → barbell; road →
    /// boot; hills, water → mountain; calisthenics, core, mobility →
    /// shield). The catalogue's icon names follow the same mapping; the
    /// icons with no prototype diary (star, flame, compass, book) take the
    /// shield as the closest neutral emblem.
    static func glyph(forDiaryIcon icon: String) -> PixelSprite {
        switch icon {
        case "barbell", "dumbbell": .barbell
        case "road": .boot
        case "hills", "water": .mountain
        default: .shield
        }
    }
}

/// One colour's pixels of a sprite or crest as a single unit-scale path.
struct PixelLayer {
    let colour: Color
    let path: Path
}

/// Pixel art turned into one path per colour, built once per sprite and
/// reused by every frame (the celebration redraws at 60 fps).
@MainActor
enum PixelArtCache {
    private static var layers: [String: [PixelLayer]] = [:]

    static func layers(_ key: String, _ pixels: () -> [[UInt32?]]) -> [PixelLayer] {
        if let cached = layers[key] { return cached }
        var paths: [UInt32: Path] = [:]
        for (y, row) in pixels().enumerated() {
            for (x, colour) in row.enumerated() {
                guard let colour else { continue }
                paths[colour, default: Path()].addRect(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        let built = paths.sorted { $0.key < $1.key }.map { PixelLayer(colour: Color(celebrationHex: $0.key), path: $0.value) }
        layers[key] = built
        return built
    }

    static func sprite(_ sprite: PixelSprite) -> [PixelLayer] {
        layers("sprite:" + sprite.grid.joined(separator: "/")) { sprite.pixels }
    }
}

/// Draws a `PixelSprite` as a grid of `scale` × `scale` point squares.
struct PixelSpriteView: View {
    let sprite: PixelSprite
    let scale: CGFloat

    var body: some View {
        let layers = PixelArtCache.sprite(sprite)
        Canvas { context, _ in
            Self.draw(layers, scale: scale, into: &context)
        }
        .frame(width: CGFloat(sprite.width) * scale, height: CGFloat(sprite.height) * scale)
        .accessibilityHidden(true)
    }

    static func draw(_ layers: [PixelLayer], scale: CGFloat, into context: inout GraphicsContext) {
        var scaled = context
        scaled.scaleBy(x: scale, y: scale)
        for layer in layers { scaled.fill(layer.path, with: .color(layer.colour)) }
    }
}

// MARK: - Crest medallion

/// The prototype's `crestCanvas`, cell for cell: a 36 × 36 medallion with a
/// dark outline, a bronze (or gold) rim lit from the upper left, a thin dark
/// inner ring, a two-tone dark centre, four rivets, and the diary glyph
/// stamped in the middle.
@MainActor
enum DiaryCrest {
    static let size = 36

    static func pixels(glyph: PixelSprite, gold: Bool) -> [[UInt32?]] {
        let key = CacheKey(glyph: glyph.grid, gold: gold)
        if let cached = cache[key] { return cached }
        let n = size
        let centre = 17.5
        let rim: (hi: UInt32, lt: UInt32, dk: UInt32) = gold ? (0xFFF6C2, 0xFFE93F, 0xB8861C) : (0xE3BD7A, 0xB08642, 0x6E5226)
        var grid = [[UInt32?]](repeating: [UInt32?](repeating: nil, count: n), count: n)
        for py in 0..<n {
            for px in 0..<n {
                let d = hypot(Double(px) - centre, Double(py) - centre)
                if d > 17.5 { continue }
                let colour: UInt32
                if d > 16.6 {
                    colour = 0x171109
                } else if d > 13.2 {
                    let upperLeft = px + py < 34
                    colour = upperLeft && d > 15 && px + py < 22 ? rim.hi : (upperLeft ? rim.lt : rim.dk)
                } else if d > 12.2 {
                    colour = 0x0D0B07
                } else {
                    colour = px + py > 40 ? 0x221E18 : 0x2E2A22
                }
                grid[py][px] = colour
            }
        }
        for (a, b) in [(17, 1), (17, 33), (1, 17), (33, 17)] {
            let light: UInt32 = gold ? 0xFFF9D6 : 0xF0D29A
            grid[b][a] = light; grid[b][a + 1] = light; grid[b + 1][a] = light
            grid[b + 1][a + 1] = 0x171109
        }
        // Math.round in the prototype rounds .5 up.
        let offsetX = Int((Double(n - glyph.width) / 2 + 0.5).rounded(.down))
        let offsetY = Int((Double(n - glyph.height) / 2 + 0.5).rounded(.down))
        for (y, row) in glyph.pixels.enumerated() {
            for (x, colour) in row.enumerated() {
                guard let colour else { continue }
                grid[offsetY + y][offsetX + x] = colour
            }
        }
        cache[key] = grid
        return grid
    }

    private struct CacheKey: Hashable { let glyph: [String]; let gold: Bool }
    private static var cache: [CacheKey: [[UInt32?]]] = [:]
}

struct DiaryCrestView: View {
    let glyph: PixelSprite
    let gold: Bool
    /// Points per crest cell: 4 on the tier hero (144 pt), 3 on the diary
    /// hero (108 pt), 2 on the task card (72 pt), 1 in a checklist row.
    let scale: CGFloat

    var body: some View {
        let layers = PixelArtCache.layers("crest:\(gold):" + glyph.grid.joined(separator: "/")) {
            DiaryCrest.pixels(glyph: glyph, gold: gold)
        }
        Canvas { context, _ in
            PixelSpriteView.draw(layers, scale: scale, into: &context)
        }
        .frame(width: CGFloat(DiaryCrest.size) * scale, height: CGFloat(DiaryCrest.size) * scale)
        .accessibilityHidden(true)
    }
}

// MARK: - Stone bevel

/// The prototype's stone tile border: 2 pt borders, light on the top and
/// left, dark on the bottom and right, mitred at the corners the way CSS
/// draws them, inside a 4 pt corner radius. `inverted` swaps the two (a
/// pressed button, a sunken reward well).
struct StoneBevel: View {
    var fill: Color
    var light: Color = CelebrationPalette.bevel
    var dark: Color = CelebrationPalette.shade
    var inverted = false
    var width: CGFloat = 2
    var cornerRadius: CGFloat = 4

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height, b = width
            let top = inverted ? dark : light
            let bottom = inverted ? light : dark
            context.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: cornerRadius))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(fill))
            context.fill(Path { p in
                p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w - b, y: b))
                p.addLine(to: CGPoint(x: b, y: b)); p.addLine(to: CGPoint(x: b, y: h - b)); p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
            }, with: .color(top))
            context.fill(Path { p in
                p.move(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h))
                p.addLine(to: CGPoint(x: b, y: h - b)); p.addLine(to: CGPoint(x: w - b, y: h - b)); p.addLine(to: CGPoint(x: w - b, y: b))
                p.closeSubpath()
            }, with: .color(bottom))
        }
        .allowsHitTesting(false)
    }
}

/// `.cbtn`: a stone tile button. `primary` is the brown selected tile with
/// gold text, `big` the 54 pt Claim now, `quiet` the transparent See diary,
/// `pulse` the gold ring Claim now wears once the show settles. Pressing
/// inverts the bevel.
struct CelebrationButtonStyle: ButtonStyle {
    enum Kind { case plain, primary, quiet }
    var kind: Kind = .plain
    var big = false
    var pulse = false

    func makeBody(configuration: Configuration) -> some View {
        let height: CGFloat = kind == .quiet ? 44 : (big ? 54 : 48)
        let size: CGFloat = kind == .quiet ? 16 : (big ? 21 : 18)
        configuration.label
            .font(IronroadStyle.celebrationFont(size: size))
            .foregroundStyle(kind == .primary ? CelebrationPalette.gold : kind == .quiet ? CelebrationPalette.muted : CelebrationPalette.cream)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: height)
            .background {
                if kind != .quiet {
                    StoneBevel(fill: kind == .primary ? CelebrationPalette.selected : CelebrationPalette.stone,
                               inverted: configuration.isPressed)
                }
            }
            .background {
                if pulse {
                    RoundedRectangle(cornerRadius: 6).fill(CelebrationPalette.gold).padding(-2)
                }
            }
            .contentShape(Rectangle())
    }
}

/// `.stars i`: a 12 pt pixel cross (a 4 × 12 bar crossed by a 12 × 4 bar).
struct PixelStar: View {
    var body: some View {
        Canvas { context, _ in
            context.fill(Path(CGRect(x: 4, y: 0, width: 4, height: 12)), with: .color(CelebrationPalette.gold))
            context.fill(Path(CGRect(x: 0, y: 4, width: 12, height: 4)), with: .color(CelebrationPalette.gold))
        }
        .frame(width: 12, height: 12)
        .accessibilityHidden(true)
    }
}
