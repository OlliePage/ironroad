import IronroadCore
import Foundation
import SwiftUI

/// The server-backed detail behind one skill tile.
///
/// Totals remain visible immediately from the grid snapshot. The active-effect
/// state and individual ledger rows arrive from a separate immutable read so
/// this screen never reconstructs historical XP on-device.
struct PhoneSkillDetailScreen: View {
    private let initialSnapshot: SkillSnapshot
    @ObservedObject var skillGridViewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    let xpFinalizationRevision: Int
    private let refreshSkills: @MainActor () async -> Void
    @StateObject private var ledgerModel: PhoneSkillLedgerViewModel
    @StateObject private var liftsModel: PhoneSkillLiftsViewModel

    init(
        snapshot: SkillSnapshot,
        skillGridViewModel: SkillGridViewModel,
        settings: ConnectionSettings,
        xpFinalizationRevision: Int = 0,
        refreshSkills: (@MainActor () async -> Void)? = nil
    ) {
        initialSnapshot = snapshot
        self.skillGridViewModel = skillGridViewModel
        self.settings = settings
        self.xpFinalizationRevision = xpFinalizationRevision
        self.refreshSkills = refreshSkills ?? { await skillGridViewModel.refresh() }
        _ledgerModel = StateObject(
            wrappedValue: PhoneSkillLedgerViewModel(
                skill: snapshot.skill,
                settings: settings
            )
        )
        _liftsModel = StateObject(
            wrappedValue: PhoneSkillLiftsViewModel(
                skill: snapshot.skill,
                settings: settings
            )
        )
    }

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                VStack(spacing: 12) {
                    hero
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
            await ledgerModel.refresh()
            if snapshot.skill.isLifting { await liftsModel.refresh() }
        }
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

