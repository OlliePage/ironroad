import IronroadCore
import SwiftUI
import UIKit

/// The place, with the traveller near and to the left and the opponent further
/// away to the upper right, as in `design/style/fight.png`. Where they are and
/// what they are doing is `FightPassage`'s to say; this only draws it.
struct FightStageView: View {
    let species: Species
    let reel: FightReel
    /// Nothing is moving, so nothing need be drawn again. The traveller breathes
    /// by a clock of their own.
    let isStill: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                backdrop
                TimelineView(.animation(paused: isStill)) { context in
                    figures(isStill ? reel.passage.moment(at: reel.passage.seconds) : reel.moment(at: context.date), proxy.size)
                }
            }
        }
        .clipped()
        .containerIdentifier("phone.fight.stage")
    }

    /// Both of them and the numbers that come off them. The camera's knocks and
    /// its closing in move all of this together, and the place behind stays put.
    private func figures(_ moment: FightMoment, _ size: CGSize) -> some View {
        let opponent = point(FightMarks.feet(of: .enemy, forward: moment.opponent.forward), size)
        let traveller = point(FightMarks.feet(of: .character, forward: moment.traveller.forward), size)
        let box = point(FightMarks.opponentBox, size)
        return ZStack {
            Ellipse()
                .fill(IronroadStyle.lagging.opacity(0.28 * moment.opponent.opacity))
                .frame(width: size.width * 0.42, height: size.height * 0.10)
                .blur(radius: 6)
                .position(opponent)
            enemyFigure
                .frame(width: box.x, height: box.y, alignment: .bottom)
                .scaleEffect(moment.opponent.scale, anchor: .bottom)
                .rotationEffect(.degrees(moment.opponent.lean), anchor: .bottom)
                .opacity(moment.opponent.opacity)
                .position(x: opponent.x, y: opponent.y - box.y / 2 - size.height * moment.opponent.lift)
            FightTraveller(rim: species.rim, reel: reel, standing: size.height * FightMarks.travellerHeight)
                .position(x: traveller.x, y: traveller.y)
            ForEach(moment.splashes, id: \.at) { splash in
                let place = point(FightMarks.splash(over: splash.over), size)
                FightSplash(text: splash.text, tint: splash.tone.tint)
                    .opacity(splash.opacity(at: moment.seconds))
                    .position(x: place.x, y: place.y - size.height * splash.rise(at: moment.seconds))
            }
        }
        .scaleEffect(moment.closeness, anchor: UnitPoint(x: FightMarks.between.x, y: FightMarks.between.y))
        .offset(x: size.width * moment.nudge.x, y: size.height * moment.nudge.y)
    }

    private func point(_ part: SIMD2<Double>, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width * part.x, y: size.height * part.y)
    }

    private var backdrop: some View {
        LinearGradient(
            colors: [IronroadStyle.inset, IronroadStyle.background, IronroadStyle.phoneRail.opacity(0.7)],
            startPoint: .top, endPoint: .bottom
        )
    }

    @ViewBuilder
    private var enemyFigure: some View {
        if UIImage(named: species.art) != nil {
            Image(species.art).resizable().scaledToFit()
        } else {
            PixelIcon(rows: FightPixelArt.enemySilhouette)
                .foregroundStyle(IronroadStyle.subdued)
        }
    }
}

extension FightSplashWords.Tone {
    fileprivate var tint: Color {
        switch self {
        case .miss: IronroadStyle.muted
        case .hurt: IronroadStyle.decayText
        case .critical: IronroadStyle.levelUp
        case .guarded: IronroadStyle.fightGuard
        }
    }
}

/// A number or a word that lands on a figure.
struct FightSplash: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: 18))
            .multilineTextAlignment(.center)
            .foregroundStyle(tint)
            .shadow(color: .black.opacity(0.9), radius: 1, x: 1, y: 1)
    }
}

#Preview("Stage") {
    FightStageView(species: FightSession.preview().species, reel: FightReel(opening: .preview(), at: .now), isStill: false)
        .frame(width: 348, height: 210)
        .background(IronroadStyle.background)
}
