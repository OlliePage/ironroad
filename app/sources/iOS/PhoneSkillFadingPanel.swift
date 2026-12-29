import IronroadCore
import SwiftUI

/// Where a fading skill is heading: the days it loses each level if it goes
/// untrained, and the double XP that brings it back.
struct PhoneSkillFadingPanel: View {
    let snapshot: SkillSnapshot
    let lastTrained: Date?
    let now: Date

    private var drops: [Date] { snapshot.fading?.drops ?? [] }
    private var best: Int { max(snapshot.level, snapshot.best ?? snapshot.level) }
    /// Where double XP ends. It can be past the best, and then "again" would not be true of it.
    private var doubled: Int { max(snapshot.level, snapshot.peakLevel ?? best) }
    private var floor: Int { snapshot.level - drops.count }
    /// Eight weeks at most, and sooner when it is as low as it can fall by then.
    private var end: Date {
        let weeks = now.addingTimeInterval(56 * 86_400)
        return min(weeks, (drops.last ?? weeks).addingTimeInterval(3 * 86_400))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("ATROPHY").foregroundStyle(IronroadStyle.fadedLevel).font(IronroadStyle.gameFont(size: 20))
                Spacer(minLength: 8)
                if let lastTrained {
                    Text("Last trained \(lastTrained.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "en_GB"))))")
                        .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream).minimumScaleFactor(0.75)
                }
            }
            .lineLimit(1)
            chart.frame(height: 190)
            if doubled > snapshot.level {
                HStack(spacing: 12) {
                    Text("2x").font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
                    Text("Double XP until \(snapshot.skill.displayName) is \(doubled)\(doubled > best ? "" : " again")")
                        .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x251410), in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0xA4553F), lineWidth: 1).allowsHitTesting(false) }
        .containerIdentifier("phone.skill.\(snapshot.skill.rawValue).fading")
    }

    private var chart: some View {
        GeometryReader { geometry in
            let plot = CGRect(x: 30, y: 22, width: max(1, geometry.size.width - 38), height: max(1, geometry.size.height - 46))
            let span = max(1, end.timeIntervalSince(now))
            let x = { (date: Date) in plot.minX + plot.width * CGFloat(min(1, max(0, date.timeIntervalSince(now) / span))) }
            let y = { (level: Int) in plot.minY + plot.height * CGFloat(best - level) / CGFloat(max(1, best - floor)) }
            let steps = Path { path in
                path.move(to: CGPoint(x: plot.minX, y: y(snapshot.level)))
                for (index, date) in drops.enumerated() where date <= end {
                    path.addLine(to: CGPoint(x: x(date), y: y(snapshot.level - index)))
                    path.addLine(to: CGPoint(x: x(date), y: y(snapshot.level - index - 1)))
                }
                path.addLine(to: CGPoint(x: plot.maxX, y: path.currentPoint?.y ?? plot.minY))
            }
            ZStack(alignment: .topLeading) {
                line(at: y(best), in: plot).stroke(IronroadStyle.phoneBronze, style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                line(at: y(floor), in: plot).stroke(IronroadStyle.muted.opacity(0.6), lineWidth: 3)
                Path { path in
                    path.addPath(steps)
                    path.addLine(to: CGPoint(x: plot.maxX, y: y(floor)))
                    path.addLine(to: CGPoint(x: plot.minX, y: y(floor)))
                    path.closeSubpath()
                }.fill(IronroadStyle.fadedLevel.opacity(0.16))
                steps.stroke(IronroadStyle.fadedLevel, lineWidth: 4)
                Rectangle().fill(IronroadStyle.figure).overlay { Rectangle().stroke(.black, lineWidth: 2) }
                    .frame(width: 11, height: 11).position(x: plot.minX, y: y(snapshot.level))

                label("\(best)", IronroadStyle.figure).position(x: 13, y: y(best))
                label("\(floor)", IronroadStyle.muted).position(x: 13, y: y(floor))
                label("your best", IronroadStyle.phoneBronze).frame(width: plot.width, alignment: .trailing)
                    .position(x: plot.midX, y: y(best) - 11)
                label("today", IronroadStyle.figure).position(x: plot.minX + 14, y: y(floor) + 15)
                label("never lower", IronroadStyle.muted).frame(width: plot.width, alignment: .trailing)
                    .position(x: plot.midX, y: y(floor) + 15)
                ForEach(named, id: \.level) { drop in
                    label("\(drop.level) on \(drop.date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "en_GB"))))",
                          IronroadStyle.cream)
                        .frame(width: 110, alignment: .leading)
                        .position(x: min(x(drop.date) + 62, plot.maxX - 40), y: y(drop.level) - 11)
                }
            }
        }
    }

    /// The first drop and one a few levels on: two dates say how fast it falls.
    private var named: [(level: Int, date: Date)] {
        [0, max(2, drops.count / 3)].filter { $0 < drops.count && drops[$0] < now.addingTimeInterval(end.timeIntervalSince(now) * 0.65) }
            .map { (snapshot.level - $0 - 1, drops[$0]) }
    }

    private func line(at y: CGFloat, in plot: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: plot.minX, y: y))
            path.addLine(to: CGPoint(x: plot.maxX, y: y))
        }
    }

    private func label(_ text: String, _ colour: Color) -> some View {
        Text(text).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(colour).lineLimit(1).fixedSize()
    }
}

/// The skill's fading in full, or how it stands while nothing is being lost.
struct PhoneSkillStanding: View {
    let snapshot: SkillSnapshot
    let ledger: SkillLedgerPayload?
    let isPaused: Bool
    let now: Date

    var body: some View {
        // An older server names only the next drop, which says nothing of how low it can fall.
        if !isPaused, snapshot.fading?.laterDropsAt != nil {
            PhoneSkillFadingPanel(snapshot: snapshot, lastTrained: ledger?.entries.filter { $0.kind == "earned" }.map(\.occurredAt).max(), now: now)
        } else {
            PhoneSkillStandingRow(snapshot: snapshot, isPaused: isPaused, now: now)
        }
    }
}
