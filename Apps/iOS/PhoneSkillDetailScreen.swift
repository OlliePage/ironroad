import IronroadCore
import Foundation
import SwiftUI

/// The server-backed detail behind one skill tile.
///
/// Totals remain visible immediately from the grid snapshot. The active-effect
/// state and individual ledger rows arrive from a separate immutable read so
/// this screen never reconstructs historical XP on-device.
struct PhoneSkillDetailScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    private let initialSnapshot: SkillSnapshot
    @ObservedObject var skillGridViewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    let xpFinalizationRevision: Int
    private let refreshSkills: @MainActor () async -> Void
    @StateObject private var ledgerModel: PhoneSkillLedgerViewModel
    @StateObject private var liftsModel: PhoneSkillLiftsViewModel
    @StateObject private var decayPause: PhoneDecayPauseStore
    /// The tab's own record of what is open, or nil where this page stands alone.
    private let place: SkillsPlace?

    init(
        snapshot: SkillSnapshot,
        skillGridViewModel: SkillGridViewModel,
        settings: ConnectionSettings,
        xpFinalizationRevision: Int = 0,
        refreshSkills: (@MainActor () async -> Void)? = nil,
        ledgerRequest: PhoneSkillLedgerRequest? = nil,
        liftsRequest: (@Sendable (URL, String, Skill) async throws -> SkillLiftsPayload)? = nil,
        decayPauseStore: PhoneDecayPauseStore? = nil,
        place: SkillsPlace? = nil
    ) {
        self.place = place
        _decayPause = StateObject(wrappedValue: decayPauseStore ?? PhoneDecayPauseStore(settings: settings))
        initialSnapshot = snapshot
        self.skillGridViewModel = skillGridViewModel
        self.settings = settings
        self.xpFinalizationRevision = xpFinalizationRevision
        self.refreshSkills = refreshSkills ?? { await skillGridViewModel.refresh() }
        _ledgerModel = StateObject(
            wrappedValue: place?.ledger(for: snapshot.skill, settings: settings) ?? PhoneSkillLedgerViewModel(
                skill: snapshot.skill,
                settings: settings,
                request: ledgerRequest
            )
        )
        _liftsModel = StateObject(
            wrappedValue: place?.liftList(for: snapshot.skill, settings: settings) ?? PhoneSkillLiftsViewModel(
                skill: snapshot.skill,
                settings: settings,
                request: liftsRequest
            )
        )
    }

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                VStack(spacing: 12) {
                    hero
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        PhoneSkillStanding(snapshot: snapshot, ledger: ledgerModel.payload,
                            isPaused: decayPause.presentation(at: context.date).isClosed, now: context.date)
                    }
                    PhoneWhetstoneAtWork(skill: snapshot.skill)
                    PhoneSkillTrainingHistory(weeklyXP: ledgerModel.payload?.weeklyXP, chosenWeek: chosenWeek)
                    // A lifting skill's lifts replace the inline XP ledger
                    // (D9, plan 2026-09-27): the ledger moves one level down,
                    // behind its own row. Every other skill is unchanged.
                    if snapshot.skill.isLifting {
                        PhoneSkillLiftsSection(skill: snapshot.skill, model: liftsModel)
                        xpLedgerRow
                    } else {
                        xpLedger
                    }
                    if !(ledgerModel.payload?.activeEffects.isEmpty ?? true) { activeEffects }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .refreshable {
                await refreshSkills()
                await decayPause.refresh()
                await ledgerModel.refresh()
                if snapshot.skill.isLifting { await liftsModel.refresh() }
            }
        }
        .preferredColorScheme(.dark)
        .navigationTitle(snapshot.skill.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: settings.configurationVersion) {
            await ledgerModel.refresh(keepingOlder: true)
            if snapshot.skill.isLifting { await liftsModel.refresh() }
        }
        .task(id: "\(settings.configurationVersion)-\(scenePhase)") {
            decayPause.setActive(scenePhase == .active)
            guard scenePhase == .active else { return }
            await decayPause.refresh()
            await refreshSkills()
        }
        .task(id: decayPause.refreshDeadline) {
            guard let deadline = decayPause.refreshDeadline else { return }
            let delay = deadline.timeIntervalSinceNow
            guard delay > 0 else { return }
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, scenePhase == .active else { return }
            await decayPause.refresh()
            await refreshSkills()
        }
        .onDisappear { decayPause.setActive(false) }
        .onChange(of: xpFinalizationRevision) { _, _ in
            Task {
                await ledgerModel.refresh()
                if snapshot.skill.isLifting { await liftsModel.refresh() }
            }
        }
        .accessibilityIdentifier(
            "phone.skill.\(snapshot.skill.rawValue).detail"
        )
    }

    private var chosenWeek: Binding<Date?>? {
        place.map { place in Binding(get: { place.week }, set: { place.week = $0 }) }
    }

    private var xpLedgerRow: some View {
        SkillsLink(route: .xpHistory(snapshot.skill)) {
            PhoneSkillXPLedgerScreen(snapshot: snapshot, settings: settings, viewModel: ledgerModel)
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        } label: {
            HStack {
                Text(LiftRecordCopy.xpHistoryRow)
                    .font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(IronroadStyle.figure)
                Spacer(minLength: 8)
                PhoneLinkChevron()
                    .foregroundStyle(IronroadStyle.figure)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .stoneSurface(
                IronroadStyle.phoneRail,
                border: IronroadStyle.phoneBronze,
                cornerRadius: 4,
                seed: snapshot.skill.designSeed &+ 2_650
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.skill.\(snapshot.skill.rawValue).xp-ledger")
    }

    private var snapshot: SkillSnapshot {
        skillGridViewModel.snapshots.first {
            $0.skill == initialSnapshot.skill
        } ?? initialSnapshot
    }

    private var hero: some View {
        HStack(spacing: 16) {
            SkillIcon(skill: snapshot.skill)
                .frame(width: 44, height: 44)
                .padding(6)
                .frame(width: 56, height: 56)
                .skillGround(snapshot, resting: SkillStoneSquare(skill: snapshot.skill, cornerCut: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.skill.displayName.uppercased())
                    .font(IronroadStyle.gameFont(size: 24))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                Text(snapshot.levelCaption)
                    .font(IronroadStyle.font(.label, size: 14))
                    .tracking(1)
                    .foregroundStyle(IronroadStyle.header)

                StackedLevel(current: snapshot.displayedCurrentLevel, base: snapshot.displayedBaseLevel, size: 28,
                    currentColourOverride: snapshot.belowPeakColour)
                    .frame(width: 76, height: 56, alignment: .leading)

                progressBlock
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            IronroadStyle.phoneFrame,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 5,
            seed: snapshot.skill.designSeed &+ 2_000,
            shadow: true
        )
        .accessibilityIdentifier(
            "phone.skill.\(snapshot.skill.rawValue).hero"
        )
    }

    @ViewBuilder
    private var progressBlock: some View {
        if let nextLevel = snapshot.nextLevelText {
            VStack(alignment: .leading, spacing: 4) {
                SkillProgressBar(progress: snapshot.progress, isDecaying: snapshot.isDecaying, height: 6, showsTrack: true)
                Text(nextLevel)
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(IronroadStyle.header)
                    .lineLimit(1)
            }
        }
    }

    private var activeEffects: some View {
        PhoneSkillActiveEffectsPanel(
            skill: snapshot.skill,
            effects: ledgerModel.payload?.activeEffects ?? [],
            isLoading: ledgerModel.isLoading && ledgerModel.payload == nil,
            errorMessage: ledgerModel.payload == nil
                ? ledgerModel.errorMessage
                : nil,
            retry: {
                Task { await ledgerModel.refresh() }
            }
        )
        .accessibilityIdentifier(
            "phone.skill.\(snapshot.skill.rawValue).active-effects"
        )
    }

    private var xpLedger: some View {
        PhoneSkillXPLedgerScreen(snapshot: snapshot, settings: settings, viewModel: ledgerModel, place: place)
            .ledgerContent
    }

}

extension SkillSnapshot {
    var levelCaption: String { isAtMaximumLevel ? "MASTERED" : "CURRENT LEVEL" }

    /// Nil at the last level, which has nothing after it.
    var nextLevelText: String? {
        guard let remaining = xpToNextLevel, !isAtMaximumLevel else { return nil }
        return "\(XPFormat.whole(remaining)) XP to level \(level + 1)"
    }

    /// Red while training has yet to win back what decay took.
    var belowPeakColour: Color? {
        displayedCurrentLevel == level && levelsLost > 0 ? IronroadStyle.fadedLevel : nil
    }
}

/// The plain stone behind a skill's picture on its own page.
struct SkillStoneSquare: ViewModifier {
    let skill: Skill
    let cornerCut: CGFloat

    func body(content: Content) -> some View {
        content.skillTileSurface(colour: IronroadStyle.skillStone, seed: skill.designSeed &+ 2_100, cornerCut: cornerCut)
    }
}

/// Tests and previews hand the skill page a fixed first page of history
/// instead of a network read.
typealias PhoneSkillLedgerRequest = @Sendable (Skill) async throws -> SkillLedgerPayload
typealias PhoneSkillLedgerPageRequest = @Sendable (Skill, String) async throws -> SkillLedgerPayload

extension SkillLedgerPayload {
    /// This reading of the newest rows, with the older ones of `earlier` still
    /// under them. If the two no longer meet, there may be rows between, so
    /// the older ones go.
    func reaching(_ earlier: SkillLedgerPayload?) -> SkillLedgerPayload {
        guard let earlier, let last = entries.last, let meets = earlier.entries.firstIndex(where: { $0.id == last.id }) else { return self }
        let known = Set(entries.map(\.id))
        let older = earlier.entries[(meets + 1)...].filter { !known.contains($0.id) }
        guard !older.isEmpty else { return self }
        return SkillLedgerPayload(skill: skill, displayName: displayName, activeEffects: activeEffects, entries: entries + older,
                                  hasMore: earlier.hasMore, nextCursor: earlier.nextCursor, weeklyXP: weeklyXP, todayXP: todayXP)
    }
}

@MainActor
final class PhoneSkillLedgerViewModel: ObservableObject {
    @Published private(set) var payload: SkillLedgerPayload?
    @Published private(set) var payloadConfigurationVersion: Int?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let skill: Skill
    private let settings: ConnectionSettings
    private let request: PhoneSkillLedgerRequest?
    private let pageRequest: PhoneSkillLedgerPageRequest?
    private var refreshGeneration = 0
    private var activeConfigurationVersion: Int?

    init(skill: Skill, settings: ConnectionSettings, request: PhoneSkillLedgerRequest? = nil,
         pageRequest: PhoneSkillLedgerPageRequest? = nil) {
        self.skill = skill
        self.settings = settings
        self.request = request
        self.pageRequest = pageRequest
    }

    /// - Parameter keepingOlder: Keeps the rows LOAD OLDER HISTORY added, where the new ones still reach them.
    func refresh(keepingOlder: Bool = false) async {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let configurationVersion = settings.configurationVersion

        if activeConfigurationVersion != configurationVersion {
            payload = nil
            payloadConfigurationVersion = nil
            errorMessage = nil
            activeConfigurationVersion = configurationVersion
        }

        guard let configuration = settings.configuration else {
            errorMessage = "Your training history isn't available yet. Check Settings."
            isLoading = false
            return
        }

        isLoading = true
        let client = SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key)
        let skill = skill, request = request
        let outcome = await ServerReadRefresh.perform(classify: Self.failure) {
            let response: SkillLedgerPayload
            if let request { response = try await request(skill) } else { response = try await client.ledger(for: skill) }
            guard response.skill == skill.rawValue else {
                throw SkillsAPIError.malformedResponse
            }
            return response
        }
        guard generation == refreshGeneration else { return }
        switch outcome {
        case .loaded(let response):
            guard configurationVersion == settings.configurationVersion else { return }
            payload = keepingOlder ? response.reaching(payload) : response
            payloadConfigurationVersion = configurationVersion
            errorMessage = nil
        case .cancelled:
            // The screen went away or was replaced mid-read; rows already
            // shown are still true, so say nothing (September 2026: Biceps
            // showed "couldn't be updated" while the server logged no error).
            // With nothing shown yet, read again outside the cancelled task:
            // opening the XP ledger row cancels the parent's first read while
            // the pushed screen, seeing it in flight, waits on it.
            if payload == nil {
                Task { await self.refresh() }
            }
        case .failed(let failure):
            errorMessage = failure.trainingHistoryMessage
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }

    func loadMore() async {
        guard !isLoading, let current = payload, let cursor = current.nextCursor,
              let configuration = settings.configuration,
              payloadConfigurationVersion == settings.configurationVersion else { return }
        let generation = refreshGeneration, version = settings.configurationVersion
        isLoading = true
        defer { if generation == refreshGeneration { isLoading = false } }
        do {
            let response: SkillLedgerPayload
            if let pageRequest { response = try await pageRequest(skill, cursor) }
            else {
                response = try await SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key)
                    .ledger(for: skill, after: cursor)
            }
            guard generation == refreshGeneration, version == settings.configurationVersion else { return }
            guard response.skill == skill.rawValue, response.nextCursor != cursor else { throw SkillsAPIError.malformedResponse }
            let known = Set(current.entries.map(\.id))
            payload = SkillLedgerPayload(skill: current.skill, displayName: current.displayName,
                activeEffects: response.activeEffects, entries: current.entries + response.entries.filter { !known.contains($0.id) },
                hasMore: response.hasMore, nextCursor: response.nextCursor,
                weeklyXP: response.weeklyXP ?? current.weeklyXP, todayXP: response.todayXP ?? current.todayXP)
            errorMessage = nil
        } catch { if generation == refreshGeneration { errorMessage = "Older history could not be loaded. Try again." } }
    }

    func refreshIfNeeded() async {
        let version = settings.configurationVersion
        if activeConfigurationVersion == version,
           isLoading || payload != nil
        {
            return
        }
        await refresh()
    }

    private nonisolated static func failure(_ error: any Error) -> ServerReadFailure {
        switch error as? SkillsAPIError {
        case .unauthorised, .notConfigured: .unauthorised
        case .malformedResponse: .unreadable
        case .transport, nil: .unreachable
        case .some: .serverError
        }
    }
}

struct PhoneSkillActiveEffectsPanel: View {
    let skill: Skill
    let effects: [SkillActiveEffectPayload]
    let isLoading: Bool
    let errorMessage: String?
    let retry: () -> Void
    @Environment(\.shellLayout) private var shellLayout
    /// Read from further away on iPad.
    private var small: CGFloat { shellLayout.style == .pad ? 15 : 12 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("ACTIVE BOOSTS & BUFFS")
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)

                Spacer(minLength: 8)

                Text(statusLabel)
                    .font(IronroadStyle.font(.label, size: small))
                    .tracking(0.55)
                    .foregroundStyle(statusColour)
            }

            if isLoading {
                HStack(spacing: 9) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(IronroadStyle.figure)
                    Text("CHECKING ACTIVE EFFECTS...")
                        .font(IronroadStyle.font(.label))
                        .tracking(0.45)
                        .foregroundStyle(IronroadStyle.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 7)
            } else if let errorMessage {
                VStack(alignment: .leading, spacing: 7) {
                    Text("BOOST STATUS UNAVAILABLE")
                        .font(IronroadStyle.font(.label))
                        .tracking(0.5)
                        .foregroundStyle(IronroadStyle.lagging)
                    Text(errorMessage)
                        .font(IronroadStyle.font(.body))
                        .foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: retry) {
                        Text("TRY AGAIN")
                            .font(IronroadStyle.gameFont(size: 14))
                            .foregroundStyle(IronroadStyle.figure)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .stoneSurface(
                                IronroadStyle.phoneSelectedTile,
                                border: IronroadStyle.phoneBronze,
                                cornerRadius: 3,
                                seed: skill.designSeed &+ 2_520
                            )
                    }
                    .buttonStyle(.plain)
                }
            } else if effects.isEmpty {
                HStack(spacing: 10) {
                    Text("1×")
                        .font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(IronroadStyle.figure)
                        .frame(width: 42, height: 34)
                        .skillTileSurface(
                            colour: IronroadStyle.skillStone,
                            seed: skill.designSeed &+ 2_510,
                            cornerCut: 5
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("NO ACTIVE EFFECTS")
                            .font(IronroadStyle.gameFont(size: 16))
                            .foregroundStyle(IronroadStyle.cream)
                        Text("Base XP rates apply. Active boosts appear here.")
                            .font(IronroadStyle.font(.body, size: 14))
                            .foregroundStyle(IronroadStyle.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                ForEach(Array(effects.enumerated()), id: \.element.id) { index, effect in
                    if index > 0 {
                        Divider().overlay(IronroadStyle.phoneBronze.opacity(0.48))
                    }
                    PhoneSkillActiveEffectRow(effect: effect)
                }
            }
        }
        .padding(14)
        .skillsPanel(
            IronroadStyle.phoneWell,
            border: effects.isEmpty
                ? IronroadStyle.phoneBronze.opacity(0.76)
                : IronroadStyle.progress.opacity(0.8),
            cornerRadius: 4,
            seed: skill.designSeed &+ 2_500,
            padFill: IronroadStyle.phoneRail.opacity(0.93),
            padBorder: IronroadStyle.progress.opacity(0.7)
        )
    }

    private var statusLabel: String {
        if isLoading { return "CHECKING" }
        if errorMessage != nil { return "UNKNOWN" }
        return effects.isEmpty ? "BASE XP" : "\(effects.count) ACTIVE"
    }

    private var statusColour: Color {
        if errorMessage != nil { return IronroadStyle.lagging }
        return effects.isEmpty ? IronroadStyle.header : IronroadStyle.progress
    }
}

private struct PhoneSkillActiveEffectRow: View {
    let effect: SkillActiveEffectPayload
    @Environment(\.shellLayout) private var shellLayout
    /// Read from further away on iPad.
    private var small: CGFloat { shellLayout.style == .pad ? 15 : 12 }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(sourceInitials)
                .font(IronroadStyle.gameFont(size: 14))
                .foregroundStyle(IronroadStyle.figure)
                .frame(width: 42, height: 38)
                .skillTileSurface(
                    colour: IronroadStyle.skillStone,
                    seed: PhoneSkillDetailFormat.seed(for: effect.id),
                    cornerCut: 4
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(effect.title.uppercased())
                    .font(IronroadStyle.gameFont(size: 16))
                    .lineLimit(2)
                    .foregroundStyle(IronroadStyle.cream)
                Text(effect.detail)
                    .font(IronroadStyle.font(.body))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Text(effectMetadata)
                    .font(IronroadStyle.font(.label, size: small))
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.progress)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
    }

    private var sourceInitials: String {
        let words = effect.sourceKind
            .split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " })
        let initials = words.prefix(2).compactMap(\.first)
        let value = String(initials).uppercased()
        return value.isEmpty ? "FX" : value
    }

    private var effectMetadata: String {
        var values = [effect.sourceKind.replacingOccurrences(of: "_", with: " ")]
        if let expiresAt = effect.expiresAt {
            values.append("ENDS \(PhoneSkillDetailFormat.shortDate(expiresAt))")
        }
        return values.joined(separator: "  ·  ").uppercased()
    }
}

