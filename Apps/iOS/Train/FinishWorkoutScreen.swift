import IronroadCore
import SwiftUI

/// The sizes the boards give the finish: `Save` on iPhone and `PadFinish`.
private struct FinishSizes {
    let size: CGFloat, total: CGFloat, totalLine: CGFloat, totalTop: CGFloat, noSets: CGFloat, caption: CGFloat, captionTop: CGFloat
    /// From the top of the page to the skills, whatever stands above them.
    let head: CGFloat
    let row: CGFloat, rowGap: CGFloat, icon: CGFloat, name: CGFloat, bar: CGFloat, light: CGFloat, barTop: CGFloat
    let save: CGFloat, saveText: CGFloat, keep: CGFloat, keepText: CGFloat, discard: CGFloat
    /// How far the empty top of the book's picture reaches up under the last
    /// skill. The iPad's page is lower than the board's and has no other room.
    let bookRise: CGFloat
    let book: CGFloat, saved: CGFloat, savedTop: CGFloat, note: CGFloat, noteTop: CGFloat, done: CGFloat, doneText: CGFloat
    /// From the top of the book to DONE.
    let ending: CGFloat
    let foot: CGFloat

    static let phone = FinishSizes(
        size: 20, total: 92, totalLine: 78, totalTop: 10, noSets: 52, caption: 26, captionTop: 2, head: 168,
        row: 74, rowGap: 14, icon: 56, name: 26, bar: 16, light: 5, barTop: 6,
        save: 68, saveText: 28, keep: 56, keepText: 24, discard: 48,
        bookRise: 0, book: 100, saved: 26, savedTop: 12, note: 20, noteTop: 7, done: 60, doneText: 24, ending: 256, foot: 34)
    static let pad = FinishSizes(
        size: 26, total: 112, totalLine: 92, totalTop: 16, noSets: 64, caption: 30, captionTop: 6, head: 180,
        row: 92, rowGap: 18, icon: 66, name: 31, bar: 18, light: 6, barTop: 7,
        save: 76, saveText: 32, keep: 64, keepText: 26, discard: 64,
        bookRise: 10, book: 80, saved: 30, savedTop: 4, note: 22, noteTop: 2, done: 76, doneText: 32, ending: 152, foot: 40)
}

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
    /// Back to TRAIN. What was saved is safe without this page.
    let leave: () -> Void

    @State private var hasWaited = false
    /// The question put away with a tap beside it. SAVE WORKOUT brings it back.
    @State private var isPutAway = false
    @State private var questionHeight = AlreadyInLogQuestion.cardSize.height
    @Environment(\.workoutMoment) private var moment

    private var sizes: FinishSizes { isPad ? .pad : .phone }
    private var page: FinishPresentation {
        FinishPresentation(finish: finish, saved: store.saved, isSaved: store.isSaved, hasWaited: hasWaited, device: DeviceWords.kind)
    }
    private var question: AlreadyInLogPayload? {
        if !isPutAway, case .alreadyInLog(let there)? = store.saved { there } else { nil }
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = TrainPageLayout.make(size: proxy.size)
            HStack(alignment: .top, spacing: layout.work.minX - (layout.exercises?.maxX ?? 0)) {
                if let list = layout.exercises { exercises(isUpright: list.width < 300).frame(width: list.width) }
                work.padding(.leading, isPad && layout.work.width >= 640 ? 16 : 0)
            }
        }
        .padding(.horizontal, isPad ? contentPadding : 16)
        .overlayPreferenceValue(PanelAnchorKey.self) { anchor in questions(anchor) }
        // Shrunk, it is still there to come back to, so it must not be found as open.
        .containerIdentifier(isInFront ? "train.finish.page" : "train.finish.shrunk")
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
            heading.fixedSize(horizontal: false, vertical: true).frame(minHeight: sizes.head, alignment: .top)
            if page.foot == .empty {
                Image("NavTrain").resizable().interpolation(.none).scaledToFit().frame(width: 150, height: 150)
                    .padding(.top, isPad ? 0 : 100)
                    .frame(maxHeight: .infinity, alignment: isPad ? .center : .top)
            } else {
                ScrollView {
                    VStack(spacing: 0) { ForEach(page.skills, content: skill) }.padding(.horizontal, isPad ? 0 : 6)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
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

    private var heading: some View {
        VStack(spacing: 0) {
            if !isPad {
                IronroadStyle.wordsText("\(page.title), \(page.size)", size: sizes.size)
                    .font(IronroadStyle.gameFont(size: sizes.size))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .accessibilityIdentifier("train.finish.size")
            }
            Group {
                if let total = page.total {
                    IronroadStyle.numberText(total, size: sizes.total).font(IronroadStyle.gameFont(size: sizes.total))
                } else {
                    IronroadStyle.numberText(page.foot == .empty ? WorkoutLogCopy.noSetsYet : WorkoutLogCopy.xpWaiting, size: sizes.noSets)
                        .font(IronroadStyle.gameFont(size: sizes.noSets))
                }
            }
            .foregroundStyle(IronroadStyle.figure)
            .shadow(color: .black, radius: 0, x: page.total == nil ? 3 : 4, y: page.total == nil ? 3 : 4)
            .lineLimit(1)
            // Only for its width: the line is lower than the face's own.
            .minimumScaleFactor(0.5)
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: sizes.totalLine)
            .padding(.top, sizes.totalTop)
            .accessibilityIdentifier("train.finish.total")
            if page.total != nil {
                IronroadStyle.numberText(page.caption, size: sizes.caption)
                    .font(IronroadStyle.gameFont(size: sizes.caption))
                    .foregroundStyle(IronroadStyle.figure)
                    .padding(.top, sizes.captionTop)
                    .accessibilityIdentifier("train.finish.caption")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func skill(_ row: FinishPresentation.SkillRow) -> some View {
        HStack(spacing: sizes.rowGap) {
            SkillIcon(skill: row.skill).frame(width: sizes.icon, height: sizes.icon)
            VStack(spacing: sizes.barTop) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(Text(row.skill.displayName).foregroundStyle(IronroadStyle.cream)) \(Text(String(row.level)).foregroundStyle(IronroadStyle.figure))")
                        .font(IronroadStyle.gameFont(size: sizes.name))
                    Spacer(minLength: 0)
                    IronroadStyle.numberText(row.toPay, size: sizes.name)
                        .font(IronroadStyle.gameFont(size: sizes.name))
                        .foregroundStyle(IronroadStyle.muted)
                        .fixedSize()
                }
                .frame(height: sizes.name)
                GeometryReader { proxy in
                    TrainPalette.roadGround
                        .overlay(alignment: .leading) {
                            TrainPalette.good
                                .overlay(alignment: .top) { Color(hex: 0x8BF5B2).frame(height: sizes.light) }
                                .frame(width: proxy.size.width * row.progress)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .frame(height: sizes.bar)
            }
        }
        .frame(height: sizes.row)
        .containerIdentifier("train.finish.skill.\(row.skill.rawValue)")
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
                // With no set to lose there is nothing to ask.
                discardButton(discard)
            }
        case .ask:
            VStack(spacing: 12) {
                Button(WorkoutLogCopy.saveWorkout, action: save)
                    .buttonStyle(TrainStartButtonStyle(height: sizes.save, text: sizes.saveText))
                    .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { question == nil ? nil : $0 }
                    .accessibilityIdentifier("train.finish.save")
                let keep = Button(WorkoutLogCopy.keepGoing, action: keepGoing)
                    .buttonStyle(TrainQuietButtonStyle(height: sizes.keep, text: sizes.keepText))
                    .accessibilityIdentifier("train.finish.keep-going")
                let discard = discardButton { place.panel = .discard }
                    .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { place.panel == .discard ? $0 : nil }
                if isPad {
                    HStack(spacing: 12) { keep; discard }
                } else {
                    keep
                    discard
                }
            }
        case .waiting:
            // Nothing takes the place of the buttons, and nothing above them moves.
            Color.clear.frame(height: isPad ? sizes.save + 12 + sizes.keep : sizes.save + 24 + sizes.keep + sizes.discard)
        case .saved(let words, let note):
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
                .frame(minHeight: sizes.ending, alignment: .top)
                Button(WorkoutLogCopy.done, action: leave)
                    .buttonStyle(TrainStartButtonStyle(height: sizes.done, text: sizes.doneText))
                    .accessibilityIdentifier("train.finish.done")
            }
            .padding(.bottom, isPad ? 0 : 4)
        }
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
            Task { await store.save() }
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
            _ = await store.answer(id, saveBoth: saveBoth)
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
            DiscardQuestion(count: finish.workout.setsDone, isCard: isPad, keep: { place.panel = nil }, discard: discard)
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
                    PadPanelCard(anchor: proxy[anchor], page: proxy.size,
                                 size: isDiscard ? DiscardQuestion.cardSize
                                     : CGSize(width: min(AlreadyInLogQuestion.cardSize.width, proxy.size.width - 16), height: questionHeight),
                                 side: .above, gap: isDiscard ? 16 : 14) {
                        asked.fixedSize(horizontal: false, vertical: true)
                            // A long name is never cut, so it makes the card taller.
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                                if !isDiscard { questionHeight = max(AlreadyInLogQuestion.cardSize.height, height) }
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

/// iPhone: a question that rises from the foot, as `SetKindPanel` does.
private struct FinishSheet<Content: View>: View {
    let isOpen: Bool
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
                    Capsule().fill(TrainPalette.quietEdge).frame(width: 44, height: 5).padding(.top, 12)
                    content.padding(.horizontal, 16).padding(.bottom, 6)
                }
                .frame(maxWidth: .infinity)
                .background {
                    let shape = UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
                    shape.fill(IronroadStyle.phoneBronze)
                        .overlay { shape.fill(TrainPalette.foot).padding(.top, 2) }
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
    let count: Int
    let isCard: Bool
    let keep: () -> Void
    let discard: () -> Void

    static let cardSize = CGSize(width: 380, height: 206)

    var body: some View {
        VStack(spacing: 0) {
            Text(WorkoutLogCopy.discard(sets: count))
                .font(IronroadStyle.gameFont(size: isCard ? 32 : 30))
                .foregroundStyle(IronroadStyle.cream)
                .frame(height: isCard ? 32 : 34)
                .padding(.top, isCard ? 26 : 12)
            Text(WorkoutLogCopy.cannotBeBroughtBack(count))
                .font(IronroadStyle.gameFont(size: isCard ? 21 : 20))
                .foregroundStyle(IronroadStyle.muted)
                .frame(height: 24)
                .padding(.top, isCard ? 8 : 4)
            Group {
                if isCard {
                    HStack(spacing: 12) {
                        keepButton.buttonStyle(TrainQuietButtonStyle(height: 64, text: 26))
                        discardButton.buttonStyle(FinishDangerButtonStyle(height: 64, text: 26))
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
        Button(WorkoutLogCopy.keep(count), action: keep).accessibilityIdentifier("train.discard.keep")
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
private struct FinishQuestionButtonStyle: ButtonStyle {
    let isDanger: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        configuration.label
            .font(IronroadStyle.gameFont(size: 24))
            .foregroundStyle(Color(hex: isDanger ? 0xFFA08C : 0xFFE7B0))
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: 60)
            .background {
                shape.fill(LinearGradient(colors: isDanger ? [Color(hex: 0x5E2119), Color(hex: 0x34110D)] : [Color(hex: 0x2E2618), Color(hex: 0x1B160E)],
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        Color(hex: isDanger ? 0xB0553F : 0x8B6A35).opacity(isDanger ? 0.53 : 0.4).frame(height: 1).padding(.top, 1).padding(.horizontal, 6)
                    }
                    .overlay { shape.strokeBorder(Color(hex: isDanger ? 0x9A3A2C : 0x6D5A38)) }
                    .shadow(color: .black.opacity(0.73), radius: 2.5, y: 2)
            }
            .brightness(configuration.isPressed ? 0.08 : 0)
            .contentShape(shape)
    }
}

extension TrainPalette {
    static let danger = Color(hex: 0xFF8A73)
}
