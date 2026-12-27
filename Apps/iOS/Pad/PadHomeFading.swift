import IronroadCore
import SwiftUI

/// The warning that skills are about to fade, laid out for an iPad: what it
/// says on one side, what it is reckoned from on the other. The iPhone's
/// receipt is the same words in one column.
struct PadHomeFading: View {
    let digest: DecayDigestOutcomePayload
    let act: () -> Void
    let next: (() -> Void)?
    let close: () -> Void

    private let gap: CGFloat = 18

    var body: some View {
        GeometryReader { proxy in
            let width = min(1_020, proxy.size.width - 48)
            panel(width: width)
                .padCloseKey(action: close)
                .frame(width: width, height: height(in: proxy.size))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padMainKeys(action: act)
        .containerIdentifier("phone.decay-digest.detail")
    }

    /// Grows with the skills it names, and scrolls them when the window is short.
    private func height(in size: CGSize) -> CGFloat {
        min(size.height - 48, 452 + CGFloat(max(0, digest.skills.count - 1)) * 73)
    }

    private func panel(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: close) {
                Text("Close").font(IronroadStyle.gameFont(size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.cream)
                    .frame(width: 104, height: 46)
                    .stoneSurface(IronroadStyle.frame, border: Color(hex: 0x5C5A4C), cornerRadius: 5, seed: 9_181)
            }
            .buttonStyle(.plain)
            .padHover(cornerRadius: 5)
            .accessibilityIdentifier("pad.home.fading.close")
            HStack(alignment: .top, spacing: gap) {
                warning.frame(width: min(400, (width * 0.4).rounded()))
                VStack(alignment: .trailing, spacing: 14) {
                    reckoning
                    HStack(spacing: 12) {
                        if let next {
                            button("Next", isMain: false, action: next).accessibilityIdentifier("phone.outcome.next")
                        }
                        button(digest.presentation.actionTitle, isMain: true, action: act)
                            .accessibilityIdentifier("phone.outcome.action")
                    }
                }
            }
        }
        .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 20)
        .background(Color(hex: 0x141109).opacity(0.9), in: RoundedRectangle(cornerRadius: PadPanes.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: PadPanes.cornerRadius).strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth)
                .allowsHitTesting(false)
        }
    }

    private var warning: some View {
        VStack(spacing: 16) {
            PhoneOutcomeIcon(token: digest.presentation.iconToken)
                .frame(width: 128, height: 128)
                .frame(width: 176, height: 176)
                .background(IronroadStyle.inset, in: Circle())
                .overlay { Circle().strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2) }
            IronroadStyle.numberText(digest.presentation.title, size: 28).foregroundStyle(IronroadStyle.decayText)
            IronroadStyle.numberText(digest.presentation.body, size: PadPanes.Size.body)
                .foregroundStyle(IronroadStyle.cream).lineSpacing(4)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 7, seed: 9_100)
    }

    private var reckoning: some View {
        VStack(alignment: .leading, spacing: 14) {
            IronroadStyle.numberText(DecayDigestContentV1.forecastAssumption(forecastAt: digest.forecastAt), size: PadPanes.Size.body)
                .foregroundStyle(IronroadStyle.cream)
            SectionLabel(PhoneWorkoutOutcomeScreen.changesHeading(isForecast: true, forecastAt: digest.forecastAt), colour: IronroadStyle.muted,
                         size: PadPanes.Size.caption)
            ViewThatFits(in: .vertical) {
                skills
                ScrollView { skills }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(PhoneWorkoutOutcomeScreen.forecastDates(digest), id: \.self) { Text($0) }
            }
            .font(IronroadStyle.font(.label, size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .stoneSurface(IronroadStyle.phoneRail.opacity(0.93), border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 9_180)
    }

    private var skills: some View {
        VStack(spacing: 0) {
            ForEach(PhoneWorkoutOutcomeScreen.shownChanges(digest.skills, awardedSkills: []), id: \.skill) { row in
                HStack(spacing: 16) {
                    SkillIcon(skill: row.skill).frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(row.skill.displayName).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
                        IronroadStyle.numberText(PhoneWorkoutOutcomeScreen.xpLine(row, isForecast: true), size: PadPanes.Size.small)
                            .foregroundStyle(IronroadStyle.muted)
                    }
                    Spacer(minLength: 8)
                    Text(PhoneWorkoutOutcomeScreen.levelLine(row)).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.decayText)
                }
                .lineLimit(1)
                .frame(minHeight: 72)
                .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.45)).frame(height: 1) }
            }
        }
    }

    private func button(_ title: String, isMain: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            IronroadStyle.numberText(title, size: PadPanes.Size.body)
                .foregroundStyle(isMain ? IronroadStyle.figure : IronroadStyle.cream).lineLimit(1)
                .padding(.horizontal, 20).frame(height: 46)
                .stoneSurface(isMain ? IronroadStyle.phoneSelectedTile : IronroadStyle.frame,
                              border: isMain ? Color(hex: 0xA67C45) : Color(hex: 0x5C5A4C), cornerRadius: 5, seed: 9_182)
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 5)
    }
}

#if DEBUG
/// The warning alone, with made-up skills and no account. `--decay-digest-many`
/// names more skills than a short window can hold.
struct PhoneDecayDigestProof: View {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("--ironroad-decay-digest-proof") }
    @StateObject private var inbox = PhoneOutcomeInbox()

    var body: some View {
        if let digest = Self.digest {
            PhoneWorkoutOutcomeScreen(detail: .decayDigest(digest), inbox: inbox, performStoredAction: { _ in }, openAdventureLog: {})
        }
    }

    private static let digest: DecayDigestOutcomePayload? = {
        let isMany = ProcessInfo.processInfo.arguments.contains("--decay-digest-many")
        let fading: Set<Skill> = isMany ? Set(Skill.allCases) : [.conditioning]
        let skills = Skill.allCases.filter(fading.contains).map { skill in
            WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: Double(LevelCurve.xp(forLevel: 38)) + 416,
                                           totalXPAfter: Double(LevelCurve.xp(forLevel: 38)) - 452, levelBefore: 38, levelAfter: 37)
        }
        let recorded = Date(timeIntervalSince1970: 1_791_525_600)
        let due = recorded.addingTimeInterval(DecayDigestConstants.warningSeconds)
        guard let words = try? DecayDigestContentV1.make(skills: skills, forecastAt: due) else { return nil }
        return DecayDigestOutcomePayload(id: "decay-digest-proof", occurredAt: recorded, finalizedAt: recorded, forecastAt: due,
                                         skills: skills, presentation: words, seenAt: nil)
    }()
}
#endif
