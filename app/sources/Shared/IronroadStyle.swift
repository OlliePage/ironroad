import CoreText
import IronroadCore
import SwiftUI

/// Skills and Watch share this front view. Only the Watch uses the item
/// badge. The large widget fits its equipment to the same base paintings.
struct TravellerPortrait: View {
    let traveller: OwnBody
    var ironbound = false

    var body: some View {
        SkillPortrait(traveller: traveller).equatable()
            .overlay(alignment: .bottomTrailing) {
                if ironbound {
                    Image("FrontBarbell").resizable().scaledToFit()
                        .frame(width: 23, height: 23)
                        .background(.black.opacity(0.8), in: Circle())
                }
            }
    }
}

/// The plain traveller on the Watch, in Equipment and under the kit in Power.
struct SkillPortrait: View, Equatable {
    let traveller: OwnBody

    var body: some View {
        if let image = Self.image(for: traveller) {
            Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
        }
    }

    static func image(for traveller: OwnBody) -> CGImage? {
        guard let portrait = UIImage(named: traveller.frontPortrait)?.cgImage else { return nil }
        return FrontPhysique.fit(portrait, to: traveller) ?? portrait
    }
}

/// The front paintings share a 312 × 488 frame. Resolve the difference between
/// the player's own muscles and those already drawn in the base painting.
enum FrontPhysique {
    static func fit(_ image: CGImage, to body: OwnBody, inset: CGPoint = .zero) -> CGImage? {
        let anchor = body.frontPortraitGrowth
        let chest = body.growth(.chest) - anchor.upper
        let back = body.growth(.back) - anchor.upper
        let shoulders = body.growth(.shoulders) - anchor.upper
        // The 60 painting gains definition, but the outlines at the arms
        // and thighs are still as narrow as 40. Correct their actual widths
        // so crossing that boundary doesn't take a player's gains away.
        let middle = body.frontPortrait == "TravellerFront60"
        let biceps = body.growth(.biceps) - anchor.upper + (middle ? 0.23 : 0)
        let triceps = body.growth(.triceps) - anchor.upper + (middle ? 0.23 : 0)
        let forearms = body.growth(.forearms) - anchor.upper + (middle ? 0.26 : 0)
        let core = body.growth(.core) - anchor.upper
        let glutes = body.growth(.glutes) - anchor.lower
        let quads = body.growth(.quads) - anchor.lower + (middle ? 0.30 : 0)
        let hamstrings = body.growth(.hamstrings) - anchor.lower + (middle ? 0.30 : 0)
        let calves = body.growth(.calves) - anchor.lower + (middle ? 0.21 : 0)
        guard [chest, back, shoulders, biceps, triceps, forearms, core,
               glutes, quads, hamstrings, calves].contains(where: { $0 != 0 }) else { return image }

        // Fall to zero with a flat tangent at each end of a muscle.
        func weight(_ distance: Double, _ radius: Double) -> Double {
            let t = max(0, 1 - abs(distance) / radius)
            return t * t * (3 - 2 * t)
        }

        // Pull the two edges of the limb apart. Most of the width goes
        // outwards to preserve the gap at the ribs and between the knees.
        func widen(_ across: Double, inner: Double, width: Double, change: Double) -> Double {
            let gain = max(-width * 0.45, change)
            let start = inner - gain * 0.18
            let end = start + width + gain
            if across < start { return -gain * 0.18 * weight(across - start, 13) }
            if across > end { return gain * 0.82 * weight(across - end, 34) }
            return gain * ((across - start) / (end - start) - 0.18)
        }

        // The last painting has a wider stance than the five preceding it.
        let spread = anchor.upper == 1 ? 10.0 : 0.0
        let stance = anchor.lower == 1 ? 15.0 : 0.0
        return PhysiqueRaster.warp(image, step: 3) { x, y in
            let row = y - Double(inset.y)
            let side = x - Double(inset.x) - 156
            let across = abs(side)
            var shift = 0.0
            if row > 76 && row < 235 {
                // The hands move outwards across the painted ladder. Follow
                // that stance to the elbow, then taper to zero at the cuff.
                let inner = 49 + 6 * anchor.upper + spread + (row - 160) * 0.36
                let sleeve = 23 + 14 * anchor.upper + spread
                let shoulder = 16 * shoulders * weight(row - 110, 34)
                let upperArm = 15 * biceps * weight(row - 149, 35)
                    + 11 * triceps * weight(row - 163, 27)
                let lowerArm = 14 * forearms * weight(row - 195, 39)
                shift += shoulder * weight(across - inner - sleeve, 43)
                shift += widen(across, inner: inner, width: sleeve, change: upperArm + lowerArm)
                let torso = 11 * chest * weight(row - 121, 32)
                    + 9 * back * weight(row - 148, 36)
                    - 6 * core * weight(row - 182, 29)
                shift += torso * weight(across - 41, 40)
            }
            // The wrap follows the hips. Carry the extra cloth into the upper
            // thigh, leave the knee clear and meet the same ankle and sole.
            if row > 204 && row < 437 {
                let hip = 11 * glutes * weight(row - 246, 42)
                let thigh = 14 * quads * weight(row - 289, 46)
                    + 10 * hamstrings * weight(row - 307, 36)
                let calf = 16 * calves * weight(row - 379, 58)
                let inner = 11 + max(0, row - 310) * 0.14
                let width = 37 + 12 * anchor.lower + stance
                // The fists sit beside the hips. Open out the full width of
                // the thigh only below their lowest knuckles.
                let knuckle = 66 + 17 * anchor.upper + max(0, row - 279) * 1.5
                let clear = min(1, max(0, (knuckle - across) / 15))
                let leg = widen(across, inner: inner, width: width, change: thigh + calf)
                shift += (hip * weight(across - width - 14, 34) + leg) * clear
            }
            return (x - (side < 0 ? -shift : shift), y)
        }
    }
}

