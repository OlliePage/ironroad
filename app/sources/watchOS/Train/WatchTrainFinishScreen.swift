import IronroadCore
import SwiftUI

/// The end of a workout: save it, go on, or throw it away. Once it is saved,
/// what it brought pours into its skills.
struct WatchTrainFinishScreen: View {
    @State private var viewedAwards: String?
    @State private var viewedForge: String?
    let train: WatchTrain
    let finish: LiveWorkoutStore.Finish
    /// Leaves the page, by way of the box if the workout brought one.
    let done: (WorkoutOutcomePayload?) -> Void

    private var page: FinishPresentation {
        FinishPresentation(finish: finish, saved: train.store.saved, isSaved: train.store.isSaved, hasWaited: train.hasWaited, device: "Watch")
    }

    var body: some View {
        if let outcome = train.result?.workoutOutcome {
            let summary = WorkoutFinishSummary(finish.workout, finishedAt: finish.workout.finishedAt ?? .now, figures: finish.figures)
            let match = summary.workoutID == outcome.workoutID ? summary.rook : nil
            if let match, viewedAwards == summary.workoutID {
                if let receipt = outcome.kinetics, receipt.eligibleUnits > 0, viewedForge != summary.workoutID {
                    WatchTrainPage { scale in
                        // This is the original receipt. Nothing on this page claims a reward.
                        KineticsRewardView(receipt: receipt, animate: outcome.seenAt == nil)
                            .frame(width: 184)
                            .scaleEffect(scale(1))
                            .placed(scale, 12, 28, 184, 162)
                        WatchMatchButton(scale: scale, opensForge: false) { viewedForge = summary.workoutID }
                    }
                    .containerIdentifier("watch.train.rook.receipt")
                } else {
                    WatchRookResult(result: match) { leave(outcome) }
                }
            } else {
                WatchSavedScreen(outcome: outcome, plan: WorkoutPourPlan(outcome, order: summary.skills, pets: outcome.petWins),
                                 gain: summary.gainOnLastTime(total: outcome.totalXP), shortfalls: train.shortfalls,
                                 since: train.resultAt ?? .now, time: train.time, hasMatch: match != nil) {
                    if match != nil { viewedAwards = summary.workoutID } else { leave(outcome) }
                }
            }
        } else if train.isAskingToDiscard {
            WatchDiscardScreen(sets: finish.workout.setsDone, xp: finish.reading?.total,
                               discard: { Task { await train.discard() } }, keep: { train.isAskingToDiscard = false })
        } else {
            WatchTrainPage { scale in
                head(scale)
                switch page.foot {
                case .empty: ask(scale, canSave: false)
                case .ask: if train.store.isSaved { question(scale) } else { ask(scale, canSave: true) }
                case .waiting:
                    ProgressView().tint(WatchTrainColour.gold).placed(scale, 84, 128, 40, 40)
                case .saved(let words, let note): saved(words, note, scale)
                // A Watch has nowhere to type it.
                case .needsWeight: saved(WorkoutLogCopy.saved, WorkoutLogCopy.giveWeightOnPhone, scale)
                }
            }
            .containerIdentifier("watch.train.finish.page")
        }
    }

    private func leave(_ outcome: WorkoutOutcomePayload?) {
        train.leave()
        done(outcome)
    }

    @ViewBuilder
    private func head(_ scale: WatchBoardScale) -> some View {
        if let total = page.total {
            IronroadStyle.numberText(total, size: scale(50))
                .foregroundStyle(WatchTrainColour.figure).outlined(scale(2))
                .lineLimit(1).minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .placed(scale, 4, 32, 200, 42)
        }
        Group {
            if finish.workout.hasLoggedSets {
                WatchTrainLine(words: caption, sizes: [16, 14, 12], scale: scale)
            } else {
                Text(WorkoutLogCopy.noSetsYet).font(IronroadStyle.gameFont(size: scale(20)))
            }
        }
        .foregroundStyle(WatchTrainColour.cream)
        .placed(scale, 4, 77, 200, 20)
    }

    /// "XP waiting, 16 sets", or "XP waiting, 16 of 20 sets".
    private var caption: String { [page.caption, page.sets ?? ""].filter { !$0.isEmpty }.joined(separator: ", ") }

