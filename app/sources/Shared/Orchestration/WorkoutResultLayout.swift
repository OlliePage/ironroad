#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// How the workout result fills an iPad. On its side the screen has the skills
/// on the left and the drop on the right; upright, the skills run across the
/// top and the drop stands beside the details below them.
public struct WorkoutResultLayout: Equatable, Sendable {
    /// Which parts this result has, and how high each would like to be at the
    /// width it is given. Nil for a part that is not there.
    public struct Parts: Equatable, Sendable {
        /// The skills, and whatever else the wide column carries.
        public var main: CGFloat
        public var drop: CGFloat?
        /// The details, where they are not part of `main`.
        public var side: CGFloat?
        public var footer: CGFloat

        public init(main: CGFloat, drop: CGFloat? = nil, side: CGFloat? = nil, footer: CGFloat) {
            self.main = main
            self.drop = drop
            self.side = side
            self.footer = footer
        }
    }

    public let main: CGRect
    public let drop: CGRect?
    public let side: CGRect?
    public let footer: CGRect
    public let height: CGFloat

    public static let columnGap: CGFloat = 18
    public static let rowGap: CGFloat = 14
    /// Least height at which a chest beside the details is still worth opening.
    public static let leastBottomRow: CGFloat = 520
    public static let tallestBottomRow: CGFloat = 620

    /// The panel's own margins, header and foot.
    public static let headerHeight: CGFloat = 68
    public static let inset: CGFloat = 22
    public static let bottomInset: CGFloat = 20

    public static func isSideBySide(window: CGSize) -> Bool { window.width > window.height }

    /// A result with little to say has a narrower panel, so that its few parts
    /// are not stretched across the whole gate.
    public static func panelWidth(window: CGFloat, isQuiet: Bool) -> CGFloat {
        let margin: CGFloat = window >= 1_300 ? 48 : window >= 1_000 ? 24 : 16
        return max(0, min(isQuiet ? 1_120 : 1_280, window - 2 * margin))
    }

    public static func leastMargin(windowHeight: CGFloat) -> CGFloat { windowHeight >= 1_000 ? 24 : 12 }

    /// The drop's column on its side: 440, or a little less on a small iPad.
    public static func sideWidth(content width: CGFloat) -> CGFloat { min(440, max(340, (width * 0.39).rounded())) }

    /// The drop's and the details' share of the lower row, upright.
    public static func halfWidth(content width: CGFloat) -> CGFloat { ((width - columnGap) / 2).rounded(.down) }

    /// Whether the details stand under the skills in the wide column. They move
    /// beside the drop upright, and take its place where there is none.
    public static func detailsInMain(sideBySide: Bool, hasDrop: Bool) -> Bool { sideBySide == hasDrop }

    public static func mainWidth(content width: CGFloat, sideBySide: Bool) -> CGFloat {
        sideBySide ? width - columnGap - sideWidth(content: width) : width
    }

    /// `available` is the height between the panel's header and its foot. The
    /// panel hugs its contents, and only a part too tall for it scrolls.
    public static func make(width: CGFloat, available: CGFloat, sideBySide: Bool, parts: Parts) -> Self {
        sideBySide ? beside(width: width, available: available, parts: parts)
            : stacked(width: width, available: available, parts: parts)
    }

    private static func beside(width: CGFloat, available: CGFloat, parts: Parts) -> Self {
        let right = sideWidth(content: width), left = width - columnGap - right
        let foot = parts.footer + rowGap
        let wanted = max(parts.main, (parts.drop ?? parts.side ?? 0) + foot)
        let height = max(min(available, wanted), min(available, foot))
        let upper = CGRect(x: left + columnGap, y: 0, width: right, height: max(0, height - foot))
        return Self(main: CGRect(x: 0, y: 0, width: left, height: height),
                    drop: parts.drop == nil ? nil : upper, side: parts.drop == nil && parts.side != nil ? upper : nil,
                    footer: CGRect(x: upper.minX, y: height - parts.footer, width: right, height: parts.footer),
                    height: height)
    }

