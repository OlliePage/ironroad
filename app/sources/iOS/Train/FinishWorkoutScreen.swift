import IronroadCore
import SwiftUI

/// The end of a workout: what it is worth, Save, and every way that can go. It
/// stands where the workout stood, and leaves nothing out of sight: a workout
/// whose question is not answered goes to the Log and to TRAIN with it.
struct FinishWorkoutScreen: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let finish: LiveWorkoutStore.Finish
    let isInFront: Bool
    let isPad: Bool
    let contentPadding: CGFloat
    let inbox: PhoneOutcomeInbox
    /// What the server paid for it, once that has come.
    let result: PhoneClaimedResult?
    let services: WorkoutPourServices
    /// Back to TRAIN. What was saved is safe without this page.
    let leave: () -> Void

    @Environment(\.smithRoute) private var smithRoute
    @State private var hasWaited = false
    @State private var aside: (workout: UUID, scope: String, remark: RookFinishAside)?
    /// The question put away with a tap beside it. SAVE WORKOUT brings it back.
    @State private var isPutAway = false
    @State private var questionHeight = AlreadyInLogQuestion.cardSize.height
    @State private var wagerQuestionHeight = DiscardQuestion.cardSize.height + 80
    @Environment(\.workoutMoment) private var moment
    @Environment(\.openBodyWeight) private var openBodyWeight
    @Environment(LiveRun.self) private var run: LiveRun?

    /// The figure refresh already in progress can supply a forecast. The
    /// review never waits for it or starts a second request for the wallet.
    private var asideReview: LiveWorkoutStore.Finish? {
        guard isInFront, !isAsking, !store.isSaved, store.problem == nil, page.foot == .ask,
              finish.workout.current != nil, store.rivalClient != nil else { return nil }
        return finish
    }

    private func prepareAside() async {
        guard let review = asideReview else { aside = nil; return }
        let scope = store.services.scope()
        let workout = review.workout
        guard !scope.isEmpty, aside?.workout != workout.id, let current = workout.current,
              hasWager || workout.rookGearLocked || workout.rookLift(current) != nil else { return }
        let figures = review.figures
        let now = store.now
        let readWallet = !hasWager && !workout.rookGearLocked && store.unreadable.isEmpty
            && NotSentYetNotice.count(store, run) == 0
        let candidate = await Task.detached(priority: .utility) {
            let wallet = readWallet ? (try? ReadSnapshotCache<SkillsPayload>.skills().load(scope: scope)) : nil
            return RookFinishAside.review(workout, figures: figures, now: now,
                                          wallet: wallet?.value.kinetics, observedAt: wallet?.observedAt)
        }.value
        guard let candidate, !Task.isCancelled, asideReview == review, scope == store.services.scope(),
              store.services.files.withVoice(scope: scope, { $0.claimFinishAside(for: workout.id) }) == true else { return }
        aside = (workout.id, scope, candidate)
    }

    private var sizes: FinishSizes { isPad ? .pad : .phone }
    private var hasWager: Bool { finish.workout.rookWagerID != nil }
    private var page: FinishPresentation {
        FinishPresentation(finish: finish, saved: store.saved, isSaved: store.isSaved, hasWaited: hasWaited, device: DeviceWords.kind,
                           unsent: max(1, NotSentYetNotice.count(store, run)))
    }
    private var question: AlreadyInLogPayload? {
        if !isPutAway, case .alreadyInLog(let there)? = store.saved { there } else { nil }
    }

    private var words: String? { isPad ? nil : "\(page.title), \(page.size)" }
    /// The same rows before Save, during the pour and after it.
    private var isSmall: Bool { page.skills.count > FinishSizes.mostTallRows }

    var body: some View {
        VStack(spacing: 0) {
            SmithWorkoutProgress(workout: finish.workout, mode: .finish)
            if let result, store.isSaved {
                // In the place of what was here, line for line.
                FinishPour(result: result, summary: WorkoutFinishSummary(finish.workout, finishedAt: finish.workout.finishedAt ?? store.now,
                                                                         figures: finish.figures),
                           inbox: inbox, services: services, training: store.services, isPad: isPad, contentPadding: contentPadding, words: words,
                           leave: leave, list: exercises)
                    .id(result.outcome.id)
            } else {
                FinishColumns(isPad: isPad, contentPadding: contentPadding, list: exercises) { work }
                    .overlayPreferenceValue(PanelAnchorKey.self) { anchors in questions(anchors?.button) }
            }
        }
        // Shrunk, it is still there to come back to, so it must not be found as open.
        .containerIdentifier(isInFront ? "train.finish.page" : "train.finish.shrunk")
        .task(id: asideReview) { await prepareAside() }
        .task(id: aside?.remark.expiresAt) {
            guard let expiry = aside?.remark.expiresAt else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSince(store.now))))
                guard !Task.isCancelled, aside?.remark.expiresAt == expiry else { return }
                aside = nil
            } catch { return }
        }
        .task(id: result?.outcome.id) {
            guard result != nil, let route = smithRoute, route.wager.state == .accepted,
                  route.wager.routineID == finish.workout.routineID else { return }
            await route.refresh()
        }
        .task(id: result?.outcome.id) {
            guard result != nil, finish.workout.rookGearLocked, let client = store.rivalClient,
                  let profile = try? await client.rivalProfile(),
                  profile.wager?.last?.workoutID == finish.workout.id else { return }
            NotificationCenter.default.post(name: .rivalGearChanged, object: nil)
        }
        .task(id: store.isSaved) {
            #if DEBUG
            if TrainFixture.showsWaited { return hasWaited = true }
            #endif
            hasWaited = false
            guard store.isSaved, moment == nil else { return }
            do { try await Task.sleep(for: store.resultWait) } catch { return }
            hasWaited = true
        }
    }

    // MARK: - What it is worth

    private var work: some View {
        VStack(spacing: 0) {
            // A long name takes another line, and the skills go down with it.
            FinishHeading(words: words, figure: page.total, noFigure: page.foot == .empty ? WorkoutLogCopy.noSetsYet : WorkoutLogCopy.xpWaiting,
                          caption: page.caption, sizes: sizes)
                .frame(minHeight: isSmall ? sizes.smallHead : sizes.head, alignment: .top)
            if page.foot == .empty {
                Image("NavTrain").resizable().interpolation(.none).scaledToFit().frame(width: 150, height: 150)
                    .padding(.top, isPad ? 0 : 100)
                    .frame(maxHeight: .infinity, alignment: isPad ? .center : .top)
            } else {
                // A wrapped title can leave less than three tall rows on a short phone.
                GeometryReader { room in
                    let compact = isSmall || room.size.height < sizes.row * CGFloat(page.skills.count)
                    ScrollView {
                        VStack(spacing: 0) {
                            if let aside, aside.workout == finish.workout.id, aside.scope == store.services.scope(),
                               asideReview != nil, let line = aside.remark.line(at: store.now) {
                                RookSpeechBox(name: finish.workout.rookName, line: line, mood: .amused)
                                    .padding(.vertical, 12)
                                    .allowsHitTesting(false)
                            }
                            ForEach(page.skills) { row in
                                FinishSkillRow(skill: row.skill, level: row.level, progress: row.progress, gain: row.toPay, sizes: sizes, isSmall: compact)
                            }
                        }
                        .padding(.horizontal, isPad ? 0 : 6)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                }
                .padding(.bottom, 8)
            }
            DraftProblemNotice(store: store).padding(.vertical, 10)
            // FINISH can stand where SAVE WORKOUT comes up, and a second touch
            // of it would save what nobody has looked at. Under a question
            // nothing here is to be found either, while that is still coming up.
            foot.modifier(TapsOnceStill()).allowsHitTesting(!isAsking)
        }
        .frame(maxWidth: isPad ? 600 : .infinity)
        .frame(maxWidth: .infinity)
        .padding(.bottom, sizes.foot)
    }

    /// iPad: they stand where they stood in the workout, with what each paid,
    /// and there is nothing more to do in them.
    private func exercises(isUpright: Bool) -> some View {
        let page = LiveWorkoutPresentation(workout: finish.workout, reading: finish.reading, road: nil)
        return ScrollView {
            VStack(spacing: 8) {
                ForEach(finish.workout.blocks) { block in
                    let done = FinishPresentation.done(block)
                    let facts = done.rows.isEmpty ? WorkoutLogCopy.noSetsYet : page.facts(done)
                    PadExerciseRow(templateID: block.templateID, name: page.name(block), facts: IronroadStyle.wordsText(facts, size: 17),
                                   xp: page.paidOrToCome(done), isInFront: false, isUpright: isUpright, xpColour: IronroadStyle.muted)
                        .containerIdentifier("train.exercise")
                }
            }
        }
        .scrollIndicators(.hidden)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    // MARK: - The foot

    @ViewBuilder
    private var foot: some View {
        switch page.foot {
        case .empty:
            VStack(spacing: 12) {
                Button(WorkoutLogCopy.keepGoingAlone, action: keepGoing)
                    .buttonStyle(TrainStartButtonStyle(height: sizes.save, text: sizes.saveText))
                    .accessibilityIdentifier("train.finish.keep-going")
                // The server may already hold the stake before the first set.
                if hasWager { askToDiscard } else { discardButton(discard) }
            }
        case .ask:
            VStack(spacing: 12) {
                Button(WorkoutLogCopy.saveWorkout, action: save)
                    .buttonStyle(TrainStartButtonStyle(height: sizes.save, text: sizes.saveText))
                    .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { question == nil ? nil : PanelAnchors(button: $0) }
                    .accessibilityIdentifier("train.finish.save")
                let keep = Button(WorkoutLogCopy.keepGoing, action: keepGoing)
                    .buttonStyle(TrainQuietButtonStyle(height: sizes.keep, text: sizes.keepText))
                    .accessibilityIdentifier("train.finish.keep-going")
                if isPad {
                    HStack(spacing: 12) { keep; askToDiscard }
                } else {
                    keep
                    askToDiscard
                }
            }
        case .waiting:
            // Nothing takes the place of the buttons, and nothing above them moves.
            Color.clear.frame(height: isPad ? sizes.save + 12 + sizes.keep : sizes.save + 24 + sizes.keep + sizes.discard)
        case .saved(let words, let note):
            ending(words, note, height: sizes.ending) {
                Button(WorkoutLogCopy.done, action: leave)
                    .buttonStyle(TrainStartButtonStyle(height: sizes.done, text: sizes.doneText))
                    .accessibilityIdentifier("train.finish.done")
            }
        case .needsWeight:
            // The second button takes its height from the words, so that the skills stay where they are.
            ending(WorkoutLogCopy.saved, WorkoutLogCopy.waitingForWeight, height: sizes.ending - (isPad ? 0 : 12 + sizes.keep)) {
                let give = Button(WorkoutLogCopy.giveYourWeight) { openBodyWeight() }
                    .buttonStyle(TrainStartButtonStyle(height: sizes.done, text: sizes.doneText))
                    .accessibilityIdentifier("train.finish.give-weight")
                let done = Button(WorkoutLogCopy.doneOnWatch, action: leave)
                    .buttonStyle(TrainQuietButtonStyle(height: isPad ? sizes.done : sizes.keep, text: sizes.keepText))
                    .accessibilityIdentifier("train.finish.done")
                if isPad {
                    HStack(spacing: 12) { give; done }
                } else {
                    VStack(spacing: 12) { give; done }
                }
            }
        }
    }

    /// What became of it, over the way out. `height` is from the top of the book to the buttons.
    private func ending(_ words: String, _ note: String?, height: CGFloat, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                PhoneLogIcon.journal.frame(width: sizes.book, height: sizes.book)
                Text(words)
                    .font(IronroadStyle.gameFont(size: sizes.saved))
                    .foregroundStyle(IronroadStyle.cream)
                    .padding(.top, sizes.savedTop)
                    .accessibilityIdentifier("train.finish.saved")
                if let note {
                    IronroadStyle.wordsText(note, size: sizes.note)
                        .font(IronroadStyle.gameFont(size: sizes.note))
                        .foregroundStyle(IronroadStyle.muted)
                        .padding(.top, sizes.noteTop)
                        .accessibilityIdentifier("train.finish.note")
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 8)
            .padding(.top, -sizes.bookRise)
            .frame(minHeight: height, alignment: .top)
            buttons()
        }
        .padding(.bottom, isPad ? 0 : 4)
    }

    private var askToDiscard: some View {
        discardButton { place.panel = .discard }
            .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { place.panel == .discard ? PanelAnchors(button: $0) : nil }
    }

    @ViewBuilder
    private func discardButton(_ action: @escaping () -> Void) -> some View {
        let button = Button(WorkoutLogCopy.discard, action: action).accessibilityIdentifier("train.finish.discard")
        if isPad {
            button.buttonStyle(FinishDangerButtonStyle(height: sizes.discard, text: sizes.keepText))
        } else {
            // The quietest of the three.
            button.buttonStyle(FinishPlainButtonStyle(height: sizes.discard))
        }
    }

    // MARK: - What the buttons do

    private func save() {
        // It is saved already, and its question was only put away.
        if store.isSaved {
            isPutAway = false
        } else {
            Task { await FinishResult(store: store, inbox: inbox).save() }
        }
    }

    private func keepGoing() {
        place.panel = nil
        store.keepGoing()
        isPutAway = false
    }

    private func discard() {
        place.panel = nil
        store.discard()
        // What could not be removed is still here, and the words say so.
        if !store.hasPage { leave() }
    }

    private func answer(saveBoth: Bool) {
        let id = LiveWorkoutStore.sentID(finish.workout)
        Task {
            await FinishResult(store: store, inbox: inbox).answer(saveBoth: saveBoth)
            if !saveBoth, !store.unsent.contains(where: { $0.id == id }) { leave() }
        }
    }

    // MARK: - Questions

    private var isAsking: Bool { place.panel == .discard || question != nil }

    private func putAway() {
        if place.panel == .discard { place.panel = nil } else { isPutAway = true }
    }

    @ViewBuilder
    private var asked: some View {
        if place.panel == .discard {
            DiscardQuestion(count: finish.workout.setsDone, xp: page.total, isCard: isPad, hasWager: hasWager,
                            keep: { place.panel = nil }, discard: discard)
        } else if let question {
            AlreadyInLogQuestion(there: question, now: store.now, isCard: isPad, answer: answer)
        }
    }

    @ViewBuilder
    private func questions(_ anchor: Anchor<CGRect>?) -> some View {
        if isPad {
            if let anchor, isAsking {
                GeometryReader { proxy in
                    // The whole window is dimmed, and this page is only a part of it.
                    Color.black.opacity(0.6).padding(-2_000).contentShape(Rectangle()).onTapGesture(perform: putAway)
                        .accessibilityIdentifier("train.panel.scrim")
                    let isDiscard = place.panel == .discard
                    let discardSize = hasWager ? CGSize(width: min(DiscardQuestion.cardSize.width, proxy.size.width - 16),
                                                       height: wagerQuestionHeight) : DiscardQuestion.cardSize
                    PadPanelCard(anchor: proxy[anchor], page: proxy.size,
                                 size: isDiscard ? discardSize
                                     : CGSize(width: min(AlreadyInLogQuestion.cardSize.width, proxy.size.width - 16), height: questionHeight),
                                 side: .above, gap: isDiscard ? 16 : 14) {
                        asked.fixedSize(horizontal: false, vertical: true)
                            // A long name is never cut, so it makes the card taller.
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                                if !isDiscard { questionHeight = max(AlreadyInLogQuestion.cardSize.height, height) }
                                else if hasWager { wagerQuestionHeight = height + 26 }
                            }
                    }
                }
                .modifier(TapsOnceStill())
            }
        } else {
            FinishSheet(isOpen: isAsking, putAway: putAway) { asked }
        }
    }
}

