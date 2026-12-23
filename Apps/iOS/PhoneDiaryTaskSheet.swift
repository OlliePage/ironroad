import IronroadCore
import SwiftUI

/// The half-height sheet an open diary task opens (TestFlight
/// AKSrT0o4n0Z_iKlVtxNlBf0): how far along the task is, then a set or outing
/// that would earn it, stepped like a planned set in the XP forecast, and the
/// exercises that count. Every step still earns the task (`DiaryExample`).
struct PhoneDiaryTaskSheet: View {
    let sheet: DiaryTaskSheet
    @State private var example: DiaryExample?

    init(sheet: DiaryTaskSheet) {
        self.sheet = sheet
        _example = State(initialValue: sheet.example)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                task
                if let example { card(example) }
                if let note = sheet.note { line(note, IronroadStyle.muted) }
                if !sheet.exercises.isEmpty { exercises }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(IronroadStyle.background)
        .containerIdentifier("notice-board.diary-sheet")
        .preferredColorScheme(.dark)
    }

    private var task: some View {
        VStack(alignment: .leading, spacing: 6) {
            line(sheet.text, size: 20)
            if let detail = sheet.detail { line(detail, IronroadStyle.muted) }
            if let fraction = sheet.progressFraction {
                ProgressView(value: fraction).tint(IronroadStyle.lagging)
            }
            if let progressText = sheet.progressText { line(progressText, IronroadStyle.muted) }
            if let countedLine = sheet.countedLine { line(countedLine, IronroadStyle.muted) }
        }
    }

    private func card(_ example: DiaryExample) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(DiaryCopy.exampleHeading)
            if let exercise = sheet.exampleExercise { line(exercise) }
            line(example.sentence, IronroadStyle.figure, size: 18)
                .accessibilityIdentifier("notice-board.diary-sheet.example")
            ForEach(Array(example.numbers.enumerated()), id: \.offset) { index, number in
                HStack(spacing: 8) {
                    if number.moves { step(.down, index, in: example) }
                    VStack(spacing: 0) {
                        if let name = number.name { line(name, size: 13) }
                        line(number.figure, IronroadStyle.figure, size: 24)
                        Text(number.unitWord).ironroadText(.label).textCase(.uppercase).lineLimit(1)
                            .foregroundStyle(IronroadStyle.muted)
                    }
                    .frame(maxWidth: .infinity)
                    if number.moves { step(.up, index, in: example) }
                }
            }
        }
        .padding(10)
        .background(IronroadStyle.phoneRail, in: RoundedRectangle(cornerRadius: 8))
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
            SectionLabel(sheet.exercisesHeading)
            ForEach(sheet.exercises, id: \.self) { line($0) }
            if let more = sheet.moreExercises { line(more, IronroadStyle.muted) }
        }
    }

    /// Any of these may carry a grouped figure ("Move 5,000 kg on the bar in
    /// one sitting."), whose comma the house face cannot draw itself.
    private func line(_ text: String, _ colour: Color = IronroadStyle.cream, size: CGFloat = 15) -> some View {
        IronroadStyle.numberText(text, size: size).foregroundStyle(colour).fixedSize(horizontal: false, vertical: true)
    }
}
