import IronroadCore
import Foundation

/// What the Settings page says about the Health workout connection.
enum CardioAwardConnectionState: String, Codable, Sendable, Equatable {
    case notEnabled
    case enabledNoData
    case active
    case needsAttention
    case unavailable

    var title: String {
        switch self {
        case .notEnabled: "Off"
        case .enabledNoData: "Waiting for a recorded workout"
        case .active: "Scoring recorded workouts"
        case .needsAttention: "Needs attention"
        case .unavailable: "Apple Health unavailable"
        }
    }

    var detail: String { detail(on: DeviceWords.kind) }

    func detail(on device: String) -> String {
        switch self {
        case .notEnabled:
            "Workouts recorded in Apple Health are not read."
        case .enabledNoData:
            "Apple Health access is on. The next workout recorded there will be scored."
        case .active:
            "Heart-rate readings stay on this \(device). Ironroad's server gets the type, times, distance, climb and power, plus one XP figure if heart rate is used."
        case .needsAttention:
            "The last read from Apple Health failed. Check Health access for Ironroad in Settings."
        case .unavailable:
            "This device has no Health data to read."
        }
    }
}

/// Where the maximum heart rate the bands are measured against came from.
enum CardioMaximumHeartRateSource: String, Codable, Sendable, Equatable {
    /// The highest rate held for half a minute inside a workout recorded
    /// in Health during the last year.
    case recordedWorkouts
    /// 220 minus age, because Health had no usable workout heart rate.
    case ageFormula
    /// Entered by hand in Settings.
    case manual

    var title: String {
        switch self {
        case .recordedWorkouts: "held in a recorded workout this year"
        case .ageFormula: "from your age, no workout heart rate in Health"
        case .manual: "set by you"
        }
    }
}

/// Where the resting heart rate the reserve scale measures from came from.
enum CardioRestingHeartRateSource: String, Codable, Sendable, Equatable {
    /// The median of the daily resting rates the Watch wrote to Health
    /// over the last fortnight.
    case health
    /// The scoring version's assumed figure, because Health had no resting
    /// rate to read.
    case assumed
    /// Entered by hand in Settings.
    case manual

    var title: String {
        switch self {
        case .health: "Health's resting rate over the last fortnight"
        case .assumed: "assumed, no resting rate in Health"
        case .manual: "set by you"
        }
    }
}

/// Where one recorded workout is on its way to becoming an award.
enum CardioAwardWorkoutState: String, Codable, Sendable, Equatable {
    /// Read from Health, but not yet scorable: its heart-rate series or
    /// energy figure has not arrived, or body mass is unknown for the
    /// kilocalorie fallback. Retried each refresh until a deadline.
    case awaitingEvidence
    /// Scored; its exact request body sits in the outbox until the server
    /// answers.
    case queued
    /// The server recorded it (or already held it).
    case recorded
    /// Never scored, with a note saying why.
    case skipped
}

