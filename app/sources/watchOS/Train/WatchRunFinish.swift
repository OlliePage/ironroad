import IronroadCore
import SwiftUI

/// The end of a run or a walk: save it, go on, or throw it away. Saved, what it
/// brought pours into its skills, and then its Kinetics.
struct WatchRunFinish: View {
    let run: WatchRun
    /// Leaves the page, by way of the box if the run brought one.
    let done: (WorkoutOutcomePayload?) -> Void

    /// Always in the order the game lists them for a run.
    private static let skills: [Skill] = [.endurance, .conditioning, .calves, .quads, .hamstrings, .glutes]

    var body: some View {
        if let page = run.racePage {
            // Whoever won the race has it before everything else.
            WatchGhostScreen(page: page, heldAt: run.isPosed ? 9 : nil, felt: { run.partyIsAt($0, of: page.end) }, again: { run.raceAgain(page.end.result) },
                             goOn: { run.raceIsSeen() })
        } else if let win = run.wonMedal {
            WatchMedalScreen(win: win, kind: medalKind, pushed: pushed(win), heldAt: run.isPosed ? WatchMedalScreen.boardMoment : nil, isUp: { run.medalIsUp() }) {
                if run.wonMedal != nil, !run.medalIsDone() { leave(run.result?.workoutOutcome) }
            }
        } else if let outcome = run.result?.workoutOutcome {
            if run.hasPoured, let card = run.kinetics {
                WatchKineticScreen(card: card, heldAt: run.isPosed ? WatchMedalScreen.boardMoment : nil) { leave(outcome) }
            } else {
                WatchSavedScreen(outcome: outcome, plan: WorkoutPourPlan(outcome, order: Self.skills, pets: outcome.petWins), since: run.resultAt ?? .now, time: run.time,
                                 notes: notes) {
                    if !run.poured() { leave(outcome) }
                }
            }
        } else if run.isAskingToDiscard, let body = run.live.body {
            WatchDiscardScreen(sets: 0, xp: nil, title: RunCopy.discard(body.activity), detail: body.distance.map { "\(RunCopy.distance($0)) \(RunCopy.kilometresHead)" } ?? "",
                               discard: { Task { await run.discard() } }, keep: { run.isAskingToDiscard = false })
        } else if let reading = run.reading(at: run.time(.now)) {
            let finish = RunFinish(reading)
            WatchTrainPage { scale in
                if run.live.ending != nil { saved(finish, scale) } else { ask(finish, scale) }
            }
            .modifier(WatchCrown(isOn: run.live.asksHowFar || run.live.asksHowLong) { run.turnTyped(by: $0) })
            .containerIdentifier("watch.run.finish.page")
        }
    }

    /// Who won, where that had no page, and where the run stands.
    private var notes: [String] { run.raceFinish?.notes(hasMedal: run.live.win != nil) ?? [] }

    /// Whose place its medal took. There is room for one, and the rest are in History on the iPhone.
    private func pushed(_ win: MedalWin) -> [String] {
        guard let lost = win.pushed.first else { return [] }
        let words = MedalWords.pushed(lost, now: run.time(.now), calendar: .current)
        return [words.whose, words.became]
    }

    private var medalKind: MedalKind { run.live.ending.flatMap { MedalKind($0.activity, isIndoor: $0.isIndoor) } ?? .running }

    private func leave(_ outcome: WorkoutOutcomePayload?) {
        run.leave()
        done(outcome)
    }

    // MARK: - Before Save

