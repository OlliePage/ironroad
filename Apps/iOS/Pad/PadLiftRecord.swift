import IronroadCore
import SwiftUI

/// One lift's workouts, read once and kept while its record is open.
@MainActor
final class PadLiftHistory: ObservableObject {
    typealias Read = @MainActor @Sendable () async throws -> [LiftHistoryRow]

    @Published private(set) var rows: [LiftHistoryRow]?
    @Published private(set) var failed = false
    private let read: Read
    private var generation = 0

    init(read: @escaping Read) { self.read = read }

    /// A read that fails leaves the rows already here.
    func refresh() async {
        generation += 1
        let run = generation
        failed = false
        do {
            let latest = try await read()
            if run == generation { rows = latest }
        } catch {
            if run == generation, !Task.isCancelled, !(error is CancellationError) { failed = true }
        }
    }
}

/// A lift's figures and its history: side by side where the pane has room for
/// both, else one below the other.
struct PadLiftRecord: View {
    let record: LiftRecordPayload
    @ObservedObject var history: PadLiftHistory
    /// What the lift counts towards is shown where this is given.
    var diaries: PhoneDiaryStore?
    /// The room inside the pane, or nil to keep to one column.
    var width: CGFloat?
    /// The pane's own margins, where it does not leave them itself.
    var sides: CGFloat = 18
    var top: CGFloat = 16
    /// Set where the record covers the list.
    var close: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            if let close { PhonePanelBackRow(action: close) }
            if let width, width >= 600 {
                let cards = min(408, (width * 0.52).rounded())
                HStack(alignment: .top, spacing: 0) {
                    scroll { figures }.frame(width: cards)
                    Rectangle().fill(PadLogStyle.rowEdge).frame(width: 1).padding(.vertical, 14).padding(.horizontal, 19)
                    scroll { workouts }
                }
                .padding(.horizontal, (width - cards < 340) ? 14 : 18)
            } else {
                scroll { figures; workouts.padding(.top, 6) }.padding(.horizontal, sides)
            }
        }
        .padding(.vertical, PadPanes.outlineWidth)
        // Kept while it is open, and read again when the lift is done again.
        .task(id: record.sessions) { await history.refresh() }
        .task { await diaries?.refreshIfStale() }
        .containerIdentifier("phone.lift.\(record.key).record")
    }

    private func scroll(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { content() }.padding(.top, top).padding(.bottom, 16)
        }
        .contentMargins(.bottom, 0, for: .scrollContent)
        .scrollIndicators(.hidden)
        .refreshable { await history.refresh() }
    }

    @ViewBuilder
    private var figures: some View {
        hero
        let records = SkillLiftsPresentation.records(record)
        if let records { LiftRecordTiles(tiles: records, skill: record.skill, isPad: true) }
        counts
        HStack(spacing: 12) {
            if records == nil {
                fact(LiftRecordCopy.bestHeading,
                     record.bestEstimatedOneRepMaxKilograms.map(SkillLiftsPresentation.kilograms) ?? LiftRecordCopy.bestBodyweight,
                     LiftRecordCopy.bestNote)
            }
            fact(LiftRecordCopy.volumeHeading, SkillLiftsPresentation.volume(record.lifetimeVolumeKilograms),
                 LiftRecordCopy.volumeNote)
        }
        .fixedSize(horizontal: false, vertical: true)
        DiaryBookObserving(diaries: diaries) { book in
            let rows = DiaryCountsTowardsPresentation.rows(book, variantTemplateIDs: Set(record.variants.map(\.templateID)))
            if !rows.isEmpty { countsTowards(rows) }
        }
        if !record.milestones.isEmpty { milestones }
    }

    private var hero: some View {
        HStack(spacing: 14) {
            PadLogPicture(icon: record.variants.sorted { $0.sessions > $1.sessions }.lazy
                .compactMap { ExercisePicture.assetName(templateID: $0.templateID) }.first
                .map(PhoneLogIcon.asset) ?? .skill(record.skill), size: 66)
            VStack(alignment: .leading, spacing: 8) {
                Text(record.name.uppercased())
                    .font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.figure).lineLimit(2)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .fixedSize(horizontal: false, vertical: true)
                label(record.firstLoggedAt.map {
                    "\(record.skill.displayName.uppercased()) · " + LiftRecordCopy.since(date: SkillLiftsPresentation.date($0))
                } ?? record.skill.displayName.uppercased())
            }
            Spacer(minLength: 0)
        }
    }

    private var counts: some View {
        card(seed: 2_802) {
            label(LiftRecordCopy.countHeading)
            HStack(spacing: 0) {
                count(record.sessions, LiftRecordCopy.timesUnit.uppercased())
                upright
                count(record.workingSets, LiftRecordCopy.setsLabel)
                upright
                count(record.repetitions, LiftRecordCopy.repsLabel)
            }
            if let next = record.nextMilestone {
                HStack(alignment: .firstTextBaseline) {
                    IronroadStyle.numberText(LiftRecordCopy.nextMilestone(name: record.name, next), size: 16)
                        .foregroundStyle(IronroadStyle.cream).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    IronroadStyle.numberText(LiftRecordCopy.remaining(next), size: 16)
                        .foregroundStyle(IronroadStyle.muted).lineLimit(1)
                }
                .padding(.top, 2)
                PadLogBar(value: next.progress, height: 6)
            }
        }
    }

    private var upright: some View {
        Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.5)).frame(width: 1, height: 50)
    }

    private func count(_ value: Int, _ unit: String) -> some View {
        VStack(spacing: 6) {
            IronroadStyle.numberText(SkillLiftsPresentation.count(value), size: 25)
                .foregroundStyle(IronroadStyle.figure).lineLimit(1).minimumScaleFactor(0.6)
            label(unit)
        }
        .frame(maxWidth: .infinity)
    }

    private func fact(_ heading: String, _ value: String, _ basis: String) -> some View {
        card(seed: 2_803) {
            VStack(alignment: .leading, spacing: 7) {
                label(heading)
                IronroadStyle.numberText(value, size: 21).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).minimumScaleFactor(0.6)
                IronroadStyle.numberText(basis, size: 15).foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    private func countsTowards(_ rows: [DiaryCountsTowardsRow]) -> some View {
        card(seed: 2_806) {
            HStack(spacing: 9) {
                DiaryMarkIcon(size: 18, identifier: "phone.lift.\(record.key).counts-towards.icon")
                label(DiaryCopy.countsTowardsHeading)
            }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(row.diaryName) · \(row.tierName)")
                        .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
                    IronroadStyle.numberText(row.taskText, size: 16).foregroundStyle(IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("phone.lift.\(record.key).counts-towards.\(row.id)")
            }
        }
        .containerIdentifier("phone.lift.\(record.key).counts-towards")
    }

    private var milestones: some View {
        card(seed: 2_805) {
            label(LiftRecordCopy.milestonesHeading)
            ForEach(Array(record.milestones.enumerated()), id: \.offset) { _, milestone in
                HStack(alignment: .firstTextBaseline) {
                    IronroadStyle.numberText(LiftRecordCopy.milestoneListLabel(name: record.name, milestone), size: 17)
                        .foregroundStyle(IronroadStyle.levelUp).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    IronroadStyle.numberText(SkillLiftsPresentation.date(milestone.reachedAt), size: 16)
                        .foregroundStyle(IronroadStyle.muted).lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var workouts: some View {
        label(LiftRecordCopy.historyHeading).padding(.top, 3)
            .accessibilityIdentifier("phone.lift.\(record.key).history")
        if let rows = history.rows {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 9) {
                        Rectangle().fill(PadLogStyle.rowEdge).frame(height: 1).padding(.bottom, 3)
                        IronroadStyle.numberText(row.dateText, size: 17).foregroundStyle(IronroadStyle.cream)
                        // A set that does not fit goes to the next line whole.
                        IronroadStyle.numberText(row.sets.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }
                            .joined(separator: "  ·  "), size: 16)
                            .foregroundStyle(IronroadStyle.muted).fixedSize(horizontal: false, vertical: true)
                        if let best = row.newBestText { PhoneNewBestSentence(text: best, size: 16) }
                    }
                }
            }
        } else if history.failed {
            Text(LiftRecordCopy.historyUnavailable)
                .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button { Task { await history.refresh() } } label: {
                Text("TRY AGAIN")
                    .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                    .frame(minWidth: 88, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padHover()
        } else {
            HStack(spacing: 9) {
                ProgressView().controlSize(.small).tint(IronroadStyle.figure)
                Text(LiftRecordCopy.historyLoading)
                    .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted)
            }
        }
    }

    private func card(seed: UInt64, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 11) { content() }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 7,
                          seed: record.skill.designSeed &+ seed)
    }

    private func label(_ text: String) -> some View {
        IronroadStyle.numberText(text, size: 15).tracking(0.5).foregroundStyle(IronroadStyle.header)
            .lineLimit(1).minimumScaleFactor(0.8)
    }
}