struct PhoneSkillXPLedgerScreen: View {
    let snapshot: SkillSnapshot
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var viewModel: PhoneSkillLedgerViewModel
    var place: SkillsPlace?
    /// The size of an iPad row's picture; nil draws the iPhone's rows. On iPad
    /// the list's heading stands still above it, so it is not drawn here.
    var padPicture: CGFloat?
    /// The mindful award an iPad has unfolded under its row.
    var award: Binding<SkillsRoute?>?

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                LazyVStack(spacing: 10) {
                    ledgerHero
                    ledgerContent
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.refresh() }
        }
        .preferredColorScheme(.dark)
        .navigationTitle("\(snapshot.skill.displayName) XP")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: settings.configurationVersion) {
            await viewModel.refreshIfNeeded()
        }
    }

    private var ledgerHero: some View {
        HStack(spacing: 12) {
            SkillIcon(skill: snapshot.skill)
                .frame(width: 62, height: 62)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(snapshot.skill.displayName.uppercased()) XP HISTORY")
                    .font(IronroadStyle.gameFont(size: 22))
                    .lineLimit(2)
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                Text("TRAINING HISTORY")
                    .font(IronroadStyle.font(.label, size: 12))
                    .tracking(0.65)
                    .foregroundStyle(IronroadStyle.header)
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: -2) {
                IronroadStyle.numberText(XPFormat.whole(snapshot.totalXP), size: 23)
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text("TOTAL XP")
                    .font(IronroadStyle.font(.label, size: 12))
                    .tracking(0.55)
                    .foregroundStyle(IronroadStyle.header)
            }
        }
        .padding(13)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 5,
            seed: snapshot.skill.designSeed &+ 2_600,
            shadow: true
        )
    }

    /// Nothing but the list, for the iPhone's skill page and the iPad's column.
    @ViewBuilder
    var ledgerContent: some View {
        if viewModel.isLoading, viewModel.payload == nil {
            PhoneSkillLedgerMessagePanel(
                title: "LOADING TRAINING...",
                message: "Loading each saved \(snapshot.skill.displayName) XP contribution.",
                isLoading: true,
                seed: snapshot.skill.designSeed &+ 2_610
            )
        } else if let payload = viewModel.payload {
            if let errorMessage = viewModel.errorMessage {
                PhoneSkillLedgerMessagePanel(
                    title: "SAVED TRAINING",
                    message: errorMessage,
                    colour: IronroadStyle.lagging,
                    seed: snapshot.skill.designSeed &+ 2_611,
                    retry: { Task { await viewModel.refresh() } }
                )
            }

            if payload.entries.isEmpty {
                PhoneSkillLedgerMessagePanel(
                    title: snapshot.totalXP > 0 ? "NO ITEMISED HISTORY" : "NO XP ENTRIES YET",
                    message: snapshot.totalXP > 0
                        ? "The balance is real, but no individual exercise rows are available for this skill."
                        : "Complete a scored workout that trains \(snapshot.skill.displayName) and its exercise XP will appear here.",
                    seed: snapshot.skill.designSeed &+ 2_612
                )
            } else {
                if padPicture == nil {
                    heading
                        .padding(.horizontal, 3)
                        .padding(.top, 4)
                }

                ForEach(payload.entries.filter { !SkillLedgerAdjustmentFold.folds($0) }) { entry in
                    let route = SkillsRoute.opened(by: entry, of: snapshot.skill,
                                                   version: viewModel.payloadConfigurationVersion)
                    if let padPicture, let award, let route, case .mindful(_, _, let version) = route {
                        PadSkillsAward(
                            entry: entry, version: version,
                            words: PhoneSkillLedgerEntryRow(entry: entry, skill: snapshot.skill, opens: route),
                            picture: padPicture, settings: settings, isOpen: award.wrappedValue == route,
                            toggle: { award.wrappedValue = award.wrappedValue == route ? nil : route })
                    } else if let route {
                        SkillsLink(route: route) {
                            SkillsDestination(route: route, place: place, settings: settings)
                        } label: {
                            row(entry, opens: route)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(route.linkIdentifier)
                    } else {
                        row(entry, opens: nil)
                    }
                }

                let adjustments = payload.entries.filter(SkillLedgerAdjustmentFold.folds)
                if !adjustments.isEmpty {
                    SkillLedgerAdjustmentFold(entries: adjustments, skill: snapshot.skill,
                                              isExpanded: showsAdjustments, padPicture: padPicture)
                }

                if payload.hasMore, payload.nextCursor != nil {
                    if padPicture == nil {
                        Button { Task { await viewModel.loadMore() } } label: {
                            Text(olderTitle)
                                .padding(.vertical, 12).frame(maxWidth: .infinity).contentShape(Rectangle())
                        }
                        .font(IronroadStyle.font(.label, size: 14))
                        .foregroundStyle(IronroadStyle.header)
                        .disabled(viewModel.isLoading)
                    } else {
                        Button { Task { await viewModel.loadMore() } } label: {
                            PadSkillsQuietButtonLabel(title: olderTitle)
                        }
                        .buttonStyle(.plain).padHover().disabled(viewModel.isLoading)
                        .accessibilityIdentifier("pad.skills.older-history")
                    }
                } else if payload.hasMore {
                    PhoneSkillLedgerMessagePanel(title: "OLDER ENTRIES REMAIN",
                        message: "Older XP remains included in your total balance.", colour: IronroadStyle.header,
                        seed: snapshot.skill.designSeed &+ 2_613)
                }
            }
        } else if let errorMessage = viewModel.errorMessage {
            PhoneSkillLedgerMessagePanel(
                title: "HISTORY UNAVAILABLE",
                message: errorMessage,
                colour: IronroadStyle.lagging,
                seed: snapshot.skill.designSeed &+ 2_614,
                retry: { Task { await viewModel.refresh() } }
            )
        }
    }

    private var olderTitle: String { viewModel.isLoading ? "LOADING…" : "LOAD OLDER HISTORY" }

    var heading: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("TRAINING HISTORY")
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.figure)
            Spacer()
            Text("NEWEST FIRST")
                .font(IronroadStyle.font(.label, size: padPicture == nil ? 12 : 15))
                .tracking(0.55)
                .foregroundStyle(IronroadStyle.header)
        }
    }

    /// For an iPad's skill column, which holds the list itself.
    @ViewBuilder
    var listWithHeading: some View {
        if let entries = viewModel.payload?.entries, !entries.isEmpty { heading.padding(.top, 4) }
        ledgerContent
    }

    private var showsAdjustments: Binding<Bool>? {
        place.map { place in Binding(get: { place.showsAdjustments }, set: { place.showsAdjustments = $0 }) }
    }

    @ViewBuilder
    private func row(_ entry: SkillLedgerEntryPayload, opens route: SkillsRoute?) -> some View {
        let words = PhoneSkillLedgerEntryRow(entry: entry, skill: snapshot.skill, opens: route)
        if let padPicture {
            PadSkillsHistoryRow(words: words, picture: padPicture, opensWorkout: route?.isWorkout == true)
        } else { words }
    }
}