    @ViewBuilder
    private func ask(_ finish: RunFinish, _ scale: WatchBoardScale) -> some View {
        if run.turnsTime {
            // It was left going. What it says ended it can be put right.
            Text(finish.leftGoingOnWatch ?? RunCopy.howLongWasIt).font(IronroadStyle.gameFont(size: scale(16))).foregroundStyle(WatchTrainColour.cream)
                .lineLimit(1).minimumScaleFactor(0.7)
                .placed(scale, 12, 28, 184, 18, alignment: .leading)
                .accessibilityIdentifier("watch.run.left-going")
            WatchDrum(drum: run.minutesDrum, isLit: true, scale: scale) { value, isChosen in
                "\(Int(value))" + (isChosen ? " \(RunCopy.minutesHead)" : "")
            }
            .placed(scale, 12, 48, 118, 82)
            .accessibilityIdentifier("watch.run.typed-minutes")
            VStack(alignment: .leading, spacing: scale(4)) {
                if run.live.asksHowFar {
                    cell(.distance(RunCopy.distance(run.live.body?.distance ?? 0)), finish, scale).contentShape(Rectangle()).onTapGesture { run.choose(time: false) }
                } else {
                    ForEach(Array(finish.figures.filter { if case .time = $0 { false } else { true } }.prefix(2).enumerated()), id: \.offset) { cell($1, finish, scale) }
                }
            }
            .placed(scale, 138, 50, 62, 80, alignment: .topLeading)
        } else if run.live.asksHowFar {
            Text(RunCopy.howFarDidYouGo).font(IronroadStyle.gameFont(size: scale(16))).foregroundStyle(WatchTrainColour.cream)
                .lineLimit(1).minimumScaleFactor(0.7)
                .placed(scale, 12, 28, 184, 18, alignment: .leading)
            WatchDrum(drum: run.typedDrum, isLit: true, scale: scale) { value, isChosen in
                RunCopy.distance(value) + (isChosen ? " \(RunCopy.kilometresHead)" : "")
            }
            .placed(scale, 12, 48, 118, 82)
            .accessibilityIdentifier("watch.run.typed")
            VStack(alignment: .leading, spacing: scale(4)) {
                ForEach(Array(finish.figures.filter { if case .distance = $0 { false } else { true } }.prefix(2).enumerated()), id: \.offset) { _, figure in
                    let isTime = if case .time = figure { run.live.asksHowLong } else { false }
                    cell(figure, finish, scale).contentShape(Rectangle()).onTapGesture { if isTime { run.choose(time: true) } }
                }
            }
            .placed(scale, 138, 50, 62, 80, alignment: .topLeading)
        } else {
            four(finish, scale)
        }
        if let caption = finish.caption {
            // "36,048 XP waiting", or that the distance looks wrong.
            let total = caption == RunCopy.xpWaiting ? finish.total : nil
            WatchTrainLine(words: total.map { "\($0) \(caption)" } ?? caption, sizes: [16, 13, 11], scale: scale)
                .foregroundStyle(total == nil ? WatchTrainColour.quiet : WatchTrainColour.figure)
                .placed(scale, 12, 131, 184, 18, alignment: .leading)
                .accessibilityIdentifier("watch.run.finish.xp")
        }
        Button(WorkoutLogCopy.saveOnWatch) { Task { await run.save() } }
            .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 184, height: 42))
            .placed(scale, 12, 152, 184, 42)
            .opacity(finish.canSave ? 1 : 0.4)
            .disabled(!finish.canSave || run.isSaving)
            .accessibilityIdentifier("watch.run.save")
        Button(WorkoutLogCopy.keepGoing) { run.keepGoing() }
            .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 90, height: 36, text: 16))
            .placed(scale, 12, 200, 90, 36)
            .accessibilityIdentifier("watch.run.keepGoing")
        Button(WorkoutLogCopy.discard) { run.isAskingToDiscard = true }
            .buttonStyle(WatchTrainButtonStyle(look: .red, scale: scale, width: 90, height: 36, text: 16))
            .placed(scale, 106, 200, 90, 36)
            .accessibilityIdentifier("watch.run.discard")
    }

    /// Distance, time, average pace and last time, two by two.
    @ViewBuilder
    private func four(_ finish: RunFinish, _ scale: WatchBoardScale) -> some View {
        if let body = run.live.ending ?? run.live.body, body.activity != .rowing, let result = body.rivalResult(at: run.time(.now)) {
            WatchTrainLine(words: result.roadFinish(name: body.race?.rivalName ?? RowRivalInstant.name), sizes: [16, 14, 12], scale: scale)
                .foregroundStyle(WatchTrainColour.cream)
                .placed(scale, 10, 12, 130, 18, alignment: .leading)
        }
        ForEach(Array(finish.figures.enumerated()), id: \.offset) { index, figure in
            cell(figure, finish, scale)
                .placed(scale, index % 2 == 0 ? 14 : 108, index < 2 ? 34 : 84, 90, 46, alignment: .topLeading)
        }
    }

    private func cell(_ figure: RunFinish.Figure, _ finish: RunFinish, _ scale: WatchBoardScale) -> some View {
        let isDistance = if case .distance = figure { true } else { false }
        let colour = switch figure {
        case .distance: WatchTrainColour.figure
        case .lastTime(_, let isAhead): isAhead ? WatchTrainColour.done : WatchTrainColour.amber
        default: WatchTrainColour.cream
        }
        let short = finish.stopped.flatMap { stopped -> StoppedShort? in
            switch figure {
            case .distance: stopped.isTime ? nil : stopped
            case .time: stopped.isTime ? stopped : nil
            case .pace, .lastTime: nil
            }
        }
        return VStack(alignment: .leading, spacing: 0) {
            IronroadStyle.numberText(figure.words, size: scale(isDistance ? 32 : 28)).font(IronroadStyle.gameFont(size: scale(isDistance ? 32 : 28)))
                .foregroundStyle(colour)
                .lineLimit(1).minimumScaleFactor(0.6)
            // Under how far it went, or how long, that this was not all of what was set.
            WatchTrainLine(words: short.map(RunCopy.ofTarget) ?? figure.caption, sizes: [14, 12, 10], scale: scale)
                .foregroundStyle(short == nil ? WatchTrainColour.quiet : WatchTrainColour.amber)
        }
    }

    // MARK: - After Save

    @ViewBuilder
    private func saved(_ finish: RunFinish, _ scale: WatchBoardScale) -> some View {
        if let question = run.question {
            ViewThatFits(in: .vertical) {
                ForEach([CGFloat(1), 0.9, 0.8, 0.7, 0.6], id: \.self) { factor in
                    let prompt = scale(19 * factor), detail = scale(15 * factor)
                    VStack(spacing: scale(3)) {
                        IronroadStyle.wordsText(question.prompt, size: prompt).font(IronroadStyle.gameFont(size: prompt))
                            .foregroundStyle(WatchTrainColour.heading)
                        IronroadStyle.wordsText(question.detail, size: detail).font(IronroadStyle.gameFont(size: detail))
                            .foregroundStyle(WatchTrainColour.cream)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.center)
            .placed(scale, 10, 32, 188, 96)
            Button(question.sameLabel) { answer(.same) }
                .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 184, height: 44))
                .placed(scale, 12, 134, 184, 44)
                .accessibilityIdentifier("watch.run.same")
            Button(question.separateLabel) { answer(.separate) }
                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 184, height: 44))
                .placed(scale, 12, 186, 184, 44)
                .accessibilityIdentifier("watch.run.separate")
        } else {
            four(finish, scale)
            if let words {
                // With a race and a place to tell there may be more of it than there is room for.
                ScrollView {
                    VStack(spacing: scale(3)) {
                        IronroadStyle.wordsText(words.words, size: scale(18)).font(IronroadStyle.gameFont(size: scale(18))).foregroundStyle(WatchTrainColour.done)
                        ForEach(notes, id: \.self) {
                            IronroadStyle.wordsText($0, size: scale(14)).font(IronroadStyle.gameFont(size: scale(14))).foregroundStyle(WatchTrainColour.cream)
                        }
                        if let note = words.note { Text(note).font(IronroadStyle.gameFont(size: scale(14))).foregroundStyle(WatchTrainColour.quiet) }
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .placed(scale, 10, 132, 188, 62)
                WatchDoneButton(scale: scale) { if !run.pressedDone() { leave(nil) } }
            } else {
                ProgressView().tint(WatchTrainColour.gold).placed(scale, 84, 144, 40, 40)
            }
        }
    }

    private func answer(_ answer: ActivityAnswer) {
        run.answer(answer)
        done(nil)
    }

    /// Nil while an answer is on its way.
    private var words: (words: String, note: String?)? {
        let here = WorkoutLogCopy.saved(on: "Watch")
        return switch run.live.saved {
        case .sending, nil: nil
        case .waitingForSignal: (here, run.waitingWords)
        case .accepted: run.hasWaited ? (WorkoutLogCopy.saved, WorkoutLogCopy.xpOnItsWay) : nil
        // It is asked in History as well, so nothing is lost.
        case .asked: run.hasWaited ? (WorkoutLogCopy.saved, nil) : nil
        case .setAside(let reason): (here, reason == RunSender.conflict ? WorkoutLogCopy.refusedAsConflict : WorkoutLogCopy.refusedAsInvalid)
        }
    }
}

