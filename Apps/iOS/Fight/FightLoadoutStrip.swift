import IronroadCore
import SwiftUI

/// Where the hand comes from: the weapon and armour the fight reads, and the
/// prayer row with lit seals, drains, locks and the Protect Item perk.
struct FightLoadoutStrip: View {
    let session: FightSession
    let setPrayer: (PrayerID, Bool) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            box(title: "EQUIPPED", seed: 7_600) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(weaponName)
                        .font(IronroadStyle.gameFont(size: 12))
                        .foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("ARMOUR \(session.state.input.armourDefence)")
                        .font(IronroadStyle.gameFont(size: 10))
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .frame(width: 104)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Equipped: \(weaponName), armour \(session.state.input.armourDefence)")

            box(title: "PRAYERS", seed: 7_601) {
                HStack(spacing: 6) {
                    ForEach(session.prayers) { entry in
                        seal(for: entry)
                    }
                    perkSeal
                }
            }
        }
        .accessibilityIdentifier("phone.fight.loadout")
    }

    private var weaponName: String {
        session.state.input.weapon.flatMap { ItemCatalog.item($0)?.name } ?? "Bare hands"
    }

    private func box<Content: View>(title: String, seed: UInt64, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 10))
                .tracking(1)
                .foregroundStyle(IronroadStyle.header)
            content()
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: seed)
    }

    private func seal(for entry: FightSession.PrayerEntry) -> some View {
        Button {
            setPrayer(entry.prayer.id, !entry.isLit)
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    Circle()
                        .fill(entry.isLit ? IronroadStyle.selectedTile : IronroadStyle.well)
                        .overlay(Circle().stroke(entry.isLit ? IronroadStyle.fightChi : IronroadStyle.subdued, lineWidth: 1.5))
                        .shadow(color: entry.isLit ? IronroadStyle.fightChi.opacity(0.8) : .clear, radius: 6)
                    if entry.isUnlocked {
                        PixelIcon(rows: FightPixelArt.halo)
                            .frame(width: 18, height: 18)
                            .opacity(entry.isLit ? 1 : 0.55)
                    } else {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(IronroadStyle.subdued)
                    }
                }
                .frame(width: 32, height: 32)
                Text(entry.isUnlocked ? "\(entry.prayer.drain)" : "\(entry.prayer.unlockLevel)")
                    .font(IronroadStyle.gameFont(size: 10))
                    .foregroundStyle(entry.isUnlocked ? IronroadStyle.cream : IronroadStyle.subdued)
            }
            .opacity(entry.isUnlocked && (entry.isLit || entry.canLight) ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!entry.isUnlocked || (!entry.isLit && !entry.canLight))
        .accessibilityLabel(sealLabel(entry))
        .accessibilityValue(entry.isLit ? "lit" : "")
        .accessibilityAddTraits(entry.isLit ? .isSelected : [])
        .accessibilityIdentifier(FightIdentifiers.prayer(entry.prayer.id))
    }

    private func sealLabel(_ entry: FightSession.PrayerEntry) -> String {
        guard entry.isUnlocked else { return "\(entry.prayer.name), locked, needs prayer \(entry.prayer.unlockLevel)" }
        var label = "\(entry.prayer.name), drains \(entry.prayer.drain) Chi a turn"
        if !entry.isLit && !entry.canLight { label += ", not enough Chi" }
        return label
    }

    private var perkSeal: some View {
        let perk = session.protectItem
        return VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(perk.isEarned ? IronroadStyle.selectedTile : IronroadStyle.well)
                    .overlay(Circle().stroke(perk.isEarned ? IronroadStyle.fightChi : IronroadStyle.subdued, lineWidth: 1.5))
                    .shadow(color: perk.isEarned ? IronroadStyle.fightChi.opacity(0.8) : .clear, radius: 6)
                Image(systemName: perk.isEarned ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(perk.isEarned ? IronroadStyle.fightChi : IronroadStyle.subdued)
            }
            .frame(width: 32, height: 32)
            Text(perk.isEarned ? "KEPT" : "\(perk.level)")
                .font(IronroadStyle.gameFont(size: 10))
                .foregroundStyle(perk.isEarned ? IronroadStyle.fightChi : IronroadStyle.subdued)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(perk.isEarned
            ? "Protect Item: a fourth item is kept on death"
            : "Protect Item, locked, needs prayer \(perk.level)")
        .accessibilityIdentifier("phone.fight.protect-item")
    }
}