enum IronroadStyle {
    static let background = Color(hex: 0x141109)
    static let frame = Color(hex: 0x3B3A31)
    static let well = Color(hex: 0x23201A)
    static let tile = Color(hex: 0x55524A)
    static let selectedTile = Color(hex: 0x6B4A33)
    static let laggingTile = Color(hex: 0x6E5426)
    static let decayingTile = Color(hex: 0x5C3128)
    static let inset = Color(hex: 0x0A0906)
    static let edge = Color(hex: 0x14120C)
    static let tileEdge = Color(hex: 0x1C1913)

    static let figure = Color(hex: 0xFFE93F)
    static let cream = Color(hex: 0xF2E6C9)
    static let muted = Color(hex: 0xA89E7E)
    static let subdued = Color(hex: 0x6D654E)
    static let header = Color(hex: 0x8F8468)
    static let progress = Color(hex: 0x4CE887)
    static let amber = Color(hex: 0xE8A33D)
    static let lagging = amber

    typealias ButtonColours = (top: UInt32, foot: UInt32, edge: UInt32, words: UInt32)
    static let plainButton: ButtonColours = (0x2E2618, 0x1B160E, 0x6D5A38, 0xFFE7B0)
    static let dangerButton: ButtonColours = (0x5E2119, 0x34110D, 0x9A3A2C, 0xFFA08C)

    static let levelUp = Color(hex: 0xF2C94C)
    static let decay = Color(hex: 0xD8433B)
    static let decayText = Color(hex: 0xFF6B5B)
    /// A level that has fallen below the skill's best.
    static let fadedLevel = Color(hex: 0xFF9A85)
    /// On rust: the bar, the dark it runs in, and the day of a drop.
    static let rustBar = Color(hex: 0xFF5A45)
    static let rustTrack = Color(hex: 0x1B0D0A)
    static let rustDay = Color(hex: 0xFFB3A3)
    static let darkLabel = Color(hex: 0x241F16)

    // The fight's three card tints and its two resource colours. Guard and
    // skill are the only cool colours in the app; they mark cards that are
    // not attacks.
    static let fightGuard = Color(hex: 0x6FA8DC)
    static let fightSkill = Color(hex: 0x5FC8B8)
    static let fightStamina = Color(hex: 0x7FB3E6)
    static let fightChi = levelUp

