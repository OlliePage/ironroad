import IronroadCore
import SwiftUI

/// Count the same sets the server will judge. Only its receipt can say who won.
struct SmithWorkoutProgress: View {
    enum Mode { case sets, rest, finish }
    @Environment(\.smithRoute) private var route
    let workout: LiveWorkout
    let mode: Mode

    var body: some View {
        if let route, route.wager.routineID == workout.routineID,
           let accepted = route.wager.acceptedAt, workout.startedAt >= accepted {
            let wager = route.wager
            if wager.state == .accepted, wager.countdown(at: route.now) != nil {
                let submission = workout.submission(finishedAt: workout.finishedAt ?? route.now, keepBoth: false)
                let hits = submission.map { SmithRules.matched(wager.targets, in: $0) } ?? 0
                let count = "\(min(hits, wager.required))/\(wager.required)"
                if mode == .rest {
                    line(count)
                } else if mode == .sets, let current = workout.current, let block = workout.block(current.block),
                          let target = wager.targets.first(where: { $0.templateID == block.templateID }) {
                    line("\(count) · \(target.target) reps in \(target.sets) sets at \(KilogramCopy.liftedKilograms(target.weightKilograms))")
                } else {
                    line("\(count) targets for \(wager.gold.name)")
                }
            } else if mode == .finish, wager.workoutID == LoggedWorkouts.workoutID(for: workout.id.uuidString.lowercased()),
                      wager.state == .won || wager.state == .lost {
                line(wager.state == .won ? "\(wager.gold.name) won" : "\(wager.silver.name) lost")
            }
        }
    }