/// Everything remembered about a recorded workout. Deliberately no heart
/// rate: samples are read, scored and forgotten; only the finished figure
/// stays.
struct CardioAwardWorkoutRecord: Codable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey {
        case state, activity, start, end, awardID, skill, xp, note, updatedAt
        case randomEventAwardAccepted, points, scoredMinutes
        // Keep the shipped document key; intensityBasis identifies its scale.
        case medianIntensityPercent = "medianPercentOfMaximum"
        case maximumHeartRate, bandMinutes, intensityBasis, restingHeartRate
        case hadSecondTry, firstSeenAt, visitorSkill, visitorSkillPaid
    }

    var state: CardioAwardWorkoutState
    let activity: CardioActivity
    let start: Date
    let end: Date
    var awardID: String?
    var skill: Skill?
    var xp: Double?
    var note: String?
    var updatedAt: Date
    /// How the score was reached, kept so a person can compare the app's
    /// reading of a session with what Fitness showed them. Optional so
    /// documents written before these existed still decode.
    /// Only a matching accepted receipt authorises an event attestation. Conflicts do not.
    var randomEventAwardAccepted: Bool? = nil
    var points: Double? = nil
    var scoredMinutes: Double? = nil
    /// The median on the scale in use (`intensityBasis`).
    var medianIntensityPercent: Double? = nil
    var maximumHeartRate: Double? = nil
    var bandMinutes: CardioWorkoutScoring.BandMinutes? = nil
    /// The scale the bands were measured on, and the resting rate the
    /// reserve scale measured from; nil for awards scored before v4 and on
    /// the kilocalorie path.
    var intensityBasis: CardioXP.IntensityBasis? = nil
    var restingHeartRate: Double? = nil
    /// Set once a refused activity has been looked at again
    /// (`HealthActivitySecondTry`), so that a second refusal stands.
    var hadSecondTry: Bool? = nil
    /// When this device first read the workout, which can be days after it
    /// ended. Absent from records saved before 27 December 2026.
    var firstSeenAt: Date? = nil
    /// The one skill a visitor who asks for minutes counts this outing for,
    /// and whether the server has paid it. The Roadwarden goes by `skill` and
    /// `randomEventAwardAccepted`. Absent from records saved before 29 December
    /// 2026, which no such visit can be waiting for.
    var visitorSkill: Skill? = nil
    var visitorSkillPaid: Bool? = nil
}

/// A queued `POST /awards/derived`, with the exact bytes that will be sent.
/// A retry after a lost response must be byte-identical so the server
/// answers `duplicate` rather than `conflict`; the request is kept beside
/// the bytes only for display, and is always the decoded form of them.
struct CardioAwardOutboxRequest: Codable, Sendable, Equatable {
    static let requiredKeys: Set<String> = [
        "awardID", "source", "skill", "xp", "occurredAt", "formulaVersion"
    ]
    /// Sent together with a mindful sitting, or not at all.
    static let sittingKeys: Set<String> = ["startedAt", "creditedMinutes", "localDay"]

    let body: Data
    let request: DerivedAwardRequest

    init(request: DerivedAwardRequest) throws {
        let body = try APIJSONCoding.encode(request)
        // Canonical form: what the server will decode, with `occurredAt` at
        // the wire's millisecond precision, so `validated()` can compare
        // the two without a false mismatch on sub-millisecond dates.
        self.body = body
        self.request = try APIJSONCoding.decode(DerivedAwardRequest.self, from: body)
        _ = try validated()
    }

    func validated() throws -> Self {
        guard body.count <= DerivedAwardConstants.default.maximumBodyBytes,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              Set(object.keys) == Self.requiredKeys || Set(object.keys) == Self.requiredKeys.union(Self.sittingKeys),
              let decoded = try? APIJSONCoding.decode(DerivedAwardRequest.self, from: body),
              decoded == request,
              DerivedAwards.isDerivedAwardID(request.awardID)
        else {
            throw CardioAwardPersistenceError.invalidDocument
        }
        return self
    }
}

struct CardioAwardRecordedSummary: Codable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey {
        case awardID, skill, xp, occurredAt, recordedAt, duplicate
        case points, scoredMinutes
        // Keep the shipped document key; intensityBasis identifies its scale.
        case medianIntensityPercent = "medianPercentOfMaximum"
        case maximumHeartRate, bandMinutes, intensityBasis, restingHeartRate
    }

    let awardID: String
    let skill: Skill
    let xp: Double
    let occurredAt: Date
    let recordedAt: Date
    /// True when the server already held this award: a retry after a lost
    /// response, or a re-read of a workout scored before.
    let duplicate: Bool
    /// The scoring details shown beside the toggle; optional so summaries
    /// written before they existed still decode.
    var points: Double? = nil
    var scoredMinutes: Double? = nil
    var medianIntensityPercent: Double? = nil
    var maximumHeartRate: Double? = nil
    var bandMinutes: CardioWorkoutScoring.BandMinutes? = nil
    var intensityBasis: CardioXP.IntensityBasis? = nil
    var restingHeartRate: Double? = nil
}

