import Foundation

/// One row from the server's insertion-ordered workout-debit feed.
public struct RecoveryEnergyWorkoutDebitPayload: Codable, Sendable, Equatable, Identifiable {
    public let sequence: Int64
    public let workoutID: String
    public let startedAt: Date?
    public let occurredAt: Date
    public let title: String
    public let cost: Int
    public let formulaVersion: Int

    public var id: Int64 { sequence }

    public init(
        sequence: Int64,
        workoutID: String,
        startedAt: Date? = nil,
        occurredAt: Date,
        title: String,
        cost: Int,
        formulaVersion: Int
    ) {
        self.sequence = sequence
        self.workoutID = workoutID
        self.startedAt = startedAt
        self.occurredAt = occurredAt
        self.title = title
        self.cost = cost
        self.formulaVersion = formulaVersion
    }

    public init(sequence: Int64, debit: RecoveryEnergyWorkoutDebit) {
        self.init(
            sequence: sequence,
            workoutID: debit.workoutID,
            startedAt: debit.startedAt,
            occurredAt: debit.occurredAt,
            title: debit.title,
            cost: debit.cost,
            formulaVersion: debit.formulaVersion
        )
    }

    public var debit: RecoveryEnergyWorkoutDebit {
        RecoveryEnergyWorkoutDebit(
            workoutID: workoutID,
            startedAt: startedAt,
            occurredAt: occurredAt,
            title: title,
            cost: cost,
            formulaVersion: formulaVersion
        )
    }

    public var event: RecoveryEnergyEvent { debit.event }

    @discardableResult
    public func validated() throws -> Self {
        guard sequence > 0 else {
            throw RecoveryEnergyValidationError.invalidSequence(sequence)
        }
        try debit.validated()
        return self
    }

}

/// A cursor-complete page. Cursor order is insertion order; clients replay the
/// derived events separately by `(effectiveAt, id)`.
public struct RecoveryEnergyWorkoutDebitPagePayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let debits: [RecoveryEnergyWorkoutDebitPayload]
    public let nextCursor: Int64
    public let hasMore: Bool

    public init(
        schemaVersion: Int = RecoveryEnergyRules.default.schemaVersion,
        debits: [RecoveryEnergyWorkoutDebitPayload],
        nextCursor: Int64,
        hasMore: Bool
    ) {
        self.schemaVersion = schemaVersion
        self.debits = debits
        self.nextCursor = nextCursor
        self.hasMore = hasMore
    }

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == RecoveryEnergyRules.default.schemaVersion else {
            throw RecoveryEnergyValidationError.unsupportedSchemaVersion(
                schemaVersion
            )
        }
        guard nextCursor >= 0 else {
            throw RecoveryEnergyValidationError.invalidCursor(nextCursor)
        }

        var previous: Int64?
        for debit in debits {
            try debit.validated()
            if let previous, debit.sequence <= previous {
                throw RecoveryEnergyValidationError.nonAscendingSequence
            }
            previous = debit.sequence
        }
        if let last = debits.last, last.sequence != nextCursor {
            throw RecoveryEnergyValidationError.cursorDoesNotMatchPage
        }
        return self
    }

    /// Validates this page against the cursor used to request it. This closes
    /// the trust boundary a shape-only validation cannot: a stale or malformed
    /// server response must never move a client's durable cursor backwards or
    /// skip unseen rows with an empty page.
    @discardableResult
    public func validated(after requestedCursor: Int64) throws -> Self {
        try validated()
        guard requestedCursor >= 0 else {
            throw RecoveryEnergyValidationError.invalidCursor(requestedCursor)
        }
        guard debits.allSatisfy({ $0.sequence > requestedCursor }),
              (!debits.isEmpty || nextCursor == requestedCursor),
              (!hasMore || !debits.isEmpty)
        else {
            throw RecoveryEnergyValidationError.cursorDoesNotMatchPage
        }
        return self
    }
}