extension PhoneSkillLedgerEntryRow {
    init(entry: SkillLedgerEntryPayload, skill: Skill, opens route: SkillsRoute?) {
        self.init(entry: entry, skill: skill)
        switch route {
        case .sets: showsSetDisclosure = true
        case .mindful: showsHealthDisclosure = true
        default: break
        }
    }
}

/// Ollie, 10 Oct 2026: replay adjustments (Progression, Award, Decay) leave
/// the XP history list and wait inside a closed fold after it.
private struct SkillLedgerAdjustmentFold: View {
    let entries: [SkillLedgerEntryPayload]
    let skill: Skill
    /// Kept by the tab where there is one, so the fold outlives its column.
    var isExpanded: Binding<Bool>?
    var padPicture: CGFloat?
    @State private var isExpandedHere = false

    static func folds(_ entry: SkillLedgerEntryPayload) -> Bool {
        [SkillLedgerEntryKind.projectionAdjustment, SkillLedgerEntryKind.awardAdjustment,
         SkillLedgerEntryKind.decayAdjustment].contains(entry.kind)
    }

    var body: some View {
        PhoneFoldSection(title: "XP ADJUSTMENTS", isExpanded: isExpanded ?? $isExpandedHere, seed: skill.designSeed &+ 2_620,
                         toggleIdentifier: "phone.skill.\(skill.rawValue).adjustments") {
            ForEach(entries) { entry in
                let words = PhoneSkillLedgerEntryRow(entry: entry, skill: skill)
                if let padPicture { PadSkillsHistoryRow(words: words, picture: padPicture) } else { words }
            }
        }
    }
}