/// The finish once its result has come. It is what marks that result as seen.
private struct FinishPour<List: View>: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    let services: WorkoutPourServices
    let isPad: Bool
    let contentPadding: CGFloat
    let words: String?
    let leave: () -> Void
    let list: (Bool) -> List
    let training: LiveWorkoutStore.Services
    @State private var model: WorkoutPourModel
    @State private var renderIdentity: PhoneOutcomePresentationIdentity

    init(result: PhoneClaimedResult, summary: WorkoutFinishSummary, inbox: PhoneOutcomeInbox, services: WorkoutPourServices,
         training: LiveWorkoutStore.Services, isPad: Bool,
         contentPadding: CGFloat, words: String?, leave: @escaping () -> Void, list: @escaping (Bool) -> List) {
        self.inbox = inbox
        self.services = services
        self.training = training
        self.isPad = isPad
        self.contentPadding = contentPadding
        self.words = words
        self.leave = leave
        self.list = list
        _model = State(initialValue: WorkoutPourModel(outcome: result.outcome, summary: summary, pours: result.pours))
        _renderIdentity = State(initialValue: inbox.presentationIdentity)
    }

    var body: some View {
        WorkoutPourScreen(model: model, services: services, isPad: isPad, contentPadding: contentPadding, words: words, hasList: true,
                          wagerSource: .init(inbox: inbox, identity: renderIdentity, files: training.files,
                                             scope: training.scope, client: training.client),
                          ended: { inbox.finishPour(model.outcome.id, identity: renderIdentity) }, close: leave, list: list)
            .task {
                await inbox.didRenderFinish(.init(outcome: model.outcome, identity: renderIdentity),
                                            hasMatch: model.summary?.hasRookMatch == true, funded: model.summary?.rookWagerID != nil)
            }
    }
}

