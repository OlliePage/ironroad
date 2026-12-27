import IronroadCore
import SwiftUI

/// Pieces the reveal and the result both draw, at the anchors in `LampRitualStage`, so the lamp is
/// the same picture in the same place when one screen hands over to the other.

extension CGPoint {
    init(_ stage: (x: Double, y: Double), sx: CGFloat, sy: CGFloat) {
        self.init(x: CGFloat(stage.x) * sx, y: CGFloat(stage.y) * sy)
    }
}

/// Where the light, the lamp, the gain and the card stand on this screen, and
/// how large they are drawn. A phone's screen is the render's own shape, so its
/// places spread with the screen and its sizes stay as they are. An iPad's plate
/// shrinks or grows the whole picture evenly.
struct LampRitualPlacement {
    /// The render's point at `anchor` stands at `origin`.
    let origin: CGPoint
    let anchor: CGPoint
    let sx: CGFloat
    let sy: CGFloat
    /// How much larger than the render the light and the card are drawn.
    var size: CGFloat = 1
    var lampSize: CGFloat = 1
    /// The part of the screen the light may fall on.
    let lit: CGRect
    var cornerRadius: CGFloat = 0
    let xp: CGPoint
    let waiting: CGPoint
    let settledXP: CGPoint
    let settledCard: CGPoint
    /// Nil where the lamp stays as the light left it.
    var settledLamp: CGPoint?
    var settledLampSize: CGFloat = 1
    var settledXPSize: CGFloat = 1
    var settledCardSize: CGFloat = 1

    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + (x - anchor.x) * sx, y: origin.y + (y - anchor.y) * sy)
    }
    func at(_ stage: (x: Double, y: Double)) -> CGPoint { at(CGFloat(stage.x), CGFloat(stage.y)) }

    static func phone(size: CGSize, safeTop: CGFloat) -> LampRitualPlacement {
        let sx = size.width / 402, sy = size.height / 874
        let plate = PhoneLampRitualStoneBackdrop.plate(screenHeight: size.height, safeTop: safeTop)
        return LampRitualPlacement(
            origin: .zero, anchor: .zero, sx: sx, sy: sy,
            lit: CGRect(x: 0, y: plate.top, width: size.width, height: max(0, size.height - plate.top)),
            xp: CGPoint(LampRitualStage.reveal.xp.centre, sx: sx, sy: sy), waiting: CGPoint(x: 201 * sx, y: 796 * sy),
            settledXP: CGPoint(LampRitualStage.result.xp.centre, sx: sx, sy: sy),
            settledCard: CGPoint(LampRitualStage.result.card.centre, sx: sx, sy: sy))
    }

    static func pad(_ layout: LampRitualPadLayout) -> LampRitualPlacement {
        let lamp = LampRitualStage.reveal.lamp.centre
        let middle = layout.lamp.midX
        let settled = PhoneLampRitualXPFigure.settledScale * layout.lightScale
        return LampRitualPlacement(
            origin: CGPoint(x: middle, y: layout.lamp.midY), anchor: CGPoint(x: lamp.x, y: lamp.y),
            sx: layout.lightScale, sy: layout.lightScale, size: layout.lightScale, lampSize: layout.lampScale,
            lit: layout.plate, cornerRadius: PadLampStone.cornerRadius,
            xp: CGPoint(x: middle, y: layout.xpY), waiting: CGPoint(x: middle, y: layout.waitingY),
            settledXP: CGPoint(x: layout.settledXP.midX, y: layout.settledXP.midY),
            settledCard: CGPoint(x: layout.settledCard.midX, y: layout.settledCard.midY),
            settledLamp: CGPoint(x: layout.settledLamp.midX, y: layout.settledLamp.midY),
            settledLampSize: layout.settledLamp.height / layout.lamp.height,
            settledXPSize: min(settled, layout.settledXP.width / PhoneLampRitualXPFigure.width) / PhoneLampRitualXPFigure.settledScale,
            settledCardSize: layout.settledCardScale)
    }
}

struct PhoneLampRitualLamp: View {
    let grade: LampGrade
    var scale: CGFloat = 1

    var body: some View {
        if let name = ItemArtworkAsset.name(for: grade.itemID, imageExists: { UIImage(named: $0) != nil }) {
            ItemTrimmedArtwork(assetName: name)
                .frame(width: 272 * scale, height: 179 * scale)
                .rotationEffect(.radians(-0.07))
        } else {
            ItemArtwork(itemID: grade.itemID).frame(width: 272 * scale, height: 179 * scale)
        }
    }
}

