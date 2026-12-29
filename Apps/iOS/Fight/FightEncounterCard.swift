import IronroadCore
import SwiftUI

/// Risk before the fight (invariant 9): the species beside your own numbers,
/// the carried weapon's type against the weakness, Flee's lock, and what lies
/// on the road from the last fight lost, which losing this one takes for good.
/// A fight already open (decision 10) shows the same card with only Resume.
struct FightEncounterCard: View {
    let encounter: FightEncounter
    let revealState: RevealState
    /// `JourneyPileCopy.atStake`, while a pile lies out.
    var atStake: String?
    let fight: () -> Void
    let walkOn: () -> Void

    private var species: Species { encounter.species }
    private var character: CombatStatistics { encounter.character }
    private var rules: CombatRules { CombatRules.supported(schemaVersion: encounter.rulesVersion) ?? .default }
    private var fleeLocked: Bool { Flee.locked(escape: character.escape, species: species, rules: rules) }
    /// The rule and the Prayer level the fight itself uses (`FightSession.sight`).
    private var sight: SpeciesSight {
        AuraSight.sight(prayerLevel: character.prayer, revealState: revealState)
    }

    var body: some View {
        VStack(spacing: 10) {
            Text(species.name.uppercased())
                .font(IronroadStyle.gameFont(size: 22))
                .lineLimit(2)
                .foregroundStyle(IronroadStyle.levelUp)
            Text(kindLine)
                .font(IronroadStyle.gameFont(size: 11))
                .lineLimit(1)
                .tracking(1)
                .foregroundStyle(IronroadStyle.header)
            FormerSelfPortrait(former: encounter.formerSelf, height: 108) {
                CreaturePicture(
                    art: species.art, tint: revealState == .undiscovered ? IronroadStyle.inset : IronroadStyle.subdued,
                    isUnknown: revealState == .undiscovered)
            }
            Text(traitLine)
                .font(IronroadStyle.gameFont(size: 11))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
            if let formerSelf = encounter.formerSelf {
                IronroadStyle.wordsText(FightCopy.formerSelfTotals(formerSelf), size: 14)
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("phone.fight.encounter.former-self")
            }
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
            if let atStake {
                IronroadStyle.wordsText(atStake, size: 14)
                    .foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.fight.encounter.at-stake")
            }
            if encounter.isResuming {
                IronroadStyle.wordsText(JourneyWalkCopy.fightOpen, size: 14)
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.fight.encounter.still-open")
            }
            if let lostAt = encounter.lostAt {
                IronroadStyle.wordsText(FightCopy.lostIfOpen(at: lostAt, now: Date(), calendar: .current), size: 14)
                    .foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.fight.encounter.lost-at")
            }
            HStack(spacing: 8) {
                if !encounter.isResuming {
                    Button(action: walkOn) {
                        Text("WALK ON")
                            .font(IronroadStyle.gameFont(size: 15))
                            .foregroundStyle(IronroadStyle.cream)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .skillTileSurface(colour: IronroadStyle.frame, seed: 7_800, cornerCut: 7)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("phone.fight.encounter.walk-on")
                }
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
        .containerIdentifier("phone.fight.encounter")
    }

    private func stat(_ label: String, _ value: Int) -> some View {
        HStack(spacing: 6) {
            Text(label).font(IronroadStyle.gameFont(size: 10)).foregroundStyle(IronroadStyle.header)
            Text("\(value)").font(IronroadStyle.gameFont(size: 12)).foregroundStyle(IronroadStyle.cream)
        }
    }

    /// Your best attack's true ceiling against this creature, the bestiary's
    /// Max Hit from your side: never the raw scaling stat. It counts the
    /// weakness and the resistances only once the trait line shows them, so
    /// the number cannot give either away.
    private var maxHit: Int {
        MaxHit.playerCeiling(
            character: character, weapon: encounter.weapon, against: species, sight: sight
        ).maximum
    }

    private var kindLine: String {
        encounter.formerSelf == nil
            ? "\(species.kind.uppercased()) • TIER \(species.tier)" : FightCopy.formerSelfLine.uppercased()
    }

    private var traitLine: String {
        FightCopy.traitText(for: FightSession.TraitLine(species: species, sight: sight))
    }

    private var weaponLine: String {
        FightCopy.weaponLine(encounter.weapon, against: species, sight: sight)
    }

    private var fleeLine: String {
        fleeLocked
            ? "Flee is locked. It needs escape \(Flee.unlockLevel(species: species, rules: rules))."
            : "Flee is open."
    }
}

#Preview("Aura sight, unmet creature") {
    ScrollView {
        VStack(spacing: 12) {
            ForEach([39, 40, 60], id: \.self) { prayer in
                let session = FightSession.preview(prayerLevel: prayer, revealState: .undiscovered)
                FightEncounterCard(
                    encounter: .preview(FightPreviewPayload(
                        species: session.species, character: session.state.input.character,
                        weapon: "wood_axe", rulesVersion: CombatRules.default.schemaVersion
                    )),
                    revealState: .undiscovered, fight: {}, walkOn: {}
                )
            }
            FightIntentPanel(panel: FightSession.preview(prayerLevel: 80, revealState: .undiscovered).intentPanel)
        }
        .padding()
    }
    .background(IronroadStyle.background)
}
