import IronroadCore
import Foundation
import SwiftUI

/// One lift's full record: lifetime counts, next milestone, best e1RM,
/// lifetime volume and the milestone history
/// (`design/concepts/records/2026-09-22-2-lift-record.png`). No fetch of its
/// own — the skill's lifts list payload already carries everything a lift's
/// page shows (plan 2026-09-27, Task 13).
struct PhoneLiftRecordScreen: View {
    let record: LiftRecordPayload
    let skill: Skill
    /// Nil when diaries are off or not yet loaded: the "Counts towards"
    /// card then simply does not show (it-diaries-polish task 3).
    var diaries: PhoneDiaryStore?

    private var variantTemplateIDs: Set<String> { Set(record.variants.map(\.templateID)) }

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                VStack(spacing: 12) {
                    hero
                    countCard
                    HStack(spacing: 10) {
                        bestTile
                        volumeTile
                    }
                    // Observes the store live (review finding 2, PR #227):
                    // if the task this card names finishes or is struck
                    // while this screen is open, the card disappears on its
                    // own next refresh rather than staying stale.
                    DiaryBookObserving(diaries: diaries) { book in
                        let rows = DiaryCountsTowardsPresentation.rows(book, variantTemplateIDs: variantTemplateIDs)
                        if !rows.isEmpty {
                            countsTowardsCard(rows)
                        }
                    }
                    if !record.milestones.isEmpty {
                        milestonesCard
                    }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
        }
        .preferredColorScheme(.dark)
        .navigationTitle(record.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .accessibilityIdentifier("phone.lift.\(record.key).record")
        .task { await diaries?.refresh() }
    }

    private var hero: some View {
        HStack(spacing: 16) {
            picture
                .frame(width: 56, height: 56)

            VStack(alignment: .leading, spacing: 2) {
                Text(record.name.uppercased())
                    .font(IronroadStyle.gameFont(size: 22))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                if let firstLoggedAt = record.firstLoggedAt {
                    Text("\(skill.displayName.uppercased()) · " + LiftRecordCopy.since(date: SkillLiftsPresentation.date(firstLoggedAt)))
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(0.4)
                        .foregroundStyle(IronroadStyle.header)
                } else {
                    Text(skill.displayName.uppercased())
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(0.4)
                        .foregroundStyle(IronroadStyle.header)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            IronroadStyle.phoneFrame,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 5,
            seed: skill.designSeed &+ 2_800,
            shadow: true
        )
        .accessibilityElement(children: .combine)
    }

    private var picture: some View {
        Group {
            if let assetName = record.variants
                .sorted(by: { $0.sessions > $1.sessions })
                .compactMap({ ExercisePicture.assetName(templateID: $0.templateID) })
                .first
            {
                ExercisePictureImage(assetName: assetName).padding(4)
            } else {
                SkillIcon(skill: skill)
            }
        }
        .frame(width: 48, height: 48)
        .padding(4)
        .skillTileSurface(colour: IronroadStyle.skillStone, seed: skill.designSeed &+ 2_801, cornerCut: 6)
    }

    private var countCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(LiftRecordCopy.countHeading)
                .font(.system(size: 10, weight: .heavy))
                .tracking(0.5)
                .foregroundStyle(IronroadStyle.header)

            HStack(spacing: 0) {
                countColumn(SkillLiftsPresentation.count(record.sessions), LiftRecordCopy.timesUnit.uppercased())
                divider
                countColumn(SkillLiftsPresentation.count(record.workingSets), LiftRecordCopy.setsLabel)
                divider
                countColumn(SkillLiftsPresentation.count(record.repetitions), LiftRecordCopy.repsLabel)
            }

            if let next = record.nextMilestone {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(LiftRecordCopy.nextMilestone(name: record.name, next))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(IronroadStyle.cream)
                        Spacer(minLength: 8)
                        Text(LiftRecordCopy.remaining(next))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                    ProgressView(value: min(max(next.progress, 0), 1))
                        .tint(IronroadStyle.levelUp)
                }
            }
        }
        .padding(14)
        .stoneSurface(IronroadStyle.phoneWell, border: IronroadStyle.phoneBronze.opacity(0.76), cornerRadius: 4, seed: skill.designSeed &+ 2_802)
    }

    private var divider: some View {
        Rectangle()
            .fill(IronroadStyle.phoneBronze.opacity(0.5))
            .frame(width: 1)
            .padding(.vertical, 4)
    }

    private func countColumn(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(IronroadStyle.gameFont(size: 24))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 9, weight: .heavy))
                .tracking(0.4)
                .foregroundStyle(IronroadStyle.header)
        }
        .frame(maxWidth: .infinity)
    }

    private var bestTile: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LiftRecordCopy.bestHeading)
                .font(.system(size: 9, weight: .heavy))
                .tracking(0.4)
                .foregroundStyle(IronroadStyle.header)
            Text(bestText)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(LiftRecordCopy.bestNote)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.phoneWell, border: IronroadStyle.phoneBronze.opacity(0.6), cornerRadius: 4, seed: skill.designSeed &+ 2_803)
    }

    private var bestText: String {
        if let best = record.bestEstimatedOneRepMaxKilograms {
            SkillLiftsPresentation.kilograms(best)
        } else {
            LiftRecordCopy.bestBodyweight
        }
    }

    private var volumeTile: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LiftRecordCopy.volumeHeading)
                .font(.system(size: 9, weight: .heavy))
                .tracking(0.4)
                .foregroundStyle(IronroadStyle.header)
            Text(SkillLiftsPresentation.volume(record.lifetimeVolumeKilograms))
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(LiftRecordCopy.volumeNote)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.phoneWell, border: IronroadStyle.phoneBronze.opacity(0.6), cornerRadius: 4, seed: skill.designSeed &+ 2_804)
    }

    /// "Counts towards": diary name, tier and task text for every open,
    /// non-struck task this lift's equipment variants would tick or advance
    /// (owner decision, 28 Sep 2026) — the same list a Lifts-list scroll
    /// mark promises.
    private func countsTowardsCard(_ rows: [DiaryCountsTowardsRow]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                DiaryMarkIcon(size: 16, identifier: "phone.lift.\(record.key).counts-towards.icon")
                Text(DiaryCopy.countsTowardsHeading)
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(IronroadStyle.header)
            }

            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(row.diaryName) · \(row.tierName)")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.3)
                        .foregroundStyle(IronroadStyle.muted)
                    Text(row.taskText)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(IronroadStyle.cream)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("phone.lift.\(record.key).counts-towards.\(row.id)")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.phoneWell, border: IronroadStyle.phoneBronze.opacity(0.76), cornerRadius: 4,
                      seed: skill.designSeed &+ 2_806)
        // `.contain`, not the default: an identifier on this container
        // would otherwise hide each row's own identifier beneath it (the
        // switch-container pattern every screen in this feature follows).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.lift.\(record.key).counts-towards")
    }

    private var milestonesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LiftRecordCopy.milestonesHeading)
                .font(.system(size: 10, weight: .heavy))
                .tracking(0.5)
                .foregroundStyle(IronroadStyle.header)

            ForEach(Array(record.milestones.enumerated()), id: \.offset) { _, milestone in
                HStack {
                    Text(LiftRecordCopy.milestoneListLabel(name: record.name, milestone))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(IronroadStyle.levelUp)
                    Spacer(minLength: 8)
                    Text(SkillLiftsPresentation.date(milestone.reachedAt))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.phoneWell, border: IronroadStyle.phoneBronze.opacity(0.76), cornerRadius: 4, seed: skill.designSeed &+ 2_805)
    }
}