struct PhoneSkillLedgerEntryRow: View {
    let entry: SkillLedgerEntryPayload
    let skill: Skill
    var showsSetDisclosure = false
    var showsHealthDisclosure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                entryMarkerView
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(width: 42, height: 42)
                    .skillTileSurface(
                        colour: IronroadStyle.skillStone,
                        seed: PhoneSkillDetailFormat.seed(for: entry.id) &+ 1,
                        cornerCut: 5
                    )

                VStack(alignment: .leading, spacing: 2) {
                    IronroadStyle.numberText(entry.headline(for: skill).uppercased(), size: 18)
                        .lineLimit(2)
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.leading)

                    // The whole title where it fits beside the day, else the short
                    // one Energy uses; a title too long for that keeps its own line.
                    let shortRoutine = WorkoutDisplayTitle.make(entrySubtitle)
                    ViewThatFits(in: .horizontal) {
                        routineBesideDay(entrySubtitle)
                        routineBesideDay(shortRoutine)
                        routineAboveDay(entrySubtitle)
                        routineAboveDay(shortRoutine)
                    }
                }

                Spacer(minLength: 6)

                VStack(alignment: .trailing, spacing: -2) {
                    IronroadStyle.numberText(signedAmountText, size: 23)
                        .foregroundStyle(entryColour)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text("\(skill.displayName.uppercased()) XP")
                        .font(.system(size: 8, weight: .heavy))
                        .lineLimit(1)
                        .tracking(0.45)
                        .foregroundStyle(IronroadStyle.header)
                }
            }

            HStack(spacing: 6) {
                Text(kindLabel)
                    .font(IronroadStyle.font(.label, size: 12))
                    .lineLimit(1)
                    .tracking(0.55)
                    .foregroundStyle(entryColour)

                Rectangle()
                    .fill(IronroadStyle.phoneBronze.opacity(0.6))
                    .frame(width: 1, height: 10)

                Text(entryDetail)
                    .font(IronroadStyle.font(.body, size: 12))
                    .lineLimit(1)
                    .foregroundStyle(IronroadStyle.muted)

                Spacer(minLength: 0)

                if let shownStatus {
                    Text(shownStatus)
                        .font(IronroadStyle.font(.label, size: 12))
                        .lineLimit(1)
                        .tracking(0.45)
                        .foregroundStyle(statusColour)

                    if opensDetail {
                        PhoneLinkChevron()
                            .foregroundStyle(IronroadStyle.figure)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze.opacity(0.82),
            cornerRadius: 4,
            seed: PhoneSkillDetailFormat.seed(for: entry.id)
        )
    }

    private func routineBesideDay(_ routine: String) -> some View {
        HStack(spacing: 6) {
            routineLabel(routine)

            Rectangle()
                .fill(IronroadStyle.phoneBronze.opacity(0.6))
                .frame(width: 1, height: 10)

            dayLabel
        }
    }

    private func routineAboveDay(_ routine: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            routineLabel(routine)
            dayLabel
        }
    }

    private func routineLabel(_ routine: String) -> some View {
        Text(routine.uppercased())
            .font(IronroadStyle.font(.label, size: 12))
            .lineLimit(1)
            .tracking(0.35)
            .foregroundStyle(IronroadStyle.header)
    }

    /// With the time where no page behind the row can say it: two walks on one
    /// day would otherwise read the same.
    var dayText: String {
        showsSetDisclosure || showsHealthDisclosure ? PhoneSkillDetailFormat.ledgerDay(entry.occurredAt)
            : PhoneSkillDetailFormat.ledgerDayAndTime(entry.occurredAt)
    }

    private var dayLabel: some View {
        Text(dayText)
            .font(IronroadStyle.font(.body, size: 12))
            .lineLimit(1)
            .foregroundStyle(IronroadStyle.muted)
    }

    /// The subtitle line under the headline: the Hevy workout that holds a
    /// parented activity's receipt, or the entry's own workout title for
    /// everything else (unchanged behaviour).
    var entrySubtitle: String {
        entry.energyCheck?.historyComparison ?? entry.parentWorkoutTitle ?? entry.workoutTitle
    }

    var entryDetail: String {
        // Not "a night without practice": decay only starts once a skill's
        // own grace (7 to 21 days, per group) has fully elapsed, so a single
        // missed night is never the cause (third review, nit). Distinct from
        // the "Nightly atrophy" subtitle just above it, rather than repeating it.
        if let check = entry.energyCheck { return check.levelKept ? "Level kept" : "Energy verified" }
        if entry.sourceRemoved == true { return "Original result · removed" }
        if awardKind == SkillLedgerEntryKind.muscleMemory { return "Original bonus XP" }
        if awardKind.hasSuffix("_adjustment") { return "Saved balance change" }
        if isDecayEntry { return "After the grace period ended" }
        if awardKind == "granted" {
            return "Explicit award, not tied to an exercise"
        }
        // A Health-only activity (no Hevy record) reads its sources line —
        // always "Recorded in Apple Health" here: `entry.parentWorkoutID`
        // is set the moment any Hevy record founds, links or separates
        // (`SQLiteSkillLedgerStore`), so reaching this branch means Health
        // is genuinely the only app that has recorded it.
        if isHealthOnlyActivity { return ActivityReceiptCopy.recordedInHealth.message }
        if healthAwardKind != nil { return "Recorded in Apple Health" }
        guard entry.detailsAvailable else {
            return awardKind == "earned"
                ? "Exercise detail wasn’t recorded"
                : "No exercise detail"
        }
        let noun = entry.setCount == 1 ? "SET" : "SETS"
        return "\(entry.setCount) CONTRIBUTING \(noun)"
    }

    /// Stage 5, Task 3: whether this row is any activity award, with or
    /// without a parent Hevy workout.
    private var isActivity: Bool {
        ActivityAwards.isActivityAwardID(entry.workoutID)
    }

    /// An activity with no Hevy record at all (owner decision 6).
    private var isHealthOnlyActivity: Bool {
        isActivity && entry.parentWorkoutID == nil
    }

    var awardKind: String {
        entry.kind.lowercased()
    }

    /// A nightly Atrophy row (`nt-decay-warning-ux`, D3) carries `xp`
    /// negative — the amount decay removed. `XPFormat.whole` writes the
    /// magnitude (it once floored at zero and read every decay night as
    /// "+0"), so the sign is added here, not left to the formatter.
    private var isDecayEntry: Bool {
        awardKind == SkillLedgerEntryKind.decay
    }

    var signedAmountText: String { EnergyHistoryPresentation.signedXP(entry.xp) }

    var kindLabel: String {
        switch awardKind {
        case "earned": "EARNED"
        case "granted": "GRANTED"
        case SkillLedgerEntryKind.decay: "ATROPHY"
        case SkillLedgerEntryKind.projectionAdjustment, SkillLedgerEntryKind.awardAdjustment,
             SkillLedgerEntryKind.decayAdjustment, SkillLedgerEntryKind.balanceAdjustment: "ADJUSTED"
        case SkillLedgerEntryKind.muscleMemory: "BONUS"
        default:
            entry.kind
                .replacingOccurrences(of: "_", with: " ")
                .uppercased()
        }
    }

    var entryColour: Color {
        if entry.energyCheck != nil || awardKind.hasSuffix("_adjustment") {
            return EnergyHistoryPresentation.colour(entry.xp)
        }
        return switch awardKind {
        case "earned": IronroadStyle.progress
        case "granted": IronroadStyle.levelUp
        case SkillLedgerEntryKind.decay: IronroadStyle.decayText
        default: IronroadStyle.cream
        }
    }

    private var healthAwardKind: HealthAwardKind? { entry.healthAwardKind(for: skill) }

    @ViewBuilder
    var entryMarkerView: some View {
        if let picture = ExercisePicture.assetName(templateID: entry.exerciseTemplateID) {
            ExercisePictureImage(assetName: picture)
                .padding(3)
        } else if entry.exerciseIndex != nil {
            // No picture for this exercise: a generic lift, never a bare "#2",
            // which reads as a rank. The row's text names the exercise.
            PixelIcon(rows: InterfacePixelArt.lift).padding(5)
        } else if awardKind == "granted" {
            Text("XP").font(IronroadStyle.gameFont(size: 15)).lineLimit(1)
        } else {
            entryGlyph
        }
    }

    /// The marker for a row with no exercise: pixel art the app already has
    /// (audit F44), never an outline system symbol.
    @ViewBuilder
    private var entryGlyph: some View {
        if isDecayEntry {
            // Atrophy's arrow, as on the skill grid: there is no pixel arrow.
            Image(systemName: "arrow.down").font(.system(size: 18, weight: .bold))
        } else if isActivity {
            SkillIcon(skill: skill).padding(4)
        } else {
            switch healthAwardKind {
            case .mindfulSession, .mobilitySession:
                SkillIcon(skill: skill).padding(4)
            case .recordedWorkout:
                IconAsset(.heart).padding(6)
            case nil:
                IconAsset(.lift).padding(5)
            }
        }
    }

    var opensDetail: Bool { showsSetDisclosure || showsHealthDisclosure }

    /// Only what training or a grant brought says more about itself.
    var shownStatus: String? {
        awardKind == "earned" || awardKind == "granted" ? statusLabel : nil
    }

    var statusColour: Color {
        opensDetail ? IronroadStyle.figure : awardKind == "granted" ? IronroadStyle.levelUp : IronroadStyle.lagging
    }

    private var statusLabel: String? {
        if showsSetDisclosure { return "VIEW SETS" }
        if showsHealthDisclosure { return "VIEW DETAILS" }
        if awardKind == "granted" { return "EXPLICIT AWARD" }
        // A Health award never had exercises to record, and an Atrophy row
        // never earned any, so "summary only" would suggest something is
        // missing rather than describing what the row actually is. An
        // activity award (stage 5, Task 3) is the same shape either way.
        if healthAwardKind != nil { return nil }
        if isDecayEntry { return nil }
        if isActivity { return nil }
        if !entry.detailsAvailable { return "SUMMARY ONLY" }
        return nil
    }
}

