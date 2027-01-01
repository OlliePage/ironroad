import Foundation

/// One set of a workout made in Ironroad. The same shape is used for what was
/// planned, what was done last time and what is sent. `kind` is "normal",
/// "warmup", "failure" or "dropset", as Hevy names them.
public struct LoggedSet: Codable, Sendable, Equatable {
    public let kind: String
    public let weightKilograms: Double?
    public let repetitions: Int?
    public let durationSeconds: Double?
    public let distanceMetres: Double?

    public init(kind: String, weightKilograms: Double? = nil, repetitions: Int? = nil, durationSeconds: Double? = nil,
                distanceMetres: Double? = nil) {
        self.kind = kind
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.durationSeconds = durationSeconds
        self.distanceMetres = distanceMetres
    }
}

/// A finished lifting workout, as the app sends it. The server keeps the bytes
/// it was sent, so a later version is a new `schemaVersion`, never a changed
/// meaning for an old field.
public struct LoggedWorkoutSubmission: Codable, Sendable, Equatable {
    public struct Exercise: Codable, Sendable, Equatable {
        /// Any string, an exercise of the player's own ("own-…") included. One
        /// the server cannot look up is kept and scores nothing.
        public let templateID: String
        public let title: String
        public let supersetID: Int?
        public let sets: [LoggedSet]

        public init(templateID: String, title: String, supersetID: Int?, sets: [LoggedSet]) {
            self.templateID = templateID
            self.title = title
            self.supersetID = supersetID
            self.sets = sets
        }
    }

    public let schemaVersion: Int
    /// A lowercase UUID the app makes when the workout starts, so that sending
    /// it again is the same workout.
    public let id: String
    public let routineID: String?
    public let title: String
    public let startedAt: Date
    public let endedAt: Date
    /// The player has been told this one is already in the Log and wants both.
    public let keepBoth: Bool
    public let exercises: [Exercise]
    /// The plan it was started from, which it settles. Sent only for one that
    /// `GET /train` named, for an older server refuses a key it does not know.
    public let planID: String?
    /// The exercises and sets planned at START and not done. Missing where all were, so that an older server, which
    /// refuses a key it does not know, is sent nothing new for those (`withoutLeftOut`).
    public let leftOut: [LeftOutLift]?
    /// One index in the accepted RookWager.sets per sent set (in exercise order).
    /// -1 leaves a warm-up or extra set out of the wager. Skipped slots are absent.
    public let rookSlots: [Int]?
    /// Explicit acceptance of a free profile match. An invitation alone is not consent.
    public let rookPracticeSlots: [Int]?
    public let rookPlanReceipt: UUID?

    public init(schemaVersion: Int, id: String, routineID: String?, title: String, startedAt: Date, endedAt: Date,
                keepBoth: Bool, exercises: [Exercise], planID: String? = nil, leftOut: [LeftOutLift]? = nil,
                rookSlots: [Int]? = nil, rookPracticeSlots: [Int]? = nil, rookPlanReceipt: UUID? = nil) {
        self.rookPlanReceipt = rookPlanReceipt
        self.schemaVersion = schemaVersion
        self.id = id
        self.routineID = routineID
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.keepBoth = keepBoth
        self.exercises = exercises
        self.planID = planID
        self.leftOut = leftOut
        self.rookSlots = rookSlots
        self.rookPracticeSlots = rookPracticeSlots
    }

    /// Older servers strictly reject new fields. Preserve every other part of the log.
    public static func withoutRookPractice(_ body: Data) -> Data? {
        guard let sent = try? APIJSONCoding.decode(Self.self, from: body), sent.rookPracticeSlots != nil else { return nil }
        return try? APIJSONCoding.encode(Self(
            schemaVersion: sent.schemaVersion, id: sent.id, routineID: sent.routineID, title: sent.title, startedAt: sent.startedAt,
            endedAt: sent.endedAt, keepBoth: sent.keepBoth, exercises: sent.exercises, planID: sent.planID,
            leftOut: sent.leftOut, rookSlots: sent.rookSlots))
    }