    private static func stacked(width: CGFloat, available: CGFloat, parts: Parts) -> Self {
        guard let drop = parts.drop else {
            let main = min(parts.main, max(0, available - parts.footer - rowGap))
            return Self(main: CGRect(x: 0, y: 0, width: width, height: main), drop: nil, side: nil,
                        footer: CGRect(x: 0, y: main + rowGap, width: width, height: parts.footer),
                        height: main + rowGap + parts.footer)
        }
        let beside = (parts.side.map { $0 + rowGap } ?? 0) + parts.footer
        let wanted = min(tallestBottomRow, max(drop, beside))
        let main = min(parts.main, max(0, available - min(wanted, leastBottomRow) - columnGap))
        let bottom = min(wanted, available - main - columnGap)
        let half = halfWidth(content: width), top = main + columnGap
        let right = CGRect(x: half + columnGap, y: top, width: width - half - columnGap, height: bottom)
        return Self(main: CGRect(x: 0, y: 0, width: width, height: main),
                    drop: CGRect(x: 0, y: top, width: half, height: bottom),
                    side: parts.side == nil ? nil
                        : CGRect(x: right.minX, y: top, width: right.width, height: max(0, bottom - parts.footer - rowGap)),
                    footer: CGRect(x: right.minX, y: right.maxY - parts.footer, width: right.width, height: parts.footer),
                    height: top + bottom)
    }
}

/// How the raised skills share a row. Few of them are pictures; many are lines.
public struct LevelCardGrid: Equatable, Sendable {
    public enum Card: Equatable, Sendable {
        /// One skill, across the whole column.
        case banner
        /// The skill's picture above its levels.
        case tall
        /// The picture beside them.
        case line
    }

    public let columns: Int
    public let card: Card
    public static let gap: CGFloat = 12
    public static let narrowestTall: CGFloat = 180

    public func cardWidth(in width: CGFloat) -> CGFloat {
        (width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)
    }

    public static func make(count: Int, width: CGFloat) -> Self {
        func side(_ columns: Int) -> CGFloat { (width - gap * CGFloat(columns - 1)) / CGFloat(columns) }
        switch count {
        case ...1: return Self(columns: 1, card: .banner)
        case 2, 3: return Self(columns: count, card: side(count) >= narrowestTall ? .tall : .line)
        case 4: return side(4) >= narrowestTall ? Self(columns: 4, card: .tall) : Self(columns: 2, card: .line)
        default: return Self(columns: width >= 600 ? 3 : 2, card: .line)
        }
    }

    /// The columns for `count` equal tiles, none left alone on a last row while
    /// a row above it is fuller than it needs to be.
    public static func tileColumns(count: Int, width: CGFloat, narrowest: CGFloat = 190) -> Int {
        let most = max(1, min(3, Int((width + gap) / (narrowest + gap))))
        guard count > 0 else { return 1 }
        let rows = (count + most - 1) / most
        return max(1, (count + rows - 1) / rows)
    }
}

/// The forge on iPad: a panel over the whole window, with the anvil at the left
/// and the words beside it, or upright with the words beneath it.
public struct ForgeSceneLayout: Equatable, Sendable {
    /// The part of the panel the scene shows in.
    public let scene: CGRect
    /// The whole picture, which may run past `scene` and is cut off there.
    public let picture: CGRect
    /// Where the metal meets the die, in the panel.
    public let contact: CGPoint
    /// The part of the panel the words stand in the middle of.
    public let words: CGRect
    public let wordsWidth: CGFloat
    /// The effort, and then what became of it, share this height, so that the
    /// button beneath them never moves.
    public let sharedHeight: CGFloat
    public let skills: ForgeSkillGrid

    /// Close and Skip, over the head of the panel.
    public static let barHeight: CGFloat = 74
    public static let headlineHeight: CGFloat = 74
    public static let gap: CGFloat = 40
    public static let buttonHeight: CGFloat = 56
    /// The XP the workout earned, above its skills.
    public static let effortHeight: CGFloat = 150
    static let foot: CGFloat = 30
    /// Room for what was forged and the pouch beneath it, and more where there is
    /// height to spare.
    static let leastShared: CGFloat = 264, roomyShared: CGFloat = 340
    static let fixedHeight = headlineHeight + 2 * gap + buttonHeight