    @ViewBuilder
    private func ask(_ scale: WatchBoardScale, canSave: Bool) -> some View {
        if canSave {
            Button(WorkoutLogCopy.saveOnWatch) { Task { await train.save() } }
                .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 184, height: 48))
                .placed(scale, 12, 100, 184, 48)
                .disabled(train.isSaving)
                .accessibilityIdentifier("watch.train.save")
        }
        Button(WorkoutLogCopy.keepGoing) { train.keepGoing() }
            .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 184, height: 36))
            .placed(scale, 12, 154, 184, 36)
            .accessibilityIdentifier("watch.train.keepGoing")
        Button(WorkoutLogCopy.discard) { train.askToDiscard() }
            .buttonStyle(WatchTrainButtonStyle(look: .red, scale: scale, width: 184, height: 36))
            .placed(scale, 12, 196, 184, 36)
            .accessibilityIdentifier("watch.train.finish.discard")
    }

    /// The Log has one like it already.
    @ViewBuilder
    private func question(_ scale: WatchBoardScale) -> some View {
        Text(WorkoutLogCopy.alreadyInLog)
            .font(IronroadStyle.gameFont(size: scale(19))).foregroundStyle(WatchTrainColour.heading)
            .placed(scale, 4, 104, 200, 24)
        Button(WorkoutLogCopy.keepOneOnWatch) { Task { await train.answer(saveBoth: false); done(nil) } }
            .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 184, height: 44))
            .placed(scale, 12, 134, 184, 44)
            .disabled(train.isSaving)
            .accessibilityIdentifier("watch.train.keepOne")
        Button(WorkoutLogCopy.keepBoth) { Task { await train.answer(saveBoth: true) } }
            .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 184, height: 44))
            .placed(scale, 12, 186, 184, 44)
            .disabled(train.isSaving)
            .accessibilityIdentifier("watch.train.keepBoth")
    }

    @ViewBuilder
    private func saved(_ words: String, _ note: String?, _ scale: WatchBoardScale) -> some View {
        VStack(spacing: scale(4)) {
            Text(words).font(IronroadStyle.gameFont(size: scale(20))).foregroundStyle(WatchTrainColour.done)
            if let note { Text(waiting ?? note).font(IronroadStyle.gameFont(size: scale(15))).foregroundStyle(WatchTrainColour.quiet) }
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
        .placed(scale, 10, 102, 188, 88)
        WatchDoneButton(scale: scale) { leave(nil) }
    }

    /// The Watch may have signal and still not be allowed to send.
    private var waiting: String? {
        let id = LiveWorkoutStore.sentID(finish.workout)
        return train.store.unsent.first { $0.id == id }.map(train.waitingWords)
    }
}

private struct WatchMatchButton: View {
    let scale: WatchBoardScale
    let opensForge: Bool
    let action: () -> Void

    var body: some View {
        Button(opensForge ? "Go to the forge" : "Match result", action: action)
            .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 184, height: 36, text: 19))
            .placed(scale, 12, 196, 184, 36)
            .accessibilityIdentifier(opensForge ? "watch.train.rook.forge" : "watch.train.rook.show")
    }
}

/// A separate page keeps the personal awards intact even in a loss.
/// Dismissing it follows the normal chest and result acknowledgement route.
private struct WatchRookResult: View {
    let result: RookResult
    let done: () -> Void

    var body: some View {
        WatchTrainPage { scale in
            Text(WorkoutLogCopy.matchXP)
                .font(IronroadStyle.gameFont(size: scale(18)))
                .foregroundStyle(WatchTrainColour.cream)
                .placed(scale, 20, 12, 110, 24, alignment: .leading)
            WatchRookScore(result: result, unit: scale(1))
                .placed(scale, 13, 38, 182, 147)
            WatchDoneButton(scale: scale, done: done)
        }
        .containerIdentifier("watch.train.rook.result")
    }
}

/// The same verdict in the live finish and a saved workout in Results.
struct WatchRookScore: View {
    let result: RookResult
    let unit: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            RookPortrait(size: 51 * unit)
            Text(result.you == result.rook ? "Draw" : result.you > result.rook ? "You won" : "\(result.rookName) won")
                .font(IronroadStyle.gameFont(size: 28 * unit))
                .foregroundStyle(WatchTrainColour.figure)
                .frame(height: 30 * unit)
                .padding(.top, 3 * unit)
            HStack(spacing: 0) {
                total("You", result.you, WatchTrainColour.cream)
                Color(hex: 0x926880).frame(width: unit, height: 35 * unit)
                total(result.rookName, result.rook, Color(hex: 0xEEC1FA))
            }
            .frame(maxWidth: .infinity, minHeight: 56 * unit)
            .background(Color(hex: 0x291C24), in: RoundedRectangle(cornerRadius: 10 * unit))
            .padding(.top, 7 * unit)
        }
    }

    private func total(_ name: String, _ xp: Int, _ colour: Color) -> some View {
        VStack(spacing: unit) {
            Text(name).font(IronroadStyle.gameFont(size: 16 * unit))
            IronroadStyle.numberText(XPFormat.whole(xp), size: 22 * unit)
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .foregroundStyle(colour)
        .frame(maxWidth: .infinity)
    }
}