/// iPhone: a question that rises from the foot, as `SetKindPanel` does.
struct FinishSheet<Content: View>: View {
    let isOpen: Bool
    /// On iPad: how wide it stands in the middle of the foot, edged at its sides too.
    var width: CGFloat?
    let putAway: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.workoutMoment) private var moment

    var body: some View {
        let below = moment.map(SetHitMotion.below) ?? 0
        ZStack(alignment: .bottom) {
            if isOpen {
                Color.black.opacity(0.72 * (1 - below))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: putAway)
                    .accessibilityIdentifier("train.panel.scrim")
                    .modifier(TapsOnceStill())
                    .transition(.opacity)
                VStack(spacing: 0) {
                    Capsule().fill(TrainPalette.quietEdge).frame(width: 44, height: 5).padding(.top, 12).opacity(width == nil ? 1 : 0)
                    content.padding(.horizontal, 16).padding(.bottom, 6)
                }
                .frame(maxWidth: width ?? .infinity)
                .background {
                    let shape = UnevenRoundedRectangle(topLeadingRadius: width == nil ? 22 : 14, topTrailingRadius: width == nil ? 22 : 14)
                    shape.fill(IronroadStyle.phoneBronze)
                        .overlay { shape.fill(TrainPalette.foot).padding(.top, 2).padding(.horizontal, width == nil ? 0 : 2) }
                        .ignoresSafeArea(edges: .bottom)
                }
                .offset(y: 390 * below)
                // On its way up, the answer that cannot be taken back passes
                // under the finger that asked.
                .modifier(TapsOnceStill())
                .transition(.move(edge: .bottom))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(moment == nil ? .easeOut(duration: SetHitMotion.riseTime) : nil, value: isOpen)
    }
}

