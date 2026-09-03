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
    let outcome: WorkoutOutcomePayload
    private(set) var beat: WatchOutcomeBeat

    init(outcome: WorkoutOutcomePayload, reduceMotion: Bool = false) {
        self.outcome = outcome
        beat = reduceMotion ? .finalSummary : .workoutXP
    }

    mutating func advance() {
        guard let next = WatchOutcomeBeat(rawValue: beat.rawValue + 1) else {
            return
        }
        beat = next
    }

    mutating func skip() {
        beat = .finalSummary
    }

    static func haptic(for outcome: WorkoutOutcomePayload) -> WatchOutcomeHaptic {
        guard outcome.totalXP > 0 else { return .none }
        return outcome.skillAwards.contains { $0.levelAfter > $0.levelBefore }
            ? .levelUp
            : .success
    }
}

struct WatchWorkoutOutcomeScreen: View {
    let presentation: WatchOutcomePresentation
    @ObservedObject var coordinator: WatchNotificationCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beat: WatchOutcomeBeat = .workoutXP

    var body: some View {
        Group {
            switch presentation {
            case .canonical(let outcome):
                canonical(outcome)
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
                .accessibilityLabel("Close workout outcome")
            }
        }
        .task(id: presentation.id) {
            guard case .canonical(let outcome) = presentation else { return }
            if reduceMotion { beat = .finalSummary }
            await Task.yield()
            await coordinator.didRenderCanonical(outcome)
        }
        .accessibilityIdentifier("watch.outcome.detail")
    }

    private func canonical(_ outcome: WorkoutOutcomePayload) -> some View {
        let displayedBeat = reduceMotion ? WatchOutcomeBeat.finalSummary : beat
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
                    Button("Skip") { beat = .finalSummary }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("watch.outcome.skip")
                    Button("Next") {
                        if let next = WatchOutcomeBeat(rawValue: beat.rawValue + 1) {
                            beat = next
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(IronroadStyle.phoneBronze)
                    .accessibilityIdentifier("watch.outcome.next")
                }
                .font(IronroadStyle.gameFont(size: 13))
            } else {
                Button(outcome.presentation.actionTitle) { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(IronroadStyle.phoneBronze)
                    .font(IronroadStyle.gameFont(size: 14))
                    .accessibilityIdentifier("watch.outcome.action")
            }
        }
        .padding(.horizontal, 5)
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
            Text("+\(xp(outcome.totalXP)) XP")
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
                Text("SKILL XP")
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
        .scrollIndicators(.hidden)
    }

    private func finalSummary(_ outcome: WorkoutOutcomePayload) -> some View {
        VStack(spacing: 5) {
            WatchOutcomeIcon(token: outcome.presentation.iconToken)
                .frame(width: 38, height: 38)
            Text(outcome.workoutTitle)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text("+\(xp(outcome.totalXP)) XP")
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.levelUp)
            Text("Total level \(outcome.totalLevelAfter)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IronroadStyle.cream)
            Text(outcome.finalizedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 9))
                .foregroundStyle(IronroadStyle.muted)
        }
        .accessibilityElement(children: .combine)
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
