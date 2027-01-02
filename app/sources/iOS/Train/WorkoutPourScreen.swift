import IronroadCore
import Observation
import SwiftUI

/// One result pouring into its skills. The clock is the time it started at, so
/// an app that was away meanwhile comes back to the finished page.
@MainActor @Observable
final class WorkoutPourModel {
    let outcome: WorkoutOutcomePayload
    /// What this device knew as it was saved. Nil where the result was opened another way.
    let summary: WorkoutFinishSummary?
    private(set) var plan: WorkoutPourPlan
    /// Its exercises, bests and runs. Without it the page only says less.
    private(set) var detail: WorkoutDetailPayload?
    /// Nil until it starts.
    private(set) var startedAt: Date?
    /// Played to its end, tapped to its end, or never to be played.
    private(set) var isOver: Bool
    /// The chest it came with. One opened here stays open on the page.
    let chest: SealedRewardOpening?
    /// Played here, and not only shown as it ended.
    private let pours: Bool
    @ObservationIgnored private var celebrated: [LevelUpNotificationPreview] = []
    @ObservationIgnored private var hasCelebratedPets = false
    @ObservationIgnored private let now: () -> Date

    /// How long a pour waits to be told of a run inside the workout.
    static let detailWait: Duration = .seconds(2)

    init(outcome: WorkoutOutcomePayload, summary: WorkoutFinishSummary?, pours: Bool, now: @escaping () -> Date = { Date() }) {
        self.outcome = outcome
        self.summary = summary
        self.now = now
        self.pours = pours
        plan = WorkoutPourPlan(outcome, order: summary?.skills ?? [], pets: outcome.petWins)
        // A workout of one row has no skills of its own, and may still have won a pet.
        isOver = !pours || outcome.skillAwards.isEmpty && outcome.petWins.isEmpty
        chest = SealedRewardReveal(reward: outcome.reward).map { SealedRewardOpening($0) }
    }

    /// The second time does nothing.
    func start() { if startedAt == nil { startedAt = now() } }

    func finishNow() { isOver = true }

    func elapsed(at date: Date) -> TimeInterval {
        if isOver { return plan.duration }
        return startedAt.map { min(plan.duration, max(0, date.timeIntervalSince($0))) } ?? 0
    }

    func load(_ read: () async throws -> WorkoutDetailPayload) async {
        guard detail == nil, let read = try? await read() else { return }
        detail = read
        plan = WorkoutPourPlan(outcome, order: summary?.skills ?? [], extraXP: extraLines.reduce(0) { $0 + $1.xp }, pets: outcome.petWins)
    }

    /// Reads the workout and pours. One with a run in it waits a moment for what the run was paid.
    func play(_ read: (() async throws -> WorkoutDetailPayload)?) async {
        guard let read, summary?.hasDistance == true, !isOver else {
            start()
            if let read { await load(read) }
            return
        }
        let late = Task {
            try? await Task.sleep(for: Self.detailWait)
            start()
        }
        await load(read)
        start()
        late.cancel()
    }

    /// True once for each banner, however often its page is drawn.
    func celebrates(_ notice: LevelUpNotificationPreview) -> Bool {
        guard !isOver, !celebrated.contains(notice) else { return false }
        celebrated.append(notice)
        return true
    }

    /// True once where it pours, however many pets it won: at the first of them,
    /// or at the end for a player who tapped to it.
    func celebratesPets() -> Bool {
        guard pours, !hasCelebratedPets, !outcome.petWins.isEmpty else { return false }
        hasCelebratedPets = true
        return true
    }

    var extraLines: [FinishExtraLine] { FinishExtraLine.lines(detail) }
    var tiles: [FinishTile] {
        var tiles = FinishTile.tiles(outcome, detail: detail, summary: summary)
        if summary?.hasRookMatch == true {
            tiles.removeAll { if case .kinetics = $0 { true } else { false } }
        }
        return tiles
    }

    /// The result from the server already includes the forged coins. Opening
    /// this scene only plays the blows, and a replay never claims them again.
    var matchForge: KineticsForgeReceipt? {
        guard summary?.hasRookMatch == true, pours, let receipt = outcome.kinetics, receipt.eligibleUnits > 0 else { return nil }
        return receipt
    }
    /// Under the tiles: the records where there is more than one, each set that fell short, and what was left out.
    var records: [FinishRecordGroup] { FinishRecordGroup.list(detail) }

    /// Last time's figure is of the lifts alone. With a run in this one the total has the run's XP too, and the words say so.
    var caption: String {
        guard let gain else { return WorkoutLogCopy.xp }
        return extraLines.isEmpty ? WorkoutLogCopy.xpOnLastTime(gain) : WorkoutLogCopy.liftsOnLastTime(gain)
    }
    /// The server's own once it is here, or this device's.
    var gain: Int? { detail?.comparison?.gain ?? (extraLines.isEmpty ? summary?.gainOnLastTime(total: outcome.totalXP) : nil) }
}

