import IronroadCore
import SwiftUI

/// Risk before the fight (invariant 9): the species beside your own numbers,
/// the carried weapon's type against the weakness, and Flee's lock. A fight
/// already open (decision 10) shows the same card with Resume and Later;
/// Later leaves it open.
struct FightEncounterCard: View {
    let encounter: FightEncounter
    let revealState: RevealState
    let fight: () -> Void
    let walkOn: () -> Void

    private var species: Species { encounter.species }
    private var character: CombatStatistics { encounter.character }
    private var rules: CombatRules { CombatRules.supported(schemaVersion: encounter.rulesVersion) ?? .default }
    private var fleeLocked: Bool { Flee.locked(escape: character.escape, species: species, rules: rules) }

    var body: some View {
        VStack(spacing: 10) {
            Text(species.name.uppercased())
                .font(IronroadStyle.gameFont(size: 22))
                .lineLimit(2)
                .foregroundStyle(IronroadStyle.levelUp)
            Text("\(species.kind.uppercased()) • TIER \(species.tier)")
                .font(IronroadStyle.gameFont(size: 11))
                .lineLimit(1)
                .tracking(1)
                .foregroundStyle(IronroadStyle.header)
            PixelIcon(rows: FightPixelArt.enemySilhouette)
                .frame(width: 72, height: 108)
                .foregroundStyle(revealState == .undiscovered ? IronroadStyle.inset : IronroadStyle.subdued)
            Text(traitLine)
                .font(IronroadStyle.gameFont(size: 11))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
            Divider().overlay(IronroadStyle.skillBevel)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
                GridRow { stat("HIT POINTS", character.hitPoints); stat("STAMINA", character.stamina) }
                GridRow { stat("CHI", character.chi); stat("MAX HIT", maxHit) }
                GridRow { stat("ACCURACY", character.accuracy); stat("DEFENCE", character.defence) }
            }
            Text(weaponLine)
                .font(.system(size: 12))
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)
            Text(fleeLine)
                .font(.system(size: 12))
                .foregroundStyle(fleeLocked ? IronroadStyle.decayText : IronroadStyle.muted)
            if encounter.isResuming {
                Text("This fight is still open. Nothing else can start until it ends.")
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("phone.fight.encounter.still-open")
            }
            HStack(spacing: 8) {
                Button(action: walkOn) {
                    Text(encounter.isResuming ? "LATER" : "WALK ON")
                        .font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.cream)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .skillTileSurface(colour: IronroadStyle.frame, seed: 7_800, cornerCut: 7)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.fight.encounter.walk-on")
                Button(action: fight) {
                    Text(encounter.isResuming ? "RESUME" : "FIGHT")
                        .font(IronroadStyle.gameFont(size: 18))
                        .foregroundStyle(IronroadStyle.levelUp)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .skillTileSurface(colour: IronroadStyle.phoneSelectedTile, seed: 7_801, cornerCut: 7)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.fight.encounter.fight")
            }
        }
        .padding(14)
        .frame(maxWidth: 320)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_802, shadow: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.fight.encounter")
    }

    private func stat(_ label: String, _ value: Int) -> some View {
        HStack(spacing: 6) {
            Text(label).font(IronroadStyle.gameFont(size: 10)).foregroundStyle(IronroadStyle.header)
            Text("\(value)").font(IronroadStyle.gameFont(size: 12)).foregroundStyle(IronroadStyle.cream)
        }
    }

    /// Your best attack's true ceiling against this creature, the bestiary's
    /// Max Hit from your side: never the raw scaling stat. An undiscovered
    /// creature is taken as neutral so the number cannot reveal its weakness.
    private var maxHit: Int {
        MaxHit.playerCeiling(
            character: character, weapon: encounter.weapon,
            against: revealState == .undiscovered ? nil : species
        ).maximum
    }

    private var traitLine: String {
        let lean = FightCopy.lean(species.lean).uppercased()
        guard revealState != .undiscovered else { return "\(lean) • WEAK: ? • RESISTS: ?" }
        let resists = species.resistances.map { $0.cardLabel.uppercased() }.joined(separator: ", ")
        return "\(lean) • WEAK: \(species.weakness.cardLabel.uppercased()) • RESISTS: \(resists)"
    }

    private var weaponLine: String {
        let moves = FightHand.attackMoves(weapon: encounter.weapon)
        let name = encounter.weapon.flatMap { ItemCatalog.item($0)?.name } ?? "Bare hands"
        let types = Set(moves.map { $0.type.cardLabel.lowercased() }).sorted().joined(separator: " and ")
        guard revealState != .undiscovered else { return "\(name): \(types). Its weakness is unknown." }
        let hitsWeakness = moves.contains { $0.type == species.weakness }
        return "\(name): \(types). " + (hitsWeakness ? "It hits the weakness." : "It does not hit the weakness.")
    }

    private var fleeLine: String {
        fleeLocked
            ? "Flee is locked. It needs escape \(Flee.unlockLevel(species: species, rules: rules))."
            : "Flee is open."
    }
}