/// The final drill-down from one skill-ledger exercise to the immutable set
/// evidence saved when that workout was scored.
struct PhoneSkillSetLedgerScreen: View {
    let entry: SkillLedgerEntryPayload
    let skill: Skill
    @ObservedObject var settings: ConnectionSettings
    let sourceConfigurationVersion: Int
    let preloadedWorkout: WorkoutDetailPayload?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.shellLayout) private var shellLayout
    private var isPad: Bool { shellLayout.style == .pad }
    /// Read from further away on iPad.
    private var small: CGFloat { isPad ? 15 : 12 }
    @StateObject private var viewModel: PhoneSkillSetLedgerViewModel

    init(
        entry: SkillLedgerEntryPayload,
        skill: Skill,
        settings: ConnectionSettings,
        sourceConfigurationVersion: Int,
        preloadedWorkout: WorkoutDetailPayload? = nil,
        viewModel: PhoneSkillSetLedgerViewModel? = nil
    ) {
        self.entry = entry
        self.skill = skill
        self.settings = settings
        self.sourceConfigurationVersion = sourceConfigurationVersion
        self.preloadedWorkout = preloadedWorkout
        _viewModel = StateObject(
            wrappedValue: viewModel ?? PhoneSkillSetLedgerViewModel(
                entry: entry,
                skill: skill,
                settings: settings,
                sourceConfigurationVersion: sourceConfigurationVersion,
                preloadedWorkout: preloadedWorkout
            )
        )
    }

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                LazyVStack(spacing: 10) {
                    content
                }
                .frame(maxWidth: 560)
                // On iPad the column it opens in has its own margin.
                .padding(.horizontal, isPad ? 0 : 14)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.refresh() }
        }
        .preferredColorScheme(.dark)
        .navigationTitle("Set XP")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: settings.configurationVersion) {
            guard settings.configurationVersion == sourceConfigurationVersion else {
                viewModel.invalidateForConfigurationChange()
                dismiss()
                return
            }
            await viewModel.refreshIfNeeded()
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading, viewModel.exercise == nil {
            PhoneSkillLedgerMessagePanel(
                title: "READING THE SETS...",
                message: "Loading the saved set-by-set XP history.",
                isLoading: true,
                seed: PhoneSkillDetailFormat.seed(for: entry.id) &+ 100
            )
        } else if let exercise = viewModel.exercise {
            exerciseHero(exercise)

            if let errorMessage = viewModel.errorMessage {
                PhoneSkillLedgerMessagePanel(
                    title: "SHOWING LAST LOADED SETS",
                    message: errorMessage,
                    colour: IronroadStyle.lagging,
                    seed: PhoneSkillDetailFormat.seed(for: entry.id) &+ 101,
                    retry: { Task { await viewModel.refresh() } }
                )
            }

            sourceExplanation
            setSectionHeader(exercise)

            if exercise.sets.isEmpty {
                PhoneSkillLedgerMessagePanel(
                    title: "NO SET DETAIL",
                    message: "No recorded sets were found for this exercise.",
                    seed: PhoneSkillDetailFormat.seed(for: entry.id) &+ 102
                )
            } else {
                ForEach(exercise.sets.sorted(by: { $0.index < $1.index })) { set in
                    PhoneSkillLedgerSetRow(set: set, skill: skill)
                }
                checksum(exercise)
            }
        } else if let errorMessage = viewModel.errorMessage {
            PhoneSkillLedgerMessagePanel(
                title: "SET HISTORY UNAVAILABLE",
                message: errorMessage,
                colour: IronroadStyle.lagging,
                seed: PhoneSkillDetailFormat.seed(for: entry.id) &+ 103,
                retry: { Task { await viewModel.refresh() } }
            )
        }
    }

    @ViewBuilder
    private func exerciseHero(_ exercise: WorkoutExercisePayload) -> some View {
        if isPad {
            stackedHero(exercise)
            rule
        } else {
            phoneHero(exercise)
        }
    }

    /// Parts an iPad's column, which is outlined already, where the iPhone has stone.
    private var rule: some View {
        Rectangle().fill(IronroadStyle.muted.opacity(0.28)).frame(height: 1)
    }

    private func stackedHero(_ exercise: WorkoutExercisePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: isPad ? 13 : 10) {
                exerciseIcon(exercise)
                exerciseIdentity(exercise)
                Spacer(minLength: 0)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(skill.displayName.uppercased()) XP")
                    .font(IronroadStyle.font(.label, size: small))
                    .lineLimit(1)
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.header)
                Spacer(minLength: 8)
                IronroadStyle.numberText("+\(XPFormat.whole(entry.xp))", size: 24)
                    .foregroundStyle(IronroadStyle.progress)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }

    private func phoneHero(_ exercise: WorkoutExercisePayload) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                exerciseIcon(exercise)
                exerciseIdentity(exercise)
                Spacer(minLength: 6)
                exerciseXPColumn
            }
            .fixedSize(horizontal: true, vertical: false)

            stackedHero(exercise)
        }
        .padding(13)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 5,
            seed: PhoneSkillDetailFormat.seed(for: entry.id) &+ 105,
            shadow: true
        )
    }

    @ViewBuilder
    private func exerciseIcon(_ exercise: WorkoutExercisePayload) -> some View {
        if isPad {
            PadSkillsPicture(templateIDs: [exercise.templateID ?? entry.exerciseTemplateID].compactMap { $0 }, size: 64) {
                SkillIcon(skill: skill).padding(5)
            }
        } else {
            phoneIcon(exercise)
        }
    }

    private func phoneIcon(_ exercise: WorkoutExercisePayload) -> some View {
        Group {
            if let picture = ExercisePicture.assetName(
                templateID: exercise.templateID ?? entry.exerciseTemplateID
            ) {
                ExercisePictureImage(assetName: picture)
            } else {
                SkillIcon(skill: skill)
            }
        }
        .frame(width: 66, height: 66)
        .padding(5)
        .frame(width: 78, height: 78)
        .skillTileSurface(
            colour: IronroadStyle.skillStone,
            seed: PhoneSkillDetailFormat.seed(for: entry.id) &+ 104,
            cornerCut: 6
        )
    }

    private func exerciseIdentity(_ exercise: WorkoutExercisePayload) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("EXERCISE \((entry.exerciseIndex ?? 0) + 1)")
                .font(IronroadStyle.font(.label, size: small))
                .tracking(0.6)
                .foregroundStyle(IronroadStyle.header)

            Text(exercise.title.uppercased())
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(2)
                .minimumScaleFactor(0.75)

            Text(entry.workoutTitle)
                .font(IronroadStyle.font(.label, size: small))
                .tracking(0.35)
                .foregroundStyle(IronroadStyle.muted)
                .lineLimit(1)

            Text(PhoneSkillDetailFormat.ledgerDate(entry.occurredAt))
                .font(IronroadStyle.font(.body, size: small))
                .foregroundStyle(IronroadStyle.muted)
        }
    }

    private var exerciseXPColumn: some View {
        VStack(alignment: .trailing, spacing: -2) {
            IronroadStyle.numberText("+\(XPFormat.whole(entry.xp))", size: 24)
                .foregroundStyle(IronroadStyle.progress)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(skill.displayName.uppercased()) XP")
                .font(IronroadStyle.font(.label, size: small))
                .lineLimit(1)
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.header)
        }
    }

    @ViewBuilder
    private var sourceExplanation: some View {
        if isPad {
            setKey.frame(maxWidth: .infinity, alignment: .leading)
            rule
        } else {
            setKey
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .stoneSurface(
                    IronroadStyle.phoneWell,
                    border: IronroadStyle.phoneBronze.opacity(0.72),
                    cornerRadius: 4,
                    seed: PhoneSkillDetailFormat.seed(for: entry.id) &+ 107
                )
        }
    }

    private var setKey: some View {
        VStack(alignment: .leading, spacing: isPad ? 10 : 7) {
            Text("SET KEY")
                .font(IronroadStyle.gameFont(size: isPad ? 16 : 15))
                .foregroundStyle(IronroadStyle.figure)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 13) {
                    setLegend(colour: IronroadStyle.progress, title: "SKILL XP")
                    setLegend(colour: IronroadStyle.muted, title: "SCORED · 0 XP")
                    setLegend(colour: IronroadStyle.lagging, title: "UNSCORED")
                }
                .fixedSize(horizontal: true, vertical: false)

                VStack(alignment: .leading, spacing: 5) {
                    setLegend(colour: IronroadStyle.progress, title: "SKILL XP")
                    setLegend(colour: IronroadStyle.muted, title: "SCORED · 0 XP")
                    setLegend(colour: IronroadStyle.lagging, title: "UNSCORED")
                }
            }
        }
    }

    private func setLegend(colour: Color, title: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(colour)
                .frame(width: 6, height: 6)
            Text(title)
                .font(IronroadStyle.font(.label, size: small))
                .tracking(0.45)
                .foregroundStyle(colour)
        }
    }

    private func setSectionHeader(_ exercise: WorkoutExercisePayload) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("SET-BY-SET XP")
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.figure)
            Spacer()
            Text(setCountLabel(exercise))
                .font(IronroadStyle.font(.label, size: small))
                .tracking(0.5)
                .foregroundStyle(IronroadStyle.header)
        }
        .padding(.horizontal, isPad ? 0 : 3)
        .padding(.top, 4)
    }

    private func checksum(_ exercise: WorkoutExercisePayload) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("TOTAL \(skill.displayName.uppercased()) XP")
                    .font(IronroadStyle.gameFont(size: 16))
                    .lineLimit(1)
                    .foregroundStyle(IronroadStyle.cream)
                Label("CHECKED AGAINST HISTORY", systemImage: "checkmark.seal.fill")
                    .font(IronroadStyle.font(.label, size: small))
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.progress)
            }
            Spacer(minLength: 8)
            IronroadStyle.numberText("+\(XPFormat.whole(selectedXP(in: exercise)))", size: 22)
                .foregroundStyle(IronroadStyle.progress)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(12)
        .skillsPanel(
            IronroadStyle.phoneWell,
            border: IronroadStyle.progress.opacity(0.7),
            cornerRadius: 4,
            seed: PhoneSkillDetailFormat.seed(for: entry.id) &+ 108,
            padBorder: IronroadStyle.progress.opacity(0.7)
        )
    }

    private func selectedXP(in exercise: WorkoutExercisePayload) -> Double {
        exercise.sets.reduce(0) {
            $0 + PhoneSkillSetLedgerMath.xp(in: $1, for: skill)
        }
    }

    private func setCountLabel(_ exercise: WorkoutExercisePayload) -> String {
        let count = exercise.sets.count
        return "\(count) RECORDED \(count == 1 ? "SET" : "SETS")"
    }
}