    /// The bytes of the same workout for a server that does not know `leftOut`. Nil where it has none.
    public static func withoutLeftOut(_ body: Data) -> Data? {
        guard let sent = try? APIJSONCoding.decode(Self.self, from: body), sent.leftOut != nil else { return nil }
        return try? APIJSONCoding.encode(Self(
            schemaVersion: sent.schemaVersion, id: sent.id, routineID: sent.routineID, title: sent.title, startedAt: sent.startedAt,
            endedAt: sent.endedAt, keepBoth: sent.keepBoth, exercises: sent.exercises, planID: sent.planID,
            rookSlots: sent.rookSlots, rookPracticeSlots: sent.rookPracticeSlots, rookPlanReceipt: sent.rookPlanReceipt))
    }
}

public enum LoggedWorkoutLimits {
    public static let planIDBytes = 64
    public static let exercises = 40
    public static let setsPerExercise = 30
    public static let sets = 500
    public static let bodyBytes = 65_536
    public static let kilograms = 1_000.0
    public static let repetitions = 1_000
    /// In one set. Above it a sum of distances could pass what a number holds,
    /// and the Log could not show the workout.
    public static let metres = 1_000_000.0
    /// The shortest set, in seconds. A hold is scored by its time divided, which
    /// must not come to nothing.
    public static let shortest = 0.001
    /// Seconds: the longest workout, how long ago one may have ended, and how
    /// far ahead of the server the phone's clock may be.
    public static let length = 86_400.0
    public static let age = 2_592_000.0
    public static let ahead = 120.0
}

public enum LoggedWorkoutError: Error, Equatable {
    /// The name of the field, never its value.
    case invalid(String)
}

public enum LoggedWorkouts {
    public static let schemaVersion = 1
    public static let idPrefix = "ironroad-"
    public static let kinds: Set<String> = ["normal", "warmup", "failure", "dropset"]
    /// How long a workout with no start time is taken to have been, in seconds.
    public static let assumedLength: Double = 3_600

    public static func workoutID(for submissionID: String) -> String { idPrefix + submissionID }

    public static func isLoggedHere(workoutID: String) -> Bool { workoutID.hasPrefix(idPrefix) }

