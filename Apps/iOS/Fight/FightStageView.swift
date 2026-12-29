import IronroadCore
import SwiftUI
import UIKit

/// The forge: backdrop, the enemy centre-right on an ember ring, you from
/// behind bottom-left, your plate and the intent panel over the corners, and
/// the hit splashes.
struct FightStageView: View {
    let session: FightSession

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                ground(size).id(session.state.events.count)
                // Between the two, and never made afresh for a turn.
                FightTraveller(rim: session.species.rim)
                    .frame(width: size.width * 0.56, height: size.height * 0.66)
                    .position(x: size.width * 0.30, y: size.height * 0.54)
                overlay(size).id(session.state.events.count)
            }
            .animation(.easeOut(duration: 0.25), value: session.state.events.count)
        }
        .clipped()
        .containerIdentifier("phone.fight.stage")
    }

    /// The place, and the enemy in it.
    private func ground(_ size: CGSize) -> some View {
        ZStack {
            backdrop
            Ellipse()
                .fill(IronroadStyle.lagging.opacity(0.28))
                .frame(width: size.width * 0.42, height: size.height * 0.10)
                .blur(radius: 6)
                .position(x: size.width * 0.66, y: size.height * 0.62)
            enemyFigure
                .frame(width: size.width * 0.34, height: size.height * 0.56)
                .position(x: size.width * 0.66, y: size.height * 0.40)
        }
    }

    /// What is said over them.
    private func overlay(_ size: CGSize) -> some View {
        ZStack {
            // Splashes are siblings positioned in stage coordinates, not
            // overlays on the figures, so they sit above each head.
            if let splash = enemySplash {
                FightSplash(text: splash.text, tint: splash.tint)
                    .position(x: size.width * 0.66, y: size.height * 0.12)
            }
            if let splash = characterSplash {
                FightSplash(text: splash.text, tint: splash.tint)
                    .position(x: size.width * 0.30, y: size.height * 0.22)
            }
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    FightYourPlate(session: session)
                    Spacer()
                    FightIntentPanel(panel: session.intentPanel)
                }
                .padding(8)
            }
        }
    }

    private var backdrop: some View {
        LinearGradient(
            colors: [IronroadStyle.inset, IronroadStyle.background, IronroadStyle.phoneRail.opacity(0.7)],
            startPoint: .top, endPoint: .bottom
        )
    }

    @ViewBuilder
    private var enemyFigure: some View {
        let art = session.species.art
        let pose = FightSession.StagePose.placeholder(for: session.enemyPose)
        Group {
            if UIImage(named: art) != nil {
                Image(art).resizable().scaledToFit()
            } else {
                PixelIcon(rows: FightPixelArt.enemySilhouette)
                    .foregroundStyle(IronroadStyle.subdued)
            }
        }
        // Reduce Motion keeps the pose and drops only the stage's animation.
        .scaleEffect(pose.scale, anchor: .bottom)
        .rotationEffect(.degrees(pose.leanDegrees), anchor: .bottom)
        .opacity(pose.opacity)
    }

    private struct Splash: Equatable {
        let text: String
        let tint: Color
    }

    private var enemySplash: Splash? {
        for event in session.latestEvents.reversed() {
            if case .attacked(actor: .character, _, let hit, let damage, let critical, let effectiveness) = event {
                guard hit else { return Splash(text: "MISS", tint: IronroadStyle.muted) }
                var text = "\(damage)"
                if critical { text += " CRIT" }
                switch effectiveness {
                case .superEffective?: text += "\nSUPER EFFECTIVE"
                case .notVeryEffective?: text += "\nNOT VERY EFFECTIVE"
                default: break
                }
                return Splash(text: text, tint: critical ? IronroadStyle.levelUp : IronroadStyle.decayText)
            }
        }
        return nil
    }

    private var characterSplash: Splash? {
        var absorbed: Int?
        for event in session.latestEvents.reversed() {
            if case .blocked(let points) = event { absorbed = points }
            if case .attacked(actor: .enemy, _, let hit, let damage, _, _) = event {
                guard hit else { return Splash(text: "MISS", tint: IronroadStyle.muted) }
                if let absorbed {
                    return Splash(text: "BLOCKED \(absorbed)" + (damage > 0 ? "\n\(damage)" : ""), tint: IronroadStyle.fightGuard)
                }
                return Splash(text: "\(damage)", tint: IronroadStyle.decayText)
            }
        }
        return nil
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
    FightStageView(session: .preview())
        .frame(width: 348, height: 240)
        .background(IronroadStyle.background)
}