/// What the pour asks the rest of the app for.
@MainActor
struct WorkoutPourServices {
    var readWorkout: ((String) async throws -> WorkoutDetailPayload)?
    var openSealedReward: PhoneWorkoutOutcomeScreen.SealedRewardOpener?
    var drops = WorkoutLogDrops.none
    var itemLog: PhoneItemLogStore?
    var settings: ConnectionSettings?
    var rookLine: ((WorkoutFinishSummary) -> RookLine?)?
    var rookReply: ((RookReply, RookLine) -> Void)?
}

/// The account and local archive belong to the original finish or bell entry.
/// A retry may read the receipt but can never accept, submit or pay a wager.
@MainActor
struct WorkoutWagerSource {
    let inbox: PhoneOutcomeInbox
    let identity: PhoneOutcomePresentationIdentity
    let files: LiveWorkoutFiles
    let scope: () -> String
    let client: () -> SkillsAPIClient?

    var isCurrent: Bool {
        !identity.readScope.isEmpty && scope() == identity.readScope && inbox.isCurrent(identity)
    }
}

/// The XP of a workout logged here, going from the total into each skill, and
/// then what else it brought. It stands where the finish stood.
struct WorkoutPourScreen<List: View>: View {
    let model: WorkoutPourModel
    let services: WorkoutPourServices
    let isPad: Bool
    let contentPadding: CGFloat
    /// Nil where the page has it for its title.
    let words: String?
    var hasList = false
    var wagerSource: WorkoutWagerSource?
    /// The pour is over and any match result has been reached.
    let ended: () -> Void
    let close: () -> Void
    @ViewBuilder let list: (_ isUpright: Bool) -> List