/// "Discard 16 sets?"
struct DiscardQuestion: View {
    let title: String
    let detail: String
    let keepWords: String
    let isCard: Bool
    private var hasWager = false
    /// A run's buttons are flat, as `RunDoneDiscard` draws them.
    let isFlat: Bool
    let keep: () -> Void
    let discard: () -> Void

    init(title: String, detail: String, keepWords: String, isCard: Bool, isFlat: Bool = false,
         keep: @escaping () -> Void, discard: @escaping () -> Void) {
        (self.title, self.detail, self.keepWords) = (title, detail, keepWords)
        (self.isCard, self.isFlat, self.keep, self.discard) = (isCard, isFlat, keep, discard)
    }

    /// - Parameter xp: what they would have paid, as it is written. Nil where nobody can say.
    init(count: Int, xp: String?, isCard: Bool, hasWager: Bool = false, keep: @escaping () -> Void, discard: @escaping () -> Void) {
        self.init(title: count == 0 ? WorkoutLogCopy.discardThis : WorkoutLogCopy.discard(sets: count),
                  detail: count == 0 ? WorkoutLogCopy.noSetsYet : WorkoutLogCopy.goes(count, xp: xp),
                  keepWords: count == 0 ? WorkoutLogCopy.keepGoing : WorkoutLogCopy.keep(count),
                  isCard: isCard, keep: keep, discard: discard)
        self.hasWager = hasWager
    }