@MainActor
final class PhoneSkillSetLedgerViewModel: ObservableObject {
    @Published private(set) var exercise: WorkoutExercisePayload?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    let entry: SkillLedgerEntryPayload
    private let skill: Skill
    private let settings: ConnectionSettings
    private let sourceConfigurationVersion: Int
    private let preloadedWorkout: WorkoutDetailPayload?
    private var refreshGeneration = 0

    init(
        entry: SkillLedgerEntryPayload,
        skill: Skill,
        settings: ConnectionSettings,
        sourceConfigurationVersion: Int,
        preloadedWorkout: WorkoutDetailPayload?
    ) {
        self.entry = entry
        self.skill = skill
        self.settings = settings
        self.sourceConfigurationVersion = sourceConfigurationVersion
        self.preloadedWorkout = preloadedWorkout
    }

    func refresh() async {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        guard settings.configurationVersion == sourceConfigurationVersion else {
            exercise = nil
            errorMessage = PhoneSkillSetLedgerError.configurationChanged.errorDescription
            isLoading = false
            return
        }

        isLoading = true
        do {
            let workout: WorkoutDetailPayload
            if let preloadedWorkout {
                workout = preloadedWorkout
            } else {
                guard let configuration = settings.configuration else {
                    throw SkillsAPIError.notConfigured
                }
                workout = try await SkillsAPIClient(
                    baseURL: configuration.url,
                    readKey: configuration.key
                ).workout(id: entry.workoutID, frozenOriginal: entry.frozenOriginal == true)
            }
            guard generation == refreshGeneration,
                  sourceConfigurationVersion == settings.configurationVersion
            else { return }
            let result = try SkillSetLedgerResolver.resolve(
                entry: entry,
                skill: skill,
                workout: workout
            )

            exercise = result
            errorMessage = nil
        } catch {
            guard generation == refreshGeneration else { return }
            // The page went away mid-read, which is not a failure. An iPad
            // window made wider or narrower still shows these sets.
            if Task.isCancelled {
                if exercise == nil { Task { await self.refresh() } }
            } else {
                errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription
            }
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }

    func refreshIfNeeded() async {
        guard settings.configurationVersion == sourceConfigurationVersion else {
            invalidateForConfigurationChange()
            return
        }
        if isLoading || exercise != nil {
            return
        }
        await refresh()
    }

    func invalidateForConfigurationChange() {
        refreshGeneration &+= 1
        exercise = nil
        errorMessage = PhoneSkillSetLedgerError.configurationChanged.errorDescription
        isLoading = false
    }
}

private struct PhoneSkillLedgerSetRow: View {
    let set: WorkoutSetPayload
    let skill: Skill
    @Environment(\.shellLayout) private var shellLayout
    private var isPad: Bool { shellLayout.style == .pad }
    /// Read from further away on iPad.
    private var small: CGFloat { isPad ? 15 : 12 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isPad {
                HStack(spacing: 11) {
                    setMarker
                    setIdentity
                    Spacer(minLength: 6)
                    setXPColumn.layoutPriority(1)
                }
            } else {
                measures
            }

            HStack(spacing: 7) {
                Circle()
                    .fill(statusColour)
                    .frame(width: 6, height: 6)
                Text(statusLabel)
                    .font(IronroadStyle.font(.label, size: small))
                    .tracking(0.5)
                    .foregroundStyle(statusColour)

                Spacer(minLength: 4)

                if let rpe = set.rpe {
                    IronroadStyle.numberText("RPE \(PhoneSkillDetailFormat.number(rpe))", size: small)
                        .tracking(0.35)
                        .foregroundStyle(IronroadStyle.muted)
                }
            }

            if !set.isScored, let message = set.message {
                Text(message)
                    .font(IronroadStyle.font(.body, size: isPad ? 15 : 14))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .skillsPanel(
            set.isScored ? IronroadStyle.phoneRail : IronroadStyle.well,
            border: set.isScored
                ? IronroadStyle.phoneBronze.opacity(0.82)
                : IronroadStyle.subdued.opacity(0.55),
            cornerRadius: 4,
            seed: UInt64(4_000 + max(0, set.index))
        )
    }

    private var measures: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 11) {
                setMarker
                setIdentity
                Spacer(minLength: 6)
                setXPColumn
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    setMarker
                    setIdentity
                    Spacer(minLength: 0)
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(skill.displayName.uppercased()) XP")
                        .font(IronroadStyle.font(.label, size: small))
                        .lineLimit(1)
                        .tracking(0.4)
                        .foregroundStyle(IronroadStyle.header)
                    Spacer(minLength: 8)
                    IronroadStyle.numberText(xpValueText, size: 22)
                        .foregroundStyle(statusColour)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }

