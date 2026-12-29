import IronroadCore
import SwiftUI

struct WatchSkillDetailScreen: View {
    let snapshot: SkillSnapshot
    /// Reads the skills again, which own every figure outside the panel.
    let refresh: () async -> Void
    @StateObject private var xp: WatchSkillXPReadModel
    @Environment(\.scenePhase) private var scenePhase

    init(snapshot: SkillSnapshot, settings: ConnectionSettings, readModel: WatchSkillXPReadModel? = nil,
         refresh: @escaping () async -> Void = {}) {
        self.snapshot = snapshot
        self.refresh = refresh
        _xp = StateObject(wrappedValue: readModel ?? WatchSkillXPReadModel(skill: snapshot.skill, settings: settings))
    }

    var body: some View {
        WatchMasterScreen(title: snapshot.skill.displayName) {
            HStack(spacing: 8) {
                SkillIcon(skill: snapshot.skill).frame(width: 62, height: 62)
                    .skillGround(snapshot, resting: EmptyModifier())
                VStack(alignment: .leading, spacing: 3) {
                    Text(snapshot.skill.displayName).font(IronroadStyle.gameFont(size: 19))
                    // Current over base, as on the phone, so a drain or boost shows;
                    // never a "/ 99" cap, which reads the same on every skill.
                    StackedLevel(current: snapshot.displayedCurrentLevel, base: snapshot.displayedBaseLevel, size: 20,
                                 currentColourOverride: snapshot.fadedLevelColour)
                        .frame(width: 56, height: 40, alignment: .leading)
                }.foregroundStyle(WatchMasterStyle.gold)
            }.accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).hero")
            WatchMasterProgress(fraction: snapshot.isAtMaximumLevel ? 1 : snapshot.progress)
            Text("\(XPFormat.whole(snapshot.totalXP)) XP").foregroundStyle(WatchMasterStyle.cream)
            Text(snapshot.isAtMaximumLevel ? "Mastered · XP still accumulates"
                 : "To level \(snapshot.level + 1): \(XPFormat.whole(snapshot.xpToNextLevel ?? 0)) XP")
                .foregroundStyle(WatchMasterStyle.muted).fixedSize(horizontal: false, vertical: true)
            WatchSkillXPPanel(xp: xp).accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).xp-recent")
            WatchMasterPanel {
                HStack { WatchMasterIcon(name: "NavSkills"); Text("XP history").foregroundStyle(WatchMasterStyle.gold) }
                HStack { Text("Earned"); Spacer(); Text(XPFormat.whole(snapshot.earnedXP)) }
                HStack { Text("Granted"); Spacer(); Text(XPFormat.whole(snapshot.grantedXP)) }
                Text("All-time components. Current XP includes the progression rules.")
                    .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
            }.accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).xp-ledger")
            if let next = NextWearablePresentation(skill: snapshot.skill, peakLevel: snapshot.peakLevel,
                                                       bestLiftingLevel: snapshot.bestLiftingLevel) {
                WatchMasterPanel {
                    HStack { WatchMasterIcon(name: "NavEquipment"); Text(NextWearablePresentation.title).foregroundStyle(WatchMasterStyle.gold) }
                    ForEach(next.items) { item in
                        HStack { ItemArtwork(itemID: item.id).frame(width: 26, height: 26); Text(item.name) }
                    }
                    Text(next.text).foregroundStyle(WatchMasterStyle.muted).fixedSize(horizontal: false, vertical: true)
                }.accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).next-wear")
            }
            NavigationLink(value: WatchOutcomeDestination.tab(.adventureLog)) {
                WatchMasterRow(icon: "NavLog", title: "Recent workouts")
            }.buttonStyle(.plain)
        }.accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).detail")
            .task(id: xp.occasion(earnedXP: snapshot.earnedXP)) { await xp.open() }
            .refreshable {
                await refresh()
                await xp.refresh()
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await xp.refresh() } } }
            .onDisappear { xp.close() }
    }
}

/// What this skill earned today and this week, the weeks before, and its newest
/// rows. The rows are named and dated as on the iPhone's XP history.
struct WatchSkillXPPanel: View {
    @ObservedObject var xp: WatchSkillXPReadModel

    var body: some View {
        WatchMasterPanel {
            Text(WatchSkillXPCopy.title).ironroadText(.body).foregroundStyle(WatchMasterStyle.gold)
            row(WatchSkillXPCopy.today, xp.today)
            row(WatchSkillXPCopy.thisWeek, xp.thisWeek)
            if let weeks = xp.weeks {
                Text(WatchSkillXPCopy.weeks).ironroadText(.body, size: 13).foregroundStyle(WatchMasterStyle.muted)
                WatchSkillWeeks(weeks: weeks)
            }
            if !xp.recent.isEmpty {
                Text(WatchSkillXPCopy.recent).ironroadText(.body).foregroundStyle(WatchMasterStyle.gold)
                ForEach(xp.recent) { contribution($0) }
            }
            ForEach(xp.notes, id: \.self) { note in
                Text(note).ironroadText(.body, size: 13).foregroundStyle(WatchMasterStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func contribution(_ entry: SkillLedgerEntryPayload) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.headline(for: xp.skill)).ironroadText(.body).lineLimit(2)
                Spacer()
                IronroadStyle.numberText(XPFormat.signed(entry.xp), size: 15).foregroundStyle(WatchMasterStyle.gold)
                    .fixedSize()
            }
            Text(entry.occurredAt.formatted(.dateTime.day().month(.abbreviated).year()))
                .ironroadText(.body, size: 13).foregroundStyle(WatchMasterStyle.muted)
        }
    }

    private func row(_ title: String, _ earned: Double?) -> some View {
        HStack {
            Text(title).ironroadText(.body)
            Spacer()
            IronroadStyle.numberText(WatchSkillXPCopy.figure(earned, isReading: xp.isReading), size: 15)
                .foregroundStyle(earned == nil ? WatchMasterStyle.muted : WatchMasterStyle.gold)
        }
    }
}

/// A bar for each week, this one last and brightest. A week without training
/// keeps its place as a thin line.
private struct WatchSkillWeeks: View {
    let weeks: [WeeklyXPPayload]

    var body: some View {
        let most = max(1, weeks.map(\.xp).max() ?? 1)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(weeks, id: \.weekStart) { week in
                Rectangle()
                    .fill(WatchMasterStyle.gold.opacity(week.weekStart == weeks.last?.weekStart ? 1 : 0.55))
                    .frame(height: max(2, 36 * week.xp / most))
            }
        }
        .frame(height: 36, alignment: .bottom)
    }
}