    static let cardSize = CGSize(width: 380, height: 206)

    var body: some View {
        VStack(spacing: 0) {
            IronroadStyle.wordsText(title, size: isCard ? 32 : 30)
                .font(IronroadStyle.gameFont(size: isCard ? 32 : 30))
                .foregroundStyle(IronroadStyle.cream)
                .frame(height: isCard ? 32 : 34)
                .padding(.top, isCard ? 26 : 12)
            IronroadStyle.wordsText(detail, size: isCard ? 21 : 20)
                .font(IronroadStyle.gameFont(size: isCard ? 21 : 20))
                .foregroundStyle(IronroadStyle.muted)
                .frame(height: 24)
                .padding(.top, isCard ? 8 : 4)
            if hasWager {
                Text("Discarding transfers no Kinetics. Your stake may stay on hold for up to 24 hours after you accepted the wager.")
                    .font(IronroadStyle.gameFont(size: isCard ? 21 : 20))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
            Group {
                if isCard {
                    HStack(spacing: 12) {
                        keepButton.buttonStyle(TrainQuietButtonStyle(height: 64, text: 26))
                        discardButton.buttonStyle(FinishDangerButtonStyle(height: 64, text: 26))
                    }
                } else if isFlat {
                    VStack(spacing: 12) {
                        discardButton.buttonStyle(FinishDangerButtonStyle(height: 60, text: 24))
                        keepButton.buttonStyle(TrainQuietButtonStyle(height: 60, text: 24))
                    }
                } else {
                    VStack(spacing: 12) {
                        discardButton.buttonStyle(FinishQuestionButtonStyle(isDanger: true))
                        keepButton.buttonStyle(FinishQuestionButtonStyle(isDanger: false))
                    }
                }
            }
            .padding(.top, 26)
        }
        .padding(.horizontal, isCard ? 20 : 0)
        .containerIdentifier("train.panel.discard")
    }

    private var keepButton: some View {
        Button(keepWords, action: keep).accessibilityIdentifier("train.discard.keep")
    }
    private var discardButton: some View {
        Button(WorkoutLogCopy.discard, action: discard).accessibilityIdentifier("train.discard.discard")
    }
}

/// "Already in your Log", and which of the two to keep.
struct AlreadyInLogQuestion: View {
    let there: AlreadyInLogPayload
    let now: Date
    let isCard: Bool
    let answer: (_ saveBoth: Bool) -> Void