    private var setMarker: some View {
        IronroadStyle.numberText(CountFormat.whole(set.index + 1), size: 25)
            .foregroundStyle(
                set.isScored ? IronroadStyle.figure : IronroadStyle.subdued
            )
            .frame(width: 42, height: 42)
            .background(IronroadStyle.inset)
            .overlay {
                Rectangle().stroke(
                    IronroadStyle.phoneBronze.opacity(0.55),
                    lineWidth: 1
                )
            }
    }

    private var setIdentity: some View {
        VStack(alignment: .leading, spacing: 2) {
            IronroadStyle.numberText(PhoneSkillDetailFormat.setMetric(set), size: 18)
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(2)
                .minimumScaleFactor(0.75)

            Text(PhoneSkillDetailFormat.setType(set.type))
                .font(IronroadStyle.font(.label, size: small))
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.header)
        }
    }

    private var setXPColumn: some View {
        VStack(alignment: .trailing, spacing: -2) {
            IronroadStyle.numberText(xpValueText, size: 22)
                .foregroundStyle(statusColour)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(skill.displayName.uppercased()) XP")
                .font(IronroadStyle.font(.label, size: small))
                .lineLimit(1)
                .tracking(0.4)
                .foregroundStyle(IronroadStyle.header)
        }
    }

    private var skillXP: Double {
        PhoneSkillSetLedgerMath.xp(in: set, for: skill)
    }

    private var xpValueText: String {
        return set.isScored ? "+\(XPFormat.whole(skillXP))" : "—"
    }

    private var statusLabel: String {
        if !set.isScored { return "NOT SCORED" }
        return skillXP > 0
            ? "CONTRIBUTED XP"
            : "NO \(skill.displayName.uppercased()) XP"
    }

    private var statusColour: Color {
        if !set.isScored { return IronroadStyle.lagging }
        return skillXP > 0 ? IronroadStyle.progress : IronroadStyle.muted
    }
}

private enum PhoneSkillSetLedgerMath {
    static func xp(in set: WorkoutSetPayload, for skill: Skill) -> Double {
        set.attributions.reduce(0) { total, attribution in
            attribution.skill == skill.rawValue ? total + attribution.xp : total
        }
    }
}

private enum PhoneSkillSetLedgerError: LocalizedError {
    case configurationChanged

    var errorDescription: String? {
        switch self {
        case .configurationChanged:
            "Connection settings changed. Reopen the history from the refreshed account."
        }
    }
}

struct PhoneSkillLedgerMessagePanel: View {
    let title: String
    let message: String
    var colour: Color = IronroadStyle.cream
    var isLoading = false
    let seed: UInt64
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 8) {
            if isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(IronroadStyle.figure)
            }

            Text(title)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(colour)
                .multilineTextAlignment(.center)
            Text(message)
                .font(IronroadStyle.font(.body, size: 16))
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let retry {
                Button(action: retry) {
                    Text("TRY AGAIN")
                        .font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .stoneSurface(
                            IronroadStyle.phoneSelectedTile,
                            border: IronroadStyle.phoneBronze,
                            cornerRadius: 3,
                            seed: seed &+ 1
                        )
                }
                .buttonStyle(.plain)
                .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .skillsPanel(
            IronroadStyle.phoneWell,
            border: colour.opacity(0.65),
            cornerRadius: 4,
            seed: seed,
            padBorder: colour.opacity(0.5)
        )
    }
}

private struct PhoneSkillXPFact: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(IronroadStyle.font(.label, size: 12))
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.header)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(value)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            IronroadStyle.inset,
            border: IronroadStyle.phoneBevelDark,
            cornerRadius: 2,
            seed: PhoneSkillDetailFormat.seed(for: label)
        )
    }
}

private struct PhoneSkillLedgerRow: View {
    let title: String
    let explanation: String
    let value: Double
    let colour: Color
    var emphasised = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased())
                    .font(IronroadStyle.gameFont(size: emphasised ? 17 : 15))
                    .lineLimit(2)
                    .foregroundStyle(emphasised ? IronroadStyle.cream : colour)

                Text(explanation)
                    .font(IronroadStyle.font(.body))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            IronroadStyle.numberText(XPFormat.whole(value), size: emphasised ? 21 : 18)
                .foregroundStyle(colour)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.vertical, 10)
    }
}