    private var xpLedgerRow: some View {
        NavigationLink {
            PhoneSkillXPLedgerScreen(snapshot: snapshot, settings: settings, viewModel: ledgerModel)
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        } label: {
            HStack {
                Text(LiftRecordCopy.xpLedgerRow)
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
        .phoneLinkIndicatorHidden()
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
                .skillTileSurface(
                    colour: IronroadStyle.skillStone,
                    seed: snapshot.skill.designSeed &+ 2_100,
                    cornerCut: 8
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.skill.displayName.uppercased())
                    .font(IronroadStyle.gameFont(size: 24))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                Text(snapshot.isAtMaximumLevel ? "MASTERED" : "CURRENT LEVEL")
                    .font(IronroadStyle.font(.label, size: 14))
                    .tracking(1)
                    .foregroundStyle(IronroadStyle.header)

                // The grid's own number: current over base, never over the
                // cap, which reads 99 on every skill and says nothing.
                StackedLevel(current: snapshot.displayedCurrentLevel, base: snapshot.level, size: 30)
                    .frame(width: 60, height: 57)

                if let label = SkillProgressCopy.label(level: snapshot.level) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(label)
                            .foregroundStyle(IronroadStyle.header)
                        Spacer(minLength: 8)
                        if let xpToNextLevel = snapshot.xpToNextLevel {
                            Text("\(XPFormat.text(xpToNextLevel)) XP to go")
                                .foregroundStyle(IronroadStyle.cream)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .font(IronroadStyle.gameFont(size: 15))
                    .padding(.top, 4)
                    SkillProgressBar(snapshot: snapshot, height: 6, track: IronroadStyle.inset)
                        .padding(.top, 3)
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
            seed: snapshot.skill.designSeed &+ 2_000,
            shadow: true
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.displayedCurrentLevel == snapshot.level
            ? "\(snapshot.skill.displayName), level \(snapshot.level)"
            : "\(snapshot.skill.displayName), level \(snapshot.displayedCurrentLevel) of a base \(snapshot.level)")
        .accessibilityValue(heroAccessibilityValue)
        .accessibilityIdentifier(
            "phone.skill.\(snapshot.skill.rawValue).hero"
        )
    }

    private var heroAccessibilityValue: String {
        let progress = SkillProgressCopy.accessibilityValue(level: snapshot.level, progress: snapshot.progress)
        guard let xpToNextLevel = snapshot.xpToNextLevel, !snapshot.isAtMaximumLevel else { return progress }
        return "\(progress), \(XPFormat.text(xpToNextLevel)) XP to go"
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
        PhoneSkillXPLedgerScreen(snapshot: snapshot, settings: settings, viewModel: ledgerModel)
            .ledgerContent
    }

}

@MainActor
private final class PhoneSkillLedgerViewModel: ObservableObject {
    @Published private(set) var payload: SkillLedgerPayload?
    @Published private(set) var payloadConfigurationVersion: Int?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let skill: Skill
    private let settings: ConnectionSettings
    private var refreshGeneration = 0
    private var activeConfigurationVersion: Int?

    init(skill: Skill, settings: ConnectionSettings) {
        self.skill = skill
        self.settings = settings
    }

    func refresh() async {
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
        let skill = skill
        let outcome = await ServerReadRefresh.perform(classify: Self.failure) {
            let response = try await client.ledger(for: skill)
            guard response.skill == skill.rawValue else {
                throw SkillsAPIError.malformedResponse
            }
            return response
        }
        guard generation == refreshGeneration else { return }
        switch outcome {
        case .loaded(let response):
            guard configurationVersion == settings.configurationVersion else { return }
            payload = response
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

private struct PhoneSkillActiveEffectsPanel: View {
    let skill: Skill
    let effects: [SkillActiveEffectPayload]
    let isLoading: Bool
    let errorMessage: String?
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("ACTIVE BOOSTS & BUFFS")
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)

                Spacer(minLength: 8)

                Text(statusLabel)
                    .font(IronroadStyle.font(.label, size: 12))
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
                    .accessibilityLabel("Try loading active effects again")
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
                        Text("Base XP rates apply. Server-approved boosts will appear here when active.")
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
        .stoneSurface(
            IronroadStyle.phoneWell,
            border: effects.isEmpty
                ? IronroadStyle.phoneBronze.opacity(0.76)
                : IronroadStyle.progress.opacity(0.8),
            cornerRadius: 4,
            seed: skill.designSeed &+ 2_500
        )
        .accessibilityElement(children: .contain)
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

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(sourceInitials)
                .font(IronroadStyle.gameFont(size: 14))
                .foregroundStyle(IronroadStyle.figure)
                .frame(width: 42, height: 38)
                .skillTileSurface(
                    colour: IronroadStyle.skillStone,
                    seed: PhoneSkillFormat.seed(for: effect.id),
                    cornerCut: 4
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(effect.title.uppercased())
                    .font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(2)
                Text(effect.detail)
                    .font(IronroadStyle.font(.body))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Text(effectMetadata)
                    .font(IronroadStyle.font(.label, size: 12))
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.progress)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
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
            values.append("ENDS \(PhoneSkillFormat.shortDate(expiresAt))")
        }
        return values.joined(separator: "  ·  ").uppercased()
    }
}

private struct PhoneSkillXPLedgerScreen: View {
    let snapshot: SkillSnapshot
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var viewModel: PhoneSkillLedgerViewModel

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
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .lineLimit(2)
                Text("TRAINING HISTORY")
                    .font(IronroadStyle.font(.label, size: 12))
                    .tracking(0.65)
                    .foregroundStyle(IronroadStyle.header)
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: -2) {
                XPAmount(xp: snapshot.totalXP, size: .headline, sign: .none,
                         colour: IronroadStyle.cream)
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
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    fileprivate var ledgerContent: some View {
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
                HStack(alignment: .firstTextBaseline) {
                    Text("TRAINING HISTORY")
                        .font(IronroadStyle.gameFont(size: 18))
                        .foregroundStyle(IronroadStyle.figure)
                    Spacer()
                    Text("NEWEST FIRST")
                        .font(IronroadStyle.font(.label, size: 12))
                        .tracking(0.55)
                        .foregroundStyle(IronroadStyle.header)
                }
                .padding(.horizontal, 3)
                .padding(.top, 4)

                ForEach(payload.entries) { entry in
                    if canOpenSetLedger(entry),
                       let sourceConfigurationVersion = viewModel.payloadConfigurationVersion
                    {
                        NavigationLink {
                            PhoneSkillSetLedgerScreen(
                                entry: entry,
                                skill: snapshot.skill,
                                settings: settings,
                                sourceConfigurationVersion: sourceConfigurationVersion
                            )
                            .phoneShellNavigationDepth(
                                PhoneShellNavigationDepth.secondPush
                            )
                        } label: {
                            PhoneSkillLedgerEntryRow(
                                entry: entry,
                                skill: snapshot.skill,
                                showsSetDisclosure: true
                            )
                        }
                        .buttonStyle(.plain)
                        .phoneLinkIndicatorHidden()
                    } else if let parentWorkoutID = entry.parentWorkoutID {
                        // Stage 5, Task 3, owner decision 6: a Hevy-held
                        // activity's ledger entry names and opens the
                        // workout that recorded it, not a separate activity
                        // entry — its receipt sits inside that workout's own
                        // detail (`activities`), not here.
                        NavigationLink {
                            PhoneWorkoutDetailScreen(
                                summary: WorkoutSummaryPayload(
                                    id: parentWorkoutID,
                                    title: entry.parentWorkoutTitle ?? entry.workoutTitle,
                                    startedAt: nil, endedAt: entry.occurredAt,
                                    exerciseCount: 0, attributions: [], detailsAvailable: true
                                ),
                                settings: settings,
                                xpFinalizationRevision: 0
                            )
                            .phoneShellNavigationDepth(
                                PhoneShellNavigationDepth.secondPush
                            )
                        } label: {
                            PhoneSkillLedgerEntryRow(
                                entry: entry,
                                skill: snapshot.skill
                            )
                        }
                        .buttonStyle(.plain)
                        .phoneLinkIndicatorHidden()
                    } else if entry.kind.lowercased() == "earned",
                              entry.exerciseIndex == nil,
                              DerivedAwards.healthAwardKind(awardID: entry.workoutID, skills: [snapshot.skill]) == .mindfulSession,
                              let version = viewModel.payloadConfigurationVersion {
                        PhoneMindfulLedgerLink(entry: entry, settings: settings,
                                               sourceConfigurationVersion: version)
                    } else {
                        PhoneSkillLedgerEntryRow(
                            entry: entry,
                            skill: snapshot.skill
                        )
                    }
                }

                if payload.hasMore {
                    PhoneSkillLedgerMessagePanel(
                        title: "OLDER ENTRIES REMAIN",
                        message: "This view shows the latest saved awards. Older XP remains safely included in your total balance.",
                        colour: IronroadStyle.header,
                        seed: snapshot.skill.designSeed &+ 2_613
                    )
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

    private func canOpenSetLedger(_ entry: SkillLedgerEntryPayload) -> Bool {
        SkillSetLedgerResolver.isEligible(entry)
    }
}

private struct PhoneSkillLedgerEntryRow: View {
    let entry: SkillLedgerEntryPayload
    let skill: Skill
    var showsSetDisclosure = false
    var showsHealthDisclosure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                entryMarkerView
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(width: 42, height: 42)
                    .skillTileSurface(
                        colour: IronroadStyle.skillStone,
                        seed: PhoneSkillFormat.seed(for: entry.id) &+ 1,
                        cornerCut: 5
                    )
                    .accessibilityHidden(true)

                // F25: rows were about 130pt tall, two to a screen. The title
                // is in its own case and at most two lines beside the amount;
                // the workout and the date each take one line at the full
                // width under both, rather than wrapping beside the amount.
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .top, spacing: 6) {
                        Text(entryTitle)
                            .font(IronroadStyle.gameFont(size: 18))
                            .foregroundStyle(IronroadStyle.cream)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .layoutPriority(1)

                        Spacer(minLength: 0)

                        VStack(alignment: .trailing, spacing: -2) {
                            XPAmount(
                                xp: isDecayEntry ? abs(entry.xp) : entry.xp,
                                size: .row,
                                sign: isDecayEntry ? .loss : .gain,
                                colour: entryColour
                            )
                            Text("\(skill.displayName.uppercased()) XP")
                                .font(IronroadStyle.font(.label, size: 12))
                                .tracking(0.45)
                                .foregroundStyle(IronroadStyle.header)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }

                    Text(entrySubtitle.uppercased())
                        .font(IronroadStyle.font(.label, size: 12))
                        .tracking(0.35)
                        .foregroundStyle(IronroadStyle.header)
                        .lineLimit(1)

                    Text(PhoneSkillFormat.ledgerDate(entry.occurredAt))
                        .font(IronroadStyle.font(.body, size: 14))
                        .foregroundStyle(IronroadStyle.muted)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 6) {
                Text(kindLabel)
                    .font(IronroadStyle.font(.label, size: 12))
                    .tracking(0.55)
                    .foregroundStyle(entryColour)

                Rectangle()
                    .fill(IronroadStyle.phoneBronze.opacity(0.6))
                    .frame(width: 1, height: 10)

                Text(entryDetail)
                    .font(IronroadStyle.font(.body, size: 12))
                    .foregroundStyle(IronroadStyle.muted)

                Spacer(minLength: 0)

                if let statusLabel {
                    Text(statusLabel)
                        .font(IronroadStyle.font(.label, size: 12))
                        .tracking(0.45)
                        .foregroundStyle(
                            (showsSetDisclosure || showsHealthDisclosure)
                                ? IronroadStyle.figure
                                : awardKind == "granted"
                                    ? IronroadStyle.levelUp
                                    : IronroadStyle.lagging
                        )

                    if showsSetDisclosure || showsHealthDisclosure {
                        PhoneLinkChevron()
                            .foregroundStyle(IronroadStyle.figure)
                            .accessibilityHidden(true)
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
            seed: PhoneSkillFormat.seed(for: entry.id)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(
            showsHealthDisclosure
                ? "Opens the award receipt and original Apple Health record details"
                : showsSetDisclosure
                    ? "Opens every recorded set and its exact \(skill.displayName) XP"
                    : ""
        )
    }

    private var entryTitle: String {
        if let exerciseTitle = entry.exerciseTitle { return exerciseTitle }
        if isDecayEntry { return "Atrophy" }
        if awardKind == "granted" { return "Granted XP" }
        // Stage 5, Task 3: a Hevy-held activity's headline is its own name
        // (already `entry.workoutTitle` — the subtitle line instead shows
        // the parent workout via `entrySubtitle`); a Health-only activity,
        // which has no Hevy record and so nothing else to name it by, reads
        // "Recorded activity" (owner decision 6).
        if isActivity {
            return entry.parentWorkoutID != nil ? entry.workoutTitle : "Recorded activity"
        }
        switch healthAwardKind {
        case .mindfulSession: return "Mindful session"
        case .mobilitySession: return "Mobility session"
        case .recordedWorkout: return "Health workout"
        case nil: return "Workout XP"
        }
    }

    /// The subtitle line under `entryTitle`: the Hevy workout that holds a
    /// parented activity's receipt, or the entry's own workout title for
    /// everything else (unchanged behaviour).
    private var entrySubtitle: String {
        entry.parentWorkoutTitle ?? entry.workoutTitle
    }

    private var entryDetail: String {
        // Not "a night without practice": decay only starts once a skill's
        // own grace (7 to 21 days, per group) has fully elapsed, so a single
        // missed night is never the cause (third review, nit). Distinct from
        // the "Nightly decay" subtitle just above it, rather than repeating it.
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

    private var accessibilityLabel: String {
        "\(kindLabel), \(entryTitle), \(accessibilityAmountText) "
            + "\(skill.displayName) XP, \(entrySubtitle), "
            + "\(PhoneSkillFormat.ledgerDate(entry.occurredAt)), \(entryDetail)"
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

    private var awardKind: String {
        entry.kind.lowercased()
    }

    /// A nightly Atrophy row (`nt-decay-warning-ux`, D3) carries `xp`
    /// negative — the amount decay removed — so only its magnitude may go
    /// through `XPFormat.text`, which floors at zero and would otherwise read
    /// every decay night as "+0"; the minus is added here.
    private var isDecayEntry: Bool {
        awardKind == SkillLedgerEntryKind.decay
    }

    private var accessibilityAmountText: String {
        isDecayEntry
            ? "minus \(XPFormat.text(abs(entry.xp)))"
            : XPFormat.text(entry.xp)
    }

    private var kindLabel: String {
        switch awardKind {
        case "earned": "EARNED"
        case "granted": "GRANTED"
        case SkillLedgerEntryKind.decay: "ATROPHY"
        default:
            entry.kind
                .replacingOccurrences(of: "_", with: " ")
                .uppercased()
        }
    }

    private var entryColour: Color {
        switch awardKind {
        case "earned": IronroadStyle.progress
        case "granted": IronroadStyle.levelUp
        case SkillLedgerEntryKind.decay: IronroadStyle.decayText
        default: IronroadStyle.cream
        }
    }

    /// Only an earned award without an exercise can be a Health award; the
    /// row's own skill is the one the award paid.
    private var healthAwardKind: HealthAwardKind? {
        guard entry.exerciseIndex == nil, awardKind == "earned" else { return nil }
        return DerivedAwards.healthAwardKind(awardID: entry.workoutID, skills: [skill])
    }

    @ViewBuilder
    private var entryMarkerView: some View {
        if let picture = ExercisePicture.assetName(templateID: entry.exerciseTemplateID) {
            ExercisePictureImage(assetName: picture)
                .padding(3)
        } else if entry.exerciseIndex != nil {
            // A lift with no picture of its own gets the generic pixel lift,
            // never its position in the workout, which read as a rank.
            PixelIcon(rows: InterfacePixelArt.lift)
                .padding(5)
        } else if awardKind == "granted" {
            Text("XP").font(IronroadStyle.gameFont(size: 15))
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
                Image("WatchHitPoints").resizable().interpolation(.none).scaledToFit()
                    .blendMode(.screen).padding(6).accessibilityHidden(true)
            case nil:
                PixelIcon(rows: InterfacePixelArt.lift).padding(5)
            }
        }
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
private struct PhoneSkillSetLedgerScreen: View {
    let entry: SkillLedgerEntryPayload
    let skill: Skill
    @ObservedObject var settings: ConnectionSettings
    let sourceConfigurationVersion: Int
    let preloadedWorkout: WorkoutDetailPayload?
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: PhoneSkillSetLedgerViewModel

    init(
        entry: SkillLedgerEntryPayload,
        skill: Skill,
        settings: ConnectionSettings,
        sourceConfigurationVersion: Int,
        preloadedWorkout: WorkoutDetailPayload? = nil
    ) {
        self.entry = entry
        self.skill = skill
        self.settings = settings
        self.sourceConfigurationVersion = sourceConfigurationVersion
        self.preloadedWorkout = preloadedWorkout
        _viewModel = StateObject(
            wrappedValue: PhoneSkillSetLedgerViewModel(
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
                .padding(.horizontal, 14)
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
                message: "Loading each set and the XP it earned.",
                isLoading: true,
                seed: PhoneSkillFormat.seed(for: entry.id) &+ 100
            )
        } else if let exercise = viewModel.exercise {
            exerciseHero(exercise)

            if let errorMessage = viewModel.errorMessage {
                PhoneSkillLedgerMessagePanel(
                    title: "SHOWING LAST LOADED SETS",
                    message: errorMessage,
                    colour: IronroadStyle.lagging,
                    seed: PhoneSkillFormat.seed(for: entry.id) &+ 101,
                    retry: { Task { await viewModel.refresh() } }
                )
            }

            sourceExplanation
            setSectionHeader(exercise)

            if exercise.sets.isEmpty {
                PhoneSkillLedgerMessagePanel(
                    title: "NO SET DETAIL",
                    message: "No recorded sets were found for this exercise.",
                    seed: PhoneSkillFormat.seed(for: entry.id) &+ 102
                )
            } else {
                ForEach(exercise.sets.sorted(by: { $0.index < $1.index })) { set in
                    PhoneSkillLedgerSetRow(set: set, skill: skill)
                }
                checksum(exercise)
            }
        } else if let errorMessage = viewModel.errorMessage {
            PhoneSkillLedgerMessagePanel(
                title: "SETS UNAVAILABLE",
                message: errorMessage,
                colour: IronroadStyle.lagging,
                seed: PhoneSkillFormat.seed(for: entry.id) &+ 103,
                retry: { Task { await viewModel.refresh() } }
            )
        }
    }

    private func exerciseHero(_ exercise: WorkoutExercisePayload) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                exerciseIcon(exercise)
                exerciseIdentity(exercise)
                Spacer(minLength: 6)
                exerciseXPColumn
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    exerciseIcon(exercise)
                    exerciseIdentity(exercise)
                    Spacer(minLength: 0)
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(skill.displayName.uppercased()) XP")
                        .font(IronroadStyle.font(.label, size: 12))
                        .lineLimit(1)
                        .tracking(0.45)
                        .foregroundStyle(IronroadStyle.header)
                    Spacer(minLength: 8)
                    XPAmount(xp: entry.xp, size: .headline)
                }
            }
        }
        .padding(13)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 5,
            seed: PhoneSkillFormat.seed(for: entry.id) &+ 105,
            shadow: true
        )
        .accessibilityElement(children: .combine)
    }

    private func exerciseIcon(_ exercise: WorkoutExercisePayload) -> some View {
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
            seed: PhoneSkillFormat.seed(for: entry.id) &+ 104,
            cornerCut: 6
        )
    }

    private func exerciseIdentity(_ exercise: WorkoutExercisePayload) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("EXERCISE \((entry.exerciseIndex ?? 0) + 1)")
                .font(IronroadStyle.font(.label, size: 12))
                .tracking(0.6)
                .foregroundStyle(IronroadStyle.header)

            Text(exercise.title.uppercased())
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(2)
                .minimumScaleFactor(0.75)

            Text(entry.workoutTitle.uppercased())
                .font(IronroadStyle.font(.label, size: 12))
                .tracking(0.35)
                .foregroundStyle(IronroadStyle.muted)
                .lineLimit(1)

            Text(PhoneSkillFormat.ledgerDate(entry.occurredAt))
                .font(IronroadStyle.font(.body, size: 12))
                .foregroundStyle(IronroadStyle.muted)
        }
    }

