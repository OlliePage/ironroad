import IronroadCore
import SwiftUI

/// The row and the heading of `ChooserScreen`, the same whether the week is being planned or a workout begun.
struct ChooserHeading: View {
    let group: ChooserModel.Group
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.18)) { toggle() } } label: {
            HStack(spacing: 8) {
                PhoneLinkChevron().foregroundStyle(IronroadStyle.header).rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 14)
                Image(systemName: "folder").font(.system(size: 13)).foregroundStyle(Color(hex: 0xC8A060))
                IronroadStyle.wordsText(group.title, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(group.summary).font(IronroadStyle.font(.body, size: 17))
                    .foregroundStyle(group.isTicked ? IronroadStyle.figure : IronroadStyle.muted)
                    .fixedSize()
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chooser.folder.\(group.id)")
    }
}

/// A row that ticks, with a › that opens it in full.
struct ChooserRow: View {
    let row: ChooserModel.Row
    /// Closer, in the column of an iPad.
    var isTight = false
    let tick: () -> Void
    let open: () -> Void
    var openSmith: (() -> Void)? = nil

    /// Whether a column `width` wide has no room for the rows as an iPhone has them.
    static func isTight(in width: CGFloat) -> Bool { width < 380 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        HStack(spacing: 0) {
            Button(action: tick) { face }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chooser.row.\(row.id.identifier)")
            if case .routine(let id) = row.id {
                SmithRoutineMark(routineID: id, open: openSmith)
            }
            if row.hasPage {
                Button(action: open) {
                    PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
                        .frame(width: 44)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .overlay(alignment: .leading) { Rectangle().fill(IronroadStyle.frame).frame(width: 1) }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chooser.open.\(row.id.identifier)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(row.isTicked ? Color(hex: 0x3A2F1A) : IronroadStyle.darkLabel, in: shape)
        .overlay { shape.strokeBorder(row.isTicked ? IronroadStyle.figure : Color(hex: 0x4A3D2A), lineWidth: isTight ? 1 : 2) }
    }

    private var face: some View {
        HStack(spacing: 10) {
            box
            XPForecastPickIcon(topSkill: row.topSkill, box: isTight ? 38 : 42)
            VStack(alignment: .leading, spacing: isTight ? 0 : 2) {
                IronroadStyle.wordsText(row.title, size: isTight ? 20 : 23).font(IronroadStyle.font(.body, size: isTight ? 20 : 23))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text(row.meta).font(IronroadStyle.font(.body, size: small))
                        .foregroundStyle(row.isEstimated ? IronroadStyle.muted : IronroadStyle.lagging)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    if row.isFromHevy { HevyMark(size: 30, isTag: true) }
                    Spacer(minLength: 4)
                    if let xp = row.xpText { IronroadStyle.numberText(xp, size: 16).foregroundStyle(IronroadStyle.levelUp).fixedSize() }
                }
                if let reason = row.reason {
                    HStack(spacing: 5) {
                        if row.isPlanned { ChooserCalendar().stroke(IronroadStyle.figure, lineWidth: 1.5).frame(width: 13, height: 13) }
                        else { ChooserClock().stroke(IronroadStyle.figure, lineWidth: 1.5).frame(width: 13, height: 13) }
                        Text(reason).font(IronroadStyle.font(.body, size: small)).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("chooser.reason")
                }
                RoutineUpdateMark(isNew: row.isNew, isNewer: row.isNewer, size: small)
            }
        }
        .padding(.vertical, 7)
        .padding(.leading, 10)
        .padding(.trailing, 10)
        .frame(minHeight: isTight ? 50 : 62)
        .contentShape(Rectangle())
    }

    private var small: CGFloat { isTight ? 15 : 17 }

    private var box: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(row.isTicked ? IronroadStyle.figure : Color(hex: 0x1B160E))
            RoundedRectangle(cornerRadius: 5).strokeBorder(row.isTicked ? IronroadStyle.figure : Color(hex: 0x55524A), lineWidth: 2)
            if row.isTicked { XPForecastTick(size: 13).foregroundStyle(IronroadStyle.background) }
        }
        .frame(width: 26, height: 26)
    }
}

/// A page of a calendar, beside what is planned.
private struct ChooserCalendar: Shape {
    func path(in rect: CGRect) -> Path {
        let top = rect.minY + rect.height * 0.15, line = rect.minY + rect.height * 0.42
        return Path { path in
            path.addRoundedRect(in: CGRect(x: rect.minX, y: top, width: rect.width, height: rect.maxY - top), cornerSize: CGSize(width: 2, height: 2))
            path.move(to: CGPoint(x: rect.minX, y: line))
            path.addLine(to: CGPoint(x: rect.maxX, y: line))
            for x in [0.3, 0.7] {
                path.move(to: CGPoint(x: rect.minX + rect.width * x, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * x, y: top + 2))
            }
        }
    }
}

/// A clock, beside what has waited longest.
private struct ChooserClock: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addEllipse(in: rect)
            path.move(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.22))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.72, y: rect.minY + rect.height * 0.63))
        }
    }
}

extension ChooserPick {
    /// The end of its row's identifier.
    var identifier: String {
        switch self {
        case .routine(let id): "routine.\(id)"
        case .pastSession(let id): "past.\(id)"
        case .plan(let id): "plan.\(id)"
        }
    }
}
