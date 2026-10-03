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

struct PhoneLampRitualPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(IronroadStyle.gameFont(size: 20)).frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(LinearGradient(colors: [Color(red: 0.95, green: 0.66, blue: 0.23), IronroadStyle.figure],
                                                      startPoint: .leading, endPoint: .trailing)))
            .foregroundStyle(IronroadStyle.background).opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct PhoneLampRitualSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(IronroadStyle.gameFont(size: 20)).frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(Color(white: 0.17))).foregroundStyle(IronroadStyle.cream)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
