import IronroadCore
import SwiftUI

struct PhoneLampRitualResult: View {
    let outcome: LampRitualOutcome
    let freshBar: LampRitualBar?
    let left: Int?
    let offersRubAnother: Bool
    let rubAnother: () -> Void
    let back: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            SkillIcon(skill: outcome.skill).frame(width: 84, height: 84)
                .shadow(color: IronroadStyle.figure.opacity(0.6), radius: 14).padding(.top, 110)
            if outcome.duplicate {
                Text(LampRitualCopy.earlierRubConfirmed).font(.subheadline).foregroundStyle(IronroadStyle.muted)
            }
            Text(LampRitualCopy.resultHeadline(skill: outcome.skill, levelBefore: outcome.levelBefore, levelAfter: outcome.levelAfter, duplicate: outcome.duplicate))
                .font(IronroadStyle.gameFont(size: 28)).foregroundStyle(IronroadStyle.figure)
            Text(LampRitualCopy.gain(outcome.xp)).font(IronroadStyle.gameFont(size: 44))
            if outcome.crossedLevel, !outcome.duplicate {
                Text(PhoneLevelUpSequence.Gain(skill: outcome.skill, before: outcome.levelBefore, after: outcome.levelAfter).congratulations)
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(IronroadStyle.muted)
            }
            if let freshBar {
                PhoneLampRitualBarView(bar: freshBar, height: 12).padding(.horizontal, 24)
                HStack { Text(LampRitualCopy.levelCaption(outcome.levelAfter)); Spacer(); Text(LampRitualCopy.levelCaption(outcome.levelAfter + 1)) }
                    .font(.caption).foregroundStyle(IronroadStyle.muted).padding(.horizontal, 24)
            }
            Spacer()
            if offersRubAnother, let left {
                Button(LampRitualCopy.rubAnother(left: left), action: rubAnother)
                    .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                    .accessibilityIdentifier("phone.lamp.ritual.rub-another")
            }
            Button(LampRitualCopy.backToInventory, action: back)
                .buttonStyle(PhoneLampRitualSecondaryButtonStyle())
                .accessibilityIdentifier("phone.lamp.ritual.back")
        }
        .padding(.horizontal, 16).padding(.bottom, 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.lamp.ritual.result")
    }
}
