import IronroadCore
import SwiftUI

/// Before START: outdoors or indoors, how far or how long, and who with. All of it is as
/// it was last time, so the usual run is two touches.
struct WatchRunSetUp: View {
    let run: WatchRun

    var body: some View {
        if let aim = run.aim {
            if run.isChoosing { WatchRunWith(run: run, activity: aim.kind.activity) } else { page(aim) }
        }
    }

    private func page(_ aim: RunAim) -> some View {
        WatchTrainPage { scale in
            WatchRunBack(scale: scale) { run.close() }.placed(scale, 14, 9, 30, 30)
            Text(aim.kind.activity == .walking ? RunCopy.walk : RunCopy.run)
                .font(IronroadStyle.gameFont(size: scale(23))).foregroundStyle(WatchTrainColour.heading)
                .placed(scale, 52, 11, 80, 26, alignment: .leading)
            place(RunCopy.outdoors, isIndoor: false, aim, scale).placed(scale, 9, 43, 92, 30)
            place(RunCopy.indoors, isIndoor: true, aim, scale).placed(scale, 107, 43, 92, 30)
            Button(RunCopy.title(aim.choice)) { run.changeTarget() }
                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 92, height: 22, corner: 8, text: 15))
                .placed(scale, 9, 75, 92, 22)
                .accessibilityIdentifier("watch.run.target")
            // With no target it is there and empty, so that nothing moves.
            WatchDrum(drum: aim.drum ?? CrownDrum(value: 0, step: 1, range: 0...0), isLit: aim.drum != nil && run.lit == .target, scale: scale) { value, isChosen in
                aim.drum == nil ? "" : aim.words(value, isChosen: isChosen)
            }
            .onTapGesture { if aim.drum != nil { run.light(.target) } }
            .placed(scale, 9, 99, 92, 88)
            .accessibilityIdentifier("watch.run.how-far")
            caption(aim.kind.activity == .walking ? RaceWords.walkWith : RaceWords.runWith, scale).placed(scale, 107, 78, 92, 16)
            with(aim, scale)
            Button(WorkoutLogCopy.start) { Task { await run.start() } }
                .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 190, height: 46))
                .placed(scale, 9, 192, 190, 46)
                .disabled(run.isStarting)
                .accessibilityIdentifier("watch.run.start")
        }
        .modifier(WatchCrown { run.turnAim(by: $0) })
        .containerIdentifier("watch.run.set-up")
    }

    private func caption(_ words: String, _ scale: WatchBoardScale) -> some View {
        Text(words).font(IronroadStyle.gameFont(size: scale(14))).foregroundStyle(WatchTrainColour.quiet)
    }

    private func place(_ words: String, isIndoor: Bool, _ aim: RunAim, _ scale: WatchBoardScale) -> some View {
        Button(words) { run.setIndoors(isIndoor) }
            .buttonStyle(WatchTrainButtonStyle(look: aim.kind.isIndoor == isIndoor ? .gold : .plain, scale: scale, width: 92, height: 30, corner: 11, text: 17))
            .accessibilityIdentifier(isIndoor ? "watch.run.indoors" : "watch.run.outdoors")
    }

    /// Who there is to race. A set pace is a second drum; anybody else is a name.
    @ViewBuilder
    private func with(_ aim: RunAim, _ scale: WatchBoardScale) -> some View {
        let races = run.runsToRace(aim.kind.activity)
        Group {
            if let problem = run.startProblem ?? (run.healthIsOff ? RunCopy.healthIsOff : nil) {
                Text(problem).font(IronroadStyle.gameFont(size: scale(13))).foregroundStyle(WatchTrainColour.amber)
                    .multilineTextAlignment(.leading).minimumScaleFactor(0.7)
            } else if races.chosen == .setPace {
                WatchDrum(drum: CrownDrum(value: races.pace, step: PaceUnit.step, range: PaceUnit.limits), isLit: run.lit == .pace, scale: scale) { value, _ in
                    PaceUnit.perKilometre.figure(value)
                }
            } else {
                let offer = run.offers(aim.kind.activity).first { $0.row == races.chosen }, shape = RoundedRectangle(cornerRadius: scale(12))
                VStack(spacing: scale(2)) {
                    Text(offer?.name ?? RaceWords.nobody).font(IronroadStyle.gameFont(size: scale(20))).foregroundStyle(JourneyScene.ghostName)
                    if let pace = offer?.secondsPerKilometre {
                        Text(PaceUnit.perKilometre.words(pace)).font(IronroadStyle.gameFont(size: scale(16))).foregroundStyle(WatchTrainColour.quiet)
                    }
                }
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                .padding(scale(5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(shape.fill(LinearGradient(colors: [Color(hex: 0x2E2618), Color(hex: 0x1B160E)], startPoint: .top, endPoint: .bottom)))
                .overlay { shape.strokeBorder(Color(hex: 0x6D5A38), lineWidth: 1) }
                .contentShape(shape)
            }
        }
        .onTapGesture { run.light(.pace) }
        .placed(scale, 107, 99, 92, 88)
        .accessibilityIdentifier("watch.run.with")
    }
}

/// The way back, as on a set's page.
private struct WatchRunBack: View {
    let scale: WatchBoardScale
    let back: () -> Void

    var body: some View {
        Button(action: back) {
            WatchTrainArrow(isForward: false).stroke(Color(hex: 0xFFE7B0), lineWidth: scale(2.8)).frame(width: scale(5.4), height: scale(10.5))
        }
        .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 30, height: 30, corner: 15))
        .accessibilityIdentifier("watch.run.back")
    }
}

