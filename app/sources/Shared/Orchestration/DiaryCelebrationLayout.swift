import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where a diary celebration's parts stand, worked out from its window. The
/// celebration covers the whole screen, the rail included, so it measures the
/// window itself rather than asking the shell underneath.
///
/// An iPhone, and any window too narrow for the rail, keeps the iPhone's
/// arrangement, and nothing here but `style` is read for it.
struct DiaryCelebrationLayout: Equatable, Sendable {
    let size: CGSize
    let safeTop: CGFloat
    let style: ShellLayout.Style

    init(size: CGSize, safeTop: CGFloat, previous: ShellLayout.Style? = nil) {
        self.size = size
        self.safeTop = safeTop
        style = ShellLayout.style(shellWidth: size.width - 2 * ShellLayout.outerMargin, previous: previous)
    }

    var isPad: Bool { style == .pad }

    private static let margin: CGFloat = 40
    static let buttonWidth: CGFloat = 360
    static let barWidth: CGFloat = 360
    static let taskCardWidth: CGFloat = 560
    static let crossSize: CGFloat = 44
    static let crossInset: CGFloat = 20

    /// The cross keeps one place on every page, clear of the status bar.
    var crossTop: CGFloat { safeTop + 16 }

    // MARK: A finished tier

    /// The crest and headline on the left, the words, chest and buttons on the right.
    var standsInHalves: Bool { isPad && size.width > size.height && size.width >= 900 }

    var halfGap: CGFloat { min(112, max(40, size.width - 2 * Self.margin - 960)) }

    var column: CGFloat {
        standsInHalves ? min(480, (size.width - 2 * Self.margin - halfGap) / 2)
                       : min(520, size.width - 2 * Self.margin)
    }

    /// Points to one crest cell. Whole numbers keep its squares even.
    var crestScale: CGFloat {
        if standsInHalves { return size.height >= 950 ? 7 : size.height >= 800 ? 6 : size.height >= 700 ? 5 : 4 }
        return size.height >= 1_200 && size.width >= 1_000 ? 6 : size.height >= 1_000 ? 5 : 4
    }

    var crestSize: CGFloat { crestScale * 36 }

    var chestSize: CGFloat {
        if standsInHalves { return size.height >= 950 ? 228 : size.height >= 800 ? 200 : 160 }
        return size.height >= 1_000 ? 180 : 132
    }

    // MARK: Fireworks

    /// How much further the sparks fly than on an iPhone. They grow with the
    /// window, and never by less than the crest they burst from.
    var spread: Double {
        guard isPad else { return 1 }
        let window = min(1.9, min(size.width / 390, size.height / 700))
        return Double(max(1, max(window, crestSize / 144)))
    }

    /// The task card is one width in every window, so its sparks have one reach.
    var taskSpread: Double { isPad ? 1.5 : 1 }

    // MARK: Several diaries

    var listWidth: CGFloat { listColumns == 2 ? 720 : min(520, size.width - 2 * Self.margin) }
    var listColumns: Int { size.width >= 900 ? 2 : 1 }

    // MARK: The reward chest

    /// The chest's own page, inside the gate.
    var chestPanel: CGRect {
        CGRect(x: 8, y: safeTop + 4, width: max(0, size.width - 16), height: max(0, size.height - safeTop - 12))
    }

    static let chestButtonWidth: CGFloat = 420
    static let chestColumn: CGFloat = 560

    /// The names of what came out, and the line under them. Their room is kept
    /// from the start, so the chest never moves when they appear.
    static func chestWords(rewards: Int) -> CGFloat { 34 + 28 * CGFloat(max(1, rewards)) }

    /// The chest and the space above it that its rewards rise into: one and a
    /// half times the iPhone's where the window has the height.
    func chestStageHeight(rewards: Int, full: CGFloat) -> CGFloat {
        let titles: CGFloat = 82, button: CGFloat = 54, gaps: CGFloat = 40, edges: CGFloat = 64
        let left = chestPanel.height - titles - Self.chestWords(rewards: rewards) - button - gaps - edges
        return min(full * 1.5, max(300, left))
    }
}
