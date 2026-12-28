import IronroadCore
import SwiftUI

/// The four records of one lift on its own page, two in a row. A lift done once
/// says when they begin.
struct LiftRecordTiles: View {
    let tiles: [LiftRecordTile]
    let skill: Skill
    let isPad: Bool

    private var gap: CGFloat { isPad ? 12 : 10 }

    var body: some View {
        VStack(alignment: .leading, spacing: gap) {
            IronroadStyle.numberText(LiftRecordCopy.recordsHeading, size: 15).tracking(0.5).foregroundStyle(IronroadStyle.header)
                .padding(.top, 2)
            if tiles.isEmpty {
                surface(0) {
                    words(LiftRecordCopy.recordsEmpty, size: 17).foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("lift.records.empty")
                }
            }
            // The last of three has the row to itself.
            ForEach(Array(stride(from: 0, to: tiles.count, by: 2)), id: \.self) { first in
                HStack(spacing: gap) {
                    ForEach(tiles[first..<min(first + 2, tiles.count)]) { tile($0) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerIdentifier("lift.records")
    }

    private func tile(_ tile: LiftRecordTile) -> some View {
        surface(UInt64(LiftRecordKind.allCases.firstIndex(of: tile.kind) ?? 0)) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    PhoneNewBestRosette(size: 28)
                    // "one-rep" is one word, never two lines.
                    words(tile.name.replacingOccurrences(of: "one-rep", with: "one-\u{2060}rep"), size: 16)
                        .foregroundStyle(IronroadStyle.cream)
                }
                // Two lines of a name or one, the figures of a row stand level.
                .frame(minHeight: 36)
                IronroadStyle.numberText(tile.figure, size: 25).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityIdentifier("lift.record.\(tile.kind.rawValue)")
                if let source = tile.source { words(source, size: 15).foregroundStyle(IronroadStyle.muted) }
                words(tile.reached, size: 15).foregroundStyle(IronroadStyle.muted)
            }
        }
    }

    private func words(_ text: String, size: CGFloat) -> some View {
        IronroadStyle.wordsText(text, size: size).fixedSize(horizontal: false, vertical: true)
    }

    private func surface(_ seed: UInt64, @ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .stoneSurface(isPad ? IronroadStyle.phoneRail : IronroadStyle.phoneWell,
                          border: isPad ? IronroadStyle.phoneBevelDark : IronroadStyle.phoneBronze.opacity(0.6),
                          cornerRadius: isPad ? 7 : 4, seed: skill.designSeed &+ 2_810 &+ seed)
    }
}