    static let cardSize = CGSize(width: 620, height: 346)

    var body: some View {
        VStack(spacing: 0) {
            Text(WorkoutLogCopy.alreadyInLog)
                .font(IronroadStyle.gameFont(size: isCard ? 32 : 30))
                .foregroundStyle(IronroadStyle.cream)
                .frame(height: 34)
                .padding(.top, isCard ? 24 : 12)
            HStack(spacing: isCard ? 16 : 14) {
                PhoneLogIcon.journal.frame(width: isCard ? 60 : 50, height: isCard ? 60 : 50)
                VStack(alignment: .leading, spacing: 2) {
                    IronroadStyle.wordsText(there.title, size: isCard ? 26 : 24)
                        .font(IronroadStyle.gameFont(size: isCard ? 26 : 24))
                        .foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("train.there.title")
                    // An older server does not say when it ended.
                    IronroadStyle.wordsText(WorkoutLogCopy.ended(there.endedAt ?? there.startedAt, now: now), size: isCard ? 20 : 17)
                        .font(IronroadStyle.gameFont(size: isCard ? 20 : 17))
                        .foregroundStyle(IronroadStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: isCard ? 88 : 78)
            .background {
                let shape = RoundedRectangle(cornerRadius: 8)
                shape.fill(TrainPalette.card).overlay { shape.strokeBorder(TrainPalette.edge) }
            }
            .padding(.top, isCard ? 18 : 16)
            Button(WorkoutLogCopy.keepOne) { answer(false) }
                .buttonStyle(TrainStartButtonStyle(height: isCard ? 70 : 60, text: isCard ? 26 : 24))
                .accessibilityIdentifier("train.there.keep-one")
                .padding(.top, 20)
            Button(WorkoutLogCopy.keepBoth) { answer(true) }
                .buttonStyle(TrainQuietButtonStyle(height: isCard ? 60 : 56, text: isCard ? 26 : 24))
                .accessibilityIdentifier("train.there.keep-both")
                .padding(.top, 12)
                .padding(.bottom, isCard ? 24 : 0)
        }
        .padding(.horizontal, isCard ? 20 : 0)
        .containerIdentifier("train.panel.there")
    }
}

// MARK: - Buttons

/// Red words with no ground.
private struct FinishPlainButtonStyle: ButtonStyle {
    let height: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: 26))
            .foregroundStyle(TrainPalette.danger)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Red words on dark red, beside a quiet button of the same size.
struct FinishDangerButtonStyle: ButtonStyle {
    let height: CGFloat
    let text: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        configuration.label
            .font(IronroadStyle.gameFont(size: text))
            .foregroundStyle(TrainPalette.danger)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background { shape.fill(Color(hex: 0x2B1712)).overlay { shape.strokeBorder(Color(hex: 0x7A3226)) } }
            .brightness(configuration.isPressed ? 0.08 : 0)
            .contentShape(shape)
    }
}

/// The two of the iPhone's Discard question, as the Watch's question has them.
struct FinishQuestionButtonStyle: ButtonStyle {
    let isDanger: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        let colours = isDanger ? IronroadStyle.dangerButton : IronroadStyle.plainButton
        configuration.label
            .font(IronroadStyle.gameFont(size: 24))
            .foregroundStyle(Color(hex: colours.words))
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: 60)
            .background {
                shape.fill(LinearGradient(colors: [Color(hex: colours.top), Color(hex: colours.foot)],
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        Color(hex: isDanger ? 0xB0553F : 0x8B6A35).opacity(isDanger ? 0.53 : 0.4).frame(height: 1).padding(.top, 1).padding(.horizontal, 6)
                    }
                    .overlay { shape.strokeBorder(Color(hex: colours.edge)) }
                    .shadow(color: .black.opacity(0.73), radius: 2.5, y: 2)
            }
            .brightness(configuration.isPressed ? 0.08 : 0)
            .contentShape(shape)
    }
}

extension TrainPalette {
    static let danger = Color(hex: 0xFF8A73)
}
