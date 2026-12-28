import IronroadCore
import SwiftUI

/// An exercise in no list: what it is called, what it works and what is
/// counted, on one page in the place of the list. The same page corrects one.
struct OwnExercisePage: View {
    let store: TrainExerciseListStore
    @Binding var form: OwnExerciseForm
    let isPad: Bool
    let cancel: () -> Void
    /// The server has it, new or corrected.
    let kept: (TrainExerciseListing) -> Void
    /// It has been removed, with its Undo on the list.
    let removed: () -> Void

    @State private var isAsking = false
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            heading
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        name
                        question(WorkoutLogCopy.whatItWorks)
                        muscles(columns: proxy.size.width < 560 ? 4 : 6)
                        line(WorkoutLogCopy.mainOneFirst).foregroundStyle(IronroadStyle.muted).padding(.top, 10)
                        question(WorkoutLogCopy.whatYouCount)
                        if form.kept == nil { count } else { line(WorkoutLogCopy.counted(form.counted), size: 23).foregroundStyle(IronroadStyle.cream) }
                        if form.kept != nil { remove }
                    }
                    .padding(EdgeInsets(top: isPad ? 10 : 18, leading: 16, bottom: 16, trailing: 16))
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
            foot
        }
        // Nothing on it moves for the keyboard: the name is above it, and a tap on a muscle puts it away.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .contentShape(Rectangle())
        .onTapGesture { isTyping = false }
        .containerIdentifier("train.own")
        #if DEBUG
        .onAppear { if TrainFixture.board == .ownTyping { isTyping = true } }
        #endif
    }

    private var heading: some View {
        HStack(spacing: 12) {
            Text(WorkoutLogCopy.ownExercise)
                .font(IronroadStyle.gameFont(size: isPad ? 28 : 30))
                .foregroundStyle(IronroadStyle.figure)
            Spacer(minLength: 0)
            Button(WorkoutLogCopy.cancel, action: cancel)
                .buttonStyle(TrainQuietButtonStyle(width: 84, height: 44, text: 20))
                .accessibilityIdentifier("train.own.cancel")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
    }

    private var name: some View {
        HStack(spacing: 12) {
            TrainExerciseArt(templateID: nil).frame(width: 48, height: 48)
            TextField("", text: $form.name, prompt: Text(WorkoutLogCopy.name).foregroundStyle(IronroadStyle.muted), axis: .vertical)
                .lineLimit(1...3)
                .font(IronroadStyle.gameFont(size: form.name.count > 24 ? 22 : 26))
                .foregroundStyle(IronroadStyle.cream)
                .tint(IronroadStyle.figure)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isTyping)
                .onChange(of: form.name) { _, typed in
                    // A field of more than one line gives Return as a new line, and here it means done.
                    guard typed.contains(where: \.isNewline) else { return }
                    form.name = typed.filter { !$0.isNewline }
                    isTyping = false
                }
                .accessibilityIdentifier("train.own.name")
        }
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 14))
        .frame(minHeight: 64)
        .background {
            let shape = RoundedRectangle(cornerRadius: 10)
            shape.fill(TrainPalette.nameBox).overlay { shape.strokeBorder(TrainPalette.quietEdge) }
        }
        .contentShape(Rectangle())
        .onTapGesture { isTyping = true }
    }

    private func question(_ words: String) -> some View {
        Text(words)
            .font(IronroadStyle.gameFont(size: 26))
            .foregroundStyle(IronroadStyle.figure)
            .padding(.top, 22)
            .padding(.bottom, 10)
    }

    private func line(_ words: String, size: CGFloat = 20) -> some View {
        IronroadStyle.wordsText(words, size: size).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - What it works

    /// All eleven, in the board's order.
    private static let muscles: [Skill] = [.chest, .back, .shoulders, .biceps, .triceps, .forearms, .core, .quads, .hamstrings, .glutes, .calves]

    private func muscles(columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(Self.muscles, id: \.self) { muscle($0) }
        }
    }

    private func muscle(_ muscle: Skill) -> some View {
        let place = form.muscles.firstIndex(of: muscle), isMain = place == 0
        let isShut = place == nil && form.isFull
        return Button {
            isTyping = false
            form.tap(muscle)
        } label: {
            VStack(spacing: 4) {
                SkillIcon(skill: muscle).frame(width: 44, height: 44)
                Text(muscle.displayName)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(isMain ? IronroadStyle.figure : place == nil ? IronroadStyle.muted : IronroadStyle.cream)
                    .fixedSize()
            }
            .frame(maxWidth: .infinity, minHeight: 88)
            .background {
                let shape = RoundedRectangle(cornerRadius: 9)
                shape.fill(isMain ? TrainPalette.mainMuscle : place == nil ? TrainPalette.row : TrainPalette.otherMuscle)
                    .overlay {
                        shape.strokeBorder(isMain ? IronroadStyle.figure : place == nil ? TrainPalette.edge : TrainPalette.gold, lineWidth: place == nil ? 1 : 2)
                    }
            }
            .opacity(isShut ? 0.38 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isShut)
        .accessibilityIdentifier("train.own.muscle.\(muscle.rawValue)")
    }

    // MARK: - What is counted

    private var count: some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        return HStack(spacing: 0) {
            ForEach(OwnExercise.Counted.allCases, id: \.self) { counted in
                let isLit = form.counted == counted
                Button {
                    isTyping = false
                    form.count(counted)
                } label: {
                    Text(WorkoutLogCopy.counted(counted))
                        .font(IronroadStyle.gameFont(size: 21))
                        .foregroundStyle(isLit ? IronroadStyle.figure : IronroadStyle.muted)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(isLit ? TrainPalette.litChoice : TrainPalette.row)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("train.own.counted.\(counted.rawValue)")
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(TrainPalette.quietEdge) }
    }

    /// It asks nothing first: Undo stands on the list it goes back to.
    private var remove: some View {
        Button {
            ask {
                if let problem = await store.remove(id: form.id) { form.problem = problem } else { removed() }
            }
        } label: {
            Text(WorkoutLogCopy.removeExercise)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(TrainPalette.failure)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .padding(.top, 22)
        .accessibilityIdentifier("train.own.remove")
    }

    // MARK: - Along the foot

    private var foot: some View {
        let exercise = form.exercise
        return VStack(spacing: 12) {
            if let problem = form.problem {
                line(WorkoutLogCopy.ownExerciseProblem(problem))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("train.own.problem")
            }
            Button(form.kept == nil ? WorkoutLogCopy.addOne : WorkoutLogCopy.saveOne) {
                guard let exercise else { return }
                isTyping = false
                ask {
                    switch await store.save(exercise) {
                    case .kept(let listing): kept(listing)
                    case .problem(let problem): form.problem = problem
                    }
                }
            }
            .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
            .opacity(exercise == nil || isAsking ? 0.38 : 1)
            .allowsHitTesting(exercise != nil && !isAsking)
            .accessibilityIdentifier("train.own.add")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func ask(_ question: @escaping @MainActor () async -> Void) {
        guard !isAsking else { return }
        isAsking = true
        form.problem = nil
        Task {
            await question()
            isAsking = false
        }
    }
}

extension TrainPalette {
    static let nameBox = Color(hex: 0x1A150E)
    static let mainMuscle = Color(hex: 0x3A2C14)
    static let otherMuscle = Color(hex: 0x2B2417)
    static let litChoice = Color(hex: 0x77502B)
}

/// The last thing in every list: a way to one that is not there.
struct MakeOwnExercise: View {
    /// What was searched for, or nothing.
    let search: String
    /// A tile among the iPad's cards, or a row.
    let isTile: Bool
    let make: () -> Void

    private var words: (name: String, line: String) {
        search.isEmpty ? (WorkoutLogCopy.makeOwn, WorkoutLogCopy.notHere) : (search, WorkoutLogCopy.makeThisOwn)
    }

    var body: some View {
        Button(action: make) {
            Group {
                if isTile {
                    VStack(spacing: 6) {
                        TrainExerciseArt(templateID: nil).frame(width: 84, height: 84)
                        text(20, 17)
                    }
                    .multilineTextAlignment(.center)
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 182)
                } else {
                    HStack(spacing: 12) {
                        TrainExerciseArt(templateID: nil).frame(width: 60, height: 60)
                        text(23, 20).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 14))
                    .frame(minHeight: 78)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: isTile ? 8 : 9).strokeBorder(TrainPalette.quietEdge, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.list.make-own")
    }

    private func text(_ name: CGFloat, _ line: CGFloat) -> some View {
        VStack(alignment: isTile ? .center : .leading, spacing: 0) {
            IronroadStyle.wordsText(words.name, size: name).foregroundStyle(IronroadStyle.cream)
            IronroadStyle.wordsText(words.line, size: line).foregroundStyle(IronroadStyle.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
