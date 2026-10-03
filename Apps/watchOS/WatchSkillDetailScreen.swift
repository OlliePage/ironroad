import IronroadCore
import SwiftUI

struct WatchSkillDetailScreen: View {
    let snapshot: SkillSnapshot
    var body: some View {
        WatchMasterScreen(title: snapshot.skill.displayName) {
            HStack(spacing: 8) {
                SkillIcon(skill: snapshot.skill).frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 3) {
                    Text(snapshot.skill.displayName).font(IronroadStyle.gameFont(size: 19))
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(String(snapshot.level)).font(IronroadStyle.gameFont(size: 34))
                        Text("/ 99").foregroundStyle(WatchMasterStyle.muted)
                    }
                }.foregroundStyle(WatchMasterStyle.gold)
            }.accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).hero")
            WatchMasterProgress(fraction: snapshot.isAtMaximumLevel ? 1 : snapshot.progress)
            Text("\(WatchSkillXPFormat.text(snapshot.totalXP)) XP").foregroundStyle(WatchMasterStyle.cream)
            Text(snapshot.isAtMaximumLevel ? "Mastered · XP still accumulates"
                 : "To level \(snapshot.level + 1): \(WatchSkillXPFormat.text(snapshot.xpToNextLevel ?? 0)) XP")
                .foregroundStyle(WatchMasterStyle.muted).fixedSize(horizontal: false, vertical: true)
            WatchMasterPanel {
                HStack { WatchMasterIcon(name: "NavSkills"); Text("XP history").foregroundStyle(WatchMasterStyle.gold) }
                HStack { Text("Earned"); Spacer(); Text(WatchSkillXPFormat.text(snapshot.earnedXP)) }
                HStack { Text("Granted"); Spacer(); Text(WatchSkillXPFormat.text(snapshot.grantedXP)) }
                Text("All-time components. Current XP includes the progression rules.")
                    .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
            }.accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).xp-ledger")
            NavigationLink(value: WatchOutcomeDestination.tab(.adventureLog)) {
                WatchMasterRow(icon: "NavLog", title: "Recent workouts")
            }.buttonStyle(.plain)
        }.accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).detail")
    }
}