/// "Run with": one touch chooses.
private struct WatchRunWith: View {
    let run: WatchRun
    let activity: ActivityType

    var body: some View {
        WatchTrainPage { scale in
            ScrollView {
                VStack(spacing: scale(5)) {
                    HStack(spacing: scale(8)) {
                        WatchRunBack(scale: scale) { run.isChoosing = false }
                        Text(activity == .walking ? RaceWords.walkWith : RaceWords.runWith)
                            .font(IronroadStyle.gameFont(size: scale(20))).foregroundStyle(WatchTrainColour.heading)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, scale(14))
                    ForEach(run.offers(activity)) { offer in
                        Button { run.choose(offer.row) } label: { row(offer, scale) }
                            .buttonStyle(WatchCardButtonStyle())
                            .accessibilityIdentifier("watch.run.with.\(offer.row)")
                    }
                }
                .padding(.top, scale(9)).padding(.bottom, scale(20))
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .containerIdentifier("watch.run.with.list")
    }

    private func row(_ offer: GhostOffer, _ scale: WatchBoardScale) -> some View {
        HStack(spacing: scale(6)) {
            VStack(alignment: .leading, spacing: scale(1)) {
                Text(offer.name).font(IronroadStyle.gameFont(size: scale(20))).foregroundStyle(WatchTrainColour.cream)
                IronroadStyle.wordsText(offer.detail, size: scale(14)).font(IronroadStyle.gameFont(size: scale(14))).foregroundStyle(WatchTrainColour.quiet)
                // A run that nobody kept the steps of goes at its average.
                if offer.item?.hasTrack == false {
                    Text(RunCopy.evenPace).font(IronroadStyle.gameFont(size: scale(14))).foregroundStyle(WatchTrainColour.quiet)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            if let pace = offer.secondsPerKilometre {
                Text(PaceUnit.perKilometre.figure(pace)).font(IronroadStyle.gameFont(size: scale(18))).foregroundStyle(JourneyScene.ghostName)
            }
        }
        .modifier(WatchTrainCard(scale: scale, isFirst: run.runsToRace(activity).chosen == offer.row))
    }
}

/// RUN and WALK, above the routines.
struct WatchRunButtons: View {
    let open: (ActivityType) -> Void
    let scale: WatchBoardScale

    var body: some View {
        HStack(spacing: scale(8)) {
            Button(RunCopy.runGold) { open(.running) }.accessibilityIdentifier("watch.run.open.run")
            Button(RunCopy.walkGold) { open(.walking) }.accessibilityIdentifier("watch.run.open.walk")
        }
        .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 93, height: 46))
        .padding(.bottom, scale(2))
    }
}
