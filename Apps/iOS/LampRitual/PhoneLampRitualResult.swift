import IronroadCore
import SwiftUI

/// Frame 5 of the approved render, under the screen's title and Done: the skill's icon in a warm
/// glow, the headline, the gain, the fresh bar and level captions in a 334 x 107 panel, and the
/// buttons at the bottom. Duplicate and small-gain results keep the same layout; only a new
/// level is in gold.
struct PhoneLampRitualResult: View {
    let outcome: LampRitualOutcome
    let railClearance: CGFloat
    let freshBar: LampRitualBar?
    let left: Int?
    let offersRubAnother: Bool
    let rubAnother: () -> Void
    let back: () -> Void

    private var celebrates: Bool { outcome.crossedLevel && !outcome.duplicate }

    var body: some View {
        VStack(spacing: 0) {
            // Enlarged by the art's transparent margin (16 of 256 px top and bottom) so the
            // visible pixels fill the render's 132 pt box; the layout still reserves 132.
            SkillIcon(skill: outcome.skill).frame(width: 151, height: 151).frame(height: 132)
                .background {
                    ZStack {
                        PhoneLampRitualGlow(color: PhoneLampRitualPalette.resultGlow, radius: 215, strength: 0.49).offset(y: 30)
                        PhoneLampRitualGlow(color: PhoneLampRitualPalette.resultCoreGlow, radius: 98, strength: 0.33).offset(y: 6)
                    }
                }
                .padding(.top, 136)
            Text(outcome.duplicate ? LampRitualCopy.earlierRubConfirmed : "")
                .font(.subheadline).foregroundStyle(IronroadStyle.muted)
                .padding(.top, 10).frame(height: 47)
            Text(LampRitualCopy.resultHeadline(skill: outcome.skill, levelBefore: outcome.levelBefore, levelAfter: outcome.levelAfter, duplicate: outcome.duplicate))
                .font(IronroadStyle.gameFont(size: 34)).foregroundStyle(celebrates ? IronroadStyle.figure : IronroadStyle.cream)
                .frame(height: 40)
            Text(LampRitualCopy.gain(outcome.xp)).font(IronroadStyle.gameFont(size: 54))
                .foregroundStyle(PhoneLampRitualPalette.resultXP)
                .frame(height: 60).padding(.top, 10)
            if let freshBar {
                VStack(alignment: .leading, spacing: 0) {
                    PhoneLampRitualBarView(bar: freshBar, height: 10).padding(.top, 30)
                    HStack {
                        Text(LampRitualCopy.levelCaption(outcome.levelAfter)).foregroundStyle(IronroadStyle.cream)
                        Spacer()
                        Text(LampRitualCopy.levelCaption(outcome.levelAfter + 1)).foregroundStyle(IronroadStyle.muted)
                    }
                    .font(IronroadStyle.gameFont(size: 19)).padding(.top, 18)
                }
                .padding(.horizontal, 19)
                .frame(width: 334, height: 107, alignment: .top)
                .lampRitualPanel()
                .padding(.top, 35)
            }
            if celebrates {
                Text(PhoneLevelUpSequence.Gain(skill: outcome.skill, before: outcome.levelBefore, after: outcome.levelAfter).congratulations)
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(IronroadStyle.muted)
                    .frame(width: 334).padding(.top, 14)
            }
            Spacer(minLength: 12)
            VStack(spacing: 11) {
                if offersRubAnother, let left {
                    Button(LampRitualCopy.rubAnother(left: left), action: rubAnother)
                        .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                        .frame(height: 53)
                        .accessibilityIdentifier("phone.lamp.ritual.rub-another")
                }
                Button(LampRitualCopy.backToInventory, action: back)
                    .buttonStyle(PhoneLampRitualSecondaryButtonStyle())
                    .accessibilityIdentifier("phone.lamp.ritual.back")
            }
            .frame(width: 342)
            // Above the stone plate's painted bottom rail, not across it.
            .padding(.bottom, railClearance)
        }
        .frame(maxWidth: .infinity)
        .background { PhoneLampRitualPalette.resultShade.ignoresSafeArea() }
        .identifiedBackdrop("phone.lamp.ritual.result")
    }
}
