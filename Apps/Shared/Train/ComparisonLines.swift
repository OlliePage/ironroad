import IronroadCore
import SwiftUI

/// How a workout in the Log stands beside the last one, better and worse alike: "571 XP less than last time",
/// "4 sets beat last time, 2 fell short", "11 of 16 sets done", "Stopped at 3.20 of 5 km".
struct ComparisonLines: View {
    let lines: [ComparisonLine]
    let size: CGFloat
    /// The Log's own word for it on each device.
    var same = IronroadStyle.muted

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(lines) { line in
                    text(line)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("log.beside-last-time")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func text(_ line: ComparisonLine) -> Text {
        line.parts.reduce(Text(verbatim: "")) { words, part in
            Text("\(words)\(IronroadStyle.wordsText(part.besideWords, size: size).foregroundStyle(colour(part.tone)))")
        }
    }

    private func colour(_ tone: ComparisonLine.Tone) -> Color {
        switch tone {
        case .better: Color(hex: 0x4CE887)
        case .worse: IronroadStyle.lagging
        case .same: same
        }
    }
}
