import Foundation
import IronroadCore
import SwiftUI

struct PhoneSkillStandingRow: View {
    let snapshot: SkillSnapshot
    let isPaused: Bool
    let now: Date
    @Environment(\.shellLayout) private var shellLayout
    private var isPad: Bool { shellLayout.style == .pad }

    var body: some View {
        let standing = SkillStandingPresentation(level: snapshot.level, best: snapshot.best, peakLevel: snapshot.peakLevel,
            decayedXP: snapshot.decayedXP, decayStartsAt: snapshot.decayStartsAt,
            decayClockIsKnown: snapshot.decayClockIsKnown, isPaused: isPaused, now: now)
        HStack(alignment: .top, spacing: isPad ? 8 : 6) {
            box("PEAK", standing.peak)
            box("ATROPHY", standing.decay)
            box("MEMORY", standing.memory)
        }
        .fixedSize(horizontal: false, vertical: isPad)
        .accessibilityIdentifier("phone.skill.\(snapshot.skill.rawValue).standing")
    }

    private func box(_ title: String, _ item: SkillStandingPresentation.Box) -> some View {
        VStack(spacing: 5) {
            Text(title).font(IronroadStyle.font(.label, size: isPad ? 15 : 12)).tracking(1)
                .foregroundStyle(IronroadStyle.header)
            IronroadStyle.numberText(item.value, size: isPad ? 22 : 20)
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1).minimumScaleFactor(0.65)
            IronroadStyle.numberText(item.caption, size: isPad ? 15 : 12)
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center).frame(minHeight: isPad ? nil : 30, alignment: .top)
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 5).padding(.vertical, 10)
        // Side by side on iPad, so one caption on two lines makes all three taller.
        .frame(maxHeight: isPad ? .infinity : nil, alignment: .top)
        .skillsCard(isPad: isPad, border: IronroadStyle.phoneBronze, cornerRadius: 4,
                    seed: snapshot.skill.designSeed &+ 2_400 &+ UInt64(title.count))
    }
}

/// Server buckets only: the paged ledger never supplies chart points.
struct PhoneSkillTrainingHistory: View {
    let weeklyXP: [WeeklyXPPayload]?
    /// Kept by the tab where there is one, so the week outlives this card.
    var chosenWeek: Binding<Date?>?
    /// The iPad's least height for the drawing, which grows into the room its
    /// column has to spare. Nil is the iPhone's one height.
    var padHeight: CGFloat?
    /// A read is under way, so nothing is known to be missing yet.
    var isReading = false
    @State private var pickedWeek: Date?
    @State private var hoveredWeek: Date?

    private var isPad: Bool { padHeight != nil }
    /// A short page keeps the drawing and gives up the room around it.
    private var isTight: Bool { padHeight.map { $0 < 50 } ?? false }
    private var selectedWeek: Date? {
        get { chosenWeek?.wrappedValue ?? pickedWeek }
        nonmutating set { if let chosenWeek { chosenWeek.wrappedValue = newValue } else { pickedWeek = newValue } }
    }