struct WatchDoneButton: View {
    let scale: WatchBoardScale
    let done: () -> Void

    var body: some View {
        Button(WorkoutLogCopy.doneOnWatch, action: done)
            .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 184, height: 36))
            .placed(scale, 12, 196, 184, 36)
            .accessibilityIdentifier("watch.train.done")
    }
}

/// The workout paid: its bars fill one skill at a time, and a level is told
/// here for the first time.
struct WatchSavedScreen: View {
    private static let brokenID = "broken"
    let outcome: WorkoutOutcomePayload
    let plan: WorkoutPourPlan
    /// How much more it paid than last time, or how much less.
    var gain: Int?
    /// Under the skills: what fell short of last time, and what was left out.
    var shortfalls: [FinishRecordGroup] = []
    let since: Date
    let time: (Date) -> Date
    /// What there is to say of a run beside its XP, a line each: "5th of 10 at 6 km."
    var notes: [String] = []
    var hasMatch = false
    let done: () -> Void

    /// What stands between the total and the skills.
    private var told: CGFloat { beforeNotes + CGFloat(notes.count) * 16 }
    private var beforeNotes: CGFloat { gain == nil ? 0 : 18 }

    var body: some View {
        WatchTrainPage { scale in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(notes, id: \.self) { note in
                    WatchTrainLine(words: note, sizes: [15, 14, 13], scale: scale).frame(height: scale(16))
                }
            }
            .foregroundStyle(WatchTrainColour.cream)
            .placed(scale, 20, 56 + beforeNotes, 180, told - beforeNotes, alignment: .topLeading)
            .accessibilityIdentifier("watch.run.notes")
            TimelineView(.animation(minimumInterval: 1 / 20)) { moment in
                pour(plan.frame(at: time(moment.date).timeIntervalSince(since)), scale)
            }
            if hasMatch {
                WatchMatchButton(scale: scale, opensForge: (outcome.kinetics?.eligibleUnits ?? 0) > 0, action: done)
            } else {
                WatchDoneButton(scale: scale, done: done)
            }
        }
        .containerIdentifier("watch.train.saved")
    }

    private func pour(_ frame: WorkoutPourPlan.Frame, _ scale: WatchBoardScale) -> some View {
        ZStack(alignment: .topLeading) {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: scale(8)) {
                        ForEach(frame.rows, id: \.skill) { row in line(row, scale).id(row.skill) }
                        if frame.isFinished {
                            BrokenGearPanel(items: outcome.brokenGear, picture: scale(40), size: scale(17))
                                .frame(width: scale(180))
                                .id(Self.brokenID)
                            ForEach(outcome.petWins, id: \.self) { pet in petLine(pet, scale) }
                            WatchShortfallLines(groups: shortfalls, name: scale(17), line: scale(16)).frame(width: scale(180))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, scale(6))
                }
                .scrollIndicators(.hidden)
                .onChange(of: frame.pouring) { _, skill in
                    if let skill { withAnimation(.easeOut(duration: 0.3)) { reader.scrollTo(skill) } }
                }
                // What broke is told on the page, and not left below its edge. A won pet comes after it.
                .onChange(of: frame.isFinished, initial: true) { _, isFinished in
                    guard isFinished else { return }
                    if !outcome.brokenGear.isEmpty {
                        withAnimation(.easeOut(duration: 0.3)) { reader.scrollTo(Self.brokenID, anchor: .bottom) }
                    } else if let pet = outcome.petWins.last {
                        withAnimation(.easeOut(duration: 0.3)) { reader.scrollTo(Self.petID(pet)) }
                    }
                }
            }
            // Between the total and Done, so that neither has a row beneath it.
            .placed(scale, 0, 60 + told, 208, 132 - told, alignment: .top)
            IronroadStyle.numberText("+\(XPFormat.whole(outcome.totalXP)) XP", size: scale(30))
                .foregroundStyle(WatchTrainColour.figure).outlined(scale(1.5))
                .lineLimit(1).minimumScaleFactor(0.6)
                .placed(scale, 20, 28, 176, 28, alignment: .leading)
            if let gain { onLastTime(gain, scale) }
            if let notice = frame.banner {
                banner(notice.subject.skill, Self.words(notice), scale)
            } else if let pet = frame.pet {
                banner(pet, PetWinPresentation.title(pet), scale)
            }
        }
    }

    private static func petID(_ pet: Skill) -> String { "pet." + pet.rawValue }

    /// It stays under the skills once its banner has gone, as on a result.
    private func petLine(_ pet: Skill, _ scale: WatchBoardScale) -> some View {
        Text(PetWinPresentation.title(pet))
            .font(IronroadStyle.gameFont(size: scale(17))).foregroundStyle(WatchTrainColour.figure)
            .lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityIdentifier("watch.train.pet")
            .id(Self.petID(pet))
    }

    private func onLastTime(_ gain: Int, _ scale: WatchBoardScale) -> some View {
        let words = WorkoutLogCopy.onLastTime(gain)
        return WatchTrainLine(words: words.prefix(1).uppercased() + words.dropFirst(), sizes: [15, 13, 11], scale: scale)
            .foregroundStyle(gain > 0 ? WatchTrainColour.done : gain < 0 ? WatchTrainColour.amber : WatchTrainColour.quiet)
            .accessibilityIdentifier("watch.train.saved.last")
            .placed(scale, 20, 57, 176, 18, alignment: .leading)
    }

    private func line(_ row: WorkoutPourPlan.Row, _ scale: WatchBoardScale) -> some View {
        HStack(spacing: scale(8)) {
            WatchTrainFrame(scale: scale, side: 36, inside: 32) { SkillIcon(skill: row.skill) }
            VStack(spacing: scale(3)) {
                HStack(spacing: scale(4)) {
                    Text(row.skill.displayName).foregroundStyle(WatchTrainColour.cream).lineLimit(1).minimumScaleFactor(0.7)
                    Text(String(row.level)).foregroundStyle(row.hasRisen ? WatchTrainColour.done : WatchTrainColour.figure)
                    Spacer(minLength: 0)
                    IronroadStyle.numberText(XPFormat.whole(row.xp), size: scale(17)).foregroundStyle(WatchTrainColour.figure)
                }
                .font(IronroadStyle.gameFont(size: scale(17)))
                RoundedRectangle(cornerRadius: scale(3)).fill(WatchTrainColour.well)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: scale(2))
                                .fill(LinearGradient(colors: [Color(hex: 0x8BF5B0), Color(hex: 0x2FAE62)], startPoint: .top, endPoint: .bottom))
                                .frame(width: proxy.size.width * min(1, max(0, row.progress)))
                        }
                        .padding(1)
                    }
                    .overlay { RoundedRectangle(cornerRadius: scale(3)).strokeBorder(WatchTrainColour.toCome) }
                    .frame(height: scale(9))
            }
        }
        .frame(width: scale(180), height: scale(36))
    }

    /// Its picture says which skill. Power has none.
    private static func words(_ notice: LevelUpNotificationPreview) -> String {
        guard notice.isRegained else { return "\(notice.subject.skill?.displayName ?? HomeHeadline.primaryTitle) \(notice.finalLevel)" }
        return notice.subject.skill == nil ? "\(notice.subject.displayName) back to \(notice.finalLevel)" : "Back to \(notice.finalLevel)"
    }

    private func banner(_ skill: Skill?, _ words: String, _ scale: WatchBoardScale) -> some View {
        let shape = RoundedRectangle(cornerRadius: scale(14))
        return HStack(spacing: scale(8)) {
            if let skill { WatchTrainFrame(scale: scale, side: 40, inside: 34) { SkillIcon(skill: skill) } }
            Text(words)
                .font(IronroadStyle.gameFont(size: scale(24))).foregroundStyle(WatchTrainColour.done)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, scale(10))
        .frame(width: scale(184), height: scale(58))
        .background(shape.fill(LinearGradient(colors: [Color(hex: 0x54401F), Color(hex: 0x33260F)], startPoint: .top, endPoint: .bottom)))
        .overlay { shape.strokeBorder(WatchTrainColour.gold, lineWidth: 2) }
        .placed(scale, 12, 95, 184, 58)
    }
}

/// By lift: "80 kg × 6, was 82.5 kg × 8", and "All 3 sets left out".
struct WatchShortfallLines: View {
    let groups: [FinishRecordGroup]
    let name: CGFloat
    let line: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 2) {
                    IronroadStyle.wordsText(group.name, size: name).foregroundStyle(WatchTrainColour.cream)
                    ForEach(group.worse.indices, id: \.self) { index in worse(WorkoutLogCopy.was(group.worse[index])) }
                    if let leftOut = group.leftOut { worse("\(WorkoutLogCopy.leftOut(leftOut)) \(WorkoutLogCopy.leftOutHead.lowercased())") }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func worse(_ words: String) -> some View {
        IronroadStyle.wordsText(words, size: line).foregroundStyle(WatchTrainColour.amber)
    }
}
