import IronroadCore
import SwiftUI

/// What has become of a finished run.
enum RunSaved: Equatable {
    /// SAVE WORKOUT has not been pressed.
    case no
    /// On its way, and its result not here yet.
    case waiting
    /// Kept here, and why nothing more is to be seen now.
    case kept(words: String, note: String?)
    /// Two apps recorded it, and the player is asked before it is paid twice.
    case asks(ActivityQuestionPayload)
}

/// The sizes the boards give a run's finish: `RunDoneRun`, `RunSavedRun` and
/// `KinForge` on iPhone, `PadRunDone` and `PadMedalDone` on iPad.
struct RunFinishSizes {
    var picture: CGFloat
    let name: CGFloat
    /// The figures the player types, in a box 54 high.
    let typed: CGFloat
    let figure: CGFloat, figureLine: CGFloat, figureCaption: CGFloat, figureGap: CGFloat
    let both: CGFloat
    let total: CGFloat, totalLine: CGFloat
    var totalTop: CGFloat
    let caption: CGFloat, captionTop: CGFloat
    var skillsTop: CGFloat
    var rows: FinishSizes
    let save: CGFloat, saveText: CGFloat, keep: CGFloat, keepText: CGFloat, button: CGFloat
    let side: CGFloat, buttonSide: CGFloat
    var foot: CGFloat
    let card: CGFloat, cardTitle: CGFloat, cardWords: CGFloat, coin: CGFloat
    /// Who won the race, what is under that, the score, and the way back to it.
    let head: CGFloat, under: CGFloat, score: CGFloat, again: CGFloat, againText: CGFloat
    /// Beside the card, with no card, how far below the card's foot, and how far in from the button's end.
    let chest: CGFloat, chestAlone: CGFloat, chestDrop: CGFloat, chestEdge: CGFloat

    static let phone = RunFinishSizes(
        picture: 318, name: 24, typed: 40, figure: 32, figureLine: 30, figureCaption: 16, figureGap: 4, both: 16,
        total: 58, totalLine: 48, totalTop: 20, caption: 18, captionTop: 4, skillsTop: 10,
        rows: rows(row: 38, gap: 9, icon: 32, name: 20, nameWidth: 166, bar: 13, gain: 58),
        save: 60, saveText: 24, keep: 50, keepText: 21, button: 60,
        side: 22, buttonSide: 16, foot: 18, card: 62, cardTitle: 24, cardWords: 16, coin: 42,
        head: 36, under: 20, score: 17, again: 46, againText: 20,
        chest: 85, chestAlone: 85, chestDrop: 14, chestEdge: 10)
    static let pad = RunFinishSizes(
        picture: 340, name: 34, typed: 50, figure: 48, figureLine: 46, figureCaption: 22, figureGap: 6, both: 22,
        total: 96, totalLine: 80, totalTop: 26, caption: 26, captionTop: 6, skillsTop: 18,
        rows: rows(row: 46, gap: 14, icon: 40, name: 26, nameWidth: 226, bar: 18, gain: 76),
        save: 72, saveText: 30, keep: 62, keepText: 26, button: 72,
        side: 28, buttonSide: 28, foot: 34, card: 78, cardTitle: 30, cardWords: 20, coin: 54,
        head: 60, under: 30, score: 24, again: 58, againText: 26,
        chest: 96, chestAlone: 134, chestDrop: 8, chestEdge: 6)
    static let wide = RunFinishSizes(
        picture: 554, name: 34, typed: 50, figure: 66, figureLine: 62, figureCaption: 26, figureGap: 8, both: 24,
        total: 104, totalLine: 84, totalTop: 62, caption: 26, captionTop: 6, skillsTop: 30,
        rows: rows(row: 56, gap: 10, icon: 44, name: 24, nameWidth: 204, bar: 20, gain: 70),
        save: 72, saveText: 30, keep: 62, keepText: 26, button: 72,
        side: 36, buttonSide: 36, foot: 40, card: 78, cardTitle: 30, cardWords: 20, coin: 54,
        head: 52, under: 30, score: 24, again: 58, againText: 26,
        chest: 96, chestAlone: 134, chestDrop: 8, chestEdge: 6)

    /// Under a line more, such as whose medal was taken or where a run was stopped, five skills are still in sight over the chest.
    static let close: RunFinishSizes = {
        var sizes = phone
        (sizes.totalTop, sizes.skillsTop, sizes.rows.smallRow) = (16, 6, 34)
        return sizes
    }()

    /// A row trains eight skills, and all of them are in sight: board `LevelsDone`.
    static let many: RunFinishSizes = {
        var sizes = phone
        (sizes.picture, sizes.skillsTop, sizes.rows.smallRow, sizes.rows.smallIcon, sizes.rows.smallBar) = (290, 6, 28, 26, 12)
        return sizes
    }()

    /// Under who won the race: board `LevelsSaved`.
    static func raced(_ skills: Int) -> RunFinishSizes {
        var sizes = phone
        (sizes.picture, sizes.totalTop, sizes.skillsTop, sizes.foot) = (250, 10, 6, 4)
        (sizes.rows.smallRow, sizes.rows.smallIcon, sizes.rows.smallBar) = skills > 5 ? (26, 26, 12) : (36, 30, 13)
        return sizes
    }

    /// Only the small rows' sizes are used: a run has more skills than the tall ones have room for.
    private static func rows(row: CGFloat, gap: CGFloat, icon: CGFloat, name: CGFloat, nameWidth: CGFloat, bar: CGFloat, gain: CGFloat) -> FinishSizes {
        let base = FinishSizes.phone
        return FinishSizes(
            size: base.size, total: base.total, totalLine: base.totalLine, totalTop: base.totalTop, noSets: base.noSets, caption: base.caption,
            captionTop: base.captionTop, head: base.head, smallHead: base.smallHead,
            row: base.row, rowGap: base.rowGap, icon: base.icon, name: base.name, bar: base.bar, light: base.light, barTop: base.barTop,
            smallRow: row, smallRowGap: gap, smallIcon: icon, smallName: name, smallNameWidth: nameWidth, smallBar: bar, smallGain: gain,
            save: base.save, saveText: base.saveText, keep: base.keep, keepText: base.keepText, discard: base.discard,
            bookRise: base.bookRise, book: base.book, saved: base.saved, savedTop: base.savedTop, note: base.note, noteTop: base.noteTop,
            done: base.done, doneText: base.doneText, ending: base.ending, foot: base.foot)
    }
}

