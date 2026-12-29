import Foundation

/// Where the lamp, the XP figure and the skill card sit on the iPhone's lamp reveal and its
/// result, in the approved render's 402 x 874 pt points. Both screens read these anchors so the
/// lamp and the XP are in the same place when the reveal hands over, and only the card travels.
enum LampRitualStage {
    struct Box: Equatable {
        let centre: (x: Double, y: Double)
        let width: Double
        let height: Double
        var left: Double { centre.x - width / 2 }
        var right: Double { centre.x + width / 2 }
        var top: Double { centre.y - height / 2 }
        var bottom: Double { centre.y + height / 2 }

        static func == (a: Box, b: Box) -> Bool {
            a.centre.x == b.centre.x && a.centre.y == b.centre.y && a.width == b.width && a.height == b.height
        }
    }

    struct Layout {
        let lamp: Box
        /// The area the figure is centred in; the figure itself shrinks to fit it.
        let xp: Box
        let card: Box
    }

    static let canvasWidth = 402.0
    static let canvasHeight = 874.0

    static let lamp = Box(centre: (201, 255.5), width: 272, height: 179)

    static let reveal = Layout(
        lamp: lamp,
        xp: Box(centre: (201, 451), width: 300, height: 66),
        card: Box(centre: (201, 698.5), width: 212, height: 145))

    // The row is the small card on the left and the figure filling the rest.
    static let result = Layout(
        lamp: lamp,
        xp: Box(centre: (256, 451), width: 244, height: 66),
        card: Box(centre: (72, 451), width: 96, height: 96))

    /// The XP counts up for most of the light; the reveal completes (or is skipped) after
    /// `lightDuration`, then the card settles beside the XP over `settle`.
    static let countUp = 2.4
    static let lightDuration = 3.0
    static let settle = 0.6
    static let lightFade = 0.5
    static let textDelay = 0.1
}