/// Frame 4's light: two warm glows, the reward-light plate and the motes. It starts where the
/// stone plate does, leaving the status bar's band dark as the render does.
struct PhoneLampRitualRewardLight: View {
    let size: CGSize
    let place: LampRitualPlacement

    var body: some View {
        ZStack {
            ZStack {
                PhoneLampRitualGlow(color: PhoneLampRitualPalette.revealGlow, radius: 530 * place.size, strength: 0.63)
                    .position(place.at(201, 380))
                PhoneLampRitualGlow(color: PhoneLampRitualPalette.revealCoreGlow, radius: 286 * place.size, strength: 0.74)
                    .position(place.at(201, 283))
                Image("LampRitualRewardLight").resizable()
                    .frame(width: 478 * place.sx, height: 820 * place.sy)
                    .opacity(0.95)
                    .position(place.at(201, 434))
            }
            .mask {
                RoundedRectangle(cornerRadius: place.cornerRadius)
                    .frame(width: place.lit.width, height: place.lit.height)
                    .position(x: place.lit.midX, y: place.lit.midY)
            }
            PhoneLampRitualMotes(source: place.at(205, 335), target: place.at(201, 622), scale: place.size)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

/// The figure shared by both screens. Dark ink with a white-gold halo on the bright plate, then
/// cream on the dimmed result; the size is animated as a scale so the glyphs never reflow.
struct PhoneLampRitualXPFigure: View {
    let text: String
    var settled = false
    var numericValue: Double?
    var scale: CGFloat = 1

    private static let size: CGFloat = 59
    static let width: CGFloat = 266
    static let settledScale: CGFloat = 54 / 59

    var body: some View {
        IronroadStyle.numberText(text, size: Self.size)
            .foregroundStyle(settled ? PhoneLampRitualPalette.resultXP : IronroadStyle.background)
            .shadow(color: PhoneLampRitualPalette.revealHalo.opacity(settled ? 0 : 1), radius: 10)
            .shadow(color: PhoneLampRitualPalette.revealHalo.opacity(settled ? 0 : 1), radius: 4)
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(width: Self.width)
            .scaleEffect(settled ? Self.settledScale * scale : scale)
            .contentTransition(.numericText(value: numericValue ?? 0))
    }
}

/// The chosen skill's framed card. Unsettled it is the reveal's 212 x 145 panel (icon, name, the
/// level before and the bar); settled it is the small card beside the XP (icon and name).
struct PhoneLampRitualSkillCard: View {
    let skill: Skill
    let levelBefore: Int
    let bar: LampRitualBar?
    var settled = false

    private let big = (width: LampRitualStage.reveal.card.width, height: LampRitualStage.reveal.card.height)
    private let small = (width: LampRitualStage.result.card.width, height: LampRitualStage.result.card.height)

    var body: some View {
        ZStack {
            bigContent.frame(width: big.width, height: big.height)
                .opacity(settled ? 0 : 1)
                .animation(.easeOut(duration: 0.25), value: settled)
            smallContent.frame(width: small.width, height: small.height)
                .opacity(settled ? 1 : 0)
                .animation(.easeIn(duration: 0.3).delay(0.2), value: settled)
        }
        .frame(width: settled ? small.width : big.width, height: settled ? small.height : big.height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .lampRitualPanel(selected: true, cornerRadius: 10)
    }

    // The render's selected panel: icon left, name and the level before the rub on the right, the
    // bar along the bottom. The icon frame is enlarged by the art's transparent margin (16 of 256
    // px top and bottom) so the visible pixels fill the render's 65 pt box.
    private var bigContent: some View {
        ZStack(alignment: .topLeading) {
            SkillIcon(skill: skill).frame(width: 74, height: 74).position(x: 55, y: 57.5)
            Text(skill.displayName).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: 110)
                .position(x: 149, y: 28)
            Text(String(levelBefore)).font(IronroadStyle.gameFont(size: 31)).foregroundStyle(IronroadStyle.figure)
                .position(x: 149, y: 66)
            if let bar {
                PhoneLampRitualBarView(bar: bar, height: 9).frame(width: 176).position(x: 106, y: 120.5)
            }
        }
    }

    private var smallContent: some View {
        ZStack {
            SkillIcon(skill: skill).frame(width: 64, height: 64).position(x: 48, y: 36)
            Text(skill.displayName).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: 84)
                .position(x: 48, y: 80)
        }
    }
}
