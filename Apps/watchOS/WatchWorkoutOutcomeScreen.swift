import IronroadCore
import SwiftUI

enum WatchOutcomeBeat: Int, CaseIterable, Sendable, Equatable, Identifiable {
    case workoutXP
    case skillSplit
    case levelTransitions
    case finalSummary

    var id: Int { rawValue }
}

struct WatchOutcomeReducer: Sendable, Equatable {
    private(set) var outcome: WorkoutOutcomePayload
    private(set) var beat: WatchOutcomeBeat
    private var consumedSkills: Set<Skill> = []
    private var completedLevelUps = false

    init(outcome: WorkoutOutcomePayload, reduceMotion: Bool = false) {
        self.outcome = outcome
        beat = WatchLevelUpGain.gains(in: .outcome(outcome)).isEmpty
            ? (reduceMotion ? .finalSummary : .workoutXP) : .levelTransitions
    }

    var levelUpGains: [WatchLevelUpGain] { WatchLevelUpGain.gains(in: .outcome(outcome)) }
    var levelUp: WatchLevelUpGain? {
        guard beat == .levelTransitions, !completedLevelUps else { return nil }
        return levelUpGains.first { !consumedSkills.contains($0.skill) }
    }
    var levelUpNumber: Int {
        levelUpGains.filter { consumedSkills.contains($0.skill) }.count + 1
    }

    /// Adopt frozen facts from the same accepted result without replaying a
    /// consumed page. An upgrade can introduce its first gain after a no-level
    /// result; completing that intro still goes directly to all receipt facts.
    func updating(_ outcome: WorkoutOutcomePayload, reduceMotion: Bool) -> Self {
        var next = self
        next.outcome = outcome
        if !next.levelUpGains.isEmpty {
            next.beat = !completedLevelUps && next.levelUpGains.contains { !consumedSkills.contains($0.skill) }
                ? .levelTransitions : .finalSummary
        } else if !levelUpGains.isEmpty || reduceMotion {
            next.beat = .finalSummary
        }
        return next
    }

    mutating func advance() {
        if let levelUp {
            consumedSkills.insert(levelUp.skill)
            if self.levelUp == nil {
                completedLevelUps = true
                beat = .finalSummary
            }
            return
        }
        guard let next = WatchOutcomeBeat(rawValue: beat.rawValue + 1) else {
            return
        }
        beat = next
    }

    mutating func skip() {
        if !levelUpGains.isEmpty { completedLevelUps = true }
        beat = .finalSummary
    }

    static func haptic(for outcome: WorkoutOutcomePayload) -> WatchOutcomeHaptic {
        let hasIncrease = outcome.progression.map { !$0.levelIncreases.isEmpty }
            ?? outcome.skillAwards.contains { $0.levelAfter > $0.levelBefore }
        if hasIncrease { return .levelUp }
        return outcome.totalXP > 0 ? .success : .none
    }

    static func haptic(for item: ProgressionInboxItem) -> WatchOutcomeHaptic {
        switch item {
        case .outcome(let outcome): haptic(for: outcome)
        case .correction: .none
        }
    }
}

/// The rows used by both the compact Stats beat and its immediately available
/// final state. Raw workout awards are deliberately separate from these deltas.
struct WatchProgressionFacts {
    let item: ProgressionInboxItem

    var workoutXP: Double? { item.workoutOutcome?.totalXP }
    var revealsWorkout: Bool { item.workoutOutcome != nil }
    var snapshotAt: Date? {
        switch item {
        case .outcome(let outcome): outcome.progression?.asOf
        case .correction(let correction): correction.finalizedAt
        }
    }
    var stats: [WorkoutOutcomeSkillProgression] {
        switch item {
        case .outcome(let outcome):
            let awarded = Set(outcome.skillAwards.map(\.skill))
            return outcome.progression?.skills.filter { $0.xpChange != 0 || awarded.contains($0.skill) } ?? []
        case .correction(let correction): return correction.skills
        }
    }
}