struct CardioAwardLocalDocument: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1
    /// What a hand-entered maximum may be. Below 100 no adult's maximum
    /// lies; above 230 none has been recorded. **Assumption.**
    static let manualMaximumRange: ClosedRange<Double> = 100...230
    /// What a hand-entered resting rate may be. Below 30 is a trained
    /// athlete asleep; above 100 is not rest. **Assumption.**
    static let manualRestingRange: ClosedRange<Double> = 30...100

    var schemaVersion: Int
    var storeInstanceID: String
    var revision: Int64
    /// Workouts recorded before this instant are never read. Set when the
    /// connection is enabled, a fortnight back (`CardioAwardStore.Constants`).
    var activationAt: Date
    var enabled: Bool
    var presentationState: CardioAwardConnectionState
    var healthKitAnchor: Data?
    var lastRefreshFailed: Bool
    /// The server's seven-day body-mass average, for the kilocalorie
    /// fallback only, with when it was read.
    var bodyMassKilograms: Double?
    var bodyMassReadAt: Date?
    /// The resolved maximum heart rate (the sustained maximum from recorded
    /// workouts, the age formula, or the manual figure), with when it was
    /// read and where it came from.
    var maximumHeartRate: Double?
    var maximumHeartRateReadAt: Date?
    var maximumHeartRateSource: CardioMaximumHeartRateSource? = nil
    /// A figure set by hand in Settings. Takes precedence over Health while
    /// present; nil returns to Health's figure.
    var maximumHeartRateOverride: Double? = nil
    /// The resting heart rate the reserve scale measures from (Health's
    /// fortnight median, the version's assumption, or the manual figure),
    /// with when it was read and where it came from. Optional so documents
    /// written before v4 still decode.
    var restingHeartRate: Double? = nil
    var restingHeartRateReadAt: Date? = nil
    var restingHeartRateSource: CardioRestingHeartRateSource? = nil
    /// A resting rate set by hand in Settings. Takes precedence over
    /// Health while present; nil returns to Health's figure.
    var restingHeartRateOverride: Double? = nil
    var workoutsByID: [String: CardioAwardWorkoutRecord]
    var outboxByAwardID: [String: CardioAwardOutboxRequest]
    /// Stage 3: queued `POST /activities/health` submissions, keyed by
    /// `submissionID` ("health-<uuid>"). Decoded as empty when the key is
    /// absent (`init(from:)` below), so a document saved before this stage
    /// still loads: `queuedLegacyAwardStillSendsIdenticalBytesAfterUpgrade`.
    var activityOutboxBySubmissionID: [String: HealthActivityOutboxRequest]
    var recordedAwardCount: Int
    var lastRecordedAward: CardioAwardRecordedSummary?
    /// True until this player has been asked, on this device, what Apple Health
    /// may count. Nil once they have, and in a document from before 29 December 2026.
    var healthIsUnasked: Bool? = nil

    init(activationAt: Date) {
        schemaVersion = Self.currentSchemaVersion
        storeInstanceID = UUID().uuidString.lowercased()
        revision = 0
        self.activationAt = activationAt
        enabled = false
        presentationState = .notEnabled
        healthKitAnchor = nil
        lastRefreshFailed = false
        bodyMassKilograms = nil
        bodyMassReadAt = nil
        maximumHeartRate = nil
        maximumHeartRateReadAt = nil
        workoutsByID = [:]
        outboxByAwardID = [:]
        activityOutboxBySubmissionID = [:]
        recordedAwardCount = 0
        lastRecordedAward = nil
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, storeInstanceID, revision, activationAt, enabled, presentationState,
             healthKitAnchor, lastRefreshFailed, bodyMassKilograms, bodyMassReadAt,
             maximumHeartRate, maximumHeartRateReadAt, maximumHeartRateSource, maximumHeartRateOverride,
             restingHeartRate, restingHeartRateReadAt, restingHeartRateSource, restingHeartRateOverride,
             workoutsByID, outboxByAwardID, activityOutboxBySubmissionID, recordedAwardCount, lastRecordedAward, healthIsUnasked
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        storeInstanceID = try container.decode(String.self, forKey: .storeInstanceID)
        revision = try container.decode(Int64.self, forKey: .revision)
        activationAt = try container.decode(Date.self, forKey: .activationAt)
        enabled = try container.decode(Bool.self, forKey: .enabled)
        presentationState = try container.decode(CardioAwardConnectionState.self, forKey: .presentationState)
        healthKitAnchor = try container.decodeIfPresent(Data.self, forKey: .healthKitAnchor)
        lastRefreshFailed = try container.decode(Bool.self, forKey: .lastRefreshFailed)
        bodyMassKilograms = try container.decodeIfPresent(Double.self, forKey: .bodyMassKilograms)
        bodyMassReadAt = try container.decodeIfPresent(Date.self, forKey: .bodyMassReadAt)
        maximumHeartRate = try container.decodeIfPresent(Double.self, forKey: .maximumHeartRate)
        maximumHeartRateReadAt = try container.decodeIfPresent(Date.self, forKey: .maximumHeartRateReadAt)
        maximumHeartRateSource = try container.decodeIfPresent(CardioMaximumHeartRateSource.self, forKey: .maximumHeartRateSource)
        maximumHeartRateOverride = try container.decodeIfPresent(Double.self, forKey: .maximumHeartRateOverride)
        restingHeartRate = try container.decodeIfPresent(Double.self, forKey: .restingHeartRate)
        restingHeartRateReadAt = try container.decodeIfPresent(Date.self, forKey: .restingHeartRateReadAt)
        restingHeartRateSource = try container.decodeIfPresent(CardioRestingHeartRateSource.self, forKey: .restingHeartRateSource)
        restingHeartRateOverride = try container.decodeIfPresent(Double.self, forKey: .restingHeartRateOverride)
        workoutsByID = try container.decode([String: CardioAwardWorkoutRecord].self, forKey: .workoutsByID)
        outboxByAwardID = try container.decode([String: CardioAwardOutboxRequest].self, forKey: .outboxByAwardID)
        activityOutboxBySubmissionID = try container.decodeIfPresent(
            [String: HealthActivityOutboxRequest].self, forKey: .activityOutboxBySubmissionID
        ) ?? [:]
        recordedAwardCount = try container.decode(Int.self, forKey: .recordedAwardCount)
        lastRecordedAward = try container.decodeIfPresent(CardioAwardRecordedSummary.self, forKey: .lastRecordedAward)
        healthIsUnasked = try container.decodeIfPresent(Bool.self, forKey: .healthIsUnasked)
    }

    func validated() throws -> Self {
        guard schemaVersion == Self.currentSchemaVersion,
              !storeInstanceID.isEmpty,
              revision >= 0,
              activationAt.timeIntervalSince1970.isFinite,
              recordedAwardCount >= 0,
              (restingHeartRateOverride.map({
                  $0.isFinite && CardioAwardLocalDocument.manualRestingRange.contains($0)
              }) ?? true),
              workoutsByID.count <= 10_000,
              outboxByAwardID.count <= 1_000,
              activityOutboxBySubmissionID.count <= 1_000,
              maximumHeartRateOverride.map({
                  $0.isFinite && CardioAwardLocalDocument.manualMaximumRange.contains($0)
              }) ?? true
        else {
            throw CardioAwardPersistenceError.invalidDocument
        }
        for (awardID, queued) in outboxByAwardID {
            guard awardID == queued.request.awardID else {
                throw CardioAwardPersistenceError.invalidDocument
            }
            _ = try queued.validated()
        }
        for (submissionID, queued) in activityOutboxBySubmissionID {
            guard submissionID == queued.request.submissionID else {
                throw CardioAwardPersistenceError.invalidDocument
            }
            _ = try queued.validated()
        }
        for (workoutID, record) in workoutsByID {
            guard CardioWorkoutScoring.isValidWorkoutID(workoutID),
                  record.start.timeIntervalSince1970.isFinite,
                  record.end.timeIntervalSince1970.isFinite
            else {
                throw CardioAwardPersistenceError.invalidDocument
            }
        }
        return self
    }
}

