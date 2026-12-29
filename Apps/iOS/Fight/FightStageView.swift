import IronroadCore
import SwiftUI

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
        return ZStack {
            Group {
                if let looks = reel.session.formerSelf.flatMap(TravellerLooks.init) {
                    FormerSelfFigure(
                        looks: looks, rim: species.rim, reel: reel,
                        standing: size.height * FightMarks.opponentHeight,
                        nearness: FightMarks.nearness(forward: moment.opponent.forward),
                        lift: size.height * moment.opponent.lift
                    ) { drawing(moment, size) }
                } else {
                    drawing(moment, size)
                }
            }
            .position(opponent)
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

    /// An opponent with no body. One with a drawing for each thing it does shows
    /// that; one without leans, grows and fades. Its middle is the ground it
    /// stands on.
    private func drawing(_ moment: FightMoment, _ size: CGSize) -> some View {
        let posture = moment.opponentBearing.to
        let isPosed = CreaturePicture.isPosed(species.art)
        let place = isPosed ? moment.opponent.posed(posture) : moment.opponent
        let box = point(isPosed ? FightMarks.creatureBox : FightMarks.opponentBox, size)
        let aside = isPosed ? size.width * FightMarks.creatureAside : 0
        return ZStack {
            // A creature with drawings has its own shade under it.
            if !isPosed {
                Ellipse()
                    .fill(IronroadStyle.lagging.opacity(0.28 * place.opacity))
                    .frame(width: size.width * 0.42, height: size.height * 0.10)
                    .blur(radius: 6)
            }
            CreaturePicture(art: species.art, posture: posture)
                .frame(width: box.x, height: box.y, alignment: .bottom)
                .scaleEffect(place.scale, anchor: .bottom)
                .rotationEffect(.degrees(place.lean), anchor: .bottom)
                .opacity(place.opacity)
                .offset(x: aside, y: -box.y / 2 - size.height * place.lift)
        }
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

#Preview("Former self") {
    let session = FightSession.previewFormerSelf()
    FightStageView(species: session.species, reel: FightReel(opening: session, at: .now), isStill: false)
        .frame(width: 348, height: 250)
        .background(IronroadStyle.background)
}

#Preview("Stage") {
    FightStageView(species: FightSession.preview().species, reel: FightReel(opening: .preview(), at: .now), isStill: false)
        .frame(width: 348, height: 210)
        .background(IronroadStyle.background)
}
