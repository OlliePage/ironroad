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
                    // Current over base, as on the phone, so a drain or boost shows;
                    // never a "/ 99" cap, which reads the same on every skill.
                    StackedLevel(current: snapshot.displayedCurrentLevel, base: snapshot.level, size: 20)
                        .frame(width: 56, height: 40, alignment: .leading)
                }.foregroundStyle(WatchMasterStyle.gold)
            }.accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).hero")
            WatchMasterProgress(fraction: snapshot.isAtMaximumLevel ? 1 : snapshot.progress)
            Text("\(XPFormat.whole(snapshot.totalXP)) XP").foregroundStyle(WatchMasterStyle.cream)
            Text(snapshot.isAtMaximumLevel ? "Mastered · XP still accumulates"
                 : "To level \(snapshot.level + 1): \(XPFormat.whole(snapshot.xpToNextLevel ?? 0)) XP")
                .foregroundStyle(WatchMasterStyle.muted).fixedSize(horizontal: false, vertical: true)
            WatchMasterPanel {
                HStack { WatchMasterIcon(name: "NavSkills"); Text("XP history").foregroundStyle(WatchMasterStyle.gold) }
                HStack { Text("Earned"); Spacer(); Text(XPFormat.whole(snapshot.earnedXP)) }
                HStack { Text("Granted"); Spacer(); Text(XPFormat.whole(snapshot.grantedXP)) }
                Text("All-time components. Current XP includes the progression rules.")
                    .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
            }.accessibilityIdentifier("watch.skill.\(snapshot.skill.rawValue).xp-ledger")
            if let next = NextWearablePresentation(skill: snapshot.skill, peakLevel: snapshot.peakLevel) {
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
    }
}
