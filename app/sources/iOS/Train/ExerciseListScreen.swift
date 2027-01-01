import IronroadCore
import SwiftUI

/// Every exercise, to change one for, to add to the workout or to do by itself. It takes the
/// place of the sets and leaves the rest clock under it; on iPad the workout's
/// own exercises stay beside it.
struct ExerciseListScreen: View {
    let list: ExerciseListPresentation
    /// Where the player's own are kept, and the page that is open on one.
    let store: TrainExerciseListStore
    let place: TrainPlace
    let isPad: Bool
    let cancel: () -> Void
    let remove: () -> Void
    let choose: ([TrainExerciseListing]) -> Void
    /// iPad, beside a routine: a tap puts the exercise in at once, or takes it out, and there is no ADD.
    var toggle: ((TrainExerciseListing) -> Void)?
    /// What one is chosen for, over the title.
    var purpose: String?
    /// One of the player's own has another name or other muscles now.
    var corrected: (TrainExerciseListing) -> Void = { _ in }

    @State private var search = ""
    @State private var skill: Skill? = ExerciseListScreen.asDrawn.skill
    @State private var equipment: ExerciseEquipment?
    @State private var chosen: [String] = ExerciseListScreen.asDrawn.chosen
    /// A swap opens on what is like the one that leaves.
    @State private var showsAll = false
    @State private var keyboardRoom: CGFloat = 0
    @FocusState private var isSearching: Bool

    /// What the board `RoutinePick` has chosen, for its photograph.
    private static var asDrawn: (skill: Skill?, chosen: [String]) {
        #if DEBUG
        if TrainFixture.board == .pick { return (.back, TrainBoards.picked) }
        #endif
        return (nil, [])
    }

    private var isSwap: Bool { list.leaving != nil }
    /// The first tap is the choice.
    private var takesOne: Bool { isSwap || list.choice == .only }
    private var isAlike: Bool { isSwap && !showsAll && !list.alike.isEmpty }
    private var words: String { search.trimmingCharacters(in: .whitespaces) }
    private var shown: [TrainExerciseListing] { list.matching(search, skill: skill, equipment: equipment) }

    var body: some View {
        if let form = place.ownExercise {
            // Its field may write once more as the page goes, which must not open it again.
            OwnExercisePage(store: store, form: Binding { place.ownExercise ?? form } set: { if place.ownExercise?.id == $0.id { place.ownExercise = $0 } },
                            isPad: isPad, cancel: { place.ownExercise = nil }, kept: kept, removed: removed)
                // Another exercise is another page.
                .id(form.id)
                // Beside a routine its ADD stands level with START.
                .padding(.bottom, toggle == nil ? 0 : -8)
        } else {
            everyExercise
        }
    }

