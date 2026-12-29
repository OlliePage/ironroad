import IronroadCore
import SwiftUI

/// The player's own former self, as somebody to fight: the traveller again, in
/// the body and the kit of that day, on the other side and turned to face them.
/// Its middle is the ground between their feet.
struct FormerSelfFigure<StandIn: View>: View {
    let looks: TravellerLooks
    /// The colour the two of them throw on each other.
    let rim: SIMD3<Float>
    /// The fight they are in. On a page there is none, and they hold `posture`.
    var reel: FightReel?
    var posture = FightPosture.guarding
    /// How high somebody of 1.8 metres is to be drawn on this mark.
    let standing: CGFloat
    /// How much larger they are for having come nearer.
    var nearness = 1.0
    /// How far off the ground they are, in points.
    var lift: CGFloat = 0
    /// What stands there if they are not ready soon, or cannot be drawn at all.
    @ViewBuilder let standIn: StandIn

    @State private var stage = FightTravellerStage(.enemy)
    /// Long enough that nothing flashes up for a frame or two before them.
    @State private var isLate = false

    var body: some View {
        FightTravellerPicture(stage: stage, standing: standing)
            .scaleEffect(nearness)
            .offset(y: -lift)
            .background { if isLate, !stage.isReady { standIn } }
            .onChange(of: reel?.number, initial: true) { stage.reel = reel }
            .onChange(of: posture, initial: true) { stage.take(posture) }
            .task(id: looks) { await stage.show(looks, rim: rim) }
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                isLate = true
            }
    }
}

/// An opponent on a page, standing on the bottom edge of its box: the player's
/// former self as they were, and for anybody else the drawing there is.
struct FormerSelfPortrait<Drawing: View>: View {
    let former: FormerSelf?
    var posture = FightPosture.guarding
    let height: CGFloat
    @ViewBuilder let drawing: Drawing

    var body: some View {
        if let looks = former.flatMap(TravellerLooks.init) {
            Color.clear
                .frame(width: height * 2 / 3, height: height)
                .overlay(alignment: .bottom) {
                    FormerSelfFigure(looks: looks, rim: Species.travellerRim, posture: posture, standing: height * 0.96) {
                        drawing.frame(width: height * 2 / 3, height: height).offset(y: -height / 2)
                    }
                    // Its middle on the edge: a held weapon reaches past the box.
                    .frame(width: 0, height: 0)
                }
        } else {
            drawing.frame(width: height * 2 / 3, height: height)
        }
    }
}