    @State private var isChestOpen = false
    @State private var breakdown: [FinishRecordGroup]?
    private enum Step { case xp, forge, checking, unavailable, cancelled, result }
    @State private var match: RookResult?
    @State private var step = Step.xp
    @State private var line: RookLine?
    @State private var replied = false
    @State private var isOnScreen = false
    @State private var headHeight: CGFloat = 0
    @State private var pageSize: CGSize = .zero
    private var pageHeight: CGFloat { pageSize.height }
    @State private var hasColumn = false
    @State private var recordsHeight: CGFloat = 0
    @Environment(\.workoutMoment) private var moment
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.scenePhase) private var scenePhase

    private var isTall: Bool { isPad && pageHeight >= 1_000 }
    private var sizes: FinishSizes {
        if isPad { return .pad }
        guard hasMatch else { return .phone }
        return .phoneMatch(page: pageSize, skills: model.outcome.skillAwards.count)
    }
    /// As the Log has it, which another page may have opened since.
    private var reveal: SealedRewardReveal? { model.chest?.reveal.asListed(in: services.drops) }
    private var hasChest: Bool { services.openSealedReward != nil && reveal?.isShut == true }
    private var pets: [Skill] { model.outcome.petWins }
    private var hasMatch: Bool { model.summary?.hasRookMatch == true }
    private var hasEnded: Bool { hasMatch ? step == .result || step == .cancelled : model.isOver }

    var body: some View {
        ZStack {
            if step == .forge, let receipt = model.matchForge {
                forge(receipt)
            } else if step == .result, let match, !isChestOpen {
                receipt(match)
            } else if !isChestOpen && (step == .checking || step == .unavailable || step == .cancelled) {
                wagerStatus
            } else {
                FinishColumns(isPad: isPad, contentPadding: contentPadding, hasList: hasList && !isChestOpen, list: listWithRecords) {
                    if isChestOpen { chestPage } else { pour }
                }
            }
        }
        .onGeometryChange(for: Bool.self) { [hasList, isPad, contentPadding] proxy in
            hasList && isPad && proxy.size.width - 2 * contentPadding >= TrainPageLayout.twoColumnWidth
        } action: { hasColumn = $0 }
        .contentShape(Rectangle())
        // A tap completes the XP here. The forge has its own Skip.
        .gesture(TapGesture().onEnded { model.finishNow() }, including: model.isOver ? .subviews : .all)
        .inFrameDetail(item: $breakdown, identifier: "train.finish.breakdown", title: { _ in "" }, hasOwnBack: true) { groups in
            VStack(spacing: 16) {
                ScrollView {
                    FinishRecordList(groups: groups, sizes: .pad)
                }
                .scrollBounceBehavior(.basedOnSize)
                Button(WorkoutLogCopy.done) { breakdown = nil }
                    .buttonStyle(TrainStartButtonStyle(height: 54, text: 24))
                    .accessibilityIdentifier("train.finish.details.done")
            }
            .padding(20)
            .padding(.top, 10)
        }
        .onAppear { isOnScreen = true }
        .onDisappear {
            isOnScreen = false
            model.chest?.leave()
            // An interrupted match still owes its forge and result.
            if !hasMatch { ended() }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.chest?.leave() } }
        .onChange(of: hasEnded, initial: true) { _, finished in if finished { ended() } }
        .task {
            let id = model.outcome.workoutID
            await model.play(services.readWorkout.flatMap { read in id.map { id in { try await read(id) } } })
        }
    }

    /// An iPad with the exercises at its left has a won pet and the records under
    /// them, where they and the chest are on the page at once.
    private func listWithRecords(isUpright: Bool) -> some View {
        VStack(spacing: 0) {
            list(isUpright)
            if !model.records.isEmpty || !pets.isEmpty {
                VStack(spacing: 12) {
                    if !pets.isEmpty { PetWinCard(pets: pets, look: .padFinish).modifier(FinishCardGround()) }
                    if !model.records.isEmpty {
                        // A long one scrolls in part of the column, so that the exercises keep theirs.
                        ScrollView {
                            FinishRecordList(groups: model.records, sizes: .pad)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .onGeometryChange(for: CGFloat.self, of: \.size.height) { recordsHeight = $0 }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(height: min(recordsHeight, max(160, pageHeight * 0.45)))
                        .modifier(FinishCardGround())
                    }
                }
                // Level with the foot of the button.
                .padding(.bottom, isTall ? sizes.foot : 24)
                .modifier(FadesIn(isShown: model.isOver, isStill: moment != nil))
            }
        }
    }

    // MARK: - The pour

    private var pour: some View {
        TimelineView(.animation(paused: model.isOver || moment != nil)) { timeline in
            let elapsed = moment ?? model.elapsed(at: timeline.date), frame = model.plan.frame(at: elapsed)
            page(frame, elapsed)
                .onChange(of: frame.isFinished, initial: true) { _, isFinished in
                    guard isFinished else { return }
                    model.finishNow()
                    celebratePets()
                }
                .onChange(of: frame.banner, initial: true) { _, banner in
                    if let banner, model.celebrates(banner) { feedback.celebrate(banner.isRegained ? .small : .forLevel(banner.finalLevel)) }
                }
                .onChange(of: frame.pet, initial: true) { _, pet in if pet != nil { celebratePets() } }
        }
    }

    private func celebratePets() {
        if model.celebratesPets() { feedback.celebrate(.large) }
    }

    /// Until a run's own XP is known there is no total to give, and a workout
    /// with no row of its own has nothing to count down.
    private func total(_ frame: WorkoutPourPlan.Frame) -> String? {
        frame.total >= 0.5 || !frame.isFinished && !frame.rows.isEmpty ? XPFormat.whole(frame.total) : nil
    }

    private func page(_ frame: WorkoutPourPlan.Frame, _ elapsed: TimeInterval) -> some View {
        let isSmall = frame.rows.count > FinishSizes.mostTallRows, head = isSmall ? sizes.smallHead : sizes.head
        return VStack(spacing: 0) {
            FinishHeading(words: words, figure: total(frame),
                          caption: frame.isFinished ? model.caption : WorkoutLogCopy.xp,
                          captionColour: frame.isFinished && (model.gain ?? 0) < 0 ? TrainPalette.rest : IronroadStyle.figure, sizes: sizes)
                .frame(minHeight: head, alignment: .top)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { headHeight = $0 }
            GeometryReader { proxy in
                ScrollView { collected(frame, isSmall: isSmall, room: proxy.size.height) }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    // The ring goes past the first row's edge, and nothing else is out there then.
                    .scrollClipDisabled(!frame.isFinished)
            }
            foot(isFinished: frame.isFinished)
        }
        .overlay {
            if let pouring = frame.pouring, let row = frame.rows.firstIndex(where: { $0.skill == pouring }) {
                let top = max(head, headHeight)
                PourSquares(elapsed: elapsed, from: top - (isPad ? 83 : 80), to: top + 10 + CGFloat(row) * (isSmall ? sizes.smallRow : sizes.row),
                            isPad: isPad)
            }
        }
        .overlay(alignment: .top) {
            if let banner = frame.banner {
                let down = PourMotion.bannerDown(frame.bannerElapsed, of: model.plan.bannerTime)
                PourBanner(notice: banner, isPad: isPad)
                    .padding(.horizontal, isPad ? 0 : -4)
                    .offset(y: (isPad ? 6 : -4) - 200 * (1 - down))
                    .allowsHitTesting(false)
            } else if let pet = frame.pet {
                let down = PourMotion.bannerDown(frame.petElapsed, of: WorkoutPourPlan.petTime)
                PourBanner(pet: pet, isPad: isPad)
                    .padding(.horizontal, isPad ? 0 : -4)
                    .offset(y: (isPad ? 6 : -4) - 200 * (1 - down))
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: isPad ? 600 : .infinity)
        .frame(maxWidth: .infinity)
        // A wide iPad's page is lower than its picture, and a lift's name has to fit above the button.
        .padding(.bottom, isPad ? (isTall ? sizes.foot : 24) : sizes.foot + 4)
        .onGeometryChange(for: CGSize.self, of: \.size) { pageSize = $0 }
    }

    private func collected(_ frame: WorkoutPourPlan.Frame, isSmall: Bool, room: CGFloat) -> some View {
        // A chest opens after the match, never as a shortcut past the forge.
        let hasChest = self.hasChest && !hasMatch
        let prizes: FinishPrizes.Sizes = isTall ? .tall : isPad ? .pad : .phone
        let records = hasColumn ? [] : model.records
        let pets = hasColumn ? [] : self.pets
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                ForEach(frame.rows, id: \.skill) { row in
                    FinishSkillRow(skill: row.skill, level: row.level, progress: row.progress, gain: "+" + XPFormat.whole(row.xp),
                                   gainColour: !isPad && hasMatch ? IronroadStyle.muted : IronroadStyle.figure,
                                   levelColour: row.hasRisen ? TrainPalette.good : IronroadStyle.figure,
                                   risenFor: frame.banner?.subject.skill == row.skill ? frame.bannerElapsed : nil, sizes: sizes, isSmall: isSmall)
                }
            }
            .padding(.horizontal, isPad ? 0 : 6)
            // Laid out from the start, so that what is read late moves nothing above it.
            Group {
                BrokenGearPanel(items: model.outcome.brokenGear, picture: isPad ? 80 : 64, size: isPad ? 26 : 22)
                    .padding(.top, 12)
                if !model.extraLines.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(model.extraLines.indices, id: \.self) { FinishExtraRow(line: model.extraLines[$0], sizes: sizes, isSmall: isSmall) }
                    }
                    .padding(.horizontal, isPad ? 0 : 6)
                    .padding(.top, 12)
                }
                if hasChest {
                    FinishPrizes(tiles: model.tiles, sizes: prizes, details: records) { breakdown = $0 }
                        .padding(.top, isTall ? 28 : 12)
                } else {
                    finishPrizes(prizes)
                        .padding(.top, isTall ? 32 : isSmall ? 12 : isPad ? 6 : 22)
                }
                if !pets.isEmpty {
                    PetWinCard(pets: pets, look: isPad ? .padFinish : .finish).modifier(FinishCardGround())
                        .padding(.top, isTall ? 30 : 14)
                }
                if hasChest {
                    // Use the space left by the actual rows. Long workouts can
                    // still scroll, with the same action fixed at the foot.
                    Color.clear
                        .frame(minHeight: isPad ? 156 : 128, maxHeight: .infinity)
                        .overlay {
                            GeometryReader { proxy in
                                let side = min(isPad ? 300.0 : 234.0, proxy.size.width * 0.68, proxy.size.height / 0.82)
                                WaitingWorkoutChest(side: side, still: moment != nil)
                                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                                    .contentShape(Rectangle())
                                    .onTapGesture(perform: openChest)
                            }
                        }
                } else if !records.isEmpty {
                    FinishRecordList(groups: records, sizes: prizes)
                        .padding(.top, isTall ? 30 : isPad ? 10 : 14)
                        .padding(.bottom, 8)
                }
            }
            .modifier(FadesIn(isShown: frame.isFinished, isStill: moment != nil))
        }
        .frame(maxWidth: .infinity, minHeight: room, alignment: .top)
    }

    /// Keep the ordinary prizes whenever there is a record or a shortfall to tell.
    @ViewBuilder
    private func finishPrizes(_ sizes: FinishPrizes.Sizes) -> some View {
        let tiles = model.tiles
        if !isPad, hasMatch, tiles == [.setsBeaten(1, short: 0)], let lift = model.summary?.improvedLift {
            let load = "\(WorkoutLogCopy.number(lift.kilograms)) kg"
            let work = lift.sets > 1 ? "\(lift.sets) × \(lift.reps) at \(load)" : "\(load) × \(lift.reps)"
            VStack(spacing: 18) {
                TrainPalette.edge.frame(height: 1)
                HStack(spacing: 16) {
                    TrainExerciseArt(templateID: lift.templateID).frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 4) {
                        IronroadStyle.wordsText(lift.title, size: 22)
                            .foregroundStyle(IronroadStyle.cream)
                        IronroadStyle.wordsText("\(work) (\(lift.gain))", size: 21)
                            .foregroundStyle(TrainPalette.good)
                            .accessibilityIdentifier("train.finish.prize")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
            }
        } else {
            FinishPrizes(tiles: tiles, sizes: sizes)
        }
    }

    private func foot(isFinished: Bool) -> some View {
        ZStack {
            Color.clear
            if isFinished {
                let next = afterXP
                Button(next.title, action: next.action)
                    .buttonStyle(TrainStartButtonStyle(height: sizes.done, text: sizes.doneText))
                    .accessibilityIdentifier(next.id)
                    // It comes up where the tap that ended the pour may have been.
                    .modifier(TapsOnceStill())
                    .transition(.opacity)
            }
        }
        .frame(height: sizes.done)
        .padding(.top, isPad ? 4 : 8)
        .animation(moment == nil ? .easeOut(duration: 0.25) : nil, value: isFinished)
    }

    private var afterXP: (title: String, id: String, action: () -> Void) {
        if model.matchForge != nil { return ("Go to the forge", "train.finish.forge", { step = .forge }) }
        if hasMatch { return ("See match result", "train.finish.result", showResult) }
        return (doneTitle, doneID, done)
    }

    private var doneTitle: String { hasChest ? WorkoutLogCopy.openTheChest : WorkoutLogCopy.done }
    private var doneID: String { hasChest ? "train.finish.chest" : "train.finish.done" }
    private func done() {
        if hasChest { openChest() } else { close() }
    }

    // MARK: - The match

    @ViewBuilder
    private func forge(_ receipt: KineticsForgeReceipt) -> some View {
        let scene = PhoneKineticsForgeView(awards: model.outcome.skillAwards, totalXP: model.outcome.totalXP,
                                          receipt: receipt, onContinue: showResult, doneTitle: "Continue",
                                          isWide: isPad, startsAtFirstBlow: true, isMatch: true, close: showResult, skip: showResult)
        if isPad {
            scene.background { PadGateBackdrop(isDimmed: true).ignoresSafeArea() }
        } else {
            // The inbox already has its own navigation bar.
            let phone = scene
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
            if hasList { NavigationStack { phone } } else { phone }
        }
    }

    private func showResult() {
        guard step == .xp || step == .forge, let summary = model.summary else { return }
        if summary.rookWagerID != nil {
            step = .checking
        } else if summary.rook?.transfer == nil {
            revealResult(summary)
        } else {
            step = .unavailable
        }
    }

    private func revealResult(_ summary: WorkoutFinishSummary) {
        guard let score = summary.rook, summary.workoutID == model.outcome.workoutID else { step = .unavailable; return }
        match = score
        line = services.rookLine?(summary)
        step = .result
    }

    private func checkWager() async {
        guard let source = wagerSource, source.isCurrent, let client = source.client(),
              let summary = model.summary, let id = summary.rookWagerID,
              summary.workoutID == model.outcome.workoutID, LoggedWorkouts.isLoggedHere(workoutID: summary.workoutID)
        else { step = .unavailable; return }
        let raw = String(summary.workoutID.dropFirst(LoggedWorkouts.idPrefix.count))
        let reply = try? await client.rookWager(workoutID: raw)
        guard !Task.isCancelled, step == .checking else { return }
        guard source.isCurrent else { step = .unavailable; return }
        guard let reply, reply.id == id, reply.workoutID == raw else { step = .unavailable; return }
        if let settled = summary.settled(with: reply) {
            try? source.files.rememberRook(settled, scope: source.identity.readScope)
            revealResult(settled)
        } else if (reply.state == .void || reply.state == .expired) && reply.receipt == nil {
            step = .cancelled
        } else {
            step = .unavailable
        }
    }

    private var wagerStatus: some View {
        VStack(spacing: 14) {
            RookPortrait(size: isPad ? 80 : 56)
            if step == .checking {
                Text("Checking the wager…")
                    .task { await checkWager() }
                ProgressView().tint(IronroadStyle.figure)
            } else if step == .cancelled {
                Text("Wager cancelled")
                Text("No Kinetics changed hands.")
                    .font(IronroadStyle.gameFont(size: 21))
                    .foregroundStyle(IronroadStyle.muted)
                Button(doneTitle, action: done)
                    .buttonStyle(TrainStartButtonStyle(height: 56, text: 24))
                    .accessibilityIdentifier(doneID)
            } else {
                Text("Wager result unavailable")
                Text("Your workout is saved. Try again here or open this workout from the bell later.")
                    .font(IronroadStyle.gameFont(size: 21))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("Later", action: close)
                        .buttonStyle(TrainQuietButtonStyle(height: 56, text: 24))
                        .accessibilityIdentifier("train.finish.rook.later")
                    Button("Try again") { step = .checking }
                        .buttonStyle(TrainStartButtonStyle(height: 56, text: 24))
                        .accessibilityIdentifier("train.finish.rook.retry")
                }
            }
        }
        .font(IronroadStyle.gameFont(size: isPad ? 34 : 27))
        .foregroundStyle(IronroadStyle.cream)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 440)
        .padding(.horizontal, 16)
        .containerIdentifier("train.finish.rook.status")
    }

    private func receipt(_ result: RookResult) -> some View {
        VStack(spacing: 12) {
            RookMatchReceipt(result: result, title: model.summary?.title ?? model.outcome.workoutTitle,
                             rival: model.summary?.rivalBody, line: line,
                             isQuiet: services.rookLine != nil && line == nil, isPad: isPad)
            Group {
                if let line, !line.replies.isEmpty, !replied, let send = services.rookReply {
                    RookChoices(line: line) { reply in
                        guard !replied, model.summary?.rookWagerID == nil || wagerSource?.isCurrent == true else { return }
                        replied = true
                        send(reply, line)
                        done()
                    }
                } else {
                    Button(doneTitle, action: done)
                        .buttonStyle(TrainStartButtonStyle(height: sizes.done, text: sizes.doneText))
                        .accessibilityIdentifier(doneID)
                }
            }
            .modifier(TapsOnceStill())
            .frame(maxWidth: 600)
            .padding(.horizontal, 16)
        }
        .padding(.bottom, isPad && !isTall ? 24 : sizes.foot + 4)
        .containerIdentifier("train.finish.rook")
    }

    // MARK: - The chest

    @ViewBuilder
    private var chestPage: some View {
        if let chest = model.chest {
            WorkoutChestPage(chest: chest, isPad: isPad, retry: openChest,
                             back: { isChestOpen = false }, done: close)
        }
    }

    private func openChest() {
        guard model.isOver || moment != nil, let chest = model.chest, let request = services.openSealedReward else { return }
        isChestOpen = true
        chest.open(settings: services.settings, itemLog: services.itemLog, feedback: feedback,
                   isOnScreen: { isOnScreen && isChestOpen && scenePhase == .active }, request: request)
    }
}