/// Stage 3's counterpart to `CardioAwardOutboxRequest`: a queued `POST
/// /activities/health`, with the exact bytes that will be sent. Its
/// encoder always writes all twelve `HealthActivities.keys` (explicit
/// `null` for an absent optional — see `HealthActivitySubmission`'s own
/// `Codable`), so `requiredKeys` is an exact set, not a subset.
struct HealthActivityOutboxRequest: Codable, Sendable, Equatable {
    let body: Data
    let request: HealthActivitySubmission

    init(request: HealthActivitySubmission) throws {
        let body = try APIJSONCoding.encode(request)
        self.body = body
        self.request = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
        _ = try validated()
    }

    func validated() throws -> Self {
        guard body.count <= HealthActivities.maximumBodyBytes,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              Set(object.keys) == Set(HealthActivities.keys),
              let decoded = try? APIJSONCoding.decode(HealthActivitySubmission.self, from: body),
              decoded == request,
              request.submissionID == ActivityAwards.healthRecordID(workoutUUID: request.workoutUUID)
        else {
            throw CardioAwardPersistenceError.invalidDocument
        }
        return self
    }
}

enum CardioAwardPersistenceError: Error {
    case invalidDocument
    case inactiveScope
    case missingApplicationSupportDirectory
}

/// One protected JSON document per server scope, exactly as Energy keeps
/// its ledger: written atomically, excluded from backup, unreadable before
/// first unlock, quarantined rather than overwritten when it will not decode.
actor CardioAwardPersistence {
    enum LoadResult: Sendable {
        case missing
        case loaded(CardioAwardLocalDocument)
        case quarantined
    }

    private let fileManager: FileManager
    private let rootOverride: URL?

    init(fileManager: FileManager = .default, rootOverride: URL? = nil) {
        self.fileManager = fileManager
        self.rootOverride = rootOverride
    }

    func load(scope: String) throws -> LoadResult {
        let url = try fileURL(scope: scope)
        guard fileManager.fileExists(atPath: url.path) else { return .missing }

        // A protected file can be temporarily unreadable before first unlock.
        // That is an I/O failure to retry, not evidence of corrupt contents.
        let data = try Data(contentsOf: url)
        do {
            let document = try JSONDecoder().decode(CardioAwardLocalDocument.self, from: data)
            return .loaded(try document.validated())
        } catch {
            let quarantine = url
                .deletingPathExtension()
                .appendingPathExtension(
                    "invalid-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.lowercased()).json"
                )
            try fileManager.moveItem(at: url, to: quarantine)
            return .quarantined
        }
    }

    /// Only the switch, for whoever must know it before a screen has started
    /// the store. Unlike `load` it moves nothing aside. False without a
    /// document: it was never turned on here. Nil when it cannot be read.
    func savedSwitch(scope: String) -> Bool? {
        struct Saved: Decodable {
            let schemaVersion: Int
            let enabled: Bool
        }
        do {
            let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: fileURL(scope: scope)))
            return saved.schemaVersion == CardioAwardLocalDocument.currentSchemaVersion ? saved.enabled : nil
        } catch CocoaError.fileReadNoSuchFile {
            return false
        } catch {
            return nil
        }
    }

    func save(_ document: CardioAwardLocalDocument, scope: String) throws {
        let document = try document.validated()
        let url = try fileURL(scope: scope)
        let directory = url.deletingLastPathComponent()
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [
                .protectionKey:
                    FileProtectionType.completeUntilFirstUserAuthentication
            ]
        )
        var protectedDirectory = directory
        var directoryValues = URLResourceValues()
        directoryValues.isExcludedFromBackup = true
        try protectedDirectory.setResourceValues(directoryValues)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(document)
        try data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    private func fileURL(scope: String) throws -> URL {
        let root: URL
        if let rootOverride {
            root = rootOverride
        } else if let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first {
            root = applicationSupport
        } else {
            throw CardioAwardPersistenceError.missingApplicationSupportDirectory
        }

        return root
            .appendingPathComponent("Ironroad", isDirectory: true)
            .appendingPathComponent("CardioAwards", isDirectory: true)
            .appendingPathComponent("cardio-\(RecoveryEnergyPersistence.scopeToken(scope)).json")
    }
}
