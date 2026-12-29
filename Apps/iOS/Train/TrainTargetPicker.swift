import IronroadCore
import SwiftUI

/// "About 41 min at your usual pace". It keeps its room when it has nothing to say.
struct TargetAbout: View {
    let words: String?
    var isPad = false

    var body: some View {
        let size: CGFloat = isPad ? 20 : 18
        IronroadStyle.wordsText(words ?? "", size: size)
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(IronroadStyle.muted)
            .fixedSize()
            .frame(height: size)
            .accessibilityIdentifier("train.target.about")
    }
}

/// How far, how long or neither, chosen before START: three choices over minus,
/// the figure and plus. A press on the figure opens the number keys in its place.
struct TrainTargetPicker: View {
    @Binding var aim: RunAim
    /// "About 2.6 km at your usual pace". Nil where it is not known.
    let about: String?
    var isPad = false
    /// Over the list on an iPhone, which has the words beside its heading instead.
    var isClose = false

    /// Nil while the figure stands.
    @State private var typed: String?
    /// What holds until something that can be set is typed.
    @State private var before = RunAim()
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            choices
            Group {
                if aim.choice == RunAim.Choice.none { Color.clear } else { figure }
            }
            // It keeps its room with no target, so that nothing below it moves.
            .frame(height: isPad ? 64 : 48)
            .padding(.top, isClose ? 8 : 16)
            if !isClose { TargetAbout(words: about, isPad: isPad).padding(.top, 10) }
        }
        .onChange(of: isTyping) { _, isTyping in if !isTyping { typed = nil } }
        .onChange(of: aim.kind) { stopTyping() }
    }

    // MARK: - The choice

    private var choices: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return HStack(spacing: 0) {
            ForEach(RunAim.Choice.allCases, id: \.self) { choice in
                Button(RunCopy.title(choice)) {
                    stopTyping()
                    aim.choice = choice
                }
                .buttonStyle(TargetChoiceStyle(isChosen: choice == aim.choice, text: isPad ? 22 : 21))
                .accessibilityIdentifier("train.target.\(choice.rawValue)")
            }
        }
        .frame(height: isPad ? 50 : 44)
        .background(TrainPalette.row)
        .clipShape(shape)
        .overlay { shape.strokeBorder(TrainPalette.quietEdge).allowsHitTesting(false) }
    }

    // MARK: - The figure

    private var figure: some View {
        HStack(spacing: 8) {
            // Only what is typed counts while the keys are up. Its room stays.
            step("−", by: -1, isOpen: aim.canGoLess, id: "train.target.less")
                .opacity(typed == nil ? 1 : 0).disabled(typed != nil)
            Group {
                if typed == nil { shown } else { field }
            }
            .frame(maxWidth: .infinity)
            if typed == nil {
                step("+", by: 1, isOpen: aim.canGoMore, id: "train.target.more")
            } else {
                Button(WorkoutLogCopy.done) { stopTyping() }
                    .buttonStyle(TrainQuietButtonStyle(width: stepWidth, height: isPad ? 64 : 48, text: isPad ? 24 : 20))
                    .frame(width: stepWidth)
                    .accessibilityIdentifier("train.target.done")
            }
        }
    }

    private var size: CGFloat { isPad ? 60 : 44 }
    private var stepWidth: CGFloat { isPad ? 100 : 76 }

    private var shown: some View {
        Button {
            before = aim
            typed = ""
        } label: {
            IronroadStyle.numberText(aim.words, size: size)
                .font(IronroadStyle.gameFont(size: size))
                .foregroundStyle(IronroadStyle.figure)
                .fixedSize()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.target.figure")
    }

    /// The figure's own place, with the unit beside it.
    private var field: some View {
        HStack(alignment: .firstTextBaseline, spacing: size / 5) {
            // The row is measured by these words, which are not seen: a field tells its own width late, and the unit was then placed by
            // the width it had before (`TrainRunFinish.box`).
            measure
                .font(IronroadStyle.gameFont(size: size))
                .fixedSize()
                .hidden()
                .overlay {
                    TextField("", text: Binding(get: { typed ?? "" }, set: { change($0) }), prompt: prompt)
                        .font(IronroadStyle.gameFont(size: size))
                        .foregroundStyle(IronroadStyle.figure)
                        .tint(IronroadStyle.figure)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(isPad ? .numbersAndPunctuation : before.typedUnit == RunCopy.kilometresHead ? .decimalPad : .numberPad)
                        .autocorrectionDisabled()
                        .fixedSize(horizontal: false, vertical: true)
                        .focused($isTyping)
                        .onSubmit { stopTyping() }
                        .onAppear { isTyping = true }
                        .accessibilityIdentifier("train.target.typed")
                        // Room for the cursor, and for a figure as it is typed.
                        .padding(.leading, -10)
                }
            Text(before.typedUnit ?? "")
                .font(IronroadStyle.gameFont(size: size))
                .foregroundStyle(IronroadStyle.figure)
                .fixedSize()
        }
    }

    /// What stands in the field: what is typed, or else what it was.
    private var measure: Text { typed.flatMap { $0.isEmpty ? nil : Text(verbatim: $0) } ?? prompt }

    private var prompt: Text {
        IronroadStyle.numberText(before.drum.map { before.words($0.value, isChosen: false) } ?? "", size: size)
            .foregroundStyle(IronroadStyle.figure.opacity(0.45))
    }

    private func step(_ words: String, by: Int, isOpen: Bool, id: String) -> some View {
        Button(words) { aim.step(by) }
            .buttonStyle(TrainQuietButtonStyle(width: stepWidth, height: isPad ? 64 : 48, text: isPad ? 36 : 28))
            .frame(width: stepWidth)
            // Held, it goes on by itself: 42 is a long way from 5.
            .buttonRepeatBehavior(.enabled)
            .opacity(isOpen ? 1 : 0.35)
            .disabled(!isOpen)
            .accessibilityIdentifier(id)
    }

    /// Taken as it is typed, so that START has it with the keys still up.
    private func change(_ words: String) {
        guard typed != nil else { return }
        typed = words
        var next = before
        next.type(words)
        aim = next
    }

    private func stopTyping() {
        typed = nil
        isTyping = false
    }
}

/// One of the three, square against its neighbours inside their one edge.
private struct TargetChoiceStyle: ButtonStyle {
    let isChosen: Bool
    let text: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: text))
            .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isChosen ? IronroadStyle.phoneSelectedTile : .clear)
            .brightness(configuration.isPressed ? 0.08 : 0)
            .contentShape(Rectangle())
    }
}