/// Rook's score is over the agreed sets only. Personal XP and the coins
/// forged from it belong to the pages that have just finished.
private struct RookMatchReceipt: View {
    let result: RookResult
    let title: String
    let rival: OwnBody?
    let line: RookLine?
    let isQuiet: Bool
    let isPad: Bool
    private let plum = Color(hex: 0xF1CBFA)
    private var name: String { result.rookName }
    private var difference: Int { result.you - result.rook }

    // Only the remembered exchanges need the full dialogue and reply layout.
    private var receiptOnly: Bool { !isPad && result.transfer != nil && line?.isStoryResult != true }

    var body: some View {
        GeometryReader { proxy in
            let wide = isPad && proxy.size.width >= 850 && proxy.size.width > proxy.size.height
            ScrollView {
                VStack(spacing: 12) {
                    if let line, !isPad, !receiptOnly, line.scene != .offer {
                        HStack(spacing: 14) {
                            Text(line.scene == .payback ? "At the forge" : "At the inn")
                                .font(IronroadStyle.gameFont(size: 26))
                                .foregroundStyle(IronroadStyle.cream)
                            Spacer(minLength: 8)
                            IronroadStyle.wordsText(line.daysSincePayback.map { $0 == 1 ? "One day later" : "\($0) days later" } ?? title, size: 20)
                                .foregroundStyle(IronroadStyle.muted)
                        }
                        .lineLimit(1)
                        .padding(.horizontal, 18)
                    } else {
                        IronroadStyle.wordsText(title, size: isPad ? 26 : receiptOnly ? 23 : 20)
                            .foregroundStyle(IronroadStyle.muted)
                            .multilineTextAlignment(.center)
                    }
                    if receiptOnly {
                        summaryPanel(height: min(proxy.size.width * 0.55, max(150, proxy.size.height - 452)))
                        score
                    } else if wide {
                        HStack(spacing: 30) {
                            conversation(height: 260)
                            score
                        }
                        .padding(.horizontal, 28)
                    } else {
                        // Use the full painting when there is room. The five-set
                        // encore and a funded receipt need more space below it.
                        let hasBench = line?.benchKilograms != nil
                        // Leave both balances above the fixed reply buttons.
                        let reserve: CGFloat = result.transfer != nil
                            ? (hasBench ? 554 : 454)
                            : (hasBench ? 430 : 365)
                        let height = min(proxy.size.width * 291 / 402, max(155, proxy.size.height - reserve))
                        conversation(height: isPad ? min(300, proxy.size.width * 0.54) : height)
                        score
                    }
                }
                .padding(.top, 8)
                .frame(maxWidth: wide ? 1_120 : 600, minHeight: wide ? proxy.size.height : nil, alignment: wide ? .center : .top)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func summaryPanel(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RookScenePicture(scene: line?.scene ?? (difference > 0 ? .payback : difference < 0 ? .encore : .offer),
                             height: height, rival: rival)
            TrainPalette.gold.frame(height: 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(plum)
                if let line {
                    Text("“\(line.headline) \(line.detail)”")
                } else if isQuiet {
                    Text("\(WorkoutLogCopy.matchXP) · \(WorkoutLogCopy.sets(result.count))")
                } else {
                    Text("“\(reaction)”")
                }
            }
            .font(IronroadStyle.gameFont(size: 24))
            .foregroundStyle(IronroadStyle.cream)
            .padding(.horizontal, 21)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 75, alignment: .leading)
        }
        .background(Color(hex: 0x281C21))
    }

    @ViewBuilder
    private func conversation(height: CGFloat) -> some View {
        if let line {
            RookConversation(line: line, rival: rival, pictureHeight: height, name: name)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                RookScenePicture(scene: difference > 0 ? .payback : difference < 0 ? .encore : .offer,
                                 height: height, rival: rival)
                TrainPalette.gold.frame(height: 2)
                if !isQuiet {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).foregroundStyle(plum)
                        Text("“\(reaction)”").foregroundStyle(IronroadStyle.cream)
                    }
                    .font(IronroadStyle.gameFont(size: isPad ? 25 : receiptOnly ? 22 : 20))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                }
            }
            .background(Color(hex: 0x291D24))
        }
    }

    private var reaction: String {
        if difference == 0 { return "A draw. Half the applause each, then." }
        if difference == 1 { return "One point. I should’ve kept my mouth shut." }
        if difference > 0 { return "All right, you got me. Same time next week?" }
        return "\(XPFormat.whole(difference)) XP. I’ll take it."
    }

    private var verdict: String {
        if difference == 0 { return "It’s a draw" }
        return "\(difference > 0 ? "You" : name) won by \(XPFormat.whole(difference)) XP"
    }

    private var score: some View {
        VStack(spacing: isPad ? 22 : receiptOnly ? 18 : result.transfer != nil ? 9 : 16) {
            IronroadStyle.numberText(verdict, size: isPad ? 36 : receiptOnly ? 32 : 28)
                .frame(maxWidth: .infinity, alignment: !receiptOnly && line?.scene == .payback ? .leading : .center)
                .foregroundStyle(difference > 0 ? IronroadStyle.figure : IronroadStyle.cream)
                .accessibilityIdentifier("train.finish.rook.verdict")
            HStack {
                IronroadStyle.numberText("You  \(XPFormat.whole(result.you))", size: isPad ? 25 : receiptOnly ? 22 : 20).foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 12)
                IronroadStyle.numberText("\(name)  \(XPFormat.whole(result.rook))", size: isPad ? 25 : receiptOnly ? 22 : 20).foregroundStyle(plum)
            }
            TrainPalette.gold.opacity(0.5).frame(height: 1)
            if let transfer = result.transfer {
                if transfer == 0 {
                    Text("No Kinetics changed hands").foregroundStyle(IronroadStyle.cream)
                } else {
                    HStack(spacing: 10) {
                        Image("KineticCoin").resizable().scaledToFit().frame(width: 40, height: 40)
                        let unit = transfer.magnitude == 1 ? "Kinetic" : "Kinetics"
                        let signed = receiptOnly ? "" : transfer > 0 ? "+" : "−"
                        IronroadStyle.wordsText("\(signed)\(CountFormat.whole(transfer)) \(unit) \(transfer > 0 ? "from" : "to") \(name)", size: isPad || receiptOnly ? 28 : 24)
                            .foregroundStyle(transfer > 0 ? TrainPalette.good : TrainPalette.rest)
                        Spacer(minLength: 0)
                    }
                }
                if let terms = result.terms, transfer > terms.baseWin {
                    Text("Base +\(terms.baseWin) · Improvement +\(transfer - terms.baseWin) over \(terms.baseline) XP")
                        .foregroundStyle(IronroadStyle.figure)
                }
                if let yours = result.yourBefore, let newYours = result.yourAfter,
                   let his = result.rookBefore, let newHis = result.rookAfter {
                    Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: isPad || receiptOnly ? 22 : 10) {
                        balance("Your balance", yours, newYours, labelColour: IronroadStyle.cream, colour: IronroadStyle.figure)
                        balance("\(name)’s balance", his, newHis, labelColour: plum, colour: plum)
                    }
                    .padding(.top, receiptOnly ? 16 : 0)
                }
            } else {
                Text("\(WorkoutLogCopy.matchXP) · \(WorkoutLogCopy.sets(result.count))")
                    .foregroundStyle(IronroadStyle.muted)
            }
        }
        .font(IronroadStyle.gameFont(size: isPad ? 25 : receiptOnly ? 22 : 20))
        .lineLimit(1).minimumScaleFactor(0.65)
        .padding(.horizontal, isPad ? 24 : receiptOnly ? 29 : 20)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }

    private func balance(_ label: String, _ before: Int64, _ after: Int64, labelColour: Color, colour: Color) -> some View {
        GridRow {
            Text(label).foregroundStyle(labelColour).frame(maxWidth: .infinity, alignment: .leading)
            IronroadStyle.numberText(KineticsFormat.amount(before), size: isPad ? 25 : receiptOnly ? 22 : 20)
                .foregroundStyle(IronroadStyle.muted)
            LevelArrow(scale: 1.15, colour: IronroadStyle.muted)
            IronroadStyle.numberText(KineticsFormat.amount(after), size: isPad ? 31 : receiptOnly ? 30 : 26)
                .foregroundStyle(colour)
        }
    }
}