private enum PhoneSkillDetailFormat {
    static func ledgerDate(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .weekday(.abbreviated)
                .day()
                .month(.abbreviated)
                .year()
                .hour()
                .minute()
        ).uppercased()
    }

    /// The day alone, for a row in the history list.
    static func ledgerDay(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year()).uppercased()
    }

    static func ledgerDayAndTime(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().hour().minute()).uppercased()
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .day()
                .month(.abbreviated)
                .hour()
                .minute()
        )
    }

    static func number(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        return value.formatted(
            .number
                .grouping(.automatic)
                .precision(.fractionLength(0...2))
        )
    }

    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "—" }
        let totalSeconds = max(0, Int(seconds.rounded()))
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let remainder = totalSeconds % 60
        if hours > 0 {
            return "\(hours):\(twoDigits(minutes)):\(twoDigits(remainder))"
        }
        return "\(minutes):\(twoDigits(remainder))"
    }

    static func setMetric(_ set: WorkoutSetPayload) -> String {
        if let weight = set.weightKilograms, let repetitions = set.repetitions {
            return "\(number(weight)) kg  ×  \(number(repetitions)) reps"
        }
        if let weight = set.weightKilograms {
            return "\(number(weight)) kg"
        }
        if let repetitions = set.repetitions {
            return "\(number(repetitions)) reps"
        }
        if let distance = set.distanceMetres, let seconds = set.durationSeconds {
            return "\(number(distance)) m  ·  \(duration(seconds))"
        }
        if let distance = set.distanceMetres {
            return "\(number(distance)) m"
        }
        if let seconds = set.durationSeconds {
            return duration(seconds)
        }
        return "No recorded metrics"
    }

    static func setType(_ rawValue: String) -> String {
        let value = rawValue
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (value.isEmpty ? "UNKNOWN SET TYPE" : value).uppercased()
    }

    static func seed(for string: String) -> UInt64 {
        string.utf8.reduce(2_400) { value, byte in
            (value ^ UInt64(byte)) &* 1_099_511_628_211
        }
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}

#if DEBUG
    /// Launch with `--ironroad-demo-set-ledger` to inspect the complete final
    /// drill-down without writing a synthetic award to production.
    struct PhoneSkillSetLedgerDemoScreen: View {
        @ObservedObject var settings: ConnectionSettings

        var body: some View {
            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    Circle()
                        .fill(IronroadStyle.levelUp)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("SET HISTORY · DEMO DATA")
                            .font(IronroadStyle.gameFont(size: 15))
                            .foregroundStyle(IronroadStyle.figure)
                        Text("PRODUCTION XP IS UNCHANGED")
                            .font(IronroadStyle.font(.label, size: 12))
                            .tracking(0.6)
                            .foregroundStyle(IronroadStyle.header)
                    }
                    Spacer(minLength: 8)
                    Text("DEBUG")
                        .font(IronroadStyle.font(.label, size: 12))
                        .tracking(0.6)
                        .foregroundStyle(IronroadStyle.levelUp)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(IronroadStyle.phoneFrame)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(IronroadStyle.phoneBronze)
                        .frame(height: 1)
                }

                NavigationStack {
                    PhoneSkillSetLedgerScreen(
                        entry: PhoneSkillSetLedgerDemoFixture.entry,
                        skill: .biceps,
                        settings: settings,
                        sourceConfigurationVersion: settings.configurationVersion,
                        preloadedWorkout: PhoneSkillSetLedgerDemoFixture.workout
                    )
                }
            }
            .background(PhoneDestinationBackground())
            .preferredColorScheme(.dark)
        }
    }

    private enum PhoneSkillSetLedgerDemoFixture {
        static let workoutID = "debug-set-ledger-workout"
        static let endedAt = Date(timeIntervalSince1970: 1_788_333_720)

        static let exercise = WorkoutExercisePayload(
            index: 2,
            title: "Cable Curl",
            templateID: "debug-cable-curl",
            sets: [
                scoredSet(
                    index: 0,
                    type: "warmup",
                    weight: 12,
                    repetitions: 15,
                    rpe: 6,
                    bicepsXP: 32.4,
                    forearmsXP: 7.2
                ),
                scoredSet(
                    index: 1,
                    weight: 16,
                    repetitions: 12,
                    rpe: 7.5,
                    bicepsXP: 37.8,
                    forearmsXP: 8.4
                ),
                scoredSet(
                    index: 2,
                    weight: 18,
                    repetitions: 10,
                    rpe: 8.5,
                    bicepsXP: 41.25,
                    forearmsXP: 9.1
                ),
                scoredSet(
                    index: 3,
                    type: "drop_set",
                    weight: 14,
                    repetitions: 12,
                    rpe: 9,
                    bicepsXP: 29.55,
                    forearmsXP: 6.7
                ),
                scoredSet(
                    index: 4,
                    weight: 12,
                    repetitions: 8,
                    rpe: 9.5,
                    bicepsXP: 0,
                    forearmsXP: 6.1
                ),
                WorkoutSetPayload(
                    index: 5,
                    type: "normal",
                    weightKilograms: 20,
                    repetitions: nil,
                    distanceMetres: nil,
                    durationSeconds: nil,
                    rpe: nil,
                    attributions: [],
                    isScored: false,
                    message: "No repetitions were recorded, so this set earned no XP."
                )
            ]
        )

        static let workout = WorkoutDetailPayload(
            id: workoutID,
            title: "Arms at Varrock Gym",
            startedAt: endedAt.addingTimeInterval(-3_480),
            endedAt: endedAt,
            attributions: exercise.attributions,
            exercises: [exercise],
            detailsAvailable: true,
            detailMessage: nil
        )

        static let entry = SkillLedgerEntryPayload(
            id: "debug-biceps-exercise-2",
            workoutID: workoutID,
            workoutTitle: "Arms at Varrock Gym",
            occurredAt: endedAt,
            exerciseIndex: 2,
            exerciseTitle: "Cable Curl",
            setCount: 5,
            xp: 141,
            kind: "earned",
            detailsAvailable: true
        )

        private static func scoredSet(
            index: Int,
            type: String = "normal",
            weight: Double,
            repetitions: Double,
            rpe: Double,
            bicepsXP: Double,
            forearmsXP: Double
        ) -> WorkoutSetPayload {
            WorkoutSetPayload(
                index: index,
                type: type,
                weightKilograms: weight,
                repetitions: repetitions,
                distanceMetres: nil,
                durationSeconds: nil,
                rpe: rpe,
                attributions: [
                    WorkoutXPAttributionPayload(skill: .biceps, xp: bicepsXP),
                    WorkoutXPAttributionPayload(skill: .forearms, xp: forearmsXP)
                ],
                isScored: true,
                message: nil
            )
        }
    }
#endif

#Preview("Skill detail") {
    NavigationStack {
        PhoneSkillDetailScreen(
            snapshot: PreviewSkillState.skills[0],
            skillGridViewModel: .preview(),
            settings: .preview()
        )
    }
}

#if DEBUG
struct PhoneMindfulDetailProofScreen: View {
    @MainActor static func makeSettings() -> ConnectionSettings {
        precondition(DeveloperLaunchMode.isIsolated)
        return ConnectionSettings(
            defaults: UserDefaults(suiteName: "MindfulDetailProfile-" + UUID().uuidString)!,
            activatesConnectivity: false, loadsStoredValues: false,
            bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in 0 })
    }

    @ObservedObject var settings: ConnectionSettings
    // An empty private suite keeps Health disabled regardless of the user's
    // standard preference. No preference value is written by this proof.
    private let healthPreferences = UserDefaults(suiteName: "MindfulDetailProof-" + UUID().uuidString)!
    private let entry = SkillLedgerEntryPayload(
        id: "mindful-proof-ledger-row", workoutID: "derived-aaaaaaaa-0000-0000-0000-000000000001",
        workoutTitle: "Mindful minutes", occurredAt: Date(timeIntervalSince1970: 1_790_758_020),
        exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: 352.85,
        kind: "earned", detailsAvailable: false)

    var body: some View {
        NavigationStack {
            ZStack {
                PhoneDestinationBackground()
                VStack(alignment: .leading, spacing: 16) {
                    Text("ISOLATED DEMO · NO HEALTH READS")
                        .font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.header)
                    let route = SkillsRoute.mindful(.prayer, entry, version: settings.configurationVersion)
                    SkillsLink(route: route) {
                        SkillsDestination(route: route, place: nil, settings: settings, healthPreferences: healthPreferences)
                    } label: {
                        PhoneSkillLedgerEntryRow(entry: entry, skill: .prayer, opens: route)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(route.linkIdentifier)
                    Spacer()
                }.padding(14)
            }
            .navigationTitle("Training history")
        }
        .preferredColorScheme(.dark)
    }
}
#endif
