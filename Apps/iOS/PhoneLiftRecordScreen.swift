import IronroadCore
import Foundation
import SwiftUI

/// One lift's full record: lifetime counts, next milestone, best e1RM,
/// lifetime volume and the milestone history
/// (`design/concepts/records/2026-09-22-2-lift-record.png`), all from the
/// skill's lifts list payload, then the ledger of every time the lift was
/// done, fetched when the page opens (sh-lift-history): Ollie expected "2
/// times" to open onto those two workouts' weights and reps.
struct PhoneLiftRecordScreen: View {
    let record: LiftRecordPayload
    let skill: Skill
    /// Nil when diaries are off or not yet loaded: the "Counts towards"
    /// card then simply does not show (it-diaries-polish task 3).
    var diaries: PhoneDiaryStore?
    /// Review builds only: shown instead of fetching.
    var reviewHistory: LiftSessionsPayload?
    @EnvironmentObject private var settings: ConnectionSettings
    @State private var history: [LiftHistoryRow]?
    @State private var historyFailed = false

    private var variantTemplateIDs: Set<String> { Set(record.variants.map(\.templateID)) }

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                VStack(spacing: 12) {
                    hero
                    let records = SkillLiftsPresentation.records(record)
                    if let records { LiftRecordTiles(tiles: records, skill: skill, isPad: false) }
                    countCard
                    if records != nil {
                        volumeTile
                    } else {
                        HStack(spacing: 10) {
                            bestTile
                            volumeTile
                        }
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
                    historyCard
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
        // `refreshIfStale` (review R2, PR #227): opening a lift record
        // skips the live fetch within a minute of the last one.
        .task { await diaries?.refreshIfStale() }
        .task(id: settings.configurationVersion) { await loadHistory() }
    }

    private func loadHistory() async {
        // Runs again when the connection changes; another world's sets must
        // never linger under this one's record.
        history = nil
        historyFailed = false
        if let reviewHistory {
            history = SkillLiftsPresentation.historyRows(reviewHistory)
            return
        }
        #if DEBUG
        if let entry = ApprovedLiftArtworkProof.selected,
           variantTemplateIDs.contains(entry.templateID),
           let sampleHistory = ApprovedLiftArtworkProof.sessions(entry) {
            history = SkillLiftsPresentation.historyRows(sampleHistory)
            return
        }
        if TrainFixture.board?.lift?.key == record.key {
            history = SkillLiftsPresentation.historyRows(LiftPageBoards.history(of: record))
            return
        }
        #endif
        do {
            history = try await Self.readHistory(of: record, skill: skill, settings: settings)
        } catch is CancellationError {
            return
        } catch {
            historyFailed = true
        }
    }

    /// Shared with the iPad's record, which stands beside the lifts.
    static func readHistory(of record: LiftRecordPayload, skill: Skill,
                            settings: ConnectionSettings) async throws -> [LiftHistoryRow] {
        guard let configuration = settings.configuration else { throw SkillsAPIError.notConfigured }
        let payload = try await SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key)
            .liftSessions(for: skill, key: record.key)
        guard payload.skill == skill, payload.key == record.key else { throw SkillsAPIError.malformedResponse }
        return SkillLiftsPresentation.historyRows(payload)
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LiftRecordCopy.historyHeading)
                .font(.system(size: 10, weight: .heavy))
                .tracking(0.5)
                .foregroundStyle(IronroadStyle.header)

            if let history {
                ForEach(history) { row in
                    historyRow(row)
                    if row.id != history.last?.id {
                        Divider().overlay(IronroadStyle.phoneBronze.opacity(0.35))
                    }
                }
            } else if historyFailed {
                Text(LiftRecordCopy.historyUnavailable)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(IronroadStyle.muted)
                Button {
                    Task { await loadHistory() }
                } label: {
                    Text("TRY AGAIN")
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.figure)
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small).tint(IronroadStyle.figure)
                    Text(LiftRecordCopy.historyLoading)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.phoneWell, border: IronroadStyle.phoneBronze.opacity(0.76), cornerRadius: 4, seed: skill.designSeed &+ 2_806)
        .accessibilityIdentifier("phone.lift.\(record.key).history")
    }

    private func historyRow(_ row: LiftHistoryRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.dateText)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(IronroadStyle.cream)
            Text(row.sets.joined(separator: "  ·  "))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let newBest = row.newBestText { PhoneNewBestSentence(text: newBest) }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)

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
            IronroadStyle.numberText(value, size: 24)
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
            IronroadStyle.numberText(bestText, size: 20)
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
            IronroadStyle.numberText(SkillLiftsPresentation.volume(record.lifetimeVolumeKilograms), size: 20)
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
        .containerIdentifier("phone.lift.\(record.key).counts-towards")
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

#if DEBUG
/// `--ironroad-lift-history-review`: a Drag Curl page with two workouts of
/// history, for simulator screenshots without a server.
enum LiftHistoryReviewSamples {
    static let record = LiftRecordPayload(
        key: "drag curl", name: "Drag Curl", skill: .biceps,
        variants: [LiftVariantPayload(templateID: "sample-drag-curl", title: "Drag Curl", mark: nil, sessions: 2)],
        sessions: 2, workingSets: 5, repetitions: 94,
        bestEstimatedOneRepMaxKilograms: 27.9, lifetimeVolumeKilograms: 1_400,
        firstLoggedAt: Date(timeIntervalSince1970: 1_701_266_400),
        milestones: [],
        nextMilestone: LiftNextMilestonePayload(unit: .repetitions, threshold: 1_000, remaining: 906, progress: 0.094)
    )

    static let history = LiftSessionsPayload(skill: .biceps, key: "drag curl", name: "Drag Curl", sessions: [
        LiftSessionPayload(workoutID: "sample-2", endedAt: Date(timeIntervalSince1970: 1_789_405_200), sets: [
            set(15, 20), set(15, 18), set(15, 16),
        ]),
        LiftSessionPayload(workoutID: "sample-1", endedAt: Date(timeIntervalSince1970: 1_701_266_400), sets: [
            set(12.5, 20), set(12.5, 20),
        ]),
    ])

    private static func set(_ kilograms: Double, _ reps: Double) -> LiftSessionSetPayload {
        LiftSessionSetPayload(mark: nil, loadKind: .load, weightKilograms: kilograms, repetitions: reps)
    }
}
#endif
