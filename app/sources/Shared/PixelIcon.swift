import IronroadCore
import SwiftUI

struct PixelIcon: View {
    let rows: [String]

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            let rowCount = max(rows.count, 1)
            let columnCount = max(rows.map(\.count).max() ?? 0, 1)
            let pixel = min(
                size.width / CGFloat(columnCount),
                size.height / CGFloat(rowCount)
            )
            let drawingSize = CGSize(
                width: CGFloat(columnCount) * pixel,
                height: CGFloat(rowCount) * pixel
            )
            let origin = CGPoint(
                x: (size.width - drawingSize.width) / 2,
                y: (size.height - drawingSize.height) / 2
            )

            for (y, row) in rows.enumerated() {
                for (x, symbol) in row.enumerated() {
                    guard let colour = PixelPalette.colour(for: symbol) else { continue }
                    context.fill(
                        Path(
                            CGRect(
                                x: origin.x + CGFloat(x) * pixel,
                                y: origin.y + CGFloat(y) * pixel,
                                width: pixel,
                                height: pixel
                            )
                        ),
                        with: .color(colour)
                    )
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private enum PixelPalette {
    static func colour(for symbol: Character) -> Color? {
        switch symbol {
        case "k": Color(red: 0.09, green: 0.07, blue: 0.05)
        case "D": Color(red: 0.20, green: 0.20, blue: 0.19)
        case "G": Color(red: 0.38, green: 0.39, blue: 0.37)
        case "g": Color(red: 0.62, green: 0.63, blue: 0.59)
        case "s": Color(red: 0.99, green: 0.80, blue: 0.57)
        case "t": Color(red: 0.91, green: 0.71, blue: 0.46)
        case "T": Color(red: 0.75, green: 0.54, blue: 0.31)
        case "d": Color(red: 0.48, green: 0.31, blue: 0.17)
        case "b": Color(red: 0.61, green: 0.42, blue: 0.20)
        case "B": Color(red: 0.43, green: 0.29, blue: 0.13)
        case "r": Color(red: 0.85, green: 0.26, blue: 0.23)
        case "R": Color(red: 0.56, green: 0.12, blue: 0.11)
        case "o": Color(red: 0.91, green: 0.48, blue: 0.17)
        case "O": Color(red: 0.69, green: 0.28, blue: 0.08)
        case "y": Color(red: 1.0, green: 0.85, blue: 0.28)
        case "Y": Color(red: 0.84, green: 0.63, blue: 0.10)
        case "n": Color(red: 0.18, green: 0.75, blue: 0.24)
        case "N": Color(red: 0.05, green: 0.42, blue: 0.12)
        case "u": Color(red: 0.22, green: 0.46, blue: 0.88)
        case "U": Color(red: 0.10, green: 0.22, blue: 0.58)
        case "c": Color(red: 0.46, green: 0.85, blue: 0.82)
        case "p": Color(red: 0.55, green: 0.32, blue: 0.78)
        case "P": Color(red: 0.28, green: 0.14, blue: 0.48)
        case "w": .white
        default: nil
        }
    }
}

extension Skill {
    var designSeed: UInt64 {
        UInt64(Self.allCases.firstIndex(of: self) ?? 0)
    }

    var pixelRows: [String] {
        switch self {
        case .chest:
            return [
                "..............", "....kkkkkk....", "...kTssssTk...", "..kTTkkkkTTk..",
                ".kTTkrrrrkTTk.", "kTTtrrrrrrTTTk", "kTttrrrrrrttTk", "kTttkrrrrkttTk",
                ".kTtkrrrrkttk.", "..kTkrrrrkTk..", "...kkrrrrkk...", "....kRrrRk....",
                "....kkkkkk....", ".............."
            ]
        case .back:
            return [
                "................", "......kkkk......", ".....kssssk.....", "......kkkk......",
                "...kkkTTTTkkk...", "..kTrrrrrrrrTk..", ".kTrrrrGGrrrrTk.", "kTrrrrkGGkrrrrTk",
                "kTrrrkkGGkkrrrTk", ".kTrrkGGGGkrrTk.", "..kTTkGGGGkTTk..", "...kkkGGGGkkk...",
                ".....kGGGGk.....", ".....kGGGGk.....", ".....kkkkkk.....", "................"
            ]
        case .shoulders:
            return [
                "..............", "....kkkkkk....", "...kGGGGGGk...", ".kkkGGkkGGkkk.",
                "krrrrk..krrrrk", "kRrrrk..krrrRk", "kRRrrkkkkrrRRk", ".kRrrGGGGrrRk.",
                "..kkkGGGGkkk..", "....kGGGGk....", "....kGggGk....", "....kkkkkk....",
                "..............", ".............."
            ]
        case .biceps:
            return [
                "..............", ".......kkkk...", "......kssssk..", ".....kstttsk..",
                "..kkkstttTk...", ".kssssttTTk...", "kstttttTTk....", "ksttkkkkk.....",
                "ksttk.........", ".ksttkkk......", "..kstttk......", "...kkkk.......",
                "..............", ".............."
            ]
        case .triceps:
            return [
                "................", ".........kkkk...", "........kssssk..", ".......kstttsk..",
                "...kkkksttTTk...", "..ksttttRRRTk...", ".ksttttRrrRk....", "kstttttRrrRk....",
                "kstttttRRRTk....", ".kstttttTTk.....", "..kkkstttk......", ".....ktttk......",
                "......kkkk......", "................", "................", "................"
            ]
        case .forearms:
            return [
                "................", "..........kkkk..", ".........kssssk.", "..kkkkkkkstttsk.",
                ".kGggggGGkstttTk", "kGgGkkGGGkstttTk", "kGggggGGGksttTTk", ".kGggggGGkttTTTk",
                "..kGGGGGGkTTTTk.", "...kkkkkkkTTkk..", "......krrrkk....", "......kRRRk.....",
                "......kkkkk.....", "................", "................", "................"
            ]
        case .quads:
            return [
                "..............", "..kkkkkkkkkk..", ".kGGGGGGGGGGk.", ".kGrrGkkGrrGk.",
                ".kGrrG..GrrGk.", ".kGrrG..GrrGk.", ".kGrrG..GrrGk.", "..krrk..krrk..",
                "..krrk..krrk..", "..kRRk..kRRk..", "...kk....kk...", "...kGk..kGk...",
                "...kkk..kkk...", ".............."
            ]
        case .hamstrings:
            return [
                "..............", "..kkkk........", ".kTttk........", "kTtrrk........",
                "kTtrrk........", ".kTrrkkkk.....", "..kTrrrrTk....", "...kkTTTtk....",
                ".....kTttk....", ".....kTrrk....", "....kTrrk.....", "...kTtk.......",
                "..kkkk........", ".............."
            ]
        case .glutes:
            return [
                "................", ".....kkkkkk.....", "...kkUUUUUUkk...", "..kUUUUUUUUUUk..",
                ".kUUUkkkkkkUUUk.", "kUUUrrrrrrrrUUUk", "kUUrrRRrrRRrrUUk", "kUrrRRRrrRRRrrUk",
                ".krrRRRkkRRRrrk.", "..krrRk..kRrrk..", "...kkk....kkk...", "...kGk....kGk...",
                "...kkk....kkk...", "................", "................", "................"
            ]
        case .calves:
            return [
                "................", "......kkkk......", ".....kssssk.....", ".....ksttTk.....",
                ".....ksttTk.....", ".....ksttTTk....", ".....kstttTTk...", ".....ksttttTk...",
                ".....ksttttTk...", ".....kTttTk.....", ".....kGGGGk.....", "....kGGGGGkkkk..",
                "...kGGGGGGGGGGk.", "...kkkkkkkkkkk..", "................", "................"
            ]
        case .core:
            return [
                "................", "....kkkkkkkk....", "...kGGGGGGGGk...", "..kGggggggggGk..",
                ".kGgkkkkkkkkgGk.", ".kGkrrrkkrrrkGk.", ".kGkryrkkryrkGk.", ".kGgkkkkkkkkgGk.",
                ".kGkrrrkkrrrkGk.", "..kGkrykkyrkGk..", "..kGrrkkkkrrGk..", "...kGGrrrrGGk...",
                "....kGGrrGGk....", ".....kGGGGk.....", "......kkkk......", "................"
            ]
        case .endurance:
            return [
                "..............", "..kkk....kkk..", ".kRrrk..kRrrk.", "kRrrrkkkkrrrRk",
                "kRrrwwrrrrrrRk", "kRrrrrwwrrrRrk", "kRrrrrrrrrrrRk", ".kRrrrrrrrrRk.",
                "..kRrryyrrRk..", "...kRrrrrRk...", "....kRrrRk....", ".....kRRk.....",
                "......kk......", ".............."
            ]
        case .conditioning:
            return [
                "......kk......", ".....koOk.....", "....koYOk.....", "...koYyyok....",
                "..koYyyyYok...", "..kYyywyyYok..", ".koYywwwYyYok.", ".koYyyyyyyYok.",
                "..koYyyyYok...", "...koYYYok....", "....kkkkkk....", "...kBBBBBBk...",
                "..kBbbbbbbBk..", "...kkkkkkkk..."
            ]
        case .flexibility:
            return [
                "................", "..........kkkk..", ".........kssssk.", "..........kkkk..",
                ".......kkkkTk...", "..kkkkkttttTTkk.", ".kcccctttttttTTk", "..kkkkktttkkkkkk",
                "......ktttk.....", ".....ktttTk.....", "....kttkTk......", "...kttk.kTk.....",
                "..kttk...kTtk...", ".kttk.....kTtk..", "kkkk......kkkk..", "................"
            ]
        case .prayer:
            return [
                "......kk......", "......kwk.....", "......kwk.....", ".....kyyk.....",
                "..kkkkyykkkk..", ".kwwyyyyyywwk.", "kwwwyywwyywwwk", ".kwwyyyyyywwk.",
                "..kkkkyykkkk..", ".....kyyk.....", "....kywwyk....", ".....kyyk.....",
                "......kk......", ".............."
            ]
        }
    }
}

/// A content icon in the app's own pixel art (app audit F44), where a
/// screen used to name an outline SF Symbol. Chevrons stay system glyphs
/// (`PhoneLinkChevron`); everything that shows *what* a row is comes from
/// here, `SkillIcon` or the asset catalogues. Guarded by
/// `PlayerTypographyScanTests`.
struct IconAsset: View {
    enum Name: CaseIterable {
        /// The Collections row for items and pet drops: the pack.
        case itemCollection
        /// The Collections row for pets.
        case pets
        /// A workout or lift with no picture of its own: the dumbbell.
        case lift
        /// XP that belongs to no skill: the fist.
        case fist
        /// The Log's book, as on the Log tab.
        case logBook
        /// Hitpoints' heart, as in the resource pill.
        case heart
    }

    let name: Name

    init(_ name: Name) {
        self.name = name
    }

    var body: some View {
        switch name {
        case .itemCollection: PixelIcon(rows: InterfacePixelArt.pack)
        case .pets: PixelIcon(rows: InterfacePixelArt.pet)
        case .lift: PixelIcon(rows: InterfacePixelArt.lift)
        case .fist: PixelIcon(rows: InterfacePixelArt.fist)
        case .logBook: catalogue("NavLog")
        // The heart is drawn on black; screen blending drops the black.
        case .heart: catalogue("WatchHitPoints").blendMode(.screen)
        }
    }

    private func catalogue(_ asset: String) -> some View {
        Image(ironroad: asset).resizable().interpolation(.none).scaledToFit()
    }
}

enum InterfacePixelArt {
    /// Neutral 20 x 24 adventurer shared by the phone equipment stage and the
    /// Watch dashboard. Future equipment and pet artwork can be composited as
    /// transparent layers without changing this permanent base.
    static let adventurer = [
        "....................",
        ".......kkkkkk.......",
        "......kbbbbbbk......",
        ".....kbbbbbbbbk.....",
        ".....kbttttttbk.....",
        ".....kttkttkttk.....",
        ".....kttttttttk.....",
        "......kttTTttk......",
        ".......kkkkkk.......",
        ".....kkkkkkkkkk.....",
        "...kkTggggggggTkk...",
        "...kTTggggggggTTk...",
        "...kTTggggggggTTk...",
        "....kkggggggggkk....",
        ".....kggggggggk.....",
        ".....kggggggggk.....",
        ".....kkDDDDDDkk.....",
        "......kDDDDDDk......",
        "......kk....kk......",
        ".....kTTk..kTTk.....",
        ".....kTTk..kTTk.....",
        ".....kTTk..kTTk.....",
        "....kkDDk..kDDkk....",
        "....kDDDD..DDDDk...."
    ]

    static let fist = [
        "............", "..kk.kk.kk..", ".kttkttkttk.", ".kttttttttk.",
        "kTttttttttk.", "kTttttttttk.", "kTtttttttk..", ".kTttttttk..",
        "..kTttttk...", "...kkkkk....", "............", "............"
    ]

    static let pack = [
        "............", "....kkkk....", "...kbbbbk...", "..kkkkkkkk..",
        ".kBbbbbbbBk.", ".kbbbbbbbbk.", ".kbkkkkkkbk.", ".kbbbbbbbbk.",
        ".kBbbbbbbBk.", "..kkkkkkkk..", "............", "............"
    ]

    static let pet = [
        "............", "............", "....kkkk....", "..kkooookk..",
        ".kooooooook.", ".kowooowook.", ".kooooooook.", "..koooooook.",
        "...kkkkkkk..", "............", "............", "............"
    ]

    /// The generic lift: a 16 x 16 pixel dumbbell drawn for any exercise that
    /// has no picture of its own, in the Log and in a skill's XP history.
    static let lift = [
        "................", "................", "...kk......kk...",
        "..kGGk....kGGk..", ".kGGGkkkkkkGGGk.", "kGGGGkGGGGkGGGGk",
        "kGGGGkGGGGkGGGGk", ".kGGGkkkkkkGGGk.", "..kGGk....kGGk..",
        "...kk......kk...", "................", "................",
        "................", "................", "................", "................"
    ]

    static let gear = [
        "............", "....kkkk....", "...kGGGGk...", ".kkGGkkGGkk.",
        "kGGGkGGkGGGk", "kGkkGggGkkGk", "kGkGgkkgGkGk", "kGGGkGGkGGGk",
        ".kkGGkkGGkk.", "...kGGGGk...", "....kkkk....", "............"
    ]

    /// The player silhouette used for the Worn Equipment tab. It deliberately
    /// represents the destination, not a piece of gear the player has earned.
    static let wornEquipment = [
        "............", "....kkkk....", "...kssssk...", "...kskksk...",
        "...kssssk...", "....kssk....", ".kkkrrrrkkk.", "kTTkrrrrkTTk",
        "...krrrrk...", "...krrrrk...", "...kk..kk...", "..kGG..GGk..",
        "..kGG..GGk..", "..kkk..kkk..", "............", "............"
    ]
}

/// The OSRS skill number: what the skill is worth now, over what it is worth
/// rested. The denominator used to be the level cap, which reads 99 on every
/// tile and so says nothing; the base level is what a drain or a boost is read
/// against, and at rest the two agree.
struct StackedLevel: View {
    let current: Int
    let base: Int
    let size: CGFloat
    var currentColourOverride: Color? = nil

    /// Drained reads low and boosted reads high, as OSRS colours them.
    private var currentColour: Color {
        if let currentColourOverride { return currentColourOverride }
        if current < base { return IronroadStyle.decayText }
        if current > base { return IronroadStyle.levelUp }
        return IronroadStyle.figure
    }

    var body: some View {
        GeometryReader { proxy in
            let gap = min(proxy.size.width * 0.08, size * 0.18)
            let numberColumnWidth = proxy.size.width / 2 - gap

            ZStack {
                Text(current, format: .number)
                    .foregroundStyle(currentColour)
                    .fixedSize()
                    .frame(width: numberColumnWidth, alignment: .trailing)
                    .position(
                        x: numberColumnWidth / 2,
                        y: proxy.size.height * 0.25
                    )
                    .shadow(color: .black, radius: 0, x: 1, y: 1)

                let centre = CGPoint(
                    x: proxy.size.width / 2,
                    y: proxy.size.height / 2
                )
                let slashHeight = min(proxy.size.height * 0.56, size * 0.86)
                let slashWidth = slashHeight * 0.36
                // Use points so the divider remains visible on Retina screens.
                let slashStroke = max(1.5, size * 0.08)
                let slash = Path { path in
                    path.move(to: CGPoint(
                        x: centre.x - slashWidth / 2,
                        y: centre.y + slashHeight / 2
                    ))
                    path.addLine(to: CGPoint(
                        x: centre.x + slashWidth / 2,
                        y: centre.y - slashHeight / 2
                    ))
                }

                slash
                    .stroke(
                        IronroadStyle.inset,
                        style: StrokeStyle(lineWidth: slashStroke + 1.5, lineCap: .round)
                    )
                    .shadow(color: .black.opacity(0.6), radius: 0, x: 0, y: 0.75)
                slash
                    .stroke(
                        IronroadStyle.cream,
                        style: StrokeStyle(lineWidth: slashStroke, lineCap: .round)
                    )

                Text(base, format: .number)
                    .fixedSize()
                    .frame(width: numberColumnWidth, alignment: .leading)
                    .position(
                        x: proxy.size.width - numberColumnWidth / 2,
                        y: proxy.size.height * 0.75
                    )
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
            }
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(IronroadStyle.figure)
        }
    }
}

/// The within-level progress bar shared by the skill grid tile and the skill
/// page, so the two cannot drift. The empty part is always drawn: a short fill with
/// no bar behind it reads as a stray dot (audit F18). The page adds a visible label.
struct SkillProgressBar: View {
    /// The empty part on a grid tile, whose stone is too dark for `inset` to show.
    static let tileTrack = IronroadStyle.muted.opacity(0.35)

    let progress: Double
    let isDecaying: Bool
    var height: CGFloat = 2
    var track: Color = IronroadStyle.inset

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(isDecaying ? IronroadStyle.rustTrack : track)
                Rectangle().fill(isDecaying ? IronroadStyle.rustBar : IronroadStyle.phoneProgress)
                    .frame(width: proxy.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: height)
    }
}