    /// The submission with its end no later than `now`: a phone's clock may be
    /// a little fast, and nothing is scored in the future.
    public static func validate(_ submission: LoggedWorkoutSubmission, now: Date) throws -> LoggedWorkoutSubmission {
        func require(_ holds: Bool, _ field: String) throws {
            guard holds else { throw LoggedWorkoutError.invalid(field) }
        }
        try require(submission.schemaVersion == schemaVersion, "schemaVersion")
        try require(UUID(uuidString: submission.id)?.uuidString.lowercased() == submission.id, "id")
        try require((1...LoggedWorkoutLimits.exercises).contains(submission.exercises.count), "exercises")
        try require(submission.exercises.reduce(0) { $0 + $1.sets.count } <= LoggedWorkoutLimits.sets, "sets")
        // SQLite ends a text at a NUL. A title that came back empty would stop
        // every Energy cost of the player's from being read.
        func isWhole(_ text: String) -> Bool { !text.utf8.contains(0) }
        try require(isWhole(submission.title), "title")
        try require(isWhole(submission.routineID ?? ""), "routineID")
        if let planID = submission.planID {
            try require(isWhole(planID) && (1...LoggedWorkoutLimits.planIDBytes).contains(planID.utf8.count), "planID")
        }
        if let leftOut = submission.leftOut {
            try require(leftOut.count <= LoggedWorkoutLimits.exercises
                        && leftOut.allSatisfy { $0.isPossible && isWhole($0.templateID) && isWhole($0.title) }, "leftOut")
        }
        for exercise in submission.exercises {
            try require(!exercise.templateID.isEmpty && isWhole(exercise.templateID), "templateID")
            try require(isWhole(exercise.title), "title")
            try require((1...LoggedWorkoutLimits.setsPerExercise).contains(exercise.sets.count), "sets")
            for set in exercise.sets {
                if let field = set.fieldOutOfBounds { throw LoggedWorkoutError.invalid(field) }
                try require(set.repetitions != nil || set.durationSeconds != nil || set.distanceMetres != nil, "sets")
            }
        }
        try require(submission.endedAt <= now.addingTimeInterval(LoggedWorkoutLimits.ahead), "endedAt")
        let endedAt = min(submission.endedAt, now)
        let length = endedAt.timeIntervalSince(submission.startedAt)
        try require(length >= 0 && length <= LoggedWorkoutLimits.length, "endedAt")
        try require(now.timeIntervalSince(endedAt) <= LoggedWorkoutLimits.age, "endedAt")
        return LoggedWorkoutSubmission(
            schemaVersion: submission.schemaVersion, id: submission.id, routineID: submission.routineID,
            title: submission.title, startedAt: submission.startedAt, endedAt: endedAt, keepBoth: submission.keepBoth,
            exercises: submission.exercises, planID: submission.planID, leftOut: submission.leftOut, rookSlots: submission.rookSlots,
            rookPracticeSlots: submission.rookPracticeSlots, rookPlanReceipt: submission.rookPlanReceipt)
    }

    /// Two lifting workouts that share at least half the shorter one's time are
    /// one workout, whichever app or device recorded them.
    public static func sameWorkout(_ a: DateInterval, _ b: DateInterval) -> Bool {
        let shared = min(a.end, b.end).timeIntervalSince(max(a.start, b.start))
        return shared >= 0 && shared * 2 >= min(a.duration, b.duration)
    }

    /// Whether what was logged here in the same time holds enough of a workout
    /// from Hevy to be the same one: half its sets. The player is not asked, so
    /// a set or two tried here must not cost them an hour logged in Hevy.
    public static func isCopy(sets theirs: Int, ofSetsLoggedHere ours: Int) -> Bool { ours * 2 >= theirs }
}

/// What the server answers when it has a logged workout. `pending` means it is
/// kept and its XP is still to come.
public struct LoggedWorkoutReceipt: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable { case scored, pending }

    public let schemaVersion: Int
    public let workoutID: String
    public let state: State
    public let duplicate: Bool
    public let resultID: String?
    /// It is `pending` until the player has said what they weigh, and nothing
    /// else will bring its XP. Missing otherwise, and from an older server.
    public let needsWeight: Bool?

    public init(schemaVersion: Int, workoutID: String, state: State, duplicate: Bool, resultID: String?, needsWeight: Bool? = nil) {
        self.schemaVersion = schemaVersion
        self.workoutID = workoutID
        self.state = state
        self.duplicate = duplicate
        self.resultID = resultID
        self.needsWeight = needsWeight
    }
}

/// The whole body of the 409 that says this workout is already in the Log. It
/// keeps the usual `error` object and names the one that is there, so the
/// player can be asked which to keep.
public struct AlreadyInLogPayload: Codable, Sendable, Equatable {
    public struct Failure: Codable, Sendable, Equatable {
        public let code: String
        public let message: String

        public init(code: String, message: String) {
            self.code = code
            self.message = message
        }
    }

    public let error: Failure
    public let workoutID: String
    public let title: String
    public let startedAt: Date
    /// When its row in the Log says it ended. A server from before 28 December
    /// 2026 does not send it, and a question kept on a phone from then lacks it.
    public let endedAt: Date?

    public init(error: Failure, workoutID: String, title: String, startedAt: Date, endedAt: Date? = nil) {
        self.error = error
        self.workoutID = workoutID
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}