    private var exerciseXPColumn: some View {
        VStack(alignment: .trailing, spacing: -2) {
            XPAmount(xp: entry.xp, size: .headline)
            Text("\(skill.displayName.uppercased()) XP")
                .font(IronroadStyle.font(.label, size: 12))
                .lineLimit(1)
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.header)
        }
    }

    private var sourceExplanation: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("SET KEY")
                .font(IronroadStyle.gameFont(size: 15))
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .stoneSurface(
            IronroadStyle.phoneWell,
            border: IronroadStyle.phoneBronze.opacity(0.72),
            cornerRadius: 4,
            seed: PhoneSkillFormat.seed(for: entry.id) &+ 107
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Set key. Green means exact \(skill.displayName) XP. "
                + "Grey means a scored set with zero \(skill.displayName) XP. "
                + "Amber means the set was not scored."
        )
    }

    private func setLegend(colour: Color, title: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(colour)
                .frame(width: 6, height: 6)
            Text(title)
                .font(IronroadStyle.font(.label, size: 12))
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
                .font(IronroadStyle.font(.label, size: 12))
                .tracking(0.5)
                .foregroundStyle(IronroadStyle.header)
        }
        .padding(.horizontal, 3)
        .padding(.top, 4)
    }

    private func checksum(_ exercise: WorkoutExercisePayload) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("TOTAL \(skill.displayName.uppercased()) XP")
                    .font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(2)
                Text("MATCHES YOUR XP HISTORY")
                    .font(IronroadStyle.font(.label, size: 12))
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.progress)
            }
            Spacer(minLength: 8)
            XPAmount(xp: selectedXP(in: exercise), size: .headline)
        }
        .padding(12)
        .stoneSurface(
            IronroadStyle.phoneWell,
            border: IronroadStyle.progress.opacity(0.7),
            cornerRadius: 4,
            seed: PhoneSkillFormat.seed(for: entry.id) &+ 108
        )
        .accessibilityElement(children: .combine)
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
private final class PhoneSkillSetLedgerViewModel: ObservableObject {
    @Published private(set) var exercise: WorkoutExercisePayload?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let entry: SkillLedgerEntryPayload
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
                ).workout(id: entry.workoutID)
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
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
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
                            .font(IronroadStyle.font(.label, size: 12))
                            .lineLimit(1)
                            .tracking(0.4)
                            .foregroundStyle(IronroadStyle.header)
                        Spacer(minLength: 8)
                        Text(xpValueText)
                            .font(IronroadStyle.gameFont(size: 22))
                            .foregroundStyle(statusColour)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }

            HStack(spacing: 7) {
                Circle()
                    .fill(statusColour)
                    .frame(width: 6, height: 6)
                Text(statusLabel)
                    .font(IronroadStyle.font(.label, size: 12))
                    .tracking(0.5)
                    .foregroundStyle(statusColour)

                Spacer(minLength: 4)

                if let rpe = set.rpe {
                    Text("RPE \(PhoneSkillFormat.number(rpe))")
                        .font(IronroadStyle.font(.label, size: 12))
                        .tracking(0.35)
                        .foregroundStyle(IronroadStyle.muted)
                }
            }

            if !set.isScored, let message = set.message {
                Text(message)
                    .font(IronroadStyle.font(.body, size: 14))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            set.isScored ? IronroadStyle.phoneRail : IronroadStyle.well,
            border: set.isScored
                ? IronroadStyle.phoneBronze.opacity(0.82)
                : IronroadStyle.subdued.opacity(0.55),
            cornerRadius: 4,
            seed: UInt64(4_000 + max(0, set.index))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var setMarker: some View {
        Text(set.index + 1, format: .number)
            .font(IronroadStyle.gameFont(size: 25))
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
            .accessibilityHidden(true)
    }

    private var setIdentity: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(PhoneSkillFormat.setMetric(set))
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(2)
                .minimumScaleFactor(0.75)

            Text(PhoneSkillFormat.setType(set.type))
                .font(IronroadStyle.font(.label, size: 12))
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.header)
        }
    }

    private var setXPColumn: some View {
        VStack(alignment: .trailing, spacing: -2) {
            Text(xpValueText)
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(statusColour)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(skill.displayName.uppercased()) XP")
                .font(IronroadStyle.font(.label, size: 12))
                .lineLimit(1)
                .tracking(0.4)
                .foregroundStyle(IronroadStyle.header)
        }
    }

    private var skillXP: Double {
        PhoneSkillSetLedgerMath.xp(in: set, for: skill)
    }

    private var xpValueText: String {
        return set.isScored ? "+\(XPFormat.text(skillXP))" : "—"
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

    private var accessibilityLabel: String {
        var value = "Set \(set.index + 1), \(PhoneSkillFormat.setMetric(set)), "
            + "\(PhoneSkillFormat.setType(set.type)), "
        if set.isScored {
            value += "\(XPFormat.text(skillXP)) \(skill.displayName) XP, "
        } else {
            value += "no XP, "
        }
        value += statusLabel.lowercased()
        if let rpe = set.rpe {
            value += ", RPE \(PhoneSkillFormat.number(rpe))"
        }
        if !set.isScored, let message = set.message {
            value += ", \(message)"
        }
        return value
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
            "Connection settings changed. Open this page again to reload your sets."
        }
    }
}