    // The skill lattice follows the supplied OSRS-inspired reference: a cool
    // slate face set inside a narrow, warm stone bevel.  Keeping these colours
    // separate from the rest of the app lets the navigation chrome stay warm
    // while the skill cells read as one interlocking panel.
    static let skillCanvas = Color(hex: 0x2C2C2C)
    static let skillStone = Color(hex: 0x4E4E4C)
    static let skillStoneDecaying = Color(hex: 0x5C3C38)
    static let skillBevel = Color(hex: 0x7E6951)
    static let skillBevelShade = Color(hex: 0x514536)
    static let skillEdge = Color(hex: 0x312F2D)
    static let skillInnerEdge = Color(hex: 0x444441)

    // A warmer, denser palette for the phone's RuneLite-style stat panel.
    // These are separate from the base colours so the compact phone treatment
    // does not silently restyle the watch navigation surfaces.
    static let phoneFrame = Color(hex: 0x4B3C27)
    static let phoneRail = Color(hex: 0x33291C)
    static let phoneWell = skillCanvas
    static let phoneTile = skillStone
    static let phoneSelectedTile = Color(hex: 0x77502B)
    static let phoneBronze = Color(hex: 0x8B6A35)
    static let phoneBevelLight = skillBevel
    static let phoneBevelDark = Color(hex: 0x171109)
    static let phoneProgress = progress
    static let phoneTileBorder = skillEdge
    static let phoneTileInset = skillBevel
    static let phoneJunction = skillCanvas

    // The Achievements list's OSRS-style diary progress bar (it-diaries-polish):
    // a segment's own empty fill and border, kept apart from the rest of the
    // phone palette since nothing else needs a tile this dark. `progress`
    // (green) and `lagging` (orange) already serve the done/partial fills.
    static let diaryBarEmpty = Color(hex: 0x2A2620)
    static let diaryBarEmptyBorder = Color(hex: 0x171109)
    static let diaryBarGap = Color(hex: 0x0A0906)

    /// The house face at a fixed size: Ironroad has no layouts that change
    /// with the system text size (owner decision, 4 Oct 2026). At each
    /// device's default size this is what `relativeTo: .body` drew (measured:
    /// iPhone at large and the Watch at xLarge both scale by exactly 1), so
    /// nothing changes there.
    static func gameFont(size: CGFloat) -> Font {
        houseFont(size: size)
    }

    /// The house's named text styles (app audit 3 Oct 2026, root R1). Every
    /// player screen sets its words in the one house face; a style names what
    /// the words are for, and its size is the one the audited screens settled
    /// on. A container too tight for the usual size may pass its own
    /// (`font(.body, size: 13)`), but the face is never anything else. The
    /// sizes are fixed: Ironroad has no layouts that change with the system
    /// text size (owner decision, 4 Oct 2026). Guarded by
    /// `PlayerTypographyScanTests`.
    enum TypeStyle: CaseIterable, Sendable {
        /// A screen, panel or card title.
        case title
        /// A small section label or caption, letter-spaced; `SectionLabel`
        /// sets it in capitals.
        case label
        /// Running text and row text.
        case body
        /// A figure the player reads at a glance: a level, a count, XP.
        case number
        /// A tappable line of text that opens something.
        case link

        var size: CGFloat {
            switch self {
            case .title: 22
            case .label: 13
            case .body: 15
            case .number: 18
            case .link: 15
            }
        }

        var tracking: CGFloat {
            switch self {
            case .label: 1
            case .title, .body, .number, .link: 0
            }
        }
    }

    static func font(_ style: TypeStyle, size: CGFloat? = nil) -> Font {
        houseFont(size: size ?? style.size)
    }

    /// The house face at a fixed point size, which the system text size never
    /// scales. The named styles, `numberText` and `HouseComma` all draw at
    /// this size, so a figure's pixel commas always match its digits.
    static func houseFont(size: CGFloat) -> Font {
        if let runeScapeFontName {
            return .custom(runeScapeFontName, fixedSize: size)
        }
        // Keep previews and development builds usable if the bundled resource
        // is ever removed or damaged.
        return .system(size: size, weight: .regular, design: .monospaced)
    }