    private var selected: WeeklyXPPayload? {
        let week = hoveredWeek ?? selectedWeek
        return weeklyXP?.first { $0.weekStart == week } ?? weeklyXP?.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isTight ? 7 : 10) {
            HStack {
                Text("LAST 12 WEEKS").font(IronroadStyle.font(.label, size: isPad ? 15 : 13)).tracking(1)
                    .accessibilityIdentifier("phone.skill.training-history")
                Spacer()
                Text("TRAINING XP").font(IronroadStyle.font(.label, size: isPad ? 15 : 12))
            }.foregroundStyle(IronroadStyle.header)
            if let weeklyXP, weeklyXP.count == 12 {
                HStack(alignment: .firstTextBaseline) {
                    Text(selected.map { "Week of \(dateLabel($0.weekStart))" } ?? "")
                        .font(IronroadStyle.font(.label, size: isPad ? 16 : 12))
                        .foregroundStyle(isPad ? IronroadStyle.cream : IronroadStyle.muted)
                        .accessibilityIdentifier("phone.skill.training-week-label")
                    Spacer()
                    if let selected {
                        IronroadStyle.numberText("\(XPFormat.whole(selected.xp)) XP", size: 18)
                            .foregroundStyle(IronroadStyle.figure)
                            .accessibilityIdentifier("phone.skill.training-week-total")
                    }
                }
                chart(weeklyXP)
                HStack {
                    Text(dateLabel(weeklyXP[0].weekStart))
                    Spacer()
                    Text("This week")
                        .accessibilityIdentifier("phone.skill.training-week-current")
                }
                .font(IronroadStyle.font(.label, size: isPad ? 15 : 12)).foregroundStyle(IronroadStyle.muted)
            } else if let padHeight {
                Group {
                    if isReading { ProgressView().tint(IronroadStyle.figure) } else { unavailable(size: 16) }
                }
                .frame(maxWidth: .infinity, minHeight: padHeight + 50, maxHeight: .infinity)
            } else {
                unavailable(size: 14).frame(height: 110)
            }
        }
        .padding(isTight ? 10 : 14)
        .skillsCard(isPad: isPad, border: IronroadStyle.phoneBronze, cornerRadius: 4, seed: 18_327)
        .onChange(of: weeklyXP) { _, weeks in
            if !((weeks ?? []).contains { $0.weekStart == selectedWeek }) { selectedWeek = nil }
        }
    }

    private func unavailable(size: CGFloat) -> some View {
        Text("Training history unavailable")
            .font(IronroadStyle.font(.label, size: size))
            .foregroundStyle(IronroadStyle.muted)
    }

    private func chart(_ weeks: [WeeklyXPPayload]) -> some View {
        GeometryReader { geometry in
            let inset: CGFloat = 5
            let width = max(0, geometry.size.width - inset * 2)
            let height = max(0, geometry.size.height - inset * 2)
            let maximum = max(1, weeks.map(\.xp).filter(\.isFinite).max() ?? 1)
            let points = weeks.enumerated().map { index, week in
                CGPoint(x: inset + CGFloat(index) / 11 * width,
                    y: inset + height * (1 - CGFloat(max(0, week.xp.isFinite ? week.xp : 0) / maximum)))
            }
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: inset, y: inset + height / 2))
                    path.addLine(to: CGPoint(x: inset + width, y: inset + height / 2))
                }.stroke(IronroadStyle.phoneBronze.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                Path { path in
                    guard let first = points.first, let last = points.last else { return }
                    path.move(to: CGPoint(x: first.x, y: inset + height))
                    // `addLines` starts afresh at its first point, which leaves the
                    // foot of the shading aslant. It shows on a chart this tall.
                    if isPad { points.forEach { path.addLine(to: $0) } } else { path.addLines(points) }
                    path.addLine(to: CGPoint(x: last.x, y: inset + height))
                    path.closeSubpath()
                }.fill(IronroadStyle.figure.opacity(0.08))
                Path { $0.addLines(points) }.stroke(IronroadStyle.figure, lineWidth: 2)
                ForEach(Array(weeks.enumerated()), id: \.element.weekStart) { index, week in
                    let highlighted = selected?.weekStart == week.weekStart
                    Rectangle().fill(IronroadStyle.figure.opacity(index == 11 ? 1 : 0.65))
                        .frame(width: highlighted || index == 11 ? 7 : 4, height: highlighted || index == 11 ? 7 : 4)
                        .overlay { if highlighted { Rectangle().stroke(IronroadStyle.phoneWell, lineWidth: 1) } }
                        .position(points[index])
                }
                HStack(spacing: 0) {
                    ForEach(weeks, id: \.weekStart) { week in
                        Button { selectedWeek = week.weekStart } label: {
                            Color.clear.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .accessibilityIdentifier("phone.skill.training-week.\(Int(week.weekStart.timeIntervalSince1970))")
                        // A pointer over a week shows its figure until it moves away.
                        .onHover { isOver in
                            if isOver { hoveredWeek = week.weekStart }
                            else if hoveredWeek == week.weekStart { hoveredWeek = nil }
                        }
                    }
                }
            }
        }.frame(minHeight: padHeight ?? 112, maxHeight: isPad ? .infinity : 112)
    }

    private func dateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.calendar = SkillWeeklyXP.calendar
        formatter.timeZone = SkillWeeklyXP.calendar.timeZone
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date)
    }
}
