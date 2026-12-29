import IronroadCore
import SwiftUI

/// The winner's page, at the same rank as a medal's climb and before it: the ghost
/// runs its laps past you and cheers for as long as you look, and under it stand the truth in
/// large letters, the score, and the way back up. It is as loud when you have beaten it at last.
struct GhostPartyPage: View {
    let page: RaceFinish.Page
    let isPad: Bool
    let again: () -> Void
    let goOn: () -> Void

    @State private var hasArrived = false
    @State private var feedback = GhostPartyFeedback()
    @AppStorage(AppSoundPreferenceStore.enabledKey) private var soundsEnabled = false
    @Environment(\.workoutMoment) private var moment
    @Environment(\.scenePhase) private var scenePhase

    private struct Sizes {
        /// Points in one of the art's pixels, and how much of the page the scene has.
        let pixel: CGFloat, stage: CGFloat
        let title: CGFloat, by: [CGFloat], gap: CGFloat, whose: CGFloat, score: CGFloat
        let button: CGFloat, buttonText: CGFloat, quiet: CGFloat, quietText: CGFloat
        let width: CGFloat, side: CGFloat, foot: CGFloat

        static let phone = Sizes(pixel: 2, stage: 0.44, title: 54, by: [42, 36, 30, 26], gap: 24, whose: 20, score: 34,
                                 button: 60, buttonText: 24, quiet: 50, quietText: 21, width: .infinity, side: 16, foot: 18)
        static let pad = Sizes(pixel: 3, stage: 0.47, title: 84, by: [60, 50, 42], gap: 34, whose: 28, score: 50,
                               button: 72, buttonText: 30, quiet: 62, quietText: 26, width: 620, side: 28, foot: 34)
    }

    private var sizes: Sizes { isPad ? .pad : .phone }
    private var isUp: Bool { hasArrived || moment != nil }

    var body: some View {
        GeometryReader { proxy in
            let stage = (proxy.size.height * sizes.stage / sizes.pixel).rounded() * sizes.pixel
            VStack(spacing: 0) {
                GhostPartyStage(page: page, scale: sizes.pixel, heldAt: moment, felt: { cue, party in feedback.play(cue, joy: party.joy) }, hasArrived: $hasArrived)
                    .frame(height: stage)
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [IronroadStyle.background.opacity(0), IronroadStyle.background], startPoint: .top, endPoint: .bottom)
                            .frame(height: 20).allowsHitTesting(false)
                    }
                words.opacity(isUp ? 1 : 0)
                Spacer(minLength: 8)
                buttons.opacity(isUp ? 1 : 0).allowsHitTesting(isUp)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(moment == nil ? .easeOut(duration: 0.18) : nil, value: isUp)
        }
        // The scene goes up under the clock.
        .ignoresSafeArea(edges: isPad ? .all : .top)
        .background(IronroadStyle.background.ignoresSafeArea())
        .onAppear {
            guard moment == nil else { return }
            let party = GhostParty(page.end, width: 200, height: 200)
            feedback.start(party.winner, joy: party.joy, sounds: soundsEnabled)
        }
        .onDisappear { feedback.stop() }
        .onChange(of: scenePhase) { _, phase in if phase == .background { feedback.stop() } }
        .containerIdentifier("train.run.party")
    }

    private var colour: Color {
        switch page.end.moment {
        case .ghostWins: page.end.result.ghost.medal?.colour ?? JourneyScene.ghostName
        case .noWin: IronroadStyle.lagging
        case .youWin, nil: IronroadStyle.figure
        }
    }

    private var words: some View {
        VStack(spacing: isPad ? 12 : 7) {
            // A long one is broken before what was done to whom, and leaves no word alone.
            ViewThatFits(in: .horizontal) {
                title(page.words.title, sizes.title)
                VStack(spacing: 0) {
                    ForEach(halves, id: \.self) { title($0, sizes.title) }
                }
                VStack(spacing: 0) {
                    ForEach(halves, id: \.self) { title($0, sizes.title * 0.8) }
                }
            }
            .foregroundStyle(colour)
            .accessibilityIdentifier("train.run.party.title")
            ViewThatFits(in: .horizontal) {
                ForEach(sizes.by, id: \.self) { size in
                    IronroadStyle.numberText(page.words.by, size: size).font(IronroadStyle.gameFont(size: size)).lineLimit(1)
                }
            }
            .foregroundStyle(IronroadStyle.cream)
            .accessibilityIdentifier("train.run.party.by")
            line(page.words.gap, sizes.gap).foregroundStyle(IronroadStyle.cream)
            line(page.words.whose, sizes.whose).foregroundStyle(IronroadStyle.muted)
            if let also = page.words.also { line(also, sizes.whose).foregroundStyle(IronroadStyle.lagging) }
            line(page.words.score, sizes.score).foregroundStyle(IronroadStyle.figure)
                .padding(.top, isPad ? 14 : 8)
                .accessibilityIdentifier("train.run.party.score")
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, sizes.side)
        .padding(.top, 4)
    }

    /// "YOUR GHOST" and "THRASHED YOU".
    private var halves: [String] {
        let words = page.words.title.split(separator: " ").map(String.init), half = words.count / 2
        return [words.prefix(half).joined(separator: " "), words.dropFirst(half).joined(separator: " ")]
    }

    private func title(_ words: String, _ size: CGFloat) -> some View {
        Text(words).font(IronroadStyle.gameFont(size: size)).lineLimit(1).fixedSize().shadow(color: .black, radius: 0, x: 3, y: 3)
    }

    private func line(_ words: String, _ size: CGFloat) -> some View {
        IronroadStyle.wordsText(words, size: size).font(IronroadStyle.gameFont(size: size)).fixedSize(horizontal: false, vertical: true)
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            Button(GhostWords.raceAgain, action: again)
                .buttonStyle(TrainStartButtonStyle(height: sizes.button, text: sizes.buttonText))
                .accessibilityIdentifier("train.run.party.again")
            Button(GhostWords.goOn, action: goOn)
                .buttonStyle(TrainQuietButtonStyle(height: sizes.quiet, text: sizes.quietText))
                .accessibilityIdentifier("train.run.party.go-on")
        }
        .frame(maxWidth: sizes.width)
        .padding(.horizontal, sizes.side)
        .padding(.bottom, sizes.foot)
    }
}
