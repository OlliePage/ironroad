import IronroadCore
import SwiftUI

/// Pieces the reveal and the result both draw, at the anchors in `LampRitualStage`, so the lamp is
/// the same picture in the same place when one screen hands over to the other.

extension CGPoint {
    init(_ stage: (x: Double, y: Double), sx: CGFloat, sy: CGFloat) {
        self.init(x: CGFloat(stage.x) * sx, y: CGFloat(stage.y) * sy)
    }
}

struct PhoneLampRitualLamp: View {
    let grade: LampGrade

    var body: some View {
        if let name = ItemArtworkAsset.name(for: grade.itemID, imageExists: { UIImage(named: $0) != nil }) {
            ItemTrimmedArtwork(assetName: name)
                .frame(width: 272, height: 179)
                .rotationEffect(.radians(-0.07))
        } else {
            ItemArtwork(itemID: grade.itemID).frame(width: 272, height: 179)
        }
    }
}

/// Frame 4's light: two warm glows, the reward-light plate and the motes. It starts where the
/// stone plate does, leaving the status bar's band dark as the render does.
struct PhoneLampRitualRewardLight: View {
    let size: CGSize
    let safeTop: CGFloat

    var body: some View {
        let sx = size.width / 402, sy = size.height / 874
        let at = { (x: CGFloat, y: CGFloat) in CGPoint(x: x * sx, y: y * sy) }
        ZStack {
            ZStack {
                PhoneLampRitualGlow(color: PhoneLampRitualPalette.revealGlow, radius: 530, strength: 0.63)
                    .position(at(201, 380))
                PhoneLampRitualGlow(color: PhoneLampRitualPalette.revealCoreGlow, radius: 286, strength: 0.74)
                    .position(at(201, 283))
                Image("LampRitualRewardLight").resizable()
                    .frame(width: 478 * sx, height: 820 * sy)
                    .opacity(0.95)
                    .position(at(201, 434))
            }
            .mask(alignment: .top) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: PhoneLampRitualStoneBackdrop.plate(screenHeight: size.height, safeTop: safeTop).top)
                    Rectangle()
                }
            }
            PhoneLampRitualMotes(source: at(205, 335), target: at(201, 622))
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

    private static let size: CGFloat = 59
    static let settledScale: CGFloat = 54 / 59

    var body: some View {
        IronroadStyle.numberText(text, size: Self.size)
            .foregroundStyle(settled ? PhoneLampRitualPalette.resultXP : IronroadStyle.background)
            .shadow(color: PhoneLampRitualPalette.revealHalo.opacity(settled ? 0 : 1), radius: 10)
            .shadow(color: PhoneLampRitualPalette.revealHalo.opacity(settled ? 0 : 1), radius: 4)
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(width: 266)
            .scaleEffect(settled ? Self.settledScale : 1)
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
