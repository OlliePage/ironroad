import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where a visitor's painting, note and button stand in an iPad's window,
/// worked out from the size of the window and the height the note asks for.
///
/// The painting is upright, so a wide window has it at full height with the
/// note beside it, and an upright window has it above the note. A visitor with
/// no painting has the note alone, in a panel before the gate. Only these
/// numbers change when the window is turned.
struct VisitorEncounterLayout: Equatable, Sendable {
    /// The paintings are 1,024 pixels across; wider than this they turn soft.
    static let widestPainting: CGFloat = 690
    /// What the words need beside a painting before the two stand side by side.
    static let leastWords: CGFloat = 440
    static let widestButton: CGFloat = 420
    static let buttonHeight: CGFloat = 54
    static let headerHeight: CGFloat = 48
    /// Space kept clear at the window's foot.
    static let foot: CGFloat = 20

    let painting: CGRect?
    let header: CGRect
    let note: CGRect
    let button: CGRect
    /// The tallest a note may be here before it has to be set smaller.
    let noteRoom: CGFloat

    /// A painting at the whole height of the window, two parts wide to three high.
    static func paintingWidth(beside window: CGSize) -> CGFloat { (window.height * 2 / 3).rounded() }

    /// Whether the painting stands beside the note rather than above it.
    static func standsBeside(_ window: CGSize) -> Bool {
        window.width >= paintingWidth(beside: window) + leastWords
    }

    /// The outlined panel a reward stands in, and a note that has no painting.
    static func panel(window: CGSize, safeTop: CGFloat) -> CGRect {
        CGRect(x: 8, y: safeTop + 4, width: max(0, window.width - 16), height: max(0, window.height - safeTop - 12))
    }

    static func noteWidth(window: CGSize, hasPainting: Bool) -> CGFloat {
        let beside = hasPainting && standsBeside(window)
        let room = window.width - (beside ? paintingWidth(beside: window) : 0)
        return max(0, min(beside ? 560 : 620, room - 48))
    }

    /// `noteHeight` is nil while the note is still being asked how tall it is.
    static func make(window: CGSize, safeTop: CGFloat, safeBottom: CGFloat, hasPainting: Bool,
                     hasButton: Bool, noteHeight: CGFloat?) -> VisitorEncounterLayout {
        let beside = hasPainting && standsBeside(window)
        let left = beside ? paintingWidth(beside: window) : 0
        let panel = hasPainting ? CGRect(origin: CGPoint(x: left, y: max(0, safeTop - 18)),
                                         size: CGSize(width: max(0, window.width - left), height: window.height))
            : panel(window: window, safeTop: safeTop)
        let header = CGRect(x: panel.minX, y: panel.minY + 12, width: panel.width, height: headerHeight)
        let gap: CGFloat = window.height < 800 ? 18 : 24
        let buttonRoom = hasButton ? gap + buttonHeight : 0
        let top = header.maxY + (hasPainting && !beside ? 4 : 12)
        let bottom = max(top, window.height - max(foot, safeBottom + 4) - (hasPainting ? 0 : 8))
        let width = noteWidth(window: window, hasPainting: hasPainting)
        let middle = left + (window.width - left) / 2
        let buttonWidth = min(widestButton, width)

        // Above the note, the painting gives way until the note is whole.
        let above = hasPainting && !beside
        let leastPainting = above ? (window.height * 0.34).rounded() + gap : 0
        let noteRoom = max(0, bottom - top - buttonRoom - leastPainting)
        let noteHeight = min(noteRoom, noteHeight ?? noteRoom)

        var painting: CGRect?
        var y: CGFloat
        if above {
            let height = max(0, min(window.height * 0.6, bottom - top - buttonRoom - gap - noteHeight)).rounded()
            let paintingWidth = min(widestPainting, max(0, window.width - 48))
            y = (top + (bottom - top - height - gap - noteHeight - buttonRoom) / 2).rounded()
            painting = CGRect(x: ((window.width - paintingWidth) / 2).rounded(), y: y,
                              width: paintingWidth, height: height)
            y += height + gap
        } else {
            if beside { painting = CGRect(x: 0, y: 0, width: left, height: window.height) }
            // In the middle of the window, unless that would run under the header or off the foot.
            let group = noteHeight + buttonRoom
            y = min(max(top, ((window.height - group) / 2).rounded()), max(top, bottom - group))
        }
        let note = CGRect(x: (middle - width / 2).rounded(), y: y, width: width, height: noteHeight)
        return VisitorEncounterLayout(
            painting: painting, header: header, note: note,
            button: CGRect(x: (middle - buttonWidth / 2).rounded(), y: note.maxY + gap,
                           width: buttonWidth, height: hasButton ? buttonHeight : 0),
            noteRoom: noteRoom)
    }

    /// How large a reward is drawn: as in the hand on a small iPad, never past
    /// what its picture can bear.
    static func rewardSize(window: CGSize) -> CGFloat {
        min(512, window.height * 0.5, window.width * 0.62).rounded()
    }
}
