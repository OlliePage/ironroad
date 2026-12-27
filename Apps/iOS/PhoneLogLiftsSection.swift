import IronroadCore
import Foundation
import SwiftUI

/// Which top-level content the phone's Log tab shows. Ollie: lift logs
/// belong in the Log tab rather than Skills tab > skill > lifts (plan
/// sh-log-lifts). Workouts is the default.
enum PhoneLogTab: CaseIterable, Hashable {
    case workouts
    case lifts
    case collections
}

/// Fetches every lifting skill's lifts concurrently, the same client path
/// `PhoneSkillLiftsViewModel` uses for one skill, and hands the merge/sort to
/// `LogLiftsPresentation`. Loads lazily — `loadIfNeeded()` is a no-op once a
/// load has been attempted — and `refresh()` is the tab's own pull-to-refresh
/// hook once the Lifts switch has been opened at least once.
@MainActor
final class PhoneLogLiftsViewModel: ObservableObject {
    @Published private(set) var payloads: [SkillLiftsPayload] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var partialFailureMessage: String?
    @Published private(set) var hasLoadedOnce = false

    private let settings: ConnectionSettings
    private let request: @Sendable (URL, String, Skill) async throws -> SkillLiftsPayload
    private var refreshGeneration = 0
    private var activeConfigurationVersion: Int?

    init(
        settings: ConnectionSettings,
        // Seeds `payloads` directly, bypassing the network (the no-network
        // review harness `PhoneLogLiftsReviewScreen` uses, the same pattern
        // `PhoneDiaryStore`'s `initialBook` follows) — `hasLoadedOnce` is
        // set too, so the view renders the seeded rows immediately.
        initialPayloads: [SkillLiftsPayload]? = nil,
        request: @escaping @Sendable (URL, String, Skill) async throws -> SkillLiftsPayload = {
            try await SkillsAPIClient(baseURL: $0, readKey: $1).skillLifts(for: $2)
        }
    ) {
        self.settings = settings
        self.request = request
        if let initialPayloads {
            payloads = initialPayloads
            hasLoadedOnce = true
        }
    }

    var historyStatus: LiftHistoryStatusPayload? {
        LogLiftsPresentation.historyStatus(payloads)
    }

    /// Called when the Lifts switch is chosen; fetches only the first time
    /// (or the first time after a configuration change resets it).
    func loadIfNeeded() async {
        guard !hasLoadedOnce else { return }
        await refresh()
    }

