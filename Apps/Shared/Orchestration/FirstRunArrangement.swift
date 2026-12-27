import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// How the first run fills an iPad's window, worked out from the window's size
/// and nothing else. A wide window has the picture on the left and the words
/// on the right, an upright one has the words under the picture, and a window
/// with room for neither keeps the iPhone's single column.
///
/// Rectangles are measured from the corner of the safe area, as the screen's
/// own `GeometryReader` measures them. They may reach outside it: the frame
/// runs on under the home indicator, as the game's own backdrop does.
struct FirstRunArrangement: Equatable, Sendable {
    enum Kind: Sendable { case column, side, stacked }

    /// Where one screen's parts stand.
    struct Places: Equatable, Sendable {
        /// The stone round the picture.
        let frame: CGRect
        /// The picture, inside the stone.
        let picture: CGRect
        let words: CGRect
        /// The page marks, the main button and anything under it.
        let foot: CGRect
    }

    /// The iPhone's own arrangement, on any iPhone and in a narrow window.
    static let phone = FirstRunArrangement(style: .phone, kind: .column, box: .zero, scale: 1)

    let style: ShellLayout.Style
    let kind: Kind
    /// The bronze outline round everything.
    let box: CGRect
    /// How much smaller than a 13-inch iPad's the words and controls are drawn.
    let scale: CGFloat

    static let margin: CGFloat = 8
    static let top: CGFloat = 28
    static let wordsWidth: CGFloat = 480
    /// The main button starts this far up a wide window, on every screen, so
    /// the player can tap through without moving their hand.
    static let footShare: CGFloat = 370.0 / 996
    private static let frameShare: CGFloat = 800.0 / 1_360
    private static let wide = CGSize(width: 1_360, height: 996)
    private static let upright = CGSize(width: 1_016, height: 1_340)

    /// `size` is the window less its safe areas, whose depths follow.
    static func make(size: CGSize, top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0,
                     previous: ShellLayout.Style? = nil) -> FirstRunArrangement {
        let window = CGSize(width: size.width + leading + trailing, height: size.height + top + bottom)
        // The same rule as the shell, so both change over together.
        let style = ShellLayout.style(shellWidth: window.width - 2 * ShellLayout.outerMargin, previous: previous)
        guard style == .pad, let kind = Self.kind(for: window) else {
            return FirstRunArrangement(style: style, kind: .column, box: .zero, scale: 1)
        }
        let left = max(margin, leading), above = max(Self.top, top)
        let box = CGRect(x: left - leading, y: above - top,
                         width: window.width - left - max(margin, trailing), height: window.height - above - margin)
        let drawn = kind == .side ? wide : upright
        return FirstRunArrangement(
            style: style, kind: kind, box: box,
            scale: min(1, box.height / drawn.height, kind == .side ? box.width / drawn.width : 1))
    }

    private static func kind(for window: CGSize) -> Kind? {
        if window.width >= 900, window.width > window.height * 1.1 { return .side }
        return window.height >= 780 ? .stacked : nil
    }

    /// A size from the 13-inch drawing at this window's scale, and never
    /// smaller than the iPhone's.
    func size(_ drawn: CGFloat, atLeast least: CGFloat = 0) -> CGFloat {
        max(least, (drawn * scale).rounded(.down))
    }

    /// The iPhone's size in its column, or an iPad drawing's.
    func either(_ phone: CGFloat, pad drawn: CGFloat) -> CGFloat {
        kind == .column ? phone : size(drawn, atLeast: phone)
    }

    /// The stone's own width round the picture.
    var stone: CGFloat { size(20, atLeast: 12) }

    /// `gap` parts the words from the foot; `rise` is how far up the window
    /// the foot starts on a screen that has no main button.
    func places(words: CGFloat, foot: CGFloat, gap: CGFloat, footShare: CGFloat = Self.footShare) -> Places {
        kind == .side ? side(words: words, foot: foot, gap: gap, footShare: footShare)
            : stacked(words: words, foot: foot, gap: gap)
    }

    private func side(words: CGFloat, foot: CGFloat, gap: CGFloat, footShare: CGFloat) -> Places {
        let frame = CGRect(x: box.minX, y: box.minY, width: (box.width * Self.frameShare).rounded(), height: box.height)
        let room = box.maxX - frame.maxX
        let width = min(Self.wordsWidth, room - 2 * size(40, atLeast: 20))
        let x = frame.maxX + (room - width) / 2
        // Words too long for the space above push the button down instead of
        // running off the top: there is always room under it.
        let highest = box.minY + 16 + words + gap
        let usual = box.maxY - box.height * footShare
        let footTop = max(usual, min(highest, box.maxY - 16 - foot))
        return places(frame: frame, words: CGRect(x: x, y: footTop - gap - words, width: width, height: words),
                      foot: CGRect(x: x, y: footTop, width: width, height: foot))
    }

    /// The words take what they need, and never less than the opening screens
    /// do, so the picture keeps one size from screen to screen where it can.
    private func stacked(words: CGFloat, foot: CGFloat, gap: CGFloat) -> Places {
        let width = min(Self.wordsWidth, box.width - 48)
        let x = box.midX - width / 2
        let footTop = box.maxY - size(42, atLeast: 24) - foot
        let above = size(30, atLeast: 18)
        let usual = box.minY + box.height * 822 / 1_340
        let frameEnd = max(box.minY, min(usual, footTop - gap - words - above))
        let middle = (frameEnd + above + footTop - gap) / 2
        return places(frame: CGRect(x: box.minX, y: box.minY, width: box.width, height: (frameEnd - box.minY).rounded()),
                      words: CGRect(x: x, y: middle - words / 2, width: width, height: words),
                      foot: CGRect(x: x, y: footTop, width: width, height: foot))
    }

    private func places(frame: CGRect, words: CGRect, foot: CGRect) -> Places {
        let inset = min(stone, frame.width / 2, frame.height / 2)
        return Places(frame: frame, picture: frame.insetBy(dx: inset, dy: inset), words: words, foot: foot)
    }

    /// Pixel art drawn at a whole number of screen pixels to each of its own.
    /// `step` is how many points that takes on an iPad's screen.
    static func sprite(_ size: CGFloat, step: CGFloat = 32) -> CGFloat {
        max(step, (size / step).rounded(.down) * step)
    }
}