    /// A figure in the house face with each thousands separator drawn as a
    /// pixel comma with a tail (`HouseComma`). The face's own comma is a 2 by
    /// 4 pixel block on the baseline, so "16,435" read as "16.435" (owner
    /// review of release 1, 4 Oct 2026); the font file may not be edited
    /// (its licence is No Derivatives), so the comma is drawn here instead.
    /// Only a comma between two digits is replaced: "+1,234 XP" gets one,
    /// "Power, Kinetics" none. The result is a `Text`, so it can carry its
    /// own colour and sit inside another `Text`.
    static func numberText(_ figure: String, size: CGFloat) -> Text {
        commaText(figure, size: size, afterWords: false)
    }

    /// A line of words in the house face, "3 sets, 45 kg", with every comma
    /// drawn: the face's own reads as a full stop there too.
    static func wordsText(_ words: String, size: CGFloat) -> Text {
        commaText(words, size: size, afterWords: true)
    }

    private static func commaText(_ figure: String, size: CGFloat, afterWords: Bool) -> Text {
        let characters = Array(figure)
        var text = Text(verbatim: "")
        var run = ""
        for (index, character) in characters.enumerated() {
            let groups = character == ","
                && index > 0 && characters[index - 1].isASCIIDigit
                && index + 1 < characters.count && characters[index + 1].isASCIIDigit
            if groups || (afterWords && character == ",") {
                // Word joiners either side: an image in Text is otherwise a
                // line-break opportunity, so "+95,440 XP" could wrap after
                // the comma instead of before "XP".
                text = Text("\(text)\(Text(verbatim: run + "\u{2060}"))\(HouseComma.text(size: size))")
                run = "\u{2060}"
            } else {
                run.append(character)
            }
        }
        return Text("\(text)\(Text(verbatim: run))").font(houseFont(size: size))
    }

    /// The house face's PostScript name once registered, or nil when the
    /// bundled file is missing (then `gameFont` falls back to monospace).
    /// Not private so the app tests can prove the face ships and registers.
    static let runeScapeFontName: String? = registerBundledFont("runescape_uf")