/// The end of a run: the runner comes in and stops, what the run was, Save, and then on
/// one page who won the race and the XP as it pours into each skill, the Kinetics that are
/// forged of it, and the chest.
struct TrainRunFinish: View {
    let reading: RunReading
    let saved: RunSaved
    /// What the server paid for it, once that has come.
    let result: PhoneClaimedResult?
    /// The medal it has won. Its climb comes before the XP, and only once.
    let win: MedalWin?
    let owesClimb: Bool
    let climbStarted: () -> Void
    /// How its race ended.
    var race: RaceFinish?
    /// "Race it again": the next one is against this ghost.
    var raceAgain: (RaceResult) -> Void = { _ in }
    let isPad: Bool
    let services: WorkoutPourServices
    let actions: RunActions
    var answer: (ActivityAnswer) -> Void = { _ in }
    /// The XP and the forge have been seen, and are not shown again.
    var seen: (WorkoutOutcomePayload) -> Void = { _ in }
    /// The question is there from the first (contract).
    var asksToDiscard = false

    @State private var pour: WorkoutPourModel?
    @State private var showsRewards = false
    @State private var isClimbing = false
    @State private var pictureFrame = CGRect.zero
    @State private var figuresFoot: CGFloat = 0
    @State private var hasForged = false
    @State private var isForging = false
    @State private var isChestOpen = false
    @State private var isOnScreen = false
    @State private var isDiscarding = false
    /// The distance that was set has been taken out of the field.
    @State private var hasCleared = false
    @State private var totalFoot: CGFloat = 0
    @State private var skillsTop: CGFloat = 0
    @State private var typed: String?
    @FocusState private var typing: Field?
    @Environment(RunDesk.self) private var desk: RunDesk?
    @Environment(\.workoutMoment) private var moment
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.scenePhase) private var scenePhase

    /// What the player may have to say.
    private enum Field { case distance, watts, minutes }

    private var isTyping: Bool { typing != nil }
    private static let space = "run.finish"
    private var page: RunFinish { RunFinish(reading) }
    private var rival: RowRivalResult? { reading.body.rivalResult(at: reading.now) }
    /// A question about the workout always takes precedence over the result.
    private var showsRiver: Bool {
        reading.body.activity == .rowing && rival != nil && (reading.body.plannedMetres ?? 0) > 0 && !page.asksHowFar && !page.asksWatts && page.leftGoing == nil
    }
    private var waitsForRewards: Bool { !isPad && showsRiver && !showsRewards && win == nil }
    /// Who won, once it is saved. A medal that was won has its climb and its words there instead, and the race a line under them.
    private var raced: RaceFinish.Page? { saved == .no || win != nil ? nil : race?.page }
    private var phone: RunFinishSizes { raced != nil ? .raced(page.skills.count) : page.skills.count > 5 ? .many : isCrowded ? .close : .phone }

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            if isChestOpen {
                chestPage
            } else {
                GeometryReader { proxy in
                    let wideEnough = isPad && proxy.size.width >= PadTrainRun.widest
                    if showsRiver, let rival, let metres = reading.body.plannedMetres,
                       wideEnough || waitsForRewards || (result == nil && win == nil) {
                        riverFinish(rival, metres: metres, size: proxy.size, wide: wideEnough)
                    } else if wideEnough {
                        wide(proxy.size)
                    } else {
                        column(isPad ? .pad : phone)
                    }
                }
                // An iPad's pages are measured from the edges of its window, as its boards are.
                .ignoresSafeArea(edges: isPad ? .all : [])
                // Over either way to stand, so that turning an iPad does not begin it again.
                if let win, let kind = MedalKind(reading.body.activity, isIndoor: reading.body.isIndoor) {
                    MedalClimbView(climb: MedalClimb(win: win), kind: kind, picture: pictureFrame, figuresFoot: figuresFoot,
                                   isOver: hasClimbed) { isClimbing = false }
                }
            }
            if isForging { forge.transition(.opacity) }
        }
        // The keyboard comes over the buttons, and nothing jumps out of its way.
        .ignoresSafeArea(.keyboard)
        .overlay { questions }
        .onAppear {
            isOnScreen = true
            if asksToDiscard { isDiscarding = true }
        }
        .onDisappear {
            isOnScreen = false
            pour?.chest?.leave()
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { pour?.chest?.leave() } }
        .onChange(of: saved, initial: true) { _, _ in begin() }
        .onChange(of: win, initial: true) { _, _ in begin() }
        .onChange(of: result?.outcome.id, initial: true) { _, _ in begin() }
        // Asked here, and not by the climb itself: it goes on with the page as it
        // was when it began, which still owed a climb and knew of no XP.
        .onChange(of: isClimbing) { _, climbs in if !climbs { begin() } }
        // The forge's pictures take a moment to make. By the time it opens they are there.
        .task(id: swimInvitation) {
            if let id = swimInvitation { await actions.inviteSwimRival(id) }
        }
        .task(id: result?.outcome.id) {
            guard result?.outcome.kinetics != nil else { return }
            _ = await Task.detached(priority: .utility) { ForgeArt.shared }.value
        }
        .containerIdentifier("train.run.done")
    }

    /// A medal's climb, and the XP as that ends. With no medal, or with one
    /// heard of once the XP has begun, the XP waits for nothing.
    private func begin() {
        guard pour == nil, !isClimbing, !waitsForRewards else { return }
        if win != nil, owesClimb {
            isClimbing = true
            return climbStarted()
        }
        guard let result else { return }
        let outcome = result.outcome
        let model = WorkoutPourModel(outcome: outcome, summary: WorkoutFinishSummary(
            workoutID: outcome.workoutID ?? outcome.id, title: page.name, minutes: 0, sets: 0, lastXP: nil, setsBeaten: 0,
            skills: page.skills.map(\.skill), hasDistance: false), pours: result.pours)
        // One opened before has been forged as well.
        hasForged = !result.pours
        pour = model
        if moment == nil { model.start() }
    }

    // MARK: - Two ways to stand

    /// The picture over everything else: iPhone, and an iPad's window that is not wide.
    private func column(_ sizes: RunFinishSizes) -> some View {
        VStack(spacing: 0) {
            if let swim = swimChallenge {
                swimHeader(swim)
            } else {
                picture(sizes)
                    // Only the facts panel asks for missing measurements.
                    // The race verdict has no fields, so keep the sky above both riders.
                    .frame(height: raced == nil ? sizes.picture - (page.asksWatts ? 86 : page.asksHowFar ? 68 : 0)
                           - (page.leftGoing == nil ? 0 : 108) : sizes.picture)
                    // A medal and its words take its place.
                    .overlay(alignment: .bottomLeading) { if win == nil, raced == nil, rival == nil { name(sizes).padding(.leading, sizes.side).padding(.bottom, 8) } }
                    .padding(.bottom, 8)
            }
            told(sizes).padding(.horizontal, sizes.side)
            paid(sizes)
        }
        // The picture goes up under the clock.
        .ignoresSafeArea(edges: .top)
    }

    // The pool distance can still be edited. This is a pace target for the value
    // in the field, never a measured crossing or a saved race against Rook.
    private var swimInvitation: UUID? {
        reading.body.requiresRivalMeeting == true && reading.body.swimRivalName == nil &&
        possibleSwim != nil ? reading.body.runID : nil
    }

    private var swimChallenge: SwimChallenge? {
        guard reading.body.requiresRivalMeeting != true || reading.body.swimRivalName != nil else { return nil }
        return possibleSwim
    }

    private var possibleSwim: SwimChallenge? {
        guard !isPad, saved == .no, reading.body.activity == .swimming, !reading.isTooFast,
              page.canSave, page.stopped == nil, page.leftGoing == nil else { return nil }
        return SwimChallenge(reading.body, previous: reading.before)
    }

    private func finishWords(_ words: String, size: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            IronroadStyle.wordsText(words, size: size).fixedSize()
            IronroadStyle.wordsText(words, size: size * 0.85).fixedSize()
            IronroadStyle.wordsText(words, size: size * 0.7).lineLimit(1)
        }
    }

    private func swimHeader(_ swim: SwimChallenge) -> some View {
        let name = reading.body.swimRivalName ?? RowRivalInstant.name
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                finishWords(page.name, size: 31)
                    .foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("train.run.name")
                Spacer(minLength: 0)
                IronroadStyle.numberText(RunCopy.metres(swim.metres), size: 25)
                    .foregroundStyle(IronroadStyle.cream).fixedSize()
            }
            .frame(height: 32)
            .padding(.horizontal, 4)
            RoadSpeech(gap: swim.comparison, line: swim.reply, finish: true, rivalName: name)
                .frame(height: 68).padding(.top, 22)
            HStack {
                time("You", swim.elapsed, leading: true)
                Spacer(minLength: 8)
                time("\(name)’s target", swim.target, leading: false)
            }
            .padding(.top, 26)
            IronroadStyle.phoneBronze.frame(height: 1).padding(.horizontal, 6).padding(.top, 12)
        }
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.top, 74).padding(.bottom, 14)
    }

    private func time(_ label: String, _ seconds: Double, leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .trailing, spacing: 4) {
            finishWords(label, size: 20)
                .foregroundStyle(leading ? IronroadStyle.muted : Color(hex: 0xEDC2F5))
                .frame(height: 22)
            finishWords(RaceWords.time(seconds), size: 44)
                .frame(height: 43)
                .foregroundStyle(leading ? IronroadStyle.figure : IronroadStyle.cream)
        }
        .padding(.horizontal, 8)
    }

    private func wide(_ size: CGSize) -> some View {
        PadRunFinishColumns(size: size) {
            picture(.wide)
        } facts: {
            VStack(alignment: .leading, spacing: 22) {
                if raced == nil { name(.wide) }
                told(.wide)
            }
        } paid: {
            paid(.wide)
        }
    }

    /// The ghost can be last time even on a personal best. Use the same best
    /// as the start screen, and never compare against a nearby distance.
    private func bestBy(_ finish: RowRivalResult, metres: Double) -> Double? {
        guard let best = desk?.runs(for: reading.body.kind)?.offers.first(where: { $0.row == .best })?.item,
              best.startedAt < reading.body.clock.startedAt, abs(best.distanceMetres - metres) < 0.5,
              best.raceSeconds - finish.yourSeconds >= 0.05 else { return nil }
        return best.raceSeconds - finish.yourSeconds
    }

    /// On a phone the rewards follow the race. On a wide iPad they replace
    /// the split times beside it, keeping the boats and the verdict in place.
    private func riverFinish(_ finish: RowRivalResult, metres: Double, size: CGSize, wide: Bool) -> some View {
        let sizes: RunFinishSizes = wide ? .wide : isPad ? .pad : .phone
        let pictureHeight = wide ? max(240, size.height * 0.54) : min(sizes.picture, max(214, size.height * 0.39))
        let side = sizes.side
        let facts = ScrollView {
            VStack(spacing: 0) {
                picture(sizes).frame(height: pictureHeight).clipped()
                TrainPalette.edge.frame(height: wide ? 3 : 1)
                RowRivalBreakdown(rivalName: reading.body.race?.rivalName ?? RowRivalInstant.name, result: finish,
                                  metres: metres, page: page, bestBy: bestBy(finish, metres: metres), isPad: isPad)
                    .padding(.horizontal, side)
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).maxY }) { figuresFoot = $0 }
                if !wide, let ghost = race?.page {
                    RowGhostFinish(row: reading.body, metres: metres, result: finish, race: ghost, wide: false)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(TrainPalette.well, in: RoundedRectangle(cornerRadius: 8))
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.quietEdge) }
                        .padding(.horizontal, side).padding(.top, 18)
                }
                if let distance = reading.body.distance, distance > metres + 0.5 {
                    let whole = reading.body.clock.raceSeconds(at: reading.body.end(at: reading.now))
                    let summary = "Whole workout: " + RaceWords.distance(distance, .rowing) + " in " + RaceWords.time(whole)
                    IronroadStyle.wordsText(summary, size: sizes.caption).font(IronroadStyle.gameFont(size: sizes.caption))
                        .foregroundStyle(IronroadStyle.cream).padding(.top, 12)
                }
                if let both = page.bothTimes {
                    IronroadStyle.wordsText(both, size: sizes.caption).font(IronroadStyle.gameFont(size: sizes.caption))
                        .foregroundStyle(IronroadStyle.muted).padding(.top, 8)
                }
            }
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        return Group {
            if wide {
                HStack(spacing: 0) {
                    facts.frame(width: size.width - min(520, max(424, size.width * 0.424)))
                    IronroadStyle.phoneBronze.frame(width: 3)
                    if pour != nil {
                        paid(sizes)
                    } else {
                        VStack(spacing: 0) {
                            ScrollView {
                                if let ghost = race?.page {
                                    RowGhostFinish(row: reading.body, metres: metres, result: finish, race: ghost, wide: true)
                                        .padding(.horizontal, side).padding(.top, 60)
                                }
                            }
                            .scrollBounceBehavior(.basedOnSize)
                            riverActions(sizes)
                        }
                    }
                }
            } else {
                VStack(spacing: 0) {
                    facts
                    riverActions(sizes)
                }
                .ignoresSafeArea(edges: .top)
            }
        }
    }

    @ViewBuilder
    private func riverActions(_ sizes: RunFinishSizes) -> some View {
        if waitsForRewards, let result {
            VStack(spacing: 16) {
                HStack {
                    Text("Workout saved").foregroundStyle(IronroadStyle.muted)
                    Spacer()
                    IronroadStyle.numberText("+" + XPFormat.whole(result.outcome.totalXP) + " XP", size: 24)
                        .foregroundStyle(IronroadStyle.figure)
                }
                .font(IronroadStyle.gameFont(size: 24))
                .lineLimit(1).minimumScaleFactor(0.7)
                Button("View rewards") {
                    showsRewards = true
                    begin()
                }
                .buttonStyle(TrainStartButtonStyle(height: sizes.save, text: sizes.saveText))
                .accessibilityIdentifier("train.run.rook.rewards")
            }
            .padding(.horizontal, sizes.side).padding(.bottom, sizes.foot)
        } else if saved == .waiting {
            Text(WorkoutLogCopy.xpOnItsWay).font(IronroadStyle.gameFont(size: sizes.saveText))
                .foregroundStyle(IronroadStyle.muted).padding(.bottom, sizes.foot + 24)
        } else {
            foot(nil, sizes)
        }
    }

    // MARK: - What the run was

    private func picture(_ sizes: RunFinishSizes) -> some View {
        let dark = Color(hex: 0x141109)
        return Group {
            if let rival, reading.body.activity == .rowing {
                RowRivalFinishScene(row: reading.body, result: rival)
            } else if let raced {
                RaceEndScene(end: raced.end, activity: reading.body.activity, metres: reading.body.distance ?? 0)
            } else {
                RunFinishPicture(reading: reading) { ground }
            }
        }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { pictureFrame = $0 }
            .overlay(alignment: .top) {
                LinearGradient(colors: [dark.opacity(0.85), dark.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 70)
            }
            .overlay(alignment: .bottom) {
                if rival == nil, sizes.picture != RunFinishSizes.wide.picture {
                    LinearGradient(colors: [dark.opacity(0), dark], startPoint: .top, endPoint: .bottom).frame(height: 50)
                }
            }
            .overlay(alignment: .top) {
                if let rival, reading.body.activity != .rowing {
                    finishWords(rival.roadFinish(name: reading.body.race?.rivalName ?? RowRivalInstant.name), size: isPad ? 32 : 22)
                        .foregroundStyle(IronroadStyle.cream)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color(hex: 0x251A26), in: RoundedRectangle(cornerRadius: 8))
                        .padding(.top, isPad ? 36 : 60)
                } else if let rival {
                    RowRivalFinishWords(rivalName: reading.body.race?.rivalName ?? RowRivalInstant.name, result: rival, isPad: isPad)
                        .padding(.horizontal, sizes.side)
                        .padding(.top, isPad ? 72 : 82)
                }
            }
    }

    /// A stretch has no road to have come along.
    @ViewBuilder
    private var ground: some View {
        if reading.body.stretches != nil {
            StretchFigure()
        } else {
            RunRoad(metres: reading.body.distance ?? 0, kit: .kit(for: reading.body.activity), figure: .arrives)
        }
    }

    private func name(_ sizes: RunFinishSizes) -> some View {
        IronroadStyle.wordsText(page.name, size: sizes.name).foregroundStyle(IronroadStyle.figure)
            .shadow(color: .black, radius: 0, x: 2, y: 2)
            .accessibilityIdentifier("train.run.name")
    }

    /// The figures of the run, and once it is saved who won its race.
    @ViewBuilder
    private func told(_ sizes: RunFinishSizes) -> some View {
        if let raced { RaceEndWords(page: raced, sizes: sizes, rival: reading.body.activity == .rowing ? rival : nil, rivalName: reading.body.race?.rivalName ?? RowRivalInstant.name) } else { facts(sizes) }
    }

    private func facts(_ sizes: RunFinishSizes) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(page.figures, id: \.caption) { figure in
                    VStack(alignment: .leading, spacing: sizes.figureGap) {
                        IronroadStyle.numberText(figure.words, size: sizes.figure)
                            .font(IronroadStyle.gameFont(size: sizes.figure))
                            .foregroundStyle(colour(figure))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(height: sizes.figureLine)
                        IronroadStyle.numberText(figure.caption, size: sizes.figureCaption).font(IronroadStyle.gameFont(size: sizes.figureCaption)).foregroundStyle(IronroadStyle.muted)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .containerIdentifier("train.run.fact")
                }
            }
            if let stopped = page.stopped {
                IronroadStyle.wordsText(RunCopy.youStopped(stopped), size: sizes.both + 1)
                    .font(IronroadStyle.gameFont(size: sizes.both + 1))
                    .foregroundStyle(TrainPalette.rest)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("train.run.stopped")
            }
            if let both = page.bothTimes {
                IronroadStyle.wordsText(both, size: sizes.both)
                    .font(IronroadStyle.gameFont(size: sizes.both))
                    .foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("train.run.both-times")
            }
            if let words = page.leftGoing {
                IronroadStyle.wordsText(words, size: sizes.both)
                    .font(IronroadStyle.gameFont(size: sizes.both))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("train.run.left-going")
                beside(.minutes, RunCopy.howLongWasIt, sizes)
            }
            if let race, !who.isEmpty {
                IronroadStyle.wordsText(who, size: sizes.both)
                    .font(IronroadStyle.gameFont(size: sizes.both))
                    .foregroundStyle(race.isLost ? TrainPalette.rest : TrainPalette.good)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("train.run.who-won")
            }
            if !stands.isEmpty {
                IronroadStyle.wordsText(stands.joined(separator: " "), size: sizes.both)
                    .font(IronroadStyle.gameFont(size: sizes.both))
                    .foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(win == nil ? "train.run.place" : "train.run.pushed")
            }
            if page.asksHowFar, page.asksWatts {
                HStack(alignment: .top, spacing: 12) {
                    under(.distance, page.howFar, sizes)
                    under(.watts, RunCopy.averageWatts, sizes)
                }
                .padding(.top, 8)
            } else if page.asksHowFar {
                // Keep the same editable field in the hierarchy while a correction
                // temporarily makes the comparison ineligible.
                beside(.distance, page.howFar, sizes, compact: swimChallenge != nil)
            } else if page.asksWatts {
                beside(.watts, RunCopy.averageWatts, sizes)
            }
        }
        .allowsHitTesting(saved == .no)
        .onChange(of: typing) { _, now in typed = now == nil ? nil : "" }
        // It begins at the distance that was set, or at what the steps came to, which is there without being typed.
        .onAppear { if page.asksHowFar, !hasCleared, !reading.body.isMeasured, reading.body.typedMetres == nil, let planned = reading.body.plannedMetres { actions.type(planned) } }
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).maxY }) { figuresFoot = $0 }
    }

    /// A line more under the figures, over as many skills as there is room for. It is the same before and after
    /// Save, so that nothing moves.
    private var isCrowded: Bool {
        let hasLine = page.stopped != nil || page.bothTimes != nil || page.leftGoing != nil
        return !stands.isEmpty || hasLine && page.skills.count > 4
    }

    /// Who won, in a line. It is not told before the run is saved, and has a page's place where no medal has.
    private var who: String {
        guard let race else { return "" }
        if rival != nil { return saved == .no ? "" : race.race.joined(separator: " ") }
        guard let page = race.page else { return race.race.joined(separator: " ") }
        return saved == .no ? "" : [page.words.line, page.words.score].map { $0 + "." }.joined(separator: " ")
    }

    /// Where it stands once it is saved. A medal is told by its climb, and when that is over, whose place it took.
    private var stands: [String] {
        guard saved != .no else { return [] }
        guard let win else { return race?.place ?? [] }
        return hasClimbed ? MedalWords.pushed(by: win, now: reading.now, calendar: .current) : []
    }

    private var hasClimbed: Bool { !isClimbing && (!owesClimb || pour != nil) }

    private func colour(_ figure: RunFinish.Figure) -> Color {
        switch figure {
        case .distance: IronroadStyle.figure
        case .lastTime(_, let isAhead): isAhead ? TrainPalette.good : TrainPalette.rest
        case .time, .pace: IronroadStyle.cream
        }
    }

    /// Nothing measured it, so the player says.
    private func beside(_ field: Field, _ question: String, _ sizes: RunFinishSizes, compact: Bool = false) -> some View {
        let text = compact ? 20 : sizes.saveText
        return HStack(spacing: 10) {
            IronroadStyle.wordsText(question, size: text).font(IronroadStyle.gameFont(size: text)).foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            box(field, sizes, compact: compact)
        }
        .padding(.top, compact ? 0 : 8)
    }

    /// Two of them share the row, each with its question below it.
    private func under(_ field: Field, _ question: String, _ sizes: RunFinishSizes) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            box(field, sizes, isWide: true)
            IronroadStyle.wordsText(question, size: sizes.figureCaption).font(IronroadStyle.gameFont(size: sizes.figureCaption)).foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func box(_ field: Field, _ sizes: RunFinishSizes, isWide: Bool = false, compact: Bool = false) -> some View {
        let digits = compact ? 31 : sizes.typed
        let kept = written(field), isOpen = typing == field, shape = RoundedRectangle(cornerRadius: 8)
        let words = isOpen ? typed ?? kept : kept, prompt = kept.isEmpty ? field == .watts ? RunCopy.noPace : "0" : kept
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            // The row is measured by these words, which are not seen. Their width is fixed after the least width, not before it: a frame
            // that has only a least gives way down to it, and "5.00" beside "km" was then "...", or under it.
            IronroadStyle.numberText(words.isEmpty ? prompt : words, size: digits)
                .font(IronroadStyle.gameFont(size: digits))
                .frame(minWidth: 40, alignment: .trailing)
                .fixedSize()
                .hidden()
                .overlay {
                    TextField("", text: Binding(get: { isOpen ? typed ?? kept : kept }, set: { if typing == field { change($0, field) } }),
                              prompt: Text(prompt).foregroundStyle(IronroadStyle.figure.opacity(0.45)))
                        .font(IronroadStyle.gameFont(size: digits))
                        .foregroundStyle(IronroadStyle.figure)
                        .tint(IronroadStyle.figure)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(isPad ? .numbersAndPunctuation : field == .distance ? .decimalPad : .numberPad)
                        .autocorrectionDisabled()
                        .fixedSize(horizontal: false, vertical: true)
                        .focused($typing, equals: field)
                        .onSubmit { typing = nil }
                        .accessibilityIdentifier(identifier(field))
                        // Room for the cursor, and for a figure as it is typed.
                        .padding(.leading, -10)
                }
            Text(unit(field)).font(IronroadStyle.gameFont(size: sizes.saveText)).foregroundStyle(IronroadStyle.muted)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: isWide ? .infinity : nil)
        .frame(height: compact ? 44 : 54)
        .background { shape.fill(TrainPalette.well).overlay { shape.strokeBorder(isOpen ? IronroadStyle.figure : Color(hex: 0x6D5A38)) } }
        .contentShape(Rectangle())
        .onTapGesture { typing = field }
    }

    private func identifier(_ field: Field) -> String {
        switch field {
        case .distance: "train.run.typed"
        case .watts: "train.run.typed-watts"
        case .minutes: "train.run.typed-minutes"
        }
    }

    private func unit(_ field: Field) -> String {
        switch field {
        case .distance: page.unit
        case .watts: RunCopy.wattsHead
        case .minutes: RunCopy.minutesHead
        }
    }

    private func written(_ field: Field) -> String {
        switch field {
        case .distance: reading.body.typedMetres.map { RunFinish.typed($0, reading.body.activity) } ?? (hasCleared ? "" : page.suggested ?? "")
        case .watts: reading.body.typedWatts.map { "\(Int($0.rounded()))" } ?? ""
        case .minutes: page.minutes
        }
    }

    private func change(_ words: String, _ field: Field) {
        typed = words
        switch field {
        case .distance:
            if let metres = RunFinish.metres(words, reading.body.activity) {
                hasCleared = false
                actions.type(metres)
            } else if words.allSatisfy({ "0., ".contains($0) }) {
                // Save waits until there is one again, but for a gym bike's, and where the steps have said.
                hasCleared = !reading.body.isMeasured
                actions.type(0)
            }
        // Without them the ride is paid by its time, so taking them away again is an answer too.
        case .watts: actions.typeWatts(RunFinish.watts(words))
        case .minutes: if let seconds = RunFinish.seconds(words) { actions.typeSeconds(seconds) }
        }
    }

    // MARK: - What it is worth

    private func paid(_ sizes: RunFinishSizes) -> some View {
        TimelineView(.animation(paused: pour == nil || pour?.isOver == true || moment != nil)) { timeline in
            let elapsed = moment ?? pour?.elapsed(at: timeline.date) ?? 0, frame = pour?.plan.frame(at: elapsed)
            VStack(spacing: 0) {
                total(frame, sizes)
                ScrollView {
                    skills(frame, sizes).padding(.horizontal, sizes.side)
                        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).minY }) { skillsTop = $0 }
                    if let frame, let pour {
                        BrokenGearPanel(items: pour.outcome.brokenGear, picture: isPad ? 80 : 64, size: isPad ? 26 : 22)
                            .padding(.horizontal, sizes.side)
                            .padding(.top, 12)
                            .opacity(frame.isFinished ? 1 : 0)
                            .animation(moment == nil ? .easeOut(duration: 0.25) : nil, value: frame.isFinished)
                    }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .scrollClipDisabled(frame?.isFinished == false)
                .padding(.top, sizes.skillsTop)
                foot(frame, sizes)
            }
            .overlay {
                if let frame, let pouring = frame.pouring, let row = frame.rows.firstIndex(where: { $0.skill == pouring }) {
                    PourSquares(elapsed: elapsed, from: totalFoot - 12, to: skillsTop + 8 + CGFloat(row) * sizes.rows.smallRow, isPad: isPad)
                }
            }
            .overlay(alignment: .top) {
                if let frame, let banner = frame.banner, let pour {
                    let down = PourMotion.bannerDown(frame.bannerElapsed, of: pour.plan.bannerTime)
                    PourBanner(notice: banner, isPad: isPad)
                        .padding(.horizontal, 12)
                        .offset(y: 4 - 130 * (1 - down))
                        .opacity(down)
                        .allowsHitTesting(false)
                } else if let frame, let pet = frame.pet {
                    let down = PourMotion.bannerDown(frame.petElapsed, of: WorkoutPourPlan.petTime)
                    PourBanner(pet: pet, isPad: isPad)
                        .padding(.horizontal, 12)
                        .offset(y: 4 - 130 * (1 - down))
                        .opacity(down)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(.named(Self.space))
            .contentShape(Rectangle())
            // Anywhere at all: straight to the end. Before that it puts the keyboard away.
            .gesture(TapGesture().onEnded {
                if isTyping { typing = nil } else { pour?.finishNow() }
            }, including: isTyping || pour.map { !$0.isOver } == true ? .all : .subviews)
            .onChange(of: frame?.isFinished, initial: true) { _, isFinished in if isFinished == true { poured() } }
            .onChange(of: frame?.banner, initial: true) { _, banner in
                if let banner, pour?.celebrates(banner) == true { feedback.celebrate(banner.isRegained ? .small : .forLevel(banner.finalLevel)) }
            }
            .onChange(of: frame?.pet, initial: true) { _, pet in if pet != nil { celebratePets() } }
        }
    }

    private func poured() {
        guard moment == nil, let pour else { return }
        pour.finishNow()
        celebratePets()
        if !forges { seen(pour.outcome) }
    }

    private func celebratePets() {
        if pour?.celebratesPets() == true { feedback.celebrate(.large) }
    }

    private func total(_ frame: WorkoutPourPlan.Frame?, _ sizes: RunFinishSizes) -> some View {
        let figure = frame.map { XPFormat.whole($0.total) } ?? page.total
        return VStack(spacing: sizes.captionTop) {
            if let figure {
                IronroadStyle.numberText(figure, size: sizes.total)
                    .font(IronroadStyle.gameFont(size: sizes.total))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 3, y: 3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: sizes.totalLine)
                    .accessibilityIdentifier("train.finish.total")
            }
            // With nothing typed there is nothing waiting either.
            if let caption = frame == nil ? page.caption : WorkoutLogCopy.xp {
                HStack(spacing: 12) {
                    Text(caption)
                        .foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("train.finish.caption")
                    // It counts up with the bars.
                    if let levels = frame.map({ RunCopy.levelsUp($0.rows.reduce(0) { $0 + max(0, $1.level - $1.levelBefore) }) }) ?? (showsAfter ? page.skills.levelsUp : nil) {
                        Text(levels)
                            .foregroundStyle(TrainPalette.good)
                            .accessibilityIdentifier("train.finish.levels")
                    }
                }
                .font(IronroadStyle.gameFont(size: sizes.caption))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, raced != nil || page.bothTimes == nil && page.stopped == nil && !page.asksHowFar && page.leftGoing == nil || sizes.totalTop > 40 ? sizes.totalTop : sizes.totalTop / 2)
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).maxY }) { totalFoot = $0 }
    }

    /// Where the XP will bring each skill. While its result is on its way they stand where they did, and then fill.
    private var showsAfter: Bool { saved != .waiting }

    private func skills(_ frame: WorkoutPourPlan.Frame?, _ sizes: RunFinishSizes) -> some View {
        VStack(spacing: 0) {
            if let frame {
                ForEach(frame.rows, id: \.skill) { row in
                    FinishSkillRow(skill: row.skill, level: row.level, progress: row.progress, gain: "+" + XPFormat.whole(row.xp),
                                   gainColour: IronroadStyle.figure, levelColour: row.hasRisen ? TrainPalette.good : IronroadStyle.figure,
                                   risenFor: frame.banner?.subject.skill == row.skill ? frame.bannerElapsed : nil, from: row.levelBefore, sizes: sizes.rows, isSmall: true)
                }
            } else {
                ForEach(page.skills) { row in
                    FinishSkillRow(skill: row.skill, level: showsAfter ? row.newLevel : row.level, progress: showsAfter ? row.newProgress : row.progress, gain: row.toPay,
                                   gainColour: showsAfter ? IronroadStyle.figure : IronroadStyle.muted, from: row.level, sizes: sizes.rows, isSmall: true)
                }
            }
        }
    }

    // MARK: - The foot

    /// As the Log has it, which another page may have opened since.
    private var reveal: SealedRewardReveal? { pour?.chest?.reveal.asListed(in: services.drops) }
    private var hasChest: Bool { services.openSealedReward != nil && reveal?.isShut == true }
    private var card: KineticCard? { KineticCard(result?.outcome.kinetics, isForged: hasForged) }
    /// Its Kinetics are still to be forged.
    private var forges: Bool { card != nil && !hasForged }

    private func foot(_ frame: WorkoutPourPlan.Frame?, _ sizes: RunFinishSizes) -> some View {
        Group {
            if let frame {
                VStack(spacing: 10) {
                    // It comes with the end of the pour: until then the last skills have its place.
                    if frame.isFinished, let pets = pour?.outcome.petWins, !pets.isEmpty {
                        PetWinCard(pets: pets, look: isPad ? .padFinish : .run).modifier(FinishCardGround())
                            // An iPad's chest that stands alone is taller than its line.
                            .padding(.bottom, isPad && card == nil && hasChest ? 8 : 0)
                    }
                    HStack(alignment: .bottom, spacing: 14) {
                        if let card { RunKineticCard(card: card, sizes: sizes) }
                        // It comes after the forge. Until then the card has the whole width.
                        if hasChest, !forges {
                            chestPicture(card == nil ? sizes.chestAlone : sizes.chest)
                                .padding(.trailing, card == nil ? 0 : sizes.chestEdge)
                                .offset(y: sizes.chestDrop)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: sizes.card, maxHeight: sizes.card, alignment: .bottom)
                    ending(sizes, isFinished: frame.isFinished)
                    onceMore(sizes)
                }
                .opacity(frame.isFinished ? 1 : 0)
                .allowsHitTesting(frame.isFinished)
                .animation(moment == nil ? .easeOut(duration: 0.25) : nil, value: frame.isFinished)
            } else {
                switch saved {
                case .no, .asks: ask(sizes)
                case .waiting: Color.clear.frame(height: sizes.save + 14 + sizes.keep)
                case .kept(let words, let note): kept(words, note, sizes)
                }
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, sizes.buttonSide)
        .padding(.bottom, sizes.foot)
    }

    private func ask(_ sizes: RunFinishSizes) -> some View {
        VStack(spacing: 14) {
            Button(WorkoutLogCopy.saveWorkout) {
                typing = nil
                actions.save()
            }
            .buttonStyle(TrainStartButtonStyle(height: sizes.save, text: sizes.saveText))
            .opacity(page.canSave ? 1 : 0.45)
            .disabled(!page.canSave)
            .accessibilityIdentifier("train.finish.save")
            HStack(spacing: 12) {
                // After the last of the stretches there is nothing to go on with.
                if reading.body.stretches?.isOver != true {
                    Button(WorkoutLogCopy.keepGoing) {
                        typing = nil
                        actions.keepGoing()
                    }
                    .buttonStyle(TrainQuietButtonStyle(height: sizes.keep, text: sizes.keepText))
                    .accessibilityIdentifier("train.finish.keep-going")
                }
                Button(WorkoutLogCopy.discard) {
                    typing = nil
                    isDiscarding = true
                }
                .buttonStyle(FinishDangerButtonStyle(height: sizes.keep, text: sizes.keepText))
                .accessibilityIdentifier("train.finish.discard")
            }
        }
        // FINISH may have stood where these come up.
        .modifier(TapsOnceStill())
    }

    private func kept(_ words: String, _ note: String?, _ sizes: RunFinishSizes) -> some View {
        VStack(spacing: 4) {
            IronroadStyle.wordsText(words, size: sizes.saveText).font(IronroadStyle.gameFont(size: sizes.saveText)).foregroundStyle(IronroadStyle.cream)
                .accessibilityIdentifier("train.finish.saved")
            if let note {
                IronroadStyle.wordsText(note, size: sizes.caption).font(IronroadStyle.gameFont(size: sizes.caption)).foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("train.finish.note")
            }
            Button(WorkoutLogCopy.done, action: actions.leave)
                .buttonStyle(TrainStartButtonStyle(height: sizes.button, text: sizes.saveText))
                .padding(.top, 8)
                .accessibilityIdentifier("train.finish.done")
            onceMore(sizes).padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .modifier(TapsOnceStill())
    }

    /// Straight to the same race, but where a medal was won, whose page is full. What was won is the player's already, and a chest stays in the Log.
    @ViewBuilder
    private func onceMore(_ sizes: RunFinishSizes) -> some View {
        if win == nil, let page = race?.page, page.end.result.ghost.kind != .justAhead {
            Button(GhostWords.raceItAgain) {
                raceAgain(page.end.result)
                actions.leave()
            }
            .buttonStyle(TrainQuietButtonStyle(height: sizes.again, text: sizes.againText))
            .accessibilityIdentifier("train.run.race.again")
        }
    }

    private func ending(_ sizes: RunFinishSizes, isFinished: Bool) -> some View {
        // The button reserves its space while the XP is landing. Give it its action ID only when it can be pressed.
        let actionID = forges ? "train.run.forge" : hasChest ? "train.finish.chest" : "train.finish.done"
        return Button(forges ? RunCopy.forge : hasChest ? WorkoutLogCopy.openTheChest : WorkoutLogCopy.done) {
            if forges {
                withAnimation(.easeOut(duration: 0.25)) { isForging = true }
            } else if hasChest {
                openChest()
            } else {
                actions.leave()
            }
        }
        .buttonStyle(TrainStartButtonStyle(height: sizes.button, text: sizes.saveText))
        .accessibilityIdentifier(isFinished ? actionID : "train.run.pouring")
    }

    private func chestPicture(_ width: CGFloat) -> some View {
        Image(RoadwardenCasketRig.closedImageName).resizable().scaledToFit().frame(width: width, height: width)
            .contentShape(Rectangle())
            .onTapGesture(perform: openChest)
    }

    // MARK: - The forge

    @ViewBuilder
    private var forge: some View {
        if let outcome = result?.outcome, let receipt = outcome.kinetics {
            let scene = PhoneKineticsForgeView(awards: KineticCard.striking(outcome.skillAwards), totalXP: outcome.totalXP, receipt: receipt,
                                               onContinue: forged, isWide: isPad, startsAtFirstBlow: true, close: forged, skip: forged)
            if isPad {
                ZStack {
                    PadGateBackdrop(isDimmed: true).ignoresSafeArea()
                    scene
                }
            } else {
                NavigationStack {
                    scene
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
                        .toolbarBackground(.visible, for: .navigationBar)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(RunCopy.skip, action: forged).accessibilityIdentifier("phone.forge.skip")
                            }
                        }
                }
            }
        }
    }

    private func forged() {
        guard isForging, let outcome = result?.outcome else { return }
        hasForged = true
        withAnimation(.easeOut(duration: 0.25)) { isForging = false }
        seen(outcome)
    }

    // MARK: - The chest

    @ViewBuilder
    private var chestPage: some View {
        if let chest = pour?.chest {
            WorkoutChestPage(chest: chest, isPad: isPad, retry: openChest,
                             back: { isChestOpen = false }, done: actions.leave)
        }
    }

    private func openChest() {
        guard let chest = pour?.chest, let request = services.openSealedReward else { return }
        isChestOpen = true
        chest.open(settings: services.settings, itemLog: services.itemLog, feedback: feedback,
                   isOnScreen: { isOnScreen && isChestOpen && scenePhase == .active }, request: request)
    }

    // MARK: - Questions

    @ViewBuilder
    private var questions: some View {
        let asked: ActivityQuestionPayload? = if case .asks(let question) = saved { question } else { nil }
        FinishSheet(isOpen: isDiscarding || asked != nil, width: isPad ? 520 : nil,
                    putAway: { if isDiscarding { isDiscarding = false } else { actions.leave() } }) {
            if isDiscarding {
                DiscardQuestion(title: RunCopy.discard(reading.body.activity), detail: WorkoutLogCopy.goes(1, xp: page.total),
                                keepWords: RunCopy.keepIt, isCard: false, isFlat: true, keep: { isDiscarding = false }, discard: {
                                    isDiscarding = false
                                    actions.discard()
                                })
            } else if let asked {
                RunSameActivityQuestion(question: asked, answer: answer, later: actions.leave)
            }
        }
    }
}

