import Foundation
import IronroadCore
import SwiftUI

struct PhoneSkillStandingRow: View {
    let snapshot: SkillSnapshot
    let isPaused: Bool
    let now: Date

    var body: some View {
        let standing = SkillStandingPresentation(level: snapshot.level, peakLevel: snapshot.peakLevel,
            decayedXP: snapshot.decayedXP, decayStartsAt: snapshot.decayStartsAt,
            decayClockIsKnown: snapshot.decayClockIsKnown, isPaused: isPaused, now: now)
        HStack(alignment: .top, spacing: 6) {
            box("PEAK", standing.peak)
            box("DECAY", standing.decay)
            box("MEMORY", standing.memory)
        }
        .accessibilityIdentifier("phone.skill.\(snapshot.skill.rawValue).standing")
    }

    private func box(_ title: String, _ item: SkillStandingPresentation.Box) -> some View {
        VStack(spacing: 5) {
            Text(title).font(IronroadStyle.font(.label, size: 12)).tracking(1)
                .foregroundStyle(IronroadStyle.header)
            IronroadStyle.numberText(item.value, size: 20)
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1).minimumScaleFactor(0.65)
            IronroadStyle.numberText(item.caption, size: 12)
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center).frame(minHeight: 30, alignment: .top)
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 5).padding(.vertical, 10)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze,
            cornerRadius: 4, seed: snapshot.skill.designSeed &+ 2_400 &+ UInt64(title.count))
    }
}

/// Server buckets only: the paged ledger never supplies chart points.
struct PhoneSkillTrainingHistory: View {
    let weeklyXP: [WeeklyXPPayload]?
    @State private var selectedWeek: Date?

    private var selected: WeeklyXPPayload? {
        weeklyXP?.first { $0.weekStart == selectedWeek } ?? weeklyXP?.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("LAST 12 WEEKS").font(IronroadStyle.font(.label, size: 13)).tracking(1)
                    .accessibilityIdentifier("phone.skill.training-history")
                Spacer()
                Text("TRAINING XP").font(IronroadStyle.font(.label, size: 12))
            }.foregroundStyle(IronroadStyle.header)
            if let weeklyXP, weeklyXP.count == 12 {
                HStack(alignment: .firstTextBaseline) {
                    Text(selected.map { "Week of \(dateLabel($0.weekStart))" } ?? "")
                        .font(IronroadStyle.font(.label, size: 12)).foregroundStyle(IronroadStyle.muted)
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
                .font(IronroadStyle.font(.label, size: 12)).foregroundStyle(IronroadStyle.muted)
            } else {
                Text("Training history unavailable")
                    .font(IronroadStyle.font(.label, size: 14))
                    .foregroundStyle(IronroadStyle.muted).frame(height: 110)
            }
        }
        .padding(14)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze,
            cornerRadius: 4, seed: 18_327)
        .onChange(of: weeklyXP) { _, weeks in
            if !((weeks ?? []).contains { $0.weekStart == selectedWeek }) { selectedWeek = nil }
        }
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
                    path.addLines(points)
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
                    }
                }
            }
        }.frame(height: 112)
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
