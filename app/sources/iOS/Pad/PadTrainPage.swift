import IronroadCore
import SwiftUI

/// TRAIN on an iPad with room for two columns: what is ticked at the left, and
/// the list with START at the right, where planning has it too.
struct PadTrainPage<List: View>: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let home: TrainHomePayload
    let model: ChooserModel?
    /// What START begins, as last read. It may be of the row ticked before.
    let begun: TrainPage.Begun?
    let snapshots: [SkillSnapshot]
    let listWidth: CGFloat
    /// The exercise that is open, in the place of a routine.
    let showsExercise: Bool
    let open: (ChooserModel.Row) -> Void
    @ViewBuilder let list: List

    private let sizes = TrainSizes.pad

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Group {
                if showsExercise, let source = place.run.source {
                    let shape = RoundedRectangle(cornerRadius: 8)
                    Group {
                        if place.run.isStretching {
                            StretchPage(refusals: source.refusals(for: .stretching), isPad: true, isBeside: true, start: place.run.start, back: place.run.close)
                        } else {
                            ExercisePage(desk: place.run, source: source, isPad: true, isBeside: true)
                        }
                    }
                        .background { TrainPalette.card.opacity(0.93) }
                        .clipShape(shape)
                        .overlay { shape.strokeBorder(TrainPalette.edge) }
                        .onAppear { place.run.openLast() }
                        // A machine that was joined and not used is let go of, as on the page that covers everything.
                        .onDisappear { if !place.run.isOpen { place.run.close() } }
                } else if place.lookedAtID != nil {
                    HevyVersionBesideList(store: store, place: place)
                } else {
                    ScrollView { ticked }.scrollIndicators(.hidden).contentMargins(.bottom, 0, for: .scrollContent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            list
                .padding(.horizontal, 13)
                .padding(.vertical, 12)
                .frame(width: listWidth)
                .background(Color(hex: 0x0A0906).opacity(0.34), in: RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(IronroadStyle.muted.opacity(0.38)).allowsHitTesting(false) }
        }
        // The left is of what is ticked.
        .onChange(of: model?.tickedRow?.id) { place.leaveLook(store) }
    }

    /// Nil once it has been answered, before the list has been read again.
    private func look(_ row: ChooserModel.Row) -> (() -> Void)? {
        guard case .routine(let id) = row.id, row.isNewer, store.routines.answeredID != id else { return nil }
        return { place.look(at: id, store) }
    }

    @ViewBuilder
    private var ticked: some View {
        if let row = model?.tickedRow {
            let card: TrainRoutineCard? = if case .routine(let id) = row.id { home.routines.first { $0.routineID == id } } else { nil }
            VStack(alignment: .leading, spacing: 0) {
                PadTickedCard(row: row, card: card, payload: begun?.start == model?.start ? begun?.payload : nil, sizes: sizes, look: look(row))
                    .contentShape(Rectangle())
                    .onTapGesture { if row.hasPage { open(row) } }
                if let card { TrainInReach(levels: card.inReach, record: card.recordInReach, snapshots: snapshots, sizes: sizes) }
            }
        }
    }
}

/// The workout START begins: how long it is, what it trains, and every exercise in it.
private struct PadTickedCard: View {
    let row: ChooserModel.Row
    /// Its card, for a routine of the library.
    let card: TrainRoutineCard?
    /// All of it, once it has been read.
    let payload: TrainStartPayload?
    let sizes: TrainSizes
    let look: (() -> Void)?

    private struct Item: Identifiable { let id: Int, templateID: String, name: String?, sets: Int? }

    private var items: [Item] {
        guard let payload else {
            return (card?.templateIDs ?? []).enumerated().map { Item(id: $0.offset, templateID: $0.element, name: nil, sets: nil) }
        }
        return payload.exercises.enumerated().map { index, exercise in
            let name = payload.figures.exercises.first { $0.templateID == exercise.templateID }?.shortName ?? exercise.title
            return Item(id: index, templateID: exercise.templateID, name: name, sets: exercise.targets.count { !$0.isWarmUp })
        }
    }

    private var skills: [Skill] { (card?.skills ?? row.topSkill.map { [$0] } ?? []).prefix(3).compactMap(Skill.init(rawValue:)) }

    private var line: String {
        if let payload {
            // With the changes made for the day, where there are any.
            return WorkoutLogCopy.size(sets: payload.exercises.reduce(0) { $0 + $1.targets.count { !$0.isWarmUp } }, minutes: card?.minutes)
        }
        return card.map { WorkoutLogCopy.size(sets: $0.setCount, minutes: $0.minutes) } ?? row.meta
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: sizes.factsGap) {
                    IronroadStyle.wordsText(row.title, size: row.title.count > 24 ? 34 : sizes.title)
                        .foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("train.card.title")
                    IronroadStyle.wordsText(line, size: sizes.facts).foregroundStyle(IronroadStyle.muted)
                    if let xp = payload?.lastXP ?? card?.lastXP {
                        IronroadStyle.numberText(WorkoutLogCopy.lastTime(XPFormat.whole(xp)), size: sizes.facts)
                            .font(IronroadStyle.gameFont(size: sizes.facts))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(spacing: sizes.skillGap) {
                    ForEach(skills, id: \.self) { SkillIcon(skill: $0).frame(width: sizes.skill, height: sizes.skill) }
                }
            }
            if let look { NewerInHevyBand(look: look) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 2), spacing: 10) {
                ForEach(items, content: exercise)
            }
        }
        .padding(sizes.cardPadding)
        .background {
            RoundedRectangle(cornerRadius: 8).fill(TrainPalette.card.opacity(0.93))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.edge) }
        }
        .containerIdentifier("train.card")
    }

    private func exercise(_ item: Item) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return HStack(spacing: 10) {
            TrainExerciseArt(templateID: item.templateID, staysInside: true)
                .padding(4)
                .frame(width: 66, height: 66)
                .background(TrainPalette.picture, in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 1) {
                if let name = item.name { IronroadStyle.wordsText(name, size: name.count > 18 ? 18 : 22).foregroundStyle(IronroadStyle.cream) }
                if let sets = item.sets { IronroadStyle.wordsText(WorkoutLogCopy.sets(sets), size: 18).foregroundStyle(IronroadStyle.muted) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .background { shape.fill(TrainPalette.row).overlay { shape.strokeBorder(TrainPalette.edge) } }
    }
}
