import IronroadCore
import SwiftUI

/// The half-height sheet an open diary task opens (TestFlight
/// AKSrT0o4n0Z_iKlVtxNlBf0): how far along the task is and how far short the
/// best so far falls, then a set or outing that would earn it, stepped like a planned set in the XP forecast, and the
/// exercises that count. Every step still earns the task (`DiaryExample`).
struct PhoneDiaryTaskSheet: View {
    let sheet: DiaryTaskSheet
    @Binding var example: DiaryExample?

    var body: some View {
        ScrollView {
            DiaryTaskDetail(sheet: sheet, example: $example)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(IronroadStyle.background)
        .containerIdentifier("notice-board.diary-sheet")
        .preferredColorScheme(.dark)
    }
}

/// What the iPhone's sheet and the iPad's card both say about an open task.
struct DiaryTaskDetail: View {
    /// The house face's sizes, and what the example stands on.
    struct Look {
        var spacing: CGFloat = 14
        var task: CGFloat = 20
        var text: CGFloat = 15
        var label: CGFloat = IronroadStyle.TypeStyle.label.size
        var example: CGFloat = 18
        var figure: CGFloat = 24
        var liftName: CGFloat = 13
        var cardPadding: CGFloat = 10
        var isStone = false

        static let phone = Look()
        static let pad = Look(spacing: 18, task: 21, text: 16, label: 15, example: 21, figure: 26, liftName: 16,
                              cardPadding: 14, isStone: true)
    }

    let sheet: DiaryTaskSheet
    @Binding var example: DiaryExample?
    var look = Look.phone

    var body: some View {
        VStack(alignment: .leading, spacing: look.spacing) {
            task
            if let example { card(example) }
            if let note = sheet.note { line(note, IronroadStyle.muted) }
            if !sheet.exercises.isEmpty { exercises }
        }
    }

    private var task: some View {
        VStack(alignment: .leading, spacing: 6) {
            line(sheet.text, size: look.task)
            if let detail = sheet.detail { line(detail, IronroadStyle.muted) }
            if let fraction = sheet.progressFraction {
                if look.isStone {
                    PadDiaryBar(fraction: fraction, height: 8, fill: IronroadStyle.lagging, track: PadDiaryInk.cardWell)
                        .padding(.vertical, 4)
                } else {
                    ProgressView(value: fraction).tint(IronroadStyle.lagging)
                }
            }
            if let progressText = sheet.progressText { line(progressText, IronroadStyle.muted) }
            if let shortfall = sheet.shortfall {
                IronroadStyle.wordsText(look.isStone ? shortfall.figuresHeld : shortfall, size: look.text)
                    .foregroundStyle(IronroadStyle.lagging).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notice-board.diary-sheet.short")
            }
            if let countedLine = sheet.countedLine { line(countedLine, IronroadStyle.muted) }
        }
    }

    private func card(_ example: DiaryExample) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(DiaryCopy.exampleHeading, size: look.label)
            if let exercise = sheet.exampleExercise { line(exercise) }
            line(example.sentence, IronroadStyle.figure, size: look.example)
                .accessibilityIdentifier("notice-board.diary-sheet.example")
            if look.isStone {
                // The mini's card is too narrow for a lift's name between its buttons.
                ViewThatFits(in: .horizontal) {
                    VStack(spacing: 8) { figures(example, namesAbove: false) }
                    VStack(spacing: 8) { figures(example, namesAbove: true) }
                }
            } else {
                figures(example, namesAbove: false)
            }
        }
        .padding(look.cardPadding)
        .modifier(ExampleCard(isStone: look.isStone))
    }

    private func figures(_ example: DiaryExample, namesAbove: Bool) -> some View {
        ForEach(Array(example.numbers.enumerated()), id: \.offset) { index, number in
            if namesAbove {
                VStack(spacing: 4) {
                    if let name = number.name { line(name, size: look.liftName) }
                    stepper(number, index, in: example, spacing: 2, name: nil)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            } else {
                stepper(number, index, in: example, spacing: 8, name: number.name)
            }
        }
    }

    private func stepper(_ number: DiaryExample.Number, _ index: Int, in example: DiaryExample, spacing: CGFloat,
                         name: String?) -> some View {
        HStack(spacing: spacing) {
            if number.moves { step(.down, index, in: example) }
            VStack(spacing: 0) {
                if let name { line(name, size: look.liftName) }
                line(number.figure, IronroadStyle.figure, size: look.figure)
                Text(number.unitWord).ironroadText(.label, size: look.label).textCase(.uppercase).lineLimit(1)
                    .foregroundStyle(IronroadStyle.muted)
            }
            .frame(maxWidth: .infinity)
            if number.moves { step(.up, index, in: example) }
        }
    }

    private func step(_ direction: DiaryExample.Direction, _ index: Int, in example: DiaryExample) -> some View {
        let next = example.stepped(index, direction)
        return Button { self.example = next ?? example } label: {
            line((direction == .up ? "+" : "−") + example.numbers[index].stepWord).stepButtonPlate()
        }
        .buttonStyle(.plain)
        .disabled(next == nil)
        .opacity(next == nil ? 0.35 : 1)
        .accessibilityIdentifier("notice-board.diary-sheet.\(direction == .up ? "more" : "less").\(index)")
    }

    private var exercises: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(sheet.exercisesHeading, size: look.label)
            ForEach(sheet.exercises, id: \.self) { line($0) }
            if let more = sheet.moreExercises { line(more, IronroadStyle.muted) }
        }
    }

    /// Any of these may carry a grouped figure ("Move 5,000 kg on the bar in
    /// one sitting."), whose comma the house face cannot draw itself.
    private func line(_ text: String, _ colour: Color = IronroadStyle.cream, size: CGFloat? = nil) -> some View {
        IronroadStyle.numberText(look.isStone ? text.figuresHeld : text, size: size ?? look.text)
            .foregroundStyle(colour).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ExampleCard: ViewModifier {
    let isStone: Bool

    func body(content: Content) -> some View {
        if isStone {
            content.stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze.opacity(0.35),
                                 cornerRadius: 6, seed: 3_460)
        } else {
            content.background(IronroadStyle.phoneRail, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
