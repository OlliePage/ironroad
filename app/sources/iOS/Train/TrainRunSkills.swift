import IronroadCore
import SwiftUI

/// From one level to another.
struct LevelArrow: View {
    var scale: CGFloat = 1
    var colour: Color = TrainPalette.good

    var body: some View {
        Path { path in
            path.addLines([CGPoint(x: 0, y: 5.5), CGPoint(x: 9, y: 5.5)])
            path.addLines([CGPoint(x: 6, y: 1), CGPoint(x: 10.5, y: 5.5), CGPoint(x: 6, y: 10)])
        }
        .applying(CGAffineTransform(scaleX: scale, y: scale))
        .stroke(colour, lineWidth: 2.4 * scale)
        .frame(width: 13 * scale, height: 11 * scale)
    }
}

/// "13", or "13 → 17" once this has brought it there.
struct LevelSteps: View {
    let from: Int, to: Int
    let size: CGFloat
    var gap: CGFloat = 5

    var body: some View {
        HStack(spacing: gap) {
            Text(String(from)).foregroundStyle(IronroadStyle.figure)
            if to > from {
                LevelArrow(scale: max(1, size / 20)).padding(.top, 3)
                Text(String(to)).foregroundStyle(TrainPalette.good)
            }
        }
        .font(IronroadStyle.gameFont(size: size))
        .lineLimit(1)
        .fixedSize()
    }
}

/// How full a level is.
struct SkillBar: View {
    let progress: Double
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            TrainPalette.roadGround
                .overlay(alignment: .leading) {
                    TrainPalette.good
                        .overlay(alignment: .top) { Color(hex: 0x8BF5B2).frame(height: (height * 0.35).rounded()) }
                        .frame(width: progress > 0 ? max(3, proxy.size.width * CGFloat(progress)) : 0)
                }
                .clipShape(RoundedRectangle(cornerRadius: min(4, height / 2)))
        }
        .frame(height: height)
    }
}

/// What the run has done for each skill so far, under its figures: boards `LevelsRun` and, where there are
/// more skills than a column has room for, `LevelsRow`.
struct RunSkillRows: View {
    let rows: [RunSkillRow]
    var scale: CGFloat = 1

    static let mostInAColumn = 5

    var body: some View {
        if rows.count > Self.mostInAColumn {
            Grid(horizontalSpacing: 16 * scale, verticalSpacing: 0) {
                ForEach(Array(stride(from: 0, to: rows.count, by: 2)), id: \.self) { first in
                    GridRow {
                        short(rows[first])
                        if first + 1 < rows.count { short(rows[first + 1]) } else { Color.clear.frame(height: 1) }
                    }
                }
            }
        } else {
            VStack(spacing: 0) { ForEach(rows) { long($0) } }
        }
    }

    private func short(_ row: RunSkillRow) -> some View {
        HStack(spacing: 7 * scale) {
            SkillIcon(skill: row.skill).frame(width: 25 * scale, height: 25 * scale)
            VStack(spacing: 2 * scale) {
                HStack(spacing: 4 * scale) {
                    Text(row.skill.displayName).font(IronroadStyle.gameFont(size: 17 * scale)).foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    LevelSteps(from: row.level, to: row.newLevel, size: 17 * scale, gap: 4 * scale)
                }
                .frame(height: 18 * scale)
                SkillBar(progress: row.newProgress, height: 6 * scale)
            }
        }
        .frame(height: 31 * scale)
        .containerIdentifier("train.run.skill.\(row.skill.rawValue)")
    }

    private func long(_ row: RunSkillRow) -> some View {
        HStack(spacing: 9 * scale) {
            SkillIcon(skill: row.skill).frame(width: 26 * scale, height: 26 * scale)
            HStack(spacing: 5 * scale) {
                Text(row.skill.displayName).font(IronroadStyle.gameFont(size: 20 * scale)).foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1).minimumScaleFactor(0.7)
                LevelSteps(from: row.level, to: row.newLevel, size: 20 * scale)
            }
            .frame(width: 166 * scale, alignment: .leading)
            SkillBar(progress: row.newProgress, height: 12 * scale)
            IronroadStyle.numberText(row.toPay, size: 20 * scale).font(IronroadStyle.gameFont(size: 20 * scale)).foregroundStyle(IronroadStyle.figure)
                .fixedSize()
                .frame(minWidth: 58 * scale, alignment: .trailing)
        }
        .frame(height: 26 * scale)
        .containerIdentifier("train.run.skill.\(row.skill.rawValue)")
    }
}