/// The ground of a card on the finish: the records', and a won pet's.
struct FinishCardGround: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(TrainPalette.row, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.edge) }
    }
}

/// Keeps its place while it cannot be seen or tapped.
private struct FadesIn: ViewModifier {
    let isShown: Bool
    let isStill: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .animation(isStill ? nil : .easeOut(duration: 0.25), value: isShown)
    }
}

/// Train has already shown the workout. Once the server confirms the contents,
/// the only remaining action is the same exit as a workout without a chest.
struct WorkoutChestPage: View {
    let chest: SealedRewardOpening
    let isPad: Bool
    let retry: () -> Void
    let back: () -> Void
    let done: () -> Void

    var body: some View {
        if case .opened(let drop) = chest.reveal.state {
            WorkoutChestContents(drop: drop, opening: chest, done: done)
                .padMainKeys(isPad, action: done)
                .padCloseKey(isPad, action: done)
                .padding(.bottom, isPad ? 24 : 12)
        } else {
            VStack(spacing: 12) {
                PhoneSealedRewardPage(title: SealedRewardRevealCopy.name(chest.reveal.casket),
                                      chest: chest, isActive: true, open: retry, close: back)
                // A failed opening remains available in the Log.
                if case .failed = chest.reveal.state {
                    Button(WorkoutLogCopy.done, action: done)
                        .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
                        .padding(.horizontal, 16)
                        .accessibilityIdentifier("train.finish.done")
                }
            }
            .frame(maxWidth: isPad ? 600 : .infinity)
            .frame(maxWidth: .infinity)
            .padding(.bottom, isPad ? 24 : 12)
        }
    }
}