private struct PhoneSkillLedgerMessagePanel: View {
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
                .accessibilityLabel("Try again")
                .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .stoneSurface(
            IronroadStyle.phoneWell,
            border: colour.opacity(0.65),
            cornerRadius: 4,
            seed: seed
        )
        .accessibilityElement(children: .contain)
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
            seed: PhoneSkillFormat.seed(for: label)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value) XP")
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
                    .foregroundStyle(emphasised ? IronroadStyle.cream : colour)
                    .lineLimit(2)

                Text(explanation)
                    .font(IronroadStyle.font(.body))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Text(XPFormat.text(value))
                .font(IronroadStyle.gameFont(size: emphasised ? 21 : 18))
                .foregroundStyle(colour)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(title), \(XPFormat.text(value)) XP. \(explanation)"
        )
    }
}

/// The skill pages' dates, set metrics and surface seeds. XP goes through
/// the shared `XPFormat`.
private enum PhoneSkillFormat {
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
                .accessibilityElement(children: .combine)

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

/// Shared by training history and the isolated native navigation proof.
private struct PhoneMindfulLedgerLink: View {
    let entry: SkillLedgerEntryPayload
    @ObservedObject var settings: ConnectionSettings
    let sourceConfigurationVersion: Int
    var healthPreferences: UserDefaults = .standard

    var body: some View {
        NavigationLink {
            PhoneMindfulAwardDetailScreen(entry: entry, settings: settings,
                sourceConfigurationVersion: sourceConfigurationVersion,
                healthPreferences: healthPreferences)
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        } label: {
            PhoneSkillLedgerEntryRow(entry: entry, skill: .prayer, showsHealthDisclosure: true)
        }
        .buttonStyle(.plain)
        .phoneLinkIndicatorHidden()
        .accessibilityIdentifier("phone.mindful.award.open")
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
                    PhoneMindfulLedgerLink(entry: entry, settings: settings,
                        sourceConfigurationVersion: settings.configurationVersion,
                        healthPreferences: healthPreferences)
                    Spacer()
                }.padding(14)
            }
            .navigationTitle("Training history")
        }
        .preferredColorScheme(.dark)
    }
}
#endif
