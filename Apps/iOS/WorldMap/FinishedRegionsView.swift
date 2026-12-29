import IronroadCore
import SwiftUI

/// What the chart is drawn with.
enum ParchmentPaint {
    static let ink = Color(red: 0.30, green: 0.21, blue: 0.12)
    static let paper = Color(red: 0.89, green: 0.80, blue: 0.63)
    static let seal = Color(red: 0.51, green: 0.23, blue: 0.16)
}

/// The roads that are closed behind the player, written on the chart's paper:
/// when each boss fell, how long the road was, and what stayed on it.
struct FinishedRegionsView: View {
    let page: FinishedRegionsPresentation

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                words(FinishedRegionsPresentation.title, size: 24)
                ForEach(page.rows) { row in entry(row) }
            }
            .padding(14)
            .padding(.bottom, 48)
        }
        .background(ParchmentPaint.paper)
        .containerIdentifier("phone.route-map.finished")
    }

    private func entry(_ row: FinishedRegionsPresentation.Row) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Rectangle().fill(ParchmentPaint.ink.opacity(0.45)).frame(height: 1)
            words(row.name, size: 20)
            words(row.ended, size: 15)
            words(row.legs, size: 15)
            words(row.lossTitle, size: 15, ParchmentPaint.seal)
            ForEach(row.lost, id: \.itemID) { stack in
                HStack(spacing: 10) {
                    ItemArtwork(itemID: stack.itemID, fit: .slot).frame(width: 32, height: 32)
                    words(ItemCatalog.name(of: stack.itemID), size: 15)
                    Spacer(minLength: 8)
                    IronroadStyle.numberText("×\(stack.quantity)", size: 15).foregroundStyle(ParchmentPaint.seal)
                }
            }
        }
        .accessibilityIdentifier("phone.route-map.finished.\(row.id)")
    }

    private func words(_ line: String, size: CGFloat, _ colour: Color = ParchmentPaint.ink) -> some View {
        IronroadStyle.wordsText(line, size: size)
            .foregroundStyle(colour)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Turns the chart over to the finished regions, and back.
struct FinishedRegionsTab: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            IronroadStyle.wordsText(title, size: 18)
                .foregroundStyle(ParchmentPaint.ink)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(ParchmentPaint.paper.opacity(0.95), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(ParchmentPaint.ink.opacity(0.5)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.route-map.turn-over")
    }
}