    /// The die's face is this far down the picture, which is half as high again
    /// as it is wide.
    static let contactShare: CGFloat = 0.65
    static let pictureRatio: CGFloat = 1.5
    /// The iPhone's scene is drawn at this width; every size in it follows.
    static let drawnWidth: CGFloat = 402
    static let roomAboveDie: CGFloat = 330, roomBelowDie: CGFloat = 200

    public var scale: CGFloat { picture.width / Self.drawnWidth }

    public static func make(panel: CGSize, skillCount: Int) -> Self {
        panel.width > panel.height ? beside(panel, skillCount) : above(panel, skillCount)
    }

    private static func beside(_ panel: CGSize, _ skillCount: Int) -> Self {
        let whole = panel.height / pictureRatio
        let width = min(whole.rounded(), (panel.width * 0.5).rounded())
        let picture = CGRect(x: (width - whole) / 2, y: 0, width: whole, height: panel.height)
        let words = CGRect(x: width, y: 0, width: panel.width - width, height: panel.height)
        // The words stand in the middle, so what the bar takes is taken twice.
        let room = panel.height - 2 * (barHeight + 4) - fixedHeight
        let skills = ForgeSkillGrid.make(count: skillCount, available: room - effortHeight)
        return Self(scene: CGRect(x: 0, y: 0, width: width, height: panel.height), picture: picture,
                    contact: CGPoint(x: picture.midX, y: picture.height * contactShare), words: words,
                    wordsWidth: min(420, words.width - 48),
                    sharedHeight: min(room, max(roomyShared, effortHeight + skills.height)), skills: skills)
    }

    /// The words keep what they need at the foot of the panel; the scene is as
    /// large as the rest allows, and the top of the wall and the floor are what
    /// it loses.
    private static func above(_ panel: CGSize, _ skillCount: Int) -> Self {
        let room = panel.height * 0.52 - foot - fixedHeight
        // The scene gives way to three rows of words, and no further.
        let skills = ForgeSkillGrid.make(count: skillCount, available: max(room - effortHeight, ForgeSkillGrid.threeRows))
        let shared = max(leastShared, effortHeight + skills.height)
        let wordsHeight = shared + foot + fixedHeight
        let sceneHeight = panel.height - wordsHeight
        // As on the iPhone: the coin rises above the die, and the pouch stands
        // below it, so the picture is only as large as leaves room for both.
        let width = min(panel.width, sceneHeight * drawnWidth / (roomAboveDie + roomBelowDie))
        let contactY = sceneHeight * roomAboveDie / (roomAboveDie + roomBelowDie)
        let picture = CGRect(x: (panel.width - width) / 2, y: contactY - width * pictureRatio * contactShare,
                             width: width, height: width * pictureRatio)
        return Self(scene: CGRect(x: 0, y: 0, width: panel.width, height: sceneHeight + 16), picture: picture,
                    contact: CGPoint(x: panel.width / 2, y: contactY),
                    words: CGRect(x: 0, y: sceneHeight, width: panel.width, height: wordsHeight - foot),
                    wordsWidth: min(480, panel.width - 64), sharedHeight: shared, skills: skills)
    }
}

/// How large the skills are drawn beside the forge, so that all of them fit.
public struct ForgeSkillGrid: Equatable, Sendable {
    public let icon: CGFloat
    public let rows: Int
    public let columns: Int
    public static let rowGap: CGFloat = 18
    /// A skill's name and what it earned, without its picture.
    static let words: CGFloat = 46
    static let threeRows = 3 * words + 2 * rowGap

    public var height: CGFloat {
        guard rows > 0 else { return 0 }
        return CGFloat(rows) * ((icon > 0 ? icon + 10 : 0) + Self.words) + CGFloat(rows - 1) * Self.rowGap
    }

    /// Three to a row while they fit, with the largest pictures that do. Then
    /// more to a row without them. In the shortest windows even those are too
    /// tall, and scroll.
    public static func make(count: Int, available: CGFloat) -> Self {
        func grid(_ columns: Int, icon: CGFloat) -> Self {
            Self(icon: icon, rows: (count + columns - 1) / columns, columns: columns)
        }
        let pictures = [64, 48, 36, 0].map { grid(3, icon: $0) }
        return (pictures + [grid(4, icon: 0)]).first { $0.height <= available } ?? grid(5, icon: 0)
    }
}