private struct WorkoutChestContents: View {
    let drop: OpenedWorkoutDrop
    let opening: SealedRewardOpening
    let done: () -> Void
    @State private var raised = false
    @State private var lidOpen = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let wide = size.width >= 560
            let columns = wide ? 3 : 2
            let rows = max(1, (drop.items.count + columns - 1) / columns)
            let art = min(size.width * (wide ? 0.38 : 0.56), size.height * 0.34)
            let side = min(size.width * (drop.items.count == 1 ? 0.50 : wide ? 0.24 : 0.34),
                           max(68, size.height * (rows > 1 ? 0.15 : 0.24)))
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 8) {
                        Spacer(minLength: 8)
                        Text(drop.items.isEmpty ? SealedRewardRevealCopy.empty : SealedRewardRevealCopy.youFound)
                            .font(IronroadStyle.gameFont(size: wide ? 38 : 27))
                            .foregroundStyle(IronroadStyle.figure)
                        Spacer(minLength: 0)
                        ForEach(0..<rows, id: \.self) { row in
                            let end = drop.items.count - (rows - row - 1) * columns
                            HStack(alignment: .top, spacing: wide ? 24 : 14) {
                                ForEach(max(0, end - columns)..<end, id: \.self) { index in
                                    item(drop.items[index], side: side, wide: wide)
                                }
                            }
                            .opacity(raised ? 1 : 0)
                            .scaleEffect(raised ? 1 : 0.18, anchor: .bottom)
                            .offset(y: raised ? 0 : art * 0.50 + CGFloat(rows - row - 1) * side)
                        }
                        Spacer(minLength: 0)
                        RoadwardenCasketRig(isOpen: lidOpen)
                            .frame(width: art, height: art)
                            .compositingGroup()
                            .shadow(color: .black, radius: 10, y: 6)
                        Spacer(minLength: 0)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, max(24, size.width * 0.08))
                    .frame(maxWidth: .infinity, minHeight: max(0, size.height - 100))
                }
                .scrollBounceBehavior(.basedOnSize)
                Button(WorkoutLogCopy.done, action: done)
                    .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
                    .frame(maxWidth: 340)
                    .padding(.horizontal, max(24, size.width * 0.08))
                    .padding(.vertical, 20)
                    .accessibilityIdentifier("phone.outcome.reward-done")
            }
            .background {
                Image("LampRitualStone").resizable().scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped().overlay(Color.black.opacity(0.44))
                    .overlay {
                        Image("LampRitualRewardLight").resizable()
                            .opacity(raised ? 0.72 : 0)
                    }
            }
            .overlay { CelebrationMetalFrame().allowsHitTesting(false) }
        }
        .onAppear {
            if opening.freshOpenID == nil {
                lidOpen = true
                raised = true
            } else {
                withAnimation(.easeInOut(duration: 0.48)) { lidOpen = true }
                withAnimation(.easeOut(duration: 0.58).delay(0.22)) { raised = true }
            }
            opening.finishShow()
        }
    }

    private func item(_ stack: ItemStack, side: CGFloat, wide: Bool) -> some View {
        let name = ItemCatalog.name(of: stack.itemID)
        return VStack(spacing: 2) {
            ItemArtwork(itemID: stack.itemID, fit: .slot)
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.65), radius: 5, y: 3)
                .overlay(alignment: .top) {
                    if opening.newItemIDs.contains(stack.itemID.rawValue) {
                        Text(SealedRewardRevealCopy.newFind)
                            .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.levelUp)
                    }
                }
            Text(stack.quantity > 1 ? "\(name) ×\(stack.quantity)" : name)
                .font(IronroadStyle.gameFont(size: wide ? 28 : 21))
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
            if let boost = EquipmentBoostSummary.chestLine(stack.itemID) {
                Text(boost).font(IronroadStyle.gameFont(size: wide ? 21 : 16))
                    .foregroundStyle(IronroadStyle.figure)
            }
        }
        .shadow(color: .black, radius: 2, y: 2)
        .frame(maxWidth: side * 1.08)
        .accessibilityIdentifier("phone.outcome.sealed-reward.item.\(stack.itemID.rawValue)")
    }
}
