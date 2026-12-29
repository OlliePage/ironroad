import Foundation
import IronroadCore

/// One end of a bar as it is drawn, 150 by 70 of the picture's own pixels:
/// where each plate stands on it, and the clip that holds them.
struct LoadedBarLayout: Equatable {
    struct Piece: Equatable {
        let asset: String
        let frame: CGRect
    }

    static let size = CGSize(width: 150, height: 70)
    static let bar = Piece(asset: "LoadedBar", frame: CGRect(x: 0, y: 28, width: 150, height: 14))
    /// Beside the collar.
    private static let inner: CGFloat = 67
    private static let clip = CGSize(width: 6, height: 18)

    /// Outwards from the collar, a pixel between each and the next. The clip is
    /// always on the bar, so plates it has no room for are only in the words.
    let pieces: [Piece]

    init(eachSide: [Double]) {
        var x = Self.inner, pieces: [Piece] = []
        func put(_ asset: String, _ size: CGSize) {
            pieces.append(Piece(asset: asset, frame: CGRect(origin: CGPoint(x: x, y: (Self.size.height - size.height) / 2), size: size)))
            x += size.width + 1
        }
        for plate in eachSide.map(Self.plate) {
            guard x + plate.size.width + 1 + Self.clip.width <= Self.size.width else { break }
            put(plate.asset, plate.size)
        }
        put("LoadedBarClip", Self.clip)
        self.pieces = pieces
    }

    private static func plate(_ kilograms: Double) -> (asset: String, size: CGSize) {
        switch kilograms {
        case 20: ("LoadedBarPlate20", CGSize(width: 11, height: 62))
        case 10: ("LoadedBarPlate10", CGSize(width: 9, height: 46))
        case 5: ("LoadedBarPlate5", CGSize(width: 7, height: 34))
        case 2.5: ("LoadedBarPlate25", CGSize(width: 5, height: 26))
        default: ("LoadedBarPlate125", CGSize(width: 4, height: 20))
        }
    }

    /// Points to one of the picture's pixels: two, or as near as `height` has
    /// room for with each pixel a whole number of the screen's. Nil below one.
    static func scale(in height: CGFloat, displayScale: CGFloat) -> CGFloat? {
        let scale = min(2, (height / size.height * displayScale).rounded(.down) / displayScale)
        return scale >= 1 ? scale : nil
    }
}

/// iPad: where the card with the weight of a barbell lift stands, and how large
/// its bar is. Over the button, but under the whole set where the bar is larger
/// there: the first sets of an exercise have nothing over them to cover.
struct WeightCardPlace: Equatable {
    /// Between the card and what it stands under, and the least it leaves at its foot.
    static let gap: CGFloat = 16
    private static let footGap: CGFloat = 8

    let barScale: CGFloat?
    let isUnder: Bool

    /// `button` is the top of the weight's button, `openSet` the foot of its set
    /// and `foot` where the rest clock begins. `card` is the height with no bar.
    init(button: CGFloat, openSet: CGFloat?, foot: CGFloat, card: CGFloat, isTyping: Bool, displayScale: CGFloat) {
        func scale(_ room: CGFloat) -> CGFloat? { LoadedBarLayout.scale(in: room - card, displayScale: displayScale) }
        let over = scale(button - 12)
        // The keys cover what is under the set.
        guard !isTyping, (over ?? 0) < 1.5, let openSet, let under = scale(foot - Self.footGap - openSet - Self.gap), under > over ?? 0 else {
            (barScale, isUnder) = (over, false)
            return
        }
        (barScale, isUnder) = (under, true)
    }
}

extension LiveWorkoutPresentation {
    /// What goes on the bar for a set. Nil for a lift with no bar, and until it has a weight.
    func barLoad(_ block: LiveWorkout.Block, _ kilograms: Double?) -> PlateRule.Load? {
        PlateRule.load(kilograms, templateID: block.templateID, title: block.title, mark: figures(block)?.mark, entryKind: kind(block))
    }
}

extension PlateRule {
    /// What goes on the bar for a lift, in a workout or in a routine. Nil for one with no bar, and until it has a weight.
    static func load(_ kilograms: Double?, templateID: String, title: String, mark: String?, entryKind: LiftEntryKind) -> Load? {
        guard let kilograms, entryKind == .weighted,
              LiftKit.of(templateID: templateID, title: title, mark: mark, entryKind: .weighted) == .barbell
        else { return nil }
        return load(kilograms)
    }
}