/// "Next Kinetic, 1,500 / 4,000 XP", and what was forged once it has been.
struct RunKineticCard: View {
    let card: KineticCard
    let sizes: RunFinishSizes

    var body: some View {
        HStack(spacing: 12) {
            Image("KineticCoin").resizable().scaledToFit().frame(width: sizes.coin, height: sizes.coin)
                // Cold metal until there is one: grey, and half as bright.
                .grayscale(card.hasForged ? 0 : 1)
                .colorMultiply(card.hasForged ? .white : Color(white: 0.5))
            VStack(alignment: .leading, spacing: 3) {
                IronroadStyle.numberText(card.title, size: sizes.cardTitle).font(IronroadStyle.gameFont(size: sizes.cardTitle))
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(height: sizes.cardTitle)
                    .accessibilityIdentifier("train.run.kinetics")
                GeometryReader { proxy in
                    Capsule().fill(Color(hex: 0x3A3122))
                    Capsule().fill(IronroadStyle.figure).frame(width: proxy.size.width * card.progress)
                }
                .frame(height: 6)
                IronroadStyle.numberText(card.words, size: sizes.cardWords).font(IronroadStyle.gameFont(size: sizes.cardWords))
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(height: sizes.cardWords)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity, minHeight: sizes.card, maxHeight: sizes.card)
        .background {
            let shape = RoundedRectangle(cornerRadius: 8)
            shape.fill(Color(hex: 0x1C1810)).overlay { shape.strokeBorder(TrainPalette.quietEdge) }
        }
        .containerIdentifier("train.run.kinetic-card")
    }
}

/// "Same activity?", in the server's own words, with a way to leave it for later.
private struct RunSameActivityQuestion: View {
    let question: ActivityQuestionPayload
    let answer: (ActivityAnswer) -> Void
    let later: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            IronroadStyle.wordsText(question.prompt, size: 30).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.cream)
            IronroadStyle.wordsText(question.detail, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)
            Button(question.sameLabel) { answer(.same) }.buttonStyle(TrainQuietButtonStyle(height: 60, text: 24))
                .accessibilityIdentifier("activity-question-same")
            Button(question.separateLabel) { answer(.separate) }.buttonStyle(TrainQuietButtonStyle(height: 60, text: 24))
                .accessibilityIdentifier("activity-question-separate")
            Button(action: later) {
                Text(RunCopy.later).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.muted)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.run.later")
        }
        .padding(.top, 12)
        .containerIdentifier("train.panel.same-activity")
    }
}