    /// Registers the bundled bitmap typeface in each app process. Runtime
    /// registration keeps the shared iOS/watchOS setup in one place instead
    /// of maintaining separate generated Info.plist font arrays.
    private static func registerBundledFont(_ resource: String) -> String? {
        guard let url = Bundle.main.url(
            forResource: resource,
            withExtension: "ttf"
        ),
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(
            url as CFURL
        ) as? [CTFontDescriptor],
        let descriptor = descriptors.first,
        let postScriptName = CTFontDescriptorCopyAttribute(
            descriptor,
            kCTFontNameAttribute
        ) as? String
        else {
            return nil
        }

        let registered = CTFontManagerRegisterFontsForURL(
            url as CFURL,
            .process,
            nil
        )
        if registered {
            return postScriptName
        }

        // Registration returns false when Preview has already registered the
        // same face. Only use it when CoreText can still resolve the requested
        // PostScript name; every other failure falls through to monospace.
        let resolved = CTFontCreateWithName(postScriptName as CFString, 12, nil)
        return CTFontCopyPostScriptName(resolved) as String == postScriptName
            ? postScriptName
            : nil
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension View {
    /// Names a container for UI tests as an empty element behind its content.
    /// `.accessibilityIdentifier` on the container itself replaces the
    /// identifier of every element inside it.
    func containerIdentifier(_ identifier: String) -> some View {
        background { Color.clear.allowsHitTesting(false).accessibilityIdentifier(identifier) }
    }

    /// Sets a named house text style: the face, its size and its spacing.
    func ironroadText(_ style: IronroadStyle.TypeStyle, size: CGFloat? = nil) -> some View {
        font(IronroadStyle.font(style, size: size))
            .tracking(style.tracking)
    }

    func stoneSurface(
        _ colour: Color,
        border: Color = IronroadStyle.tileEdge,
        cornerRadius: CGFloat,
        seed: UInt64,
        shadow: Bool = false
    ) -> some View {
        modifier(
            StoneSurfaceModifier(
                colour: colour,
                border: border,
                cornerRadius: cornerRadius,
                seed: seed,
                shadow: shadow
            )
        )
    }

    /// The shared skill-cell treatment used by the phone and Watch grids.
    /// Adjacent chamfers expose the dark gutter and form the small concave
    /// junctions visible in the supplied reference.
    func skillTileSurface(
        colour: Color = IronroadStyle.skillStone,
        seed: UInt64,
        cornerCut: CGFloat
    ) -> some View {
        modifier(
            SkillTileSurfaceModifier(
                colour: colour,
                seed: seed,
                cornerCut: cornerCut
            )
        )
    }

    /// The muscle-memory marker: a 2 pt `IronroadStyle.progress` edge that
    /// follows the skill tile's chamfered outline, drawn over the normal edge.
    /// No text and no icon. Apply it after `skillTileSurface` with the same
    /// `cornerCut`; the tile's clip keeps it inside the outline.
    func muscleMemoryEdge(_ boosted: Bool, cornerCut: CGFloat) -> some View {
        overlay {
            if boosted {
                SkillTileShape(cornerCut: cornerCut)
                    .inset(by: 1)
                    .stroke(IronroadStyle.progress, lineWidth: 2)
            }
        }
    }
}

/// The thousands separator drawn on the house face's pixel grid (owner
/// review of release 1, 4 Oct 2026). Measured with CoreText from
/// `runescape_uf.ttf`: the face is drawn on a grid of 16 pixels to the em;
/// digits are 6 by 10 pixels with a 7-pixel advance, and its comma is a 2 by
/// 4 pixel block standing on the baseline, a full stop (2 by 1) drawn taller,
/// so the two read alike. This comma is the face's own apostrophe shape (a
/// 2 by 2 head, then a tail of one pixel down and one down-left) lowered so
/// the head sits on the baseline and the tail hangs two pixels below it,
/// inside the face's 4-pixel descent. It keeps the font comma's 3-pixel
/// advance, so a figure is exactly as wide as before.
enum HouseComma {
    static let rows = ["##.", "##.", ".#.", "#.."]
    /// The tail's depth below the baseline, in pixels.
    static let pixelsBelowBaseline = 2
    static let pixelsPerEm: CGFloat = 16

    /// The drawn comma as a piece of a line, its tail below the baseline.
    ///
    /// The offset is set on the `Text`: inside one, the image's own baseline
    /// offset is ignored. A lowered run adds its drop to its font's descent,
    /// which would make the line taller, so this run is set in the face at a
    /// quarter size: one pixel of descent and two of drop stay inside the
    /// line's four. An image's size does not follow the font's.
    static func text(size: CGFloat) -> Text {
        Text(image(size: size))
            .font(IronroadStyle.houseFont(size: size / 4))
            .baselineOffset(-CGFloat(pixelsBelowBaseline) * size / pixelsPerEm)
    }

    /// Image pixels per pixel of the face. Text does not honour an image's
    /// interpolation setting, so a 3 by 4 bitmap would be smoothed into a
    /// blur; drawn eight times larger it scales down with edges as sharp as
    /// the face's own glyphs.
    static let oversample = 8

    static func image(size: CGFloat) -> Image {
        let scale = pixelsPerEm * CGFloat(oversample) / size
        return Image(decorative: cgImage, scale: scale).renderingMode(.template)
    }

    /// White on clear, `oversample` image pixels to each pixel of the face;
    /// the text's colour tints it. Drawn once: the pill and the island
    /// re-render often. Immutable after creation, so sharing it is safe.
    nonisolated(unsafe) static let cgImage: CGImage = drawCGImage()

    private static func drawCGImage() -> CGImage {
        let width = rows[0].count * oversample, height = rows.count * oversample
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        for (y, row) in rows.enumerated() {
            for (x, cell) in row.enumerated() where cell == "#" {
                // Core Graphics counts rows up from the bottom.
                context.fill(CGRect(x: x * oversample, y: (rows.count - 1 - y) * oversample,
                                    width: oversample, height: oversample))
            }
        }
        return context.makeImage()!
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}

/// A small letter-spaced section label in the house face, in capitals
/// (audit F07). It replaces the hand-written `.font(.system(...)).tracking()`
/// labels that sat beside pixel labels on the same card.
struct SectionLabel: View {
    let text: String
    let colour: Color
    let size: CGFloat?

    init(_ text: String, colour: Color = IronroadStyle.header, size: CGFloat? = nil) {
        self.text = text
        self.colour = colour
        self.size = size
    }

    var body: some View {
        IronroadStyle.numberText(text.uppercased(), size: size ?? IronroadStyle.TypeStyle.label.size)
            .tracking(IronroadStyle.TypeStyle.label.tracking)
            .foregroundStyle(colour)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

struct SkillTileShape: InsettableShape {
    let cornerCut: CGFloat
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard bounds.width > 0, bounds.height > 0 else { return Path() }

        let cut = min(
            max(0, cornerCut - insetAmount * 0.35),
            min(bounds.width, bounds.height) / 2
        )

        return Path { path in
            let step = cut / 3

            path.move(to: CGPoint(x: bounds.minX + cut, y: bounds.minY))
            path.addLine(to: CGPoint(x: bounds.maxX - cut, y: bounds.minY))
            path.addLine(to: CGPoint(x: bounds.maxX - cut + step, y: bounds.minY + step))
            path.addLine(to: CGPoint(x: bounds.maxX - cut + step * 2, y: bounds.minY + step * 2))
            path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY + cut))
            path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY - cut))
            path.addLine(to: CGPoint(x: bounds.maxX - step, y: bounds.maxY - cut + step))
            path.addLine(to: CGPoint(x: bounds.maxX - step * 2, y: bounds.maxY - cut + step * 2))
            path.addLine(to: CGPoint(x: bounds.maxX - cut, y: bounds.maxY))
            path.addLine(to: CGPoint(x: bounds.minX + cut, y: bounds.maxY))
            path.addLine(to: CGPoint(x: bounds.minX + step * 2, y: bounds.maxY - step))
            path.addLine(to: CGPoint(x: bounds.minX + step, y: bounds.maxY - step * 2))
            path.addLine(to: CGPoint(x: bounds.minX, y: bounds.maxY - cut))
            path.addLine(to: CGPoint(x: bounds.minX, y: bounds.minY + cut))
            path.addLine(to: CGPoint(x: bounds.minX + step, y: bounds.minY + step * 2))
            path.addLine(to: CGPoint(x: bounds.minX + step * 2, y: bounds.minY + step))
            path.closeSubpath()
        }
    }