    func refresh() async {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let configurationVersion = settings.configurationVersion

        if activeConfigurationVersion != configurationVersion {
            payloads = []
            errorMessage = nil
            partialFailureMessage = nil
            hasLoadedOnce = false
            activeConfigurationVersion = configurationVersion
        }

        guard let configuration = settings.configuration else {
            errorMessage = LiftRecordCopy.unavailableMessage
            isLoading = false
            return
        }

        isLoading = true
        let liftingSkills = Skill.lifting
        let request = request
        let results: [(Int, Result<SkillLiftsPayload, Error>)] = await withTaskGroup(
            of: (Int, Result<SkillLiftsPayload, Error>).self
        ) { group in
            for (index, skill) in liftingSkills.enumerated() {
                group.addTask {
                    do {
                        let payload = try await request(configuration.url, configuration.key, skill)
                        return (index, .success(payload))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var collected: [(Int, Result<SkillLiftsPayload, Error>)] = []
            for await entry in group { collected.append(entry) }
            return collected.sorted { $0.0 < $1.0 }
        }

        guard generation == refreshGeneration, configurationVersion == settings.configurationVersion else { return }

        let successes = results.compactMap { _, result -> SkillLiftsPayload? in
            if case .success(let payload) = result { return payload }
            return nil
        }
        let failureCount = results.count - successes.count

        if successes.isEmpty, failureCount > 0 {
            errorMessage = LiftRecordCopy.unavailableMessage
            partialFailureMessage = nil
        } else {
            payloads = successes
            errorMessage = nil
            partialFailureMessage = failureCount > 0 ? LiftRecordCopy.partialLoadFailure : nil
            hasLoadedOnce = true
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }
}

/// Observes `diaries` (when present) so a `@Published var book` change
/// redraws whatever `content` reads from it — an optional `PhoneDiaryStore`
/// itself cannot be held behind `@ObservedObject` (SwiftUI requires the
/// wrapped type, not `Optional<Wrapped>`, to conform to `ObservableObject`),
/// so this is the one place that unwraps it into a genuinely reactive
/// child. Review finding 2, PR #227: without this, a view merely holding
/// `var diaries: PhoneDiaryStore?` never redraws when the book changes —
/// the diary mark and "Counts towards" both need it, live, in
/// `PhoneLogLiftsSection` and `PhoneLiftRecordScreen`.
struct DiaryBookObserving<Content: View>: View {
    var diaries: PhoneDiaryStore?
    @ViewBuilder var content: (DiariesPayload?) -> Content

    var body: some View {
        if let diaries {
            Observed(diaries: diaries, content: content)
        } else {
            content(nil)
        }
    }

    private struct Observed: View {
        @ObservedObject var diaries: PhoneDiaryStore
        @ViewBuilder var content: (DiariesPayload?) -> Content
        var body: some View { content(diaries.book) }
    }
}

/// The Log tab's "Lifts" content: every lift the player has done across
/// every lifting skill, most-done first, with a name search
/// (`design/concepts/records/2026-09-22-1-skill-lifts.png` is the row look
/// this reuses via `PhoneLiftRowContent`; this screen is new).
struct PhoneLogLiftsSection: View {
    @ObservedObject var model: PhoneLogLiftsViewModel
    let openLift: (LiftRecordPayload) -> Void
    /// Nil when diaries are off or the store has not loaded a book yet, in
    /// which case no row is ever marked and nothing errors (it-diaries-polish
    /// task 3).
    var diaries: PhoneDiaryStore?
    /// The Log keeps the words typed, so that they outlast this list.
    var keptQuery: Binding<String>?
    @State private var ownQuery = ""
    private var search: Binding<String> { keptQuery ?? $ownQuery }
    private var query: String { search.wrappedValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let historyStatus = model.historyStatus, let statusLine = LiftRecordCopy.historyStatus(historyStatus) {
                Text(statusLine)
                    .font(IronroadStyle.font(.body, size: 14))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if model.hasLoadedOnce {
                DiaryBookObserving(diaries: diaries) { book in loadedContent(book: book) }
            } else if model.isLoading {
                loadingPanel
            } else if let errorMessage = model.errorMessage {
                unavailablePanel(errorMessage)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            IronroadStyle.phoneFrame,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 5,
            seed: 2_950
        )
        .accessibilityIdentifier("phone.log.lifts")
        .task { await model.loadIfNeeded() }
        // Loads the diary book — cache first, then live
        // (`PhoneDiaryStore.refresh()`) — the moment the Lifts view
        // appears, not only once Challenges has been opened first (review
        // finding 2, PR #227): a cold launch shows yesterday's marks at
        // once and today's soon after. `refreshIfStale` (review R2) skips
        // the live fetch on a repeat visit within the last minute.
        .task { await diaries?.refreshIfStale() }
    }

    private var mergedLifts: [LiftRecordPayload] {
        LogLiftsPresentation.merge(model.payloads)
    }

    @ViewBuilder
    private func loadedContent(book: DiariesPayload?) -> some View {
        header(count: mergedLifts.count)
        searchField

        if let partialFailureMessage = model.partialFailureMessage {
            Text(partialFailureMessage)
                .font(IronroadStyle.font(.body, size: 14))
                .foregroundStyle(IronroadStyle.lagging)
        }

        if mergedLifts.isEmpty {
            Text(LiftRecordCopy.logLiftsEmpty)
                .font(IronroadStyle.font(.body, size: 16))
                .foregroundStyle(IronroadStyle.muted)
                .padding(.vertical, 6)
        } else {
            let rows = LogLiftsPresentation.rows(mergedLifts, query: query, diaries: book)
            if rows.isEmpty {
                Text(LiftRecordCopy.logLiftsNoMatch(query.trimmingCharacters(in: .whitespacesAndNewlines)))
                    .font(IronroadStyle.font(.body, size: 16))
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(.vertical, 6)
                    .accessibilityIdentifier("phone.log.lifts.no-match")
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { logRow in
                        liftRow(logRow)
                        if logRow.id != rows.last?.id {
                            Divider().overlay(IronroadStyle.phoneBronze.opacity(0.35))
                        }
                    }
                }
            }
        }
    }

    private func header(count: Int) -> some View {
        IronroadStyle.numberText(LiftRecordCopy.logLiftsHeading(count), size: 18)
            .foregroundStyle(IronroadStyle.figure)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(IronroadStyle.muted)
            TextField("Search lifts", text: search)
                .font(IronroadStyle.font(.body, size: 16))
                .foregroundStyle(IronroadStyle.cream)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityIdentifier("phone.log.lifts.search.field")
            if !query.isEmpty {
                Button {
                    search.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(IronroadStyle.muted)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.log.lifts.search.clear")
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 34)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze.opacity(0.55),
            cornerRadius: 3,
            seed: 2_960
        )
        .accessibilityIdentifier("phone.log.lifts.search")
    }

    private func liftRow(_ logRow: LogLiftRow) -> some View {
        // The whole section occupies one List cell. Multiple NavigationLinks
        // in that cell can activate together and stack sibling records.
        Button {
            openLift(logRow.lift)
        } label: {
            PhoneLiftRowContent(row: logRow.row, skill: logRow.skill, subtitle: logRow.skill.displayName,
                               diaryMark: logRow.isDiaryMarked)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.log.lifts.lift.\(logRow.id.replacingOccurrences(of: " ", with: "-"))")
    }

    private var loadingPanel: some View {
        HStack(spacing: 9) {
            ProgressView().controlSize(.small).tint(IronroadStyle.figure)
            Text(LiftRecordCopy.loading)
                .font(IronroadStyle.font(.body))
                .foregroundStyle(IronroadStyle.muted)
        }
        .padding(.vertical, 8)
    }

    private func unavailablePanel(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LiftRecordCopy.unavailableTitle)
                .font(IronroadStyle.font(.body))
                .foregroundStyle(IronroadStyle.lagging)
            Text(message)
                .font(IronroadStyle.font(.body))
                .foregroundStyle(IronroadStyle.muted)
            Button {
                Task { await model.refresh() }
            } label: {
                Text("TRY AGAIN")
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.figure)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }
}