    private func line(_ text: String) -> some View {
        HStack(spacing: 5) {
            Image("SmithCoin").resizable().scaledToFit().frame(width: 25, height: 25)
            IronroadStyle.numberText(text, size: 19)
                .foregroundStyle(Color(hex: 0xE0C18B)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(TrainPalette.pill, in: Capsule())
        .accessibilityIdentifier("smith.workout")
    }
}

/// The workout while its sets are logged: what it has paid, the exercise in
/// hand, and what is still to come. One tap on a count logs a set, and the next
/// one stands ready in its place.
struct LiveWorkoutScreen: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let workout: LiveWorkout
    let isInFront: Bool
    let isPad: Bool
    let contentPadding: CGFloat

    /// The last set whose plate has met the total, and the last that is wholly still.
    @State private var landed: UUID?
    @State private var settled: UUID?
    /// How much of the sets an iPad's on-screen keyboard covers.
    @State private var keyboardRoom: CGFloat = 0
    /// How high the place for the sets is.
    @State private var setsHeight: CGFloat = 0
    @State private var showingGear = false
    @State private var checkedOffer: UUID?
    @State private var expiredOffer: String?
    @Environment(\.workoutMoment) private var moment
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @Environment(\.celebrationFeedback) private var feedback

    private var page: LiveWorkoutPresentation { LiveWorkoutPresentation(workout: workout, reading: store.reading, road: store.road) }
    private var hit: LiveWorkoutStore.Hit? { store.hit.flatMap { $0.id == settled ? nil : $0 } }
    private var hasLanded: Bool { moment.map { $0 >= SetHitMotion.landing } ?? (store.hit?.id == landed) }
    private var inHand: LiveWorkout.Block? { workout.inHand.flatMap(workout.block) }
    /// One with nothing in it yet is not done.
    private var isAllDone: Bool { workout.current == nil && workout.correcting == nil && !workout.blocks.isEmpty }
    private var showsRoad: Bool { place.showsRoad(workout) }
    /// A road of either kind covers the sets.
    private var isUnderRoad: Bool { showsRoad || !isPad && roadClock != nil }

    /// Show the offer on the active workout before the first set, including a warm-up.
    private var offerID: UUID? {
        if isInFront, scenePhase == .active, !isUnderRoad, place.panel == nil, workout.hold == nil,
           workout.routineID != nil, workout.planID == nil,
           workout.rookWagerID == nil, !store.rookUncertain, workout.current?.block == workout.inHand,
           workout.rookWagerInvitation != nil, store.rookWagersEnabled {
            return workout.id
        }
        return nil
    }

    private var wager: RookWager? {
        guard let id = offerID, let quote = store.rookQuote, quote.state == .offered,
              quote.id != expiredOffer, store.rookQuoteDeadline(quote) > store.now,
              quote.workoutID == id.uuidString.lowercased(), workout.canBindRookWager(quote),
              quote.validTerms != nil
        else { return nil }
        return quote
    }
    /// The clock of a run or a walk that is open on its moving road.
    /// None while a finished exercise is open again: its sets are what the player asked to see.
    private var roadClock: LiveWorkout.DistanceClock? {
        workout.distanceClock.flatMap { page.setRoad == nil || place.isShrunk($0) || workout.reopened != nil ? nil : $0 }
    }

    /// Begin preparing as the road opens. Never delay its first frame.
    private var pendingLine: RookAside? {
        guard isInFront, showsRoad, let rest = workout.rest,
              rest.endsAt.timeIntervalSince(rest.startedAt) >= RestRoad.shortestRestWithLine,
              workout.restLine?.kind != .note, place.dialogue.current?.row == rest.after else { return nil }
        return place.dialogue.current
    }

    private var workoutLog: some View {
        VStack(spacing: 0) {
            // On iPad the page's own title says both, and any tab shrinks it.
            if !isPad, let list = openList {
                exerciseList(list)
            } else {
            if !isPad { header }
            SmithWorkoutProgress(workout: workout, mode: .sets)
            GeometryReader { proxy in
                let (layout, sizes) = workoutLayout(proxy.size)
                HStack(alignment: .top, spacing: layout.work.minX - (layout.exercises?.maxX ?? 0)) {
                    if let list = layout.exercises { exercises(isUpright: list.width < 300).frame(width: list.width) }
                    if isPad, let list = openList {
                        exerciseList(list)
                    } else if isPad, let hold = workout.hold {
                        holding(hold, width: layout.work.width)
                    } else if isPad, let clock = roadClock, let road = page.setRoad {
                        SetRoadScreen(store: store, place: place, page: page, clock: clock, road: road, isPad: true, sizes: sizes) {}
                    } else {
                        work(sizes, showsHead: layout.exercises == nil)
                    }
                }
                .background {
                    if sizes.rookColumn > 0 {
                        LinearGradient(colors: [Color(hex: 0x1D1B15), Color(hex: 0x12160F)],
                                       startPoint: .top, endPoint: .bottom)
                            .padding(.horizontal, -contentPadding)
                    }
                }
            }
            .padding(.horizontal, isPad ? contentPadding : 6)
            }
            DraftProblemNotice(store: store).padding(.horizontal, 16).padding(.vertical, 8)
            foot
        }
    }

    var body: some View {
        Group {
            if !isPad, let quote = wager {
                RookMatchStrip(showGear: { showingGear = true }, store: store, workout: workout, text: 20, quote: quote,
                               checking: false, phonePage: page)
            } else {
                workoutLog
            }
        }
        .contentShape(Rectangle())
        // Only what is not itself a button closes the panel, so the strip goes on logging.
        .onTapGesture { place.panel = nil }
        .overlayPreferenceValue(HitPlaceKey.self) { places in plate(places) }
        // The road fades in over the sets, and only then are they gone.
        .opacity(isUnderRoad ? 0 : 1)
        .animation(isUnderRoad ? .linear(duration: 0.01).delay(TrainPlace.roadFadeTime) : nil, value: isUnderRoad)
        .overlay { recordPopUp }
        .overlay { road }
        .overlay { holdScreen }
        .overlay { setRoadScreen }
        .inFrameDetail(item: Binding(
            get: { showingGear ? workout.rivalMatch : nil },
            set: { showingGear = $0 != nil }
        ), identifier: "train.rival.details", title: { $0.name + "  ·  Gear wager" }) { _ in
            if let profile = store.rivalProfile {
                ScrollView {
                    GearStakeForm(profile: profile, workoutID: workout.id) { terms in
                        let confirmed = await store.lockGear(terms)
                        if confirmed || store.rookUncertain { showingGear = false }
                        return confirmed
                    }
                    .id(workout.id)
                    .padding(20)
                    .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.cream)
                }
            }
        }
        .overlayPreferenceValue(PanelAnchorKey.self) { anchors in panels(anchors) }
        .disabled(store.rookDeciding || store.rookUncertain)
        .overlay {
            // An acceptance can still be in flight after relaunch or opt-out.
            if store.rookDeciding || store.rookUncertain {
                RookDecisionStatus(store: store)
            }
        }
        // Shrunk, it is still there to come back to, so it must not be found as open.
        .containerIdentifier(isInFront ? "train.workout" : "train.workout.shrunk")
        .onChange(of: workout, initial: true) {
            place.dialogue.follow(workout, profile: store.rivalProfile)
        }
        .task(id: pendingLine) { await place.dialogue.prepare(pendingLine) }
        .task(id: store.hit?.id) { await followHit() }
        .task(id: RoadTurn(workout: workout, isBlocked: isRoadBlocked, waits: store.roadWaitsUntil, isPad: isPad)) { await followRest() }
        .task(id: restEnd) { await goOnWhenRestEnds() }
        .task(id: workout.hold) { await followHold() }
        .task(id: workout.unpriced) { await priceNew() }
        .task(id: offerID) {
            guard let id = offerID, checkedOffer != id else { return }
            await store.requestRookQuote(for: id)
            if !Task.isCancelled { checkedOffer = id }
        }
        .task(id: wager) {
            guard let quote = wager else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, store.rookQuoteDeadline(quote).timeIntervalSince(store.now))))
                expiredOffer = quote.id
            } catch { /* The offer has already left the screen. */ }
        }
        .onChange(of: isInFront && scenePhase == .active, initial: true) { _, isLooking in
            // A phone on the bench must not go dark between two sets.
            UIApplication.shared.isIdleTimerDisabled = isLooking
            if !isLooking, moment == nil { store.endAnnouncements() }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: - What happens by itself

    private func followHit() async {
        guard moment == nil, let hit = store.hit, hit.id != settled else { return }
        do {
            try await Task.sleep(for: .seconds(hit.gain != 0 ? SetHitMotion.landing : 0))
            withAnimation(.easeInOut(duration: SetHitMotion.roadTime)) { landed = hit.id }
            try await Task.sleep(for: .seconds(SetHitMotion.end - (hit.gain != 0 ? SetHitMotion.landing : 0)))
            settled = hit.id
        } catch {
            // Another set was logged, and that one is followed instead.
        }
    }

    /// Nothing opens over a panel, nor over a finished exercise the player has open again, nor over an Undo.
    private var isRoadBlocked: Bool { place.panel != nil || isKeptToSets }
    private var isKeptToSets: Bool {
        // After a warm-up the rest road can log the first working set directly.
        // Leave the invitation in view before that tap would opt out.
        workout.reopened != nil || store.removed != nil
            || (!isPad && workout.rookInvitation(at: workout.current) != nil)
    }

    /// What the road opens or closes by, but for the time.
    private struct RoadTurn: Equatable {
        let rest: LiveWorkout.Rest?, face: RestFace?, isBlocked: Bool, waits: Date?, isPad: Bool

        init(workout: LiveWorkout, isBlocked: Bool, waits: Date?, isPad: Bool) {
            (rest, face, self.isBlocked, self.waits, self.isPad) = (workout.rest, workout.restFace, isBlocked, waits, isPad)
        }
    }

    /// At once, and then at each moment of the rest that can change it.
    private func followRest() async {
        func follow() {
            let waits = store.roadWaitsUntil.map { $0 > store.now } ?? false
            place.followRest(workout, now: store.now, isPad: isPad, isBlocked: waits || isKeptToSets)
        }
        follow()
        guard moment == nil, let rest = workout.rest else { return }
        let turns = [rest.startedAt.addingTimeInterval(RestRoad.secondsBeforeOpening), store.roadWaitsUntil, rest.endsAt,
                     rest.endsAt.addingTimeInterval(RestRoad.secondsReady)].compactMap(\.self).sorted()
        for turn in turns {
            let left = turn.timeIntervalSince(store.now)
            guard left > 0 else { continue }
            do { try await Task.sleep(for: .seconds(left + 0.02)) } catch { return }
            follow()
        }
    }

    /// Only while the exercise just finished waits for the player to go on. One
    /// the player opened again stays until they leave it.
    private var restEnd: Date? { workout.next == nil || workout.reopened != nil ? nil : workout.rest?.endsAt }

    /// The next exercise opens on its button, or by itself as the rest ends. A
    /// finished one opened after that, to put a set right, stays open, and so
    /// does the exercise a panel is open over.
    private func goOnWhenRestEnds() async {
        guard moment == nil, let left = restEnd?.timeIntervalSince(store.now), left > 0 else { return }
        do { try await Task.sleep(for: .seconds(left)) } catch { return }
        if place.panel == nil { goOn() }
    }

    /// At its target a hold logs itself. The celebration is for a ring the
    /// player saw close, and not for one that closed while the app was away.
    private func followHold() async {
        guard let hold = workout.hold else { return }
        while store.workout?.hold == hold {
            let left = hold.endsAt.timeIntervalSince(store.now)
            guard left > 0 else {
                store.settleHold()
                if isInFront, left > -1 { feedback.celebrate(.small) }
                return
            }
            do { try await Task.sleep(for: .seconds(min(1, left) + 0.005)) } catch { return }
        }
    }

    private func goOn() {
        guard let next = store.workout?.next else { return }
        store.change { $0.bringForward(next) }
    }

    /// `FinishWorkoutScreen` takes this page's place.
    private func finish() {
        place.panel = nil
        Task { await store.beginFinish() }
    }

    // MARK: - The page

    private var header: some View {
        WorkoutHeader(workout: workout, isTitleBetween: true, shrink: { place.isWorkoutOpen = false }) {
            Button(action: finish) {
                Text(WorkoutLogCopy.finish)
                    .font(IronroadStyle.gameFont(size: 26))
                    .foregroundStyle(IronroadStyle.figure)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            // With every set done the card has the one FINISH. The name stays where it was.
            .accessibilityIdentifier(isAllDone ? "train.finish.away" : "train.finish")
            .opacity(isAllDone ? 0 : 1)
            .allowsHitTesting(!isAllDone)
        }
    }

    /// Keep the player's log at least 396 points wide, even in a resized window.
    /// Use the upright exercise list to make space before narrowing the set controls.
    private func workoutLayout(_ size: CGSize) -> (TrainPageLayout, SetTableSizes) {
        let comparing = inHand.map { block in
            block.rows.contains { workout.rookLift(.init(block: block.id, row: $0.id)) != nil }
        } == true
        if isPad, comparing, store.rookScore != nil, size.width >= 940 {
            let layout = TrainPageLayout.make(size: size, widestList: 250)
            let available = layout.work.width - 10
            let rival = min(336, (available * 0.42).rounded(.down), available - 396)
            let sizes = SetTableSizes.make(isPad: true, columns: layout.columns, work: available - rival)
            return (layout, sizes.withRookColumn(width: rival))
        }
        let layout = TrainPageLayout.make(size: size)
        let sizes = SetTableSizes.make(isPad: isPad, columns: layout.columns, work: layout.work.width)
        return (layout, comparing ? sizes.withRook() : sizes)
    }

    private func heads(_ block: LiveWorkout.Block, sizes: SetTableSizes) -> some View {
        HStack(spacing: 10) {
            SetTableHeads(heads: page.heads(block), sizes: sizes, store: store, workout: workout)
            if sizes.rookColumn > 0 {
                PadRookHeads(size: sizes.headText).frame(width: sizes.rookColumn)
            }
        }
    }

    private func work(_ sizes: SetTableSizes, showsHead: Bool) -> some View {
        let page = page, inset = isPad ? sizes.inset : 10
        let quote = wager
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                if sizes.rookColumn > 0, let score = store.rookScore, let block = inHand {
                    let end = score.sharedXPEnd(workout: workout, road: store.road)
                    PadMatchTitle(exercise: page.name(block), score: score, sharedXPEnd: end, workout: workout,
                                  road: store.road, sizes: sizes)
                        .padding(.horizontal, inset)
                    PadRookHeader(store: store, score: score, sharedXPEnd: end, exercise: page.name(block))
                        .frame(width: sizes.rookColumn)
                } else {
                    WorkoutTotals(workout: workout, road: store.road, hit: hit, hasLanded: hasLanded, sizes: sizes)
                        .padding(.horizontal, inset)
                        .padding(.top, isPad ? 0 : 6)
                        // Its rings stand taller than its line.
                        .padding(.bottom, sizes.marker / 2)
                }
            }
            // Keep the choice and the column headings still as the sets scroll.
            VStack(spacing: 0) {
                if let block = inHand {
                    if showsHead { name(block, page: page, sizes: sizes).padding(.horizontal, inset) }
                    // The last set can end the workout without another rest.
                    // Keep the ending in the log, clear of Finish and Undo.
                    if let aside = place.dialogue.current, aside.isPayoff, workout.rest == nil,
                       aside.workoutID == workout.id, aside.row.block == block.id,
                       workout.newestLogged == aside.row, workout.restLine?.kind != .note,
                       place.panel == nil, workout.reopened == nil, store.removed == nil {
                        RookSpeechBox(name: workout.rookName, line: place.dialogue.words(for: aside), mood: aside.mood)
                            .frame(maxWidth: 520)
                            .padding(.horizontal, 8).padding(.bottom, 6)
                    } else if place.panel == nil, sizes.rookColumn == 0, !sizes.inlineRook {
                        RookMatchStrip(showGear: { showingGear = true }, store: store, workout: workout, text: sizes.headText, quote: quote,
                                       checking: offerID != nil && checkedOffer != workout.id)
                            .padding(.horizontal, isPad ? inset : 2)
                    }
                    if quote == nil, note(block) == nil { heads(block, sizes: sizes) }
                }
            }
            .padding(.top, max(0, sizes.roadGaps.below - sizes.marker / 2 + sizes.road / 2))
            if quote == nil { setLog(sizes, page: page, showsHead: showsHead, inset: inset) }
        }
        .background(alignment: .trailing) {
            if sizes.rookColumn > 0 {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(hex: 0x231A22))
                    .strokeBorder(Color(hex: 0x78566B), lineWidth: 1.5)
                    .frame(width: sizes.rookColumn)
            }
        }
        .padKeyboardRoom($keyboardRoom)
    }

    private func setLog(_ sizes: SetTableSizes, page: LiveWorkoutPresentation, showsHead: Bool, inset: CGFloat) -> some View {
        // Beside the list there is nothing over the sets to scroll away.
        let fitted = showsHead ? sizes : logSizes(sizes)
        return VStack(spacing: 0) {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 0).id(Self.topID)
                        if let block = inHand {
                            if let note = note(block) {
                                // The heads belong next to the sets, and a long note must be able to leave the page.
                                IronroadStyle.wordsText(note, size: sizes.rest)
                                    .font(IronroadStyle.gameFont(size: sizes.rest))
                                    .foregroundStyle(IronroadStyle.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, inset)
                                    .padding(.trailing, sizes.rookSpace)
                                    .padding(.bottom, 8)
                                heads(block, sizes: sizes)
                            }
                            LiveSetTable(store: store, place: place, page: page, block: block, hit: hit, sizes: fitted, finish: finish)
                        }
                        if showsHead { others(page, inset: inset) }
                    }
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.hidden)
                // Opened again, or come to its end, it stands where it was left.
                .onAppear { reader.scrollTo(shownID) }
                .onChange(of: workout.current) { show(reader, sizes, in: setsHeight) }
                .onChange(of: workout.correcting) { show(reader, sizes, in: setsHeight) }
                .onChange(of: place.panel) { _, panel in if panel != nil { show(reader, sizes, in: setsHeight) } }
                // A window that turns, or a keyboard, takes room from the sets.
                .onGeometryChange(for: CGFloat.self, of: \.size.height) {
                    let shrinking = $0 < setsHeight
                    setsHeight = $0
                    if place.panel != nil || (shrinking && sizes.rookColumn > 0 && workout.next != nil) {
                        show(reader, sizes, in: $0)
                    }
                }
                .onChange(of: fitted.row) {
                    // A note or a wrapped next lift can exceed the space reserved
                    // for a paired log. Keep the action visible when that happens.
                    let flexible = sizes.rookColumn > 0 && (workout.next != nil || inHand.flatMap(note) != nil)
                    if fitted.row < sizes.row && !flexible {
                        reader.scrollTo(Self.topID, anchor: .top)
                    } else {
                        reader.scrollTo(shownID, anchor: anchor(sizes, in: setsHeight))
                    }
                }
                .onChange(of: workout.inHand) { reader.scrollTo(Self.topID, anchor: .top) }
            }
            .overlay(alignment: .bottom) { setRemoved.padding(.horizontal, 10).padding(.bottom, 10) }
            // The iPad's shell stands still under a keyboard, so the sets make way themselves.
            .padding(.bottom, isPad ? keyboardRoom : 0)
            if isPad, showsHead, !isAllDone {
                HStack(spacing: 8) {
                    swapButton(inHand, height: 64)
                    finishButton(height: 64)
                }
                .padding(.vertical, 10)
            }
        }
    }

    /// A set that was done has just been taken out, and here is the way back,
    /// in the strip a routine's own Undo has.
    private var setRemoved: some View {
        NoticeStrip(notice: store.removed.map { removed in
            .init(id: removed.set.set.id, words: WorkoutLogCopy.setRemoved, undo: { store.putBackSet() },
                  identifier: "train.set.removed", undoIdentifier: "train.set.put-back")
        })
    }

    private func logSizes(_ sizes: SetTableSizes) -> SetTableSizes {
        guard let block = inHand else { return sizes }
        let rows = page.rows(block)
        if let index = rows.firstIndex(where: { $0.state == .current }) {
            return sizes.fitting(finished: index, in: setsHeight)
        }
        // Between lifts the active row belongs to the next block.
        guard sizes.rookColumn > 0, workout.next != nil else { return sizes }
        return sizes.fitting(finished: rows.count, in: setsHeight, showingNext: true)
    }

    private static let topID = "train.top", afterNextID = "train.after-next"

    /// What has to be in view: the set in hand, or the exercise that comes next.
    /// The one after that is under its card, and with both there the card is whole.
    private var shownID: String {
        isPad || workout.next == nil || page.toDo.isEmpty ? LiveSetTable.currentID : Self.afterNextID
    }

    /// Only as far as it takes to have that in view.
    private func show(_ reader: ScrollViewProxy, _ sizes: SetTableSizes, in height: CGFloat) {
        guard moment == nil else { return }
        withAnimation(.easeOut(duration: 0.2)) { reader.scrollTo(shownID, anchor: anchor(sizes, in: height)) }
    }

    /// Over an iPad's keyboard there may be no room for the whole of the set.
    /// Then what is being typed is whole, and the foot of what is under it is not.
    private func anchor(_ sizes: SetTableSizes, in height: CGFloat) -> UnitPoint? {
        guard isPad, height < sizes.panel else { return nil }
        return switch place.panel {
        case .entry: .top
        case .weight: sizes.typingWeight(in: height)
        default: nil
        }
    }

    private func note(_ block: LiveWorkout.Block) -> String? { block.notes.flatMap { $0.isEmpty ? nil : $0 } }

    private func name(_ block: LiveWorkout.Block, page: LiveWorkoutPresentation, sizes: SetTableSizes) -> some View {
        HStack(spacing: 12) {
            TrainExerciseArt(templateID: block.templateID).frame(width: sizes.picture, height: sizes.picture)
            ViewThatFits(in: .horizontal) {
                nameWords(block, page: page, sizes: sizes, isWrapped: false)
                nameWords(block, page: page, sizes: sizes, isWrapped: true)
            }
            Spacer(minLength: 0)
            // Without it a name wraps as it would beside it. The stack holds the room: a frame round nothing is nothing.
            if !isPad { ZStack { swapButton(block, height: 40, width: 66, text: 20) }.frame(minWidth: 66) }
        }
        .frame(minHeight: sizes.picture)
        .padding(.bottom, sizes.inlineRook && !isPad ? 2 : 8)
    }

    /// A name of two lines stands closer than the face's own line height, and
    /// its rest a little under it.
    private func nameWords(_ block: LiveWorkout.Block, page: LiveWorkoutPresentation, sizes: SetTableSizes, isWrapped: Bool) -> some View {
        VStack(alignment: .leading, spacing: isWrapped ? 5 : 0) {
            IronroadStyle.wordsText(page.name(block), size: sizes.name)
                .modifier(CloseLines(height: isWrapped ? sizes.name - 4 : nil))
                .foregroundStyle(IronroadStyle.cream)
                .accessibilityIdentifier("train.exercise.name")
            if block.restSeconds > 0 {
                IronroadStyle.wordsText(WorkoutLogCopy.rest(WorkoutLogCopy.clock(Double(block.restSeconds))), size: sizes.rest)
                    .foregroundStyle(IronroadStyle.muted)
            }
        }
        .fixedSize(horizontal: !isWrapped, vertical: true)
        // The picture stands beside the words, not beside the room under them.
        .alignmentGuide(VerticalAlignment.center) { $0.height / 2 }
        .padding(.bottom, isWrapped ? 5 : 0)
    }

    /// Below the sets, where there is no room for a list beside them.
    @ViewBuilder
    private func others(_ page: LiveWorkoutPresentation, inset: CGFloat) -> some View {
        if isPad {
            VStack(spacing: 8) {
                PadWorkoutList(page: page, arrangement: .pairs, isUpright: false, open: open)
                addButton
            }
        } else {
            VStack(spacing: 0) {
                if workout.next == nil, !(page.toDo + page.finished).isEmpty { TrainPalette.line.frame(height: 1).padding(.bottom, 4) }
                ForEach(page.toDo) { block in
                    Button { open(block.id) } label: { other(block, page: page) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("train.exercise")
                        // The clock's line may touch the foot of it, where nothing is drawn.
                        .background(alignment: .top) {
                            if block.id == page.toDo.first?.id { Color.clear.frame(height: 70).id(Self.afterNextID) }
                        }
                }
                ForEach(page.finished) { block in
                    Button { open(block.id) } label: { finished(block, page: page) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("train.exercise.finished")
                }
                addButton.padding(.top, 8)
            }
            .padding(.horizontal, inset)
        }
    }

    private func other(_ block: LiveWorkout.Block, page: LiveWorkoutPresentation) -> some View {
        HStack(spacing: 12) {
            TrainExerciseArt(templateID: block.templateID).frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 0) {
                IronroadStyle.wordsText(page.name(block), size: 26)
                    .foregroundStyle(IronroadStyle.cream)
                IronroadStyle.wordsText(page.facts(block), size: 17)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let xp = page.toCome(block) {
                IronroadStyle.numberText(xp, size: 20)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(TrainPalette.heads)
                    .fixedSize()
            }
        }
        .frame(minHeight: 72)
        .contentShape(Rectangle())
    }

    /// Done, as a set is: green to the edges of the sets, with what it paid and
    /// a tick. A long name makes it taller.
    private func finished(_ block: LiveWorkout.Block, page: LiveWorkoutPresentation) -> some View {
        HStack(spacing: 12) {
            TrainExerciseArt(templateID: block.templateID).frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 0) {
                IronroadStyle.wordsText(page.name(block), size: 26)
                    .foregroundStyle(IronroadStyle.cream)
                Text(WorkoutLogCopy.finished)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if let xp = page.paidOrToCome(block) {
                    IronroadStyle.numberText(xp, size: 26)
                        .font(IronroadStyle.gameFont(size: 26))
                        .foregroundStyle(IronroadStyle.figure)
                } else {
                    Text(WorkoutLogCopy.xpWaiting)
                        .font(IronroadStyle.gameFont(size: 17))
                        .foregroundStyle(TrainPalette.loggedLast)
                }
                TrainCheck().stroke(TrainPalette.good, lineWidth: 3).padding(2).frame(width: 20, height: 16)
            }
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 64)
        .background(TrainPalette.logged)
        .contentShape(Rectangle())
        .padding(.horizontal, -10)
        .padding(.top, 4)
    }

    /// iPad: every exercise down the left, with Finish beneath.
    private func exercises(isUpright: Bool) -> some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: 8) {
                    PadWorkoutList(page: page, arrangement: .column, isUpright: isUpright, open: open)
                    addButton
                }
            }
            .scrollIndicators(.hidden)
            if isPad, let id = workout.rookWagerID {
                PadRookWager(id: id, quote: workout.rookAgreement ?? store.rookQuote)
            }
            if !isAllDone {
                HStack(spacing: 12) {
                    swapButton(inHand, height: 76, width: isUpright ? nil : 154)
                    finishButton(height: 76, width: isUpright ? nil : 154)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private func finishButton(height: CGFloat, width: CGFloat? = nil) -> some View {
        Button(WorkoutLogCopy.finish, action: finish)
            .buttonStyle(TrainQuietButtonStyle(width: width, height: height, text: 26, colour: IronroadStyle.figure))
            .accessibilityIdentifier("train.finish")
    }

    private func open(_ block: UUID) {
        place.panel = nil
        store.change { $0.bringForward(block) }
    }

    // MARK: - Along the foot

    /// On iPhone the weight and the typed figures take the rest clock's place.
    @ViewBuilder
    private var foot: some View {
        if !isPad, !showsRoad, roadClock == nil, footPanel != nil {
            typing
        } else if let rest = workout.rest {
            RestClockBar(rest: rest, length: workout.restLength ?? 0, isPad: isPad, isNarrow: isPad && contentPadding < 20,
                         notice: store.saysAlertsAreOff ? WorkoutLogCopy.alertsOff(on: DeviceWords.kind) : nil,
                         openRoad: { place.openRoad(store, isPad: isPad) }) { seconds in
                // Below nought it is over, and what waited for it goes on.
                store.moveRest(by: seconds)
            }
            .background(alignment: .top) { footGround() }
        } else if isPad, let hold = workout.hold {
            workFoot { width in HoldButtons(store: store, hold: hold, sizes: Self.holdSizes(width)) }
        } else if isPad, let clock = roadClock {
            workFoot { _ in
                Button(WorkoutLogCopy.done) {
                    place.panel = nil
                    store.logDistance(clock.row)
                }
                .buttonStyle(TrainStartButtonStyle(height: 76, text: 34))
                .modifier(TapsOnceStill())
                .accessibilityIdentifier("train.done")
            }
        } else if isPad, !isAllDone {
            // Its place is kept between rests, or Finish would jump at every set.
            footGround().frame(height: RestClockBar.padHeight)
        }
    }

    @ViewBuilder
    private var typing: some View {
        if let panel = footPanel {
            panel
                .frame(height: WeightPanel.footHeight(footBarScale, isTyping: isTypingWeight), alignment: .top)
                .background(alignment: .top) { footGround(line: TrainPalette.quietEdge) }
                .transition(.move(edge: .bottom))
        }
    }

    /// iPhone: the road over the sets. The iPad's has the whole window (`LiveWorkoutHost`).
    private var road: some View {
        ZStack {
            if !isPad, showsRoad, let rest = workout.rest {
                GeometryReader { proxy in
                    RestRoadScreen(store: store, place: place, workout: workout, rest: rest, insets: proxy.safeAreaInsets) { typing }
                        .ignoresSafeArea()
                }
                .transition(.opacity)
            }
        }
        .animation(TrainPlace.roadFade(showsRoad), value: showsRoad)
    }

    /// iPhone: a run or a walk has the whole screen while its clock runs.
    private var setRoadScreen: some View {
        ZStack {
            if !isPad, let clock = roadClock, let road = page.setRoad {
                GeometryReader { proxy in
                    SetRoadScreen(store: store, place: place, page: page, clock: clock, road: road, isPad: false, sizes: .phone,
                                  insets: proxy.safeAreaInsets) { typing }
                        .ignoresSafeArea()
                }
                .transition(.opacity)
            }
        }
        .animation(TrainPlace.roadFade(roadClock != nil), value: roadClock != nil)
    }

    // MARK: - A hold going on

    /// iPhone: the hold has the whole screen, whether it began on the sets or on the road.
    private var holdScreen: some View {
        ZStack {
            if !isPad, let hold = workout.hold {
                GeometryReader { proxy in
                    HoldScreen(store: store, page: page, hold: hold, insets: proxy.safeAreaInsets).ignoresSafeArea()
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: workout.hold == nil)
    }

    private static func holdSizes(_ width: CGFloat) -> HoldSizes { width < 480 ? .phone : .pad }

    /// iPad: in the place of the sets, with the exercises still beside it.
    private func holding(_ hold: HoldClock, width: CGFloat) -> some View {
        let sizes = Self.holdSizes(width)
        return HoldFace(store: store, page: page, hold: hold, sizes: sizes)
            .padding(.top, -4)
            .background { HoldLight(sizes: sizes, edge: TrainPalette.holdLight.opacity(0)) }
            .containerIdentifier("train.hold")
    }

    /// iPad: buttons along the foot, where the rest's clock comes when they are done with.
    private func workFoot(@ViewBuilder _ buttons: @escaping (CGFloat) -> some View) -> some View {
        GeometryReader { proxy in
            let layout = TrainPageLayout.make(size: CGSize(width: proxy.size.width - 2 * contentPadding, height: proxy.size.height))
            buttons(layout.work.width)
                .frame(width: layout.work.width)
                .padding(.leading, contentPadding + layout.work.minX)
                .padding(.top, 14)
        }
        .frame(height: RestClockBar.padHeight)
        .background(alignment: .top) { footGround() }
    }

    private func footGround(line: Color = TrainPalette.edge) -> some View {
        UnevenRoundedRectangle(bottomLeadingRadius: isPad ? 10 : 0, bottomTrailingRadius: isPad ? 10 : 0)
            .fill(TrainPalette.foot)
            .overlay(alignment: .top) { line.frame(height: isPad ? 0 : 1) }
            .ignoresSafeArea(edges: isPad ? [] : .bottom)
    }

    private var footPanel: AnyView? {
        switch place.panel {
        case .weight, .entry: panelContent(isCard: false, barScale: footBarScale)
        default: nil
        }
    }

    // MARK: - Panels

    /// What goes on the bar at the weight in the open panel. Nil where no bar is drawn.
    private var barLoad: PlateRule.Load? {
        guard case .weight(let row)? = place.panel, let block = workout.block(row.block) else { return nil }
        return page.barLoad(block, workout.row(row)?.set.weightKilograms)
    }
    /// Before it has a weight, too.
    private var hasBar: Bool { place.panel?.row.flatMap { workout.block($0.block) }.map { page.barLoad($0, 0) != nil } ?? false }
    private var drawsBar: Bool { barLoad.map { !$0.isLighterThanBar } ?? false }
    private var isTypingWeight: Bool { if case .weight? = place.panel { place.typed != nil } else { false } }
    /// The number keys take the bar's room, or they would push the set off the page.
    private var footBarScale: CGFloat? { drawsBar && place.typed == nil ? 2 : nil }

    /// The weight, a typed distance or time, by what is open.
    private func panelContent(isCard: Bool, barScale: CGFloat? = nil) -> AnyView? {
        guard let panel = place.panel, let row = panel.row, let block = workout.block(row.block), let set = workout.row(row)?.set else {
            return nil
        }
        switch panel {
        case .weight:
            return AnyView(WeightPanel(kilograms: set.weightKilograms, kind: page.kind(block), mark: page.figures(block)?.mark, place: place,
                                       isCard: isCard, load: barLoad, barScale: barScale) { kilograms in
                let following = place.following ?? workout.following(row)
                place.following = following
                store.change { $0.setWeight(kilograms, row, following: following) }
            })
        case .entry(_, let field):
            return AnyView(TypedEntryPanel(field: field, set: set, place: place, isCard: isCard,
                                           keepDistance: { metres in store.change { $0.setDistance(metres, row) } },
                                           keepTime: { seconds in store.change { $0.setTime(seconds, row) } }))
        case .kind:
            let kinds = block.rows.map(\.set.kind)
            guard let index = block.rows.firstIndex(where: { $0.id == row.row }) else { return nil }
            return AnyView(SetKindPanel(kinds: kinds, index: index, isCard: isCard, choose: { kind in
                place.panel = nil
                store.change { $0.setKind(kind, row) }
            }, remove: {
                place.panel = nil
                store.removeSet(row)
            }))
        // The strip is in the set's own place.
        case .typedHold, .discard, .swap, .addExercises, .folders, .hevysVersion:
            return nil
        }
    }

    @ViewBuilder
    private func panels(_ anchors: PanelAnchors?) -> some View {
        if isPad {
            if let anchors, let panel = place.panel {
                GeometryReader { proxy in
                    let isWeight = if case .weight = panel { true } else { false }
                    let anchor = proxy[anchors.button], openSet = anchors.openSet.map { proxy[$0].maxY }
                    // Its place goes by the lift and not by the weight, or it would jump as the weight is stepped.
                    let card = !isWeight || !hasBar ? nil : WeightCardPlace(button: anchor.minY, openSet: openSet, foot: proxy.size.height - RestClockBar.padHeight,
                                                                            card: WeightPanel.cardSize(nil).height, isTyping: isTypingWeight, displayScale: displayScale)
                    let isUnder = card?.isUnder ?? false
                    // Under the set the room for the bar is kept, so that the buttons stay where they are.
                    let barScale = drawsBar || isUnder ? card?.barScale : nil
                    let isKind = if case .kind = panel { true } else { false }
                    let isEntry = if case .entry = panel { true } else { false }
                    if isKind {
                        Color.black.opacity(0.6).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { place.panel = nil }
                            .accessibilityIdentifier("train.panel.scrim")
                    }
                    if let content = panelContent(isCard: true, barScale: barScale) {
                        PadPanelCard(anchor: anchor, page: proxy.size,
                                     size: isKind ? SetKindPanel.cardSize : isEntry ? TypedEntryPanel.cardSize : WeightPanel.cardSize(barScale),
                                     side: isKind ? .beside : isUnder ? .under(openSet ?? 0) : .above) { content }
                    }
                }
            }
        } else {
            let isOpen = if case .kind = place.panel { true } else { false }
            ZStack(alignment: .bottom) {
                if isOpen {
                    Color.black.opacity(0.72 * (1 - (moment.map(SetHitMotion.below) ?? 0)))
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { place.panel = nil }
                        .accessibilityIdentifier("train.panel.scrim")
                        .transition(.opacity)
                    panelContent(isCard: false)
                        .frame(maxWidth: .infinity)
                        // Its last row may stand low: only the home line is beneath it.
                        .padding(.bottom, -10)
                        .background {
                            let shape = UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
                            shape.fill(IronroadStyle.phoneBronze)
                                .overlay { shape.fill(TrainPalette.foot).padding(.top, 2) }
                                .ignoresSafeArea(edges: .bottom)
                        }
                        .offset(y: 390 * (moment.map(SetHitMotion.below) ?? 0))
                        .transition(.move(edge: .bottom))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .animation(moment == nil ? .easeOut(duration: SetHitMotion.riseTime) : nil, value: isOpen)
        }
    }

    // MARK: - XP on its way

    @ViewBuilder
    private func plate(_ places: [HitPlace: Anchor<CGRect>]) -> some View {
        // A superset's partner is on the page already, so its panel stands where the row was.
        if let hit, let total = places[.total], let row = places[.row] ?? places[.panel] {
            GeometryReader { proxy in
                let from = proxy[row]
                HitPlate(hit: hit, row: places[.row] == nil ? CGRect(x: from.minX, y: from.minY, width: from.width, height: 42) : from,
                         total: proxy[total], sizes: plateSizes(proxy.size))
            }
            .allowsHitTesting(false)
        }
    }

    /// A record: over the title and Finish on iPhone, and beside the figures at
    /// the top of a wide iPad, over the sets' own column.
    @ViewBuilder
    private var recordPopUp: some View {
        if let record = store.announcements.first {
            GeometryReader { proxy in
                let (layout, _) = workoutLayout(CGSize(width: proxy.size.width - 2 * (isPad ? contentPadding : 6), height: proxy.size.height))
                let width = min(RecordPopUp.size.width, proxy.size.width - 24)
                let column = contentPadding + layout.work.minX - 10, middle = (proxy.size.width - width) / 2
                RecordPopUp(announcement: record, width: width) { store.announcementEnded(record.id) }
                    .id(record.id)
                    .offset(x: layout.columns == 1 ? middle : max(12, min(column, proxy.size.width - width - 12)),
                            y: isPad ? 38 - proxy.frame(in: .global).minY : -10)
            }
            .allowsHitTesting(false)
        }
    }

    private func plateSizes(_ size: CGSize) -> SetTableSizes {
        workoutLayout(CGSize(width: size.width - 2 * (isPad ? contentPadding : 6), height: size.height)).1
    }
}

private struct RookMatchStrip: View {
    @State private var line: RookLine?
    @State private var voiceWorkout: UUID?
    let showGear: () -> Void
    let store: LiveWorkoutStore
    let workout: LiveWorkout
    let text: CGFloat
    let quote: RookWager?
    let checking: Bool
    var phonePage: LiveWorkoutPresentation? = nil
    private let plum = Color(hex: 0xF1CBFA)
    var body: some View {
        if workout.current?.block == workout.inHand,
           let offer = (quote == nil ? workout.rookInvitation(at: workout.current) : workout.rookWagerInvitation) {
            Group {
                if quote != nil, voiceWorkout != workout.id {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let quote, let price = quote.validTerms {
                    let card = RookWagerCard(price: price, name: workout.rookName, rival: workout.rivalBody,
                                             sets: quote.sets.count, line: line, isPending: store.rookDeciding,
                                             accept: { answer(quote, accept: true) },
                                             decline: { answer(quote, accept: false) }, page: phonePage)
                    if phonePage != nil {
                        card
                    } else {
                        ScrollView {
                            card.padding(.vertical, 8).frame(maxWidth: .infinity)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                } else if checking {
                    HStack(spacing: 10) {
                        RookPortrait(size: 32)
                        Text("Checking the stakes…").font(IronroadStyle.gameFont(size: text + 3))
                            .foregroundStyle(plum)
                        ProgressView().tint(IronroadStyle.figure)
                    }
                    .frame(height: 48)
                } else {
                    invitation(offer)
                }
            }
            .task(id: workout.id) {
                line = store.rookInvitationLine(for: workout.id)
                voiceWorkout = workout.id
            }
        } else if let id = workout.rookWagerID, store.rookScore == nil, phonePage == nil {
            RookStakes(id: id, quote: workout.rookAgreement ?? store.rookQuote)
        } else if let score = store.rookScore {
            // A warm-up or a different exercise has no comparison column.
            RookScoreButton(store: store, workout: workout, score: score, text: text) {
                HStack(spacing: 6) {
                    RookPortrait(size: 22)
                    if workout.rookWagerID != nil {
                        Text("Est.").font(IronroadStyle.gameFont(size: text + 1))
                    }
                    IronroadStyle.numberText(WorkoutLogCopy.rookMargin(score, name: workout.rookName), size: text + 1)
                    TrainChevron().stroke(lineWidth: 1.5).frame(width: 10, height: 5)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(plum)
                .frame(height: 34)
            }
        }
    }

    private func answer(_ quote: RookWager, accept: Bool) {
        Task {
            guard store.rookQuote == quote, !store.rookDeciding, !store.rookUncertain else { return }
            await store.answerRookQuote(accept: accept)
        }
    }

    private func invitation(_ offer: RookInvitation) -> some View {
        let border = RoundedRectangle(cornerRadius: 11)
        let first = workout.rivalMatch?.isFirstSession == true
        return VStack(alignment: .leading, spacing: 12) {
            if first {
                HStack {
                    RookPortrait(size: 42)
                    Text("First session together · \(workout.rookName)")
                        .font(IronroadStyle.gameFont(size: text + 4)).foregroundStyle(plum)
                }
            } else if let line {
                RookConversation(line: line, rival: workout.rivalBody, pictureHeight: 160, name: workout.rookName)
            } else {
                HStack(spacing: 12) {
                    RookPortrait(size: text * 3.45)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(workout.rookName) wants to work in")
                            .font(IronroadStyle.gameFont(size: text + 7))
                            .foregroundStyle(plum)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Text("“\(WorkoutLogCopy.rookChallenge(offer))”")
                            .font(IronroadStyle.gameFont(size: text + 4))
                            .foregroundStyle(IronroadStyle.cream)
                            .lineLimit(2).minimumScaleFactor(0.8)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            // A warm-up is not a turn. The server still checks the exact invitation deadline.
            if !first, workout.planID == nil, workout.rivalMatch != nil, !workout.rookGearLocked, workout.rookWagerID == nil,
               store.now.timeIntervalSince(workout.startedAt) < 300,
               let wager = store.rivalProfile?.wager, wager.locked == nil, store.rivalClient != nil {
                Button("View gear wager", action: showGear)
                    .foregroundStyle(plum)
                    .font(IronroadStyle.gameFont(size: text + 2))
                    .accessibilityIdentifier("train.rival.match")
            }
            Text(first ? "Set your starting weights. No stakes or scores." : "Most match XP over \(WorkoutLogCopy.sets(offer.count)) wins.")
                .font(IronroadStyle.gameFont(size: text + 2))
                .foregroundStyle(IronroadStyle.figure)
            HStack(spacing: 10) {
                Button(WorkoutLogCopy.trainSolo) { store.change(isNews: false) { $0.trainSolo() } }
                    .buttonStyle(TrainQuietButtonStyle(height: 44, text: text + 6))
                    .frame(maxWidth: text * 7)
                    .accessibilityIdentifier("train.rook.solo")
                Button(first || workout.planID != nil ? "Train together" : "Take the challenge") { store.change(isNews: false) { $0.acceptRookMatch() } }
                    .buttonStyle(TrainStartButtonStyle(height: 44, text: text + 8))
                    .accessibilityIdentifier("train.rook.accept")
            }
            .lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(12)
        .background(Color(hex: 0x291D24), in: border)
        .overlay(border.strokeBorder(Color(hex: 0xB38969), lineWidth: 1.5))
        .padding(.vertical, 6)
    }
}

/// Open the score from the Rook column without moving the set under the player's thumb.
struct RookScoreButton<Label: View>: View {
    let store: LiveWorkoutStore
    let workout: LiveWorkout
    let score: RookScore
    let text: CGFloat
    @ViewBuilder let label: Label
    @State private var showsScore = false
    private let plum = Color(hex: 0xF1CBFA)

    var body: some View {
        Button { showsScore = true } label: {
            label.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.rook.score")
        .popover(isPresented: $showsScore) {
            VStack(spacing: 12) {
                let label = workout.rookWagerID == nil ? WorkoutLogCopy.matchXP : "Est. match XP"
                Text("\(label) · \(WorkoutLogCopy.sets(score.count, of: score.total))")
                    .foregroundStyle(IronroadStyle.muted)
                    .lineLimit(1).minimumScaleFactor(0.75)
                HStack {
                    Text("You")
                    Spacer()
                    IronroadStyle.numberText(XPFormat.whole(score.you), size: text + 4)
                        .foregroundStyle(IronroadStyle.figure)
                }
                HStack {
                    RookPortrait(size: 28)
                    Text(workout.rookName).foregroundStyle(plum)
                    Spacer()
                    IronroadStyle.numberText(XPFormat.whole(score.rook), size: text + 4)
                }
                IronroadStyle.numberText(WorkoutLogCopy.rookMargin(score, name: workout.rookName), size: text + 3)
                    .foregroundStyle(score.you > score.rook ? TrainPalette.good : plum)
                if let row = workout.current, row.block == workout.inHand, workout.correcting == nil,
                   let lift = workout.rookLift(row) {
                    Text("\(workout.rookName) · \(WorkoutLogCopy.rookSet(lift))")
                    if let reps = score.leadAt {
                        Text(WorkoutLogCopy.repsForLead(reps)).foregroundStyle(IronroadStyle.figure)
                    }
                }
                if let id = workout.rookWagerID {
                    RookStakes(id: id, quote: workout.rookAgreement ?? store.rookQuote)
                } else if workout.rookGearLocked {
                    Text("Gear wager accepted").foregroundStyle(plum)
                } else {
                    Button(WorkoutLogCopy.trainSolo) {
                        showsScore = false
                        store.change(isNews: false) { $0.trainSolo() }
                    }
                    .buttonStyle(TrainQuietButtonStyle(height: 44, text: text + 2))
                    .accessibilityIdentifier("train.rook")
                }
            }
            .font(IronroadStyle.gameFont(size: text + 4))
            .foregroundStyle(IronroadStyle.cream)
            .padding(16)
            .frame(width: 258)
            .presentationBackground(Color(hex: 0x291D24))
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// The house face has more room between two lines than the boards give them.
/// Lines brought closer stand at the foot of the room they had.
private struct CloseLines: ViewModifier {
    let height: CGFloat?

    func body(content: Content) -> some View {
        if #available(iOS 26, *), let height { content.lineHeight(.exact(points: height)).offset(y: -10) } else { content }
    }
}

/// iPhone: the way back to the app, the workout's name with how long it has
/// gone on, and what ends it.
struct WorkoutHeader<End: View>: View {
    let workout: LiveWorkout
    /// Halfway between what is drawn at either side, not between the places to tap.
    var isTitleBetween = false
    let shrink: () -> Void
    @ViewBuilder let end: End

    var body: some View {
        HStack(spacing: 10) {
            Button(action: shrink) {
                TrainChevron()
                    .stroke(IronroadStyle.cream, lineWidth: 2.5)
                    .frame(width: 16, height: 8)
                    .padding(.leading, 8)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.shrink")
            .padding(.trailing, isTitleBetween ? -18 : 0)
            Spacer(minLength: 0)
            IronroadStyle.wordsText(workout.title, size: 26)
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
            WorkoutClock(startedAt: workout.startedAt)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize()
            Spacer(minLength: 0)
            end
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 16)
    }
}

extension WorkoutPourServices {
    /// Keep the identity captured when the result was opened, including on replay.
    func withRook(files: LiveWorkoutFiles, scope: String) -> Self {
        var copy = self
        copy.rookLine = { summary in
            files.withVoice(scope: scope) { $0.afterForge(summary) } ?? nil
        }
        copy.rookReply = { reply, line in
            _ = files.withVoice(scope: scope) { $0.reply(reply, to: line) }
        }
        return copy
    }
}