    private var everyExercise: some View {
        VStack(spacing: 0) {
            if toggle == nil { heading }
            if !isAlike { finder }
            GeometryReader { proxy in
                let columns = proxy.size.width < 560 ? 1 : proxy.size.width < 900 ? 2 : 3
                if isAlike {
                    // As many of the four as stand whole above the button. It scrolls only where two do not.
                    ViewThatFits(in: .vertical) {
                        choices(4, columns: columns)
                        choices(3, columns: columns)
                        choices(2, columns: columns)
                        ScrollView { choices(4, columns: columns) }.scrollIndicators(.hidden)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            if let toggle { cards(columns: max(1, Int(proxy.size.width / 210)), toggle) } else { rows(columns: columns) }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 16)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.immediately)
                }
            }
            .padding(.bottom, isPad ? keyboardRoom : 0)
            foot
        }
        .overlay(alignment: .bottom) {
            NoticeStrip(notice: store.removed.map { removed in
                .init(id: removed.id, words: WorkoutLogCopy.routineNotice(.exerciseRemoved), undo: { Task { await store.undoRemove() } })
            })
            .padding(.horizontal, 16)
            .padding(.bottom, isAlike || !chosen.isEmpty ? 84 : 12)
        }
        .padKeyboardRoom($keyboardRoom)
        .contentShape(Rectangle())
        // A tap between the rows is not a tap on the page beneath, which closes what is open.
        .onTapGesture { isSearching = false }
        .containerIdentifier("train.list")
    }

    // MARK: - One of the player's own

    private func make() {
        isSearching = false
        place.ownExercise = OwnExerciseForm(search: search, skill: skill)
    }

    private func correct(_ own: OwnExercise) {
        isSearching = false
        place.ownExercise = OwnExerciseForm(correcting: own)
    }

    /// A new one does what a tap on its row would have done.
    private func kept(_ listing: TrainExerciseListing) {
        guard let form = place.ownExercise, form.id == listing.id else { return }
        place.ownExercise = nil
        guard form.kept == nil else { return corrected(listing) }
        search = ""
        skill = nil
        equipment = nil
        if takesOne { choose([listing]) } else if let toggle { toggle(listing) } else { chosen.append(listing.id) }
    }

    private func removed() {
        chosen.removeAll { $0 == place.ownExercise?.id }
        place.ownExercise = nil
    }

    /// Beside the row it is on, so that neither takes the other's tap.
    @ViewBuilder
    private func pencil(_ listing: TrainExerciseListing) -> some View {
        if let own = listing.own {
            Button { correct(own) } label: {
                RoutinePencil().fill(TrainPalette.heads).frame(width: 18, height: 18)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.list.correct")
        }
    }

    private var heading: some View {
        TrainListHeading(title: isSwap ? WorkoutLogCopy.swapExercise : takesOne ? WorkoutLogCopy.allExercises : WorkoutLogCopy.addExercises,
                         purpose: purpose, identifier: "train.list.cancel", cancel: cancel)
    }

    // MARK: - Finding one

    private var finder: some View {
        VStack(spacing: 10) {
            TrainListField(search: $search, focus: $isSearching, prompt: WorkoutLogCopy.search, identifier: "train.list.search")
            ScrollView(.horizontal) {
                HStack(spacing: 8) { ForEach(Skill.allCases.filter(\.isLifting), id: \.self) { muscle($0) } }
                    .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            if !list.equipment.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) { ForEach(list.equipment, id: \.self) { kit($0) } }
                        .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private func muscle(_ muscle: Skill) -> some View {
        Button { skill = skill == muscle ? nil : muscle } label: {
            SkillIcon(skill: muscle)
                .frame(width: 40, height: 40)
                .frame(width: 54, height: 54)
                .background { box(isChosen: skill == muscle) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.list.muscle.\(muscle.rawValue)")
    }

    private func kit(_ kit: ExerciseEquipment) -> some View {
        Button { equipment = equipment == kit ? nil : kit } label: {
            Text(WorkoutLogCopy.equipment(kit))
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 14)
                .frame(minWidth: 54, minHeight: 54)
                .background { box(isChosen: equipment == kit) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.list.equipment.\(kit.rawValue)")
    }

    private func box(isChosen: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        return shape.fill(isChosen ? TrainPalette.chosenRow : TrainPalette.row)
            .overlay { shape.strokeBorder(isChosen ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isChosen ? 2 : 1) }
    }

    // MARK: - The one that leaves

    @ViewBuilder
    private var leaving: some View {
        if let block = list.leaving, let listing = list.leavingListing {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    TrainExerciseArt(templateID: block.templateID).frame(width: 68, height: 68)
                    VStack(alignment: .leading, spacing: 0) {
                        IronroadStyle.wordsText(listing.shortName ?? listing.title, size: 26).foregroundStyle(IronroadStyle.cream)
                        // Beside the short line, so that the name above has the whole width.
                        HStack(spacing: 8) {
                            IronroadStyle.wordsText(list.leavingLine, size: 20).foregroundStyle(IronroadStyle.muted)
                            Spacer(minLength: 0)
                            if list.canRemove { removeButton }
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 14))
                .frame(minHeight: 88)
                .background { card(isChosen: false) }
                SwapArrows()
                    .stroke(TrainPalette.gold, lineWidth: 3)
                    .frame(width: 18, height: 24)
                    .padding(.top, 11)
                    .padding(.bottom, isPad ? 11 : 18)
                HStack(spacing: 6) {
                    Text(WorkoutLogCopy.sameMuscles)
                        .font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(IronroadStyle.muted)
                    Spacer(minLength: 0)
                    ForEach(list.skills, id: \.self) { SkillIcon(skill: $0).frame(width: 28, height: 28) }
                }
                .padding(.bottom, 8)
            }
        }
    }

    /// It takes no more height than the line it stands on, and a thumb has more than is drawn.
    private var removeButton: some View {
        Button(action: remove) {
            let shape = RoundedRectangle(cornerRadius: 8)
            Text(WorkoutLogCopy.remove)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(TrainPalette.failure)
                .frame(width: 84, height: 28)
                .background { shape.fill(TrainPalette.quiet).overlay { shape.strokeBorder(TrainPalette.quietEdge) } }
                .frame(width: 100, height: 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -10)
        .accessibilityIdentifier("train.list.remove")
    }

    // MARK: - The exercises

    /// The one that leaves, and so many of those that may come.
    private func choices(_ most: Int, columns: Int) -> some View {
        let offered = Array(list.alike.prefix(most))
        return VStack(spacing: 0) {
            leaving
            VStack(spacing: 9) {
                ForEach(Array(stride(from: 0, to: offered.count, by: columns)), id: \.self) { first in
                    HStack(alignment: .top, spacing: 9) {
                        ForEach(first..<(first + columns), id: \.self) { place in
                            // An empty place keeps the last card as wide as the others.
                            if place < offered.count { row(offered[place]) } else { Color.clear.frame(height: 1) }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, isPad ? 4 : 14)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private func rows(columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9, alignment: .top), count: columns), spacing: 9) {
            ForEach(shown) { row($0) }
            MakeOwnExercise(search: words, isTile: false, make: make)
        }
    }

    /// `PadRoutine`'s: the picture large, and a green tick on what the routine has.
    private func cards(columns: Int, _ toggle: @escaping (TrainExerciseListing) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
            ForEach(shown) { listing in
                let isHere = list.state(listing) == .alreadyHere, name = listing.title
                Button { toggle(listing) } label: {
                    VStack(spacing: 4) {
                        TrainExerciseArt(templateID: listing.id, staysInside: true).frame(width: 112, height: 112)
                        IronroadStyle.wordsText(name, size: name.count > 22 ? 17 : 20)
                            .foregroundStyle(isHere ? IronroadStyle.figure : IronroadStyle.cream)
                        if !isHere { IronroadStyle.wordsText(list.line(listing), size: 17).foregroundStyle(IronroadStyle.muted) }
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .frame(maxWidth: .infinity, minHeight: 182)
                    .background { card(isChosen: isHere) }
                    .overlay(alignment: .topTrailing) {
                        if isHere {
                            TrainCheck().stroke(Color(hex: 0xD9FFE6), lineWidth: 2.5).frame(width: 14, height: 11)
                                .frame(width: 28, height: 28)
                                .background { Circle().fill(Color(hex: 0x2F6B3D)).overlay { Circle().strokeBorder(TrainPalette.good) } }
                                .padding(8)
                                .transition(.scale)
                        }
                    }
                    .animation(.easeOut(duration: 0.22), value: isHere)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("train.list.card")
                .overlay(alignment: .topLeading) { pencil(listing) }
            }
            MakeOwnExercise(search: words, isTile: true, make: make)
        }
    }

    private func row(_ listing: TrainExerciseListing) -> some View {
        let isHere = list.state(listing) == .alreadyHere, place = chosen.firstIndex(of: listing.id)
        let picture: CGFloat = isAlike ? 76 : 60
        return Button {
            if takesOne { choose([listing]) } else { chosen = ExerciseListPresentation.toggled(listing.id, in: chosen) }
        } label: {
            HStack(spacing: 12) {
                TrainExerciseArt(templateID: listing.id, staysInside: isAlike).frame(width: picture, height: picture)
                words(listing.title, list.line(listing), size: isAlike ? 26 : 23)
                // Room for its pencil, which is a button of its own.
                if listing.own != nil { Color.clear.frame(width: 44, height: 44) }
                if !takesOne { marker(place, isHere: isHere) }
            }
            .padding(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 14))
            .frame(minHeight: isAlike ? 88 : 78)
            .background { card(isChosen: place != nil) }
            .opacity(isHere ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isHere)
        .accessibilityIdentifier("train.list.exercise")
        .overlay(alignment: .trailing) { pencil(listing).padding(.trailing, takesOne ? 14 : 58) }
    }

    private func words(_ name: String, _ line: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            IronroadStyle.wordsText(name, size: size).foregroundStyle(IronroadStyle.cream)
            IronroadStyle.wordsText(line, size: 20).foregroundStyle(IronroadStyle.muted)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// An empty ring, or a gold disc with its number in the order tapped.
    private func marker(_ place: Int?, isHere: Bool) -> some View {
        ZStack {
            if isHere {
                TrainCheck().stroke(TrainPalette.good, lineWidth: 3).frame(width: 18, height: 13)
            } else {
                Circle().strokeBorder(TrainPalette.quietEdge, lineWidth: 2)
                if let place {
                    Circle().fill(IronroadStyle.figure)
                        .overlay {
                            Text("\(place + 1)").font(IronroadStyle.gameFont(size: 23)).foregroundStyle(Color(hex: 0x241A08))
                        }
                        .transition(.scale)
                }
            }
        }
        .frame(width: 32, height: 32)
        .animation(.easeOut(duration: 0.2), value: place != nil)
    }

    private func card(isChosen: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return shape.fill(TrainPalette.card)
            .overlay { shape.strokeBorder(isChosen ? TrainPalette.gold : TrainPalette.edge, lineWidth: isChosen ? 2 : 1) }
    }

    // MARK: - Along the foot

    @ViewBuilder
    private var foot: some View {
        if isAlike {
            Button(WorkoutLogCopy.allExercises) { showsAll = true }
                .buttonStyle(TrainQuietButtonStyle(height: 56, text: 24))
                .accessibilityIdentifier("train.list.all")
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        } else if !chosen.isEmpty {
            Button(WorkoutLogCopy.add(chosen.count)) {
                choose(chosen.compactMap { id in list.exercises.first { $0.id == id } })
            }
            .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
            .accessibilityIdentifier("train.list.add")
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}

/// One down and one up, from the exercise that leaves to those that may come.
private struct SwapArrows: Shape {
    func path(in rect: CGRect) -> Path {
        // Drawn on the board's grid of 18 by 24.
        let scale = CGAffineTransform(scaleX: rect.width / 18, y: rect.height / 24).concatenating(.init(translationX: rect.minX, y: rect.minY))
        return Path { path in
            for line in [[(6, 1), (6, 23)], [(0, 17), (6, 24), (12, 17)], [(18, 25), (18, 3)], [(12, 9), (18, 2), (24, 9)]] as [[(CGFloat, CGFloat)]] {
                path.move(to: CGPoint(x: line[0].0, y: line[0].1))
                for point in line.dropFirst() { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
            }
        }
        .applying(scale)
    }
}

/// The end of a workout's exercises: a way to more of them.
struct AddExercisesButton: View {
    var height: CGFloat = 60
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                TrainPlus().stroke(IronroadStyle.figure, lineWidth: 3).frame(width: 16, height: 16)
                Text(WorkoutLogCopy.addExercises).font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.cream)
            }
            .frame(maxWidth: .infinity, minHeight: height)
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(TrainPalette.quietEdge, style: StrokeStyle(lineWidth: 2, dash: [7, 5])) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.add-exercises")
    }
}

extension LiveWorkoutScreen {
    /// A list from an older server is empty, and then there is nothing to choose from.
    var offersExercises: Bool { !store.exerciseList.exercises.isEmpty }

    var openList: ExerciseListPresentation? {
        let choice: ExerciseListPresentation.Choice? = switch place.panel {
        case .swap(let block) where workout.canSwap(block): .swap(block)
        case .addExercises: .add
        default: nil
        }
        return choice.map { ExerciseListPresentation(choice: $0, workout: workout, exercises: store.exerciseList.exercises) }
    }

    func exerciseList(_ list: ExerciseListPresentation) -> some View {
        ExerciseListScreen(list: list, store: store.exerciseList, place: place, isPad: isPad, cancel: { place.panel = nil }, remove: {
            place.panel = nil
            if let leaving = list.leaving { store.remove(block: leaving.id) }
        }, choose: { chosen in
            place.panel = nil
            if let leaving = list.leaving, let one = chosen.first { store.swap(block: leaving.id, for: one) } else { store.add(chosen) }
        })
        // Another choice is another list, with nothing typed or chosen in it.
        .id(list.leaving?.id)
    }

    @ViewBuilder
    func swapButton(_ block: LiveWorkout.Block?, height: CGFloat, width: CGFloat? = nil, text: CGFloat = 26) -> some View {
        if offersExercises, let block, workout.canSwap(block.id) {
            Button(WorkoutLogCopy.swap) { place.panel = .swap(block.id) }
                .buttonStyle(TrainQuietButtonStyle(width: width, height: height, text: text))
                .accessibilityIdentifier("train.swap")
        }
    }

    @ViewBuilder
    var addButton: some View {
        if offersExercises { AddExercisesButton { place.panel = .addExercises } }
    }

    /// Whatever joined with no signal is priced when there is one.
    func priceNew() async {
        guard workout.unpriced != nil else { return }
        while await !store.priceNew() {
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
        }
    }
}

/// Exercise and routine searches share the same way back and the same field.
struct TrainListHeading: View {
    let title: String
    var purpose: String?
    let identifier: String
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                if let purpose {
                    Text(purpose).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream).lineLimit(1).fixedSize()
                }
                IronroadStyle.wordsText(title, size: 34)
                    .font(IronroadStyle.gameFont(size: 34))
                    .foregroundStyle(IronroadStyle.figure)
            }
            Spacer(minLength: 0)
            Button(WorkoutLogCopy.cancel, action: cancel)
                .buttonStyle(TrainQuietButtonStyle(width: 84, height: 44, text: 20))
                .accessibilityIdentifier(identifier)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
    }
}

struct TrainListField: View {
    @Binding var search: String
    let focus: FocusState<Bool>.Binding
    let prompt: String
    let identifier: String

    var body: some View {
        HStack(spacing: 12) {
            TrainGlass().stroke(IronroadStyle.muted, lineWidth: 2.5).frame(width: 17, height: 17)
            TextField("", text: $search, prompt: Text(prompt).foregroundStyle(IronroadStyle.muted))
                .font(IronroadStyle.gameFont(size: 23))
                .foregroundStyle(IronroadStyle.cream)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused(focus)
                .accessibilityIdentifier(identifier)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background {
            let shape = RoundedRectangle(cornerRadius: 9)
            shape.fill(TrainPalette.picture).overlay { shape.strokeBorder(TrainPalette.quietEdge) }
        }
        .padding(.horizontal, 16)
    }
}