/// The Kinetics it forged and how far the next one is. A record's light goes
/// once round the edge, and the page leaves by itself or at a touch.
struct WatchKineticScreen: View {
    let card: KineticCard
    /// A board's photograph is of one moment.
    let heldAt: TimeInterval?
    let done: () -> Void
    @State private var since = Date.now

    static let seconds = 4.0

    var body: some View {
        WatchTrainPage { scale in
            RadialGradient(stops: [.init(color: Color(hex: 0xC8853A).opacity(0.53), location: 0), .init(color: Color(hex: 0xC8853A).opacity(0.13), location: 0.38),
                                   .init(color: .clear, location: 0.62)],
                           center: .init(x: 0.5, y: 0.38), startRadius: 0, endRadius: scale(186))
            Image(ironroad: "KineticCoin").resizable().scaledToFit()
                // Cold metal until there is one.
                .grayscale(card.hasForged ? 0 : 1).brightness(card.hasForged ? 0 : -0.25)
                .placed(scale, 62, 30, 84, 84)
            IronroadStyle.numberText(card.title, size: scale(32)).font(IronroadStyle.gameFont(size: scale(32)))
                .foregroundStyle(WatchTrainColour.figure).outlined(scale(2))
                .lineLimit(1).minimumScaleFactor(0.6)
                .placed(scale, 8, 124, 192, 34)
                .accessibilityIdentifier("watch.run.kinetics")
            Capsule().fill(Color(hex: 0x3A3122))
                .overlay(alignment: .leading) { WatchTrainColour.figure.frame(width: scale(132) * card.progress) }
                .clipShape(Capsule())
                .placed(scale, 38, 186, 132, 7)
            IronroadStyle.numberText(card.words, size: scale(21)).font(IronroadStyle.gameFont(size: scale(21))).foregroundStyle(WatchTrainColour.cream)
                .lineLimit(1).minimumScaleFactor(0.6)
                .placed(scale, 8, 196, 192, 24)
            TimelineView(.animation(paused: heldAt != nil)) { moment in
                WatchEdgeLight(time: heldAt ?? moment.date.timeIntervalSince(since), spark: nil, scale: scale)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: done)
        .task {
            guard heldAt == nil, (try? await Task.sleep(for: .seconds(Self.seconds))) != nil else { return }
            done()
        }
        .containerIdentifier("watch.run.kinetics.page")
    }
}
