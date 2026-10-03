import IronroadCore

public enum LampRitualPhase: Equatable, Sendable {
    case choosing
    case selected(Skill)
    case submitting(Skill)
    case revealing(LampRitualOutcome)
    case result(LampRitualOutcome)
    case failed(LampRitualFailure)
}

public enum LampRitualEvent: Equatable, Sendable {
    case select(Skill)
    case deselect
    case holdCompleted
    case confirmed(LampRitualOutcome)
    case failed(LampRitualFailure)
    case revealFinished
    case rubAnother
    case dismissFailure
}

/// The ritual's screen states. The spend itself lives in the book; this
/// only decides what the player sees, so a late or repeated event can never
/// move the screen somewhere that would invite a second spend.
public enum LampRitualFlow {
    public static func reduce(_ phase: LampRitualPhase, _ event: LampRitualEvent) -> LampRitualPhase {
        switch (phase, event) {
        case (.choosing, .select(let skill)), (.selected, .select(let skill)): .selected(skill)
        case (.selected, .deselect): .choosing
        case (.selected(let skill), .holdCompleted): .submitting(skill)
        // A replay of an earlier rub is a confirmation, not a new reward, so it skips the celebration.
        case (.submitting, .confirmed(let outcome)), (.failed, .confirmed(let outcome)):
            outcome.duplicate ? .result(outcome) : .revealing(outcome)
        case (.submitting, .failed(let failure)): .failed(failure)
        // Only a server-proven outcome may leave Check result: a refusal settles the request, whereas
        // "not sent" or a missing key would make the screen dismissable while the spend is still unknown.
        case (.failed(let current), .failed(let failure)):
            !current.needsCheckResult || failure.needsCheckResult || failure == .refused ? .failed(failure) : phase
        case (.revealing(let outcome), .revealFinished): .result(outcome)
        case (.result, .rubAnother): .choosing
        case (.failed(let failure), .dismissFailure): failure.needsCheckResult ? phase : .choosing
        default: phase
        }
    }

    public static func initialPhase(hasPendingRequest: Bool, isStorageBlocked: Bool) -> LampRitualPhase {
        if isStorageBlocked { return .failed(.recoveryBlocked) }
        return hasPendingRequest ? .failed(.unconfirmed) : .choosing
    }

    public static func offersRubAnother(left: Int?, stockFresh: Bool, levelsLive: Bool) -> Bool {
        stockFresh && levelsLive && (left ?? 0) > 0
    }
}