struct WatchWorkoutOutcomeScreen: View {
    let presentation: WatchOutcomePresentation
    @ObservedObject var coordinator: WatchNotificationCoordinator
    let onAction: (WatchCanonicalPresentation) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var sequence: WatchLevelUpSequence

    init(presentation: WatchOutcomePresentation, coordinator: WatchNotificationCoordinator,
         onAction: @escaping (WatchCanonicalPresentation) -> Void,
         sequence: WatchLevelUpSequence? = nil) {
        self.presentation = presentation
        self.coordinator = coordinator
        self.onAction = onAction
        _sequence = StateObject(wrappedValue: sequence ?? WatchLevelUpSequence())
    }

    var body: some View {
        Group {
            switch presentation {
            case .canonical(let accepted):
                switch accepted.item {
                case .outcome(let outcome): canonical(outcome, accepted: accepted)
                case .correction(let correction): correctionSummary(correction)
                }
            case .connectionRequired(_, let envelope):
                fallback(
                    envelope: envelope,
                    title: "Connect to view result",
                    message: "Open Ironroad on iPhone and check the Watch connection."
                )
            case .unavailable(_, let envelope):
                fallback(
                    envelope: envelope,
                    title: "Outcome unavailable",
                    message: "This result was not found on the connected server."
                )
            case .routeFallback:
                fallback(
                    envelope: nil,
                    title: "Open Adventure Log",
                    message: "This notification route was not recognised. No result was marked seen."
                )
            }
        }
        .containerBackground(IronroadStyle.background.gradient, for: .navigation)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel("Close result")
            }
        }
        .task(id: presentation) {
            // A new accepted identity resets even when the event ID is reused
            // on another connection. Corrections never enter the reveal.
            guard !Task.isCancelled, case .canonical(let accepted) = presentation,
                  coordinator.isCurrentPresentation(accepted) else { return }
            sequence.activate(accepted, reduceMotion: reduceMotion)
            await Task.yield()
            guard !Task.isCancelled else { return }
            await coordinator.didRenderCanonical(accepted)
        }
        .onChange(of: reduceMotion) { _, value in
            guard case .canonical(let accepted) = presentation,
                  coordinator.isCurrentPresentation(accepted) else { return }
            sequence.activate(accepted, reduceMotion: value)
        }
        .accessibilityIdentifier("watch.outcome.detail")
    }

    @ViewBuilder
    private func canonical(_ outcome: WorkoutOutcomePayload, accepted: WatchCanonicalPresentation) -> some View {
        if let frame = sequence.frame(for: accepted, reduceMotion: reduceMotion) {
            if let gain = frame.reducer.levelUp {
                WatchLevelUpDialog(gain: gain, pageNumber: frame.reducer.levelUpNumber,
                                   pageCount: frame.reducer.levelUpGains.count,
                                   recordedAt: outcome.progression?.asOf ?? outcome.finalizedAt,
                                   continueAction: { advance(frame) }, skipAction: { skip(frame) })
            } else {
                receipt(outcome, frame: frame)
            }
        }
    }

    private func receipt(_ outcome: WorkoutOutcomePayload, frame: WatchLevelUpSequence.Frame) -> some View {
        let displayedBeat = frame.reducer.beat
        return VStack(spacing: 5) {
            Group {
                switch displayedBeat {
                case .workoutXP:
                    workoutXP(outcome)
                case .skillSplit:
                    skillSplit(outcome)
                case .levelTransitions:
                    levelTransitions(outcome)
                case .finalSummary:
                    finalSummary(outcome)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if displayedBeat != .finalSummary {
                HStack(spacing: 6) {
                    Button("Skip") { skip(frame) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("watch.outcome.skip")
                    Button("Next") { advance(frame) }
                        .buttonStyle(.borderedProminent)
                        .tint(IronroadStyle.phoneBronze)
                        .accessibilityIdentifier("watch.outcome.next")
                }
                .font(IronroadStyle.gameFont(size: 13))
            } else {
                Button(outcome.presentation.actionTitle, action: storedAction)
                    .buttonStyle(.borderedProminent)
                    .tint(IronroadStyle.phoneBronze)
                    .font(IronroadStyle.gameFont(size: 14))
                    .accessibilityIdentifier("watch.outcome.action")
            }
        }
        .padding(.horizontal, 5)
    }

    private func advance(_ frame: WatchLevelUpSequence.Frame) {
        guard coordinator.isCurrentPresentation(frame.presentation) else { return }
        sequence.advance(frame)
    }

    private func skip(_ frame: WatchLevelUpSequence.Frame) {
        guard coordinator.isCurrentPresentation(frame.presentation) else { return }
        sequence.skip(frame)
    }

    private func workoutXP(_ outcome: WorkoutOutcomePayload) -> some View {
        VStack(spacing: 4) {
            WatchOutcomeIcon(token: outcome.presentation.iconToken)
                .frame(width: 44, height: 44)
            Text(outcome.presentation.title)
                .font(IronroadStyle.gameFont(size: 19))
                .foregroundStyle(IronroadStyle.levelUp)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.66)
            Text("+\(xp(outcome.totalXP)) \(outcome.schemaVersion == 2 ? "workout XP" : "XP")")
                .font(IronroadStyle.gameFont(size: 23))
                .foregroundStyle(IronroadStyle.figure)
            Text(outcome.presentation.body)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
        .accessibilityElement(children: .combine)
    }

    private func skillSplit(_ outcome: WorkoutOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 5) {
                Text(outcome.schemaVersion == 2 ? "WORKOUT XP" : "SKILL XP")
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.figure)
                if outcome.skillAwards.isEmpty {
                    Text("No skill XP awarded")
                        .font(.system(size: 11))
                        .foregroundStyle(IronroadStyle.muted)
                } else {
                    ForEach(outcome.skillAwards, id: \.skill) { award in
                        HStack(spacing: 5) {
                            WatchOutcomeSkillIcon(skill: award.skill)
                                .frame(width: 24, height: 24)
                            Text(award.skill.displayName)
                                .font(IronroadStyle.gameFont(size: 13))
                            Spacer(minLength: 2)
                            Text("+\(xp(award.xpAwarded))")
                                .font(IronroadStyle.gameFont(size: 14))
                                .foregroundStyle(IronroadStyle.figure)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(IronroadStyle.well)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func levelTransitions(_ outcome: WorkoutOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 6) {
                if outcome.progression != nil {
                    currentStats(WatchProgressionFacts(item: .outcome(outcome)))
                } else {
                Text("LEVELS")
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.figure)
                let transitions = outcome.skillAwards.filter {
                    $0.levelAfter > $0.levelBefore
                }
                if transitions.isEmpty {
                    Text("No levels gained")
                        .font(.system(size: 11))
                        .foregroundStyle(IronroadStyle.muted)
                } else {
                    ForEach(transitions, id: \.skill) { award in
                        VStack(spacing: 1) {
                            Text(award.skill.displayName)
                                .font(IronroadStyle.gameFont(size: 13))
                            Text("\(award.levelBefore) → \(award.levelAfter)")
                                .font(IronroadStyle.gameFont(size: 19))
                                .foregroundStyle(IronroadStyle.levelUp)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func finalSummary(_ outcome: WorkoutOutcomePayload) -> some View {
        ScrollView {
        VStack(spacing: 5) {
            WatchOutcomeIcon(token: outcome.presentation.iconToken)
                .frame(width: 38, height: 38)
            Text(outcome.workoutTitle)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text("+\(xp(outcome.totalXP)) \(outcome.schemaVersion == 2 ? "workout XP" : "XP")")
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.levelUp)
            Text("Total level \(outcome.totalLevelAfter)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IronroadStyle.cream)
            Text(outcome.finalizedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 9))
                .foregroundStyle(IronroadStyle.muted)
            if outcome.progression != nil {
                currentStats(WatchProgressionFacts(item: .outcome(outcome)))
            }
            receiptStatus
        }
        }
        .scrollIndicators(.hidden)
    }

    private func correctionSummary(_ correction: CorrectionOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 7) {
                WatchOutcomeIcon(token: correction.presentation.iconToken)
                    .frame(width: 34, height: 34)
                Text(correction.presentation.title)
                    .font(IronroadStyle.gameFont(size: 19))
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityAddTraits(.isHeader)
                Text(correction.presentation.body)
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.cream)
                currentStats(WatchProgressionFacts(item: .correction(correction)))
                receiptStatus
                Button(correction.presentation.actionTitle, action: storedAction)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("watch.correction.action")
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 5)
        }
        .accessibilityIdentifier("watch.correction.detail")
    }

    func currentStats(_ facts: WatchProgressionFacts) -> some View {
        VStack(spacing: 5) {
            Text("STATS AT SYNC")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.cream)
                .accessibilityAddTraits(.isHeader)
            if let date = facts.snapshotAt {
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 9))
                    .foregroundStyle(IronroadStyle.muted)
            }
            if facts.stats.isEmpty {
                Text("No current Stats change")
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
            }
            ForEach(facts.stats, id: \.skill) { row in
                VStack(spacing: 2) {
                    HStack(spacing: 4) {
                        WatchOutcomeSkillIcon(skill: row.skill).frame(width: 22, height: 22)
                        Text(row.skill.displayName).font(IronroadStyle.gameFont(size: 13))
                        Spacer(minLength: 2)
                        Text("\(row.levelBefore) → \(row.levelAfter)")
                            .font(IronroadStyle.gameFont(size: 16))
                    }
                    Text("\(signedXP(row.xpChange)) current XP")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(IronroadStyle.cream)
                .padding(5)
                .background(IronroadStyle.well)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.skill.displayName), level \(row.levelBefore) to \(row.levelAfter), \(signedXP(row.xpChange)) current XP")
            }
        }
        .accessibilityIdentifier("watch.outcome.current-stats")
    }

    @ViewBuilder
    private var receiptStatus: some View {
        if let message = coordinator.receiptSyncMessage {
            Text(message).font(.system(size: 10)).foregroundStyle(IronroadStyle.muted)
            Button("Retry sync") { Task { await coordinator.retryPendingReceipts() } }
                .font(.system(size: 11))
                .buttonStyle(.bordered)
        }
    }

    private func signedXP(_ value: Double) -> String {
        if value > 0 { return "+\(xp(value))" }
        if value < 0 { return "−\(xp(-value))" }
        return "0"
    }

    private func storedAction() {
        guard case .canonical(let captured) = presentation else { return }
        onAction(captured)
    }

    private func fallback(
        envelope: WatchNotificationEnvelope?,
        title: String,
        message: String
    ) -> some View {
        ScrollView {
            VStack(spacing: 7) {
                Image("NavLog")
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(width: 42, height: 42)
                    .accessibilityHidden(true)
                if let envelope {
                    Text(envelope.title)
                        .font(IronroadStyle.gameFont(size: 17))
                        .foregroundStyle(IronroadStyle.figure)
                    Text(envelope.body)
                        .font(.system(size: 10))
                        .foregroundStyle(IronroadStyle.cream)
                }
                Text(title)
                    .font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(IronroadStyle.levelUp)
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
        }
    }

    private func xp(_ value: Double) -> String {
        if value.rounded() == value { return String(Int(value)) }
        return value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

private struct WatchOutcomeIcon: View {
    let token: WorkoutOutcomeIconToken

    var body: some View {
        switch token {
        case .adventureLog:
            Image("NavLog")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .accessibilityHidden(true)
        case .skill(let skill):
            WatchOutcomeSkillIcon(skill: skill)
        }
    }
}

private struct WatchOutcomeSkillIcon: View {
    let skill: Skill

    var body: some View {
        SkillIcon(skill: skill)
    }
}