    func inset(by amount: CGFloat) -> SkillTileShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

private struct SkillTileSurfaceModifier: ViewModifier {
    let colour: Color
    let seed: UInt64
    let cornerCut: CGFloat

    func body(content: Content) -> some View {
        let shape = SkillTileShape(cornerCut: cornerCut)
        let bevelShape = shape.inset(by: 0.8)
        let faceShape = shape.inset(by: 2.5)

        content
            .background {
                ZStack {
                    shape
                        .fill(IronroadStyle.skillEdge)
                    bevelShape
                        .fill(IronroadStyle.skillBevelShade)
                    bevelShape
                        .stroke(IronroadStyle.skillBevel, lineWidth: 1.35)
                    faceShape
                        .fill(colour)
                        .overlay {
                            LinearGradient(
                                colors: [
                                    .white.opacity(0.035),
                                    .clear,
                                    .black.opacity(0.06)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .clipShape(faceShape)
                        }
                        .overlay {
                            SkillTileGrain(seed: seed)
                                .clipShape(faceShape)
                        }
                }
            }
            .overlay {
                shape
                    .stroke(.black.opacity(0.72), lineWidth: 0.8)
            }
            .overlay {
                faceShape
                    .stroke(IronroadStyle.skillInnerEdge, lineWidth: 0.8)
            }
            .clipShape(shape)
    }
}

private struct SkillTileGrain: View {
    let seed: UInt64

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            var random = StoneRandom(seed: seed &+ 0x517C_C1B7)
            let count = max(20, Int((size.width * size.height) / 360))

            for index in 0..<count {
                let side = 1.5 + random.unit * 4.5
                let point = CGPoint(
                    x: random.unit * size.width,
                    y: random.unit * size.height
                )
                let colour = index.isMultiple(of: 3)
                    ? Color.white.opacity(0.018)
                    : Color.black.opacity(0.024)
                context.fill(
                    Path(
                        CGRect(
                            x: point.x,
                            y: point.y,
                            width: side,
                            height: side
                        )
                    ),
                    with: .color(colour)
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct StoneSurfaceModifier: ViewModifier {
    let colour: Color
    let border: Color
    let cornerRadius: CGFloat
    let seed: UInt64
    let shadow: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)

        content
            .background {
                shape
                    .fill(colour)
                    .overlay {
                        StoneNoise(seed: seed)
                            .clipShape(shape)
                    }
            }
            .overlay {
                shape.stroke(border, lineWidth: 1)
            }
            .overlay {
                shape.stroke(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.15),
                            .clear,
                            .black.opacity(0.52)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .padding(1)
            }
            .shadow(
                color: shadow ? .black.opacity(0.55) : .clear,
                radius: shadow ? 17 : 0,
                y: shadow ? 10 : 0
            )
    }
}

private struct StoneNoise: View {
    let seed: UInt64

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            var random = StoneRandom(seed: seed)
            let count = max(24, Int((size.width * size.height) / 180))

            for index in 0..<count {
                let x = random.unit * size.width
                let y = random.unit * size.height
                let side = 0.6 + random.unit * 1.8
                let colour = index.isMultiple(of: 3)
                    ? Color.white.opacity(0.035)
                    : Color.black.opacity(0.055)
                context.fill(
                    Path(CGRect(x: x, y: y, width: side, height: side)),
                    with: .color(colour)
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct StoneRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    var unit: Double {
        mutating get {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
    }
}

/// XP as the player reads it: "+1,234 XP", whole and grouped, in the house
/// face at one of three fixed sizes so XP never appears in a fourth type
/// style, with its grouping commas drawn as `HouseComma`.
struct XPAmount: View {
    enum Size {
        case small, medium, large

        var points: CGFloat {
            switch self {
            case .small: 13
            case .medium: 17
            case .large: 25
            }
        }

    }

    enum Sign {
        /// "+16,435": XP gained, the usual case.
        case gain
        /// "−120" (a true minus): XP lost, such as a night of atrophy.
        case loss
        /// "16,435": a running total.
        case none
    }

    /// The amount; a loss may pass its magnitude with `sign: .loss`.
    let value: Double
    var size: Size = .medium
    var sign: Sign = .gain
    /// Off where a separate "XP" caption already sits under the figure.
    var showsUnit = true
    var colour: Color = IronroadStyle.progress

    var text: String {
        let figure = XPFormat.whole(value)
        // `XPFormat.whole` writes the magnitude, so a negative amount must
        // not be left to read as a gain: it takes the minus whatever the
        // caller asked for, unless it rounds to a plain zero.
        let prefix = switch sign {
        case .gain: value < 0 && figure != "0" ? "−" : "+"
        case .loss: "−"
        case .none: value < 0 && figure != "0" ? "−" : ""
        }
        return prefix + figure + (showsUnit ? " XP" : "")
    }

    var body: some View {
        IronroadStyle.numberText(text, size: size.points)
            .foregroundStyle(colour)
            .lineLimit(1)
            .fixedSize()
    }
}

/// A tile's name above its value. Neither text scales down: the name keeps its
/// one line at a width the layout reserves (`TileLabelMetrics`), and the value
/// sits below it instead of competing with it for width.
struct TileLabel<Value: View>: View {
    static var nameSize: CGFloat { 9 }
    static var nameTracking: CGFloat { 0.3 }

    let name: String
    @ViewBuilder var value: () -> Value

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name)
                .font(.system(size: Self.nameSize, weight: .heavy))
                .tracking(Self.nameTracking)
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(1)
                .layoutPriority(1)
            value()
        }
    }
}
