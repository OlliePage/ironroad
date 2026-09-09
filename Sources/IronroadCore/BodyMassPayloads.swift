import Foundation

public enum BodyMassSource: String, Codable, Sendable, Equatable {
    case manual
    case healthKit = "healthkit"

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let value = Self(rawValue: raw) else { throw BodyMassValidationError.unknownSource }
        self = value
    }
}

public struct BodyMassReadingRequest: Codable, Sendable, Equatable {
    public let readingID: String
    public let kilograms: Double
    public let measuredAt: Date
    public let source: BodyMassSource

    public init(readingID: String, kilograms: Double, measuredAt: Date, source: BodyMassSource) {
        self.readingID = readingID
        self.kilograms = kilograms
        self.measuredAt = measuredAt
        self.source = source
    }
}

public struct BodyMassLatestPayload: Codable, Sendable, Equatable {
    public let readingID: String
    public let kilograms: Double
    public let measuredAt: Date
    public let source: BodyMassSource

    public init(readingID: String, kilograms: Double, measuredAt: Date, source: BodyMassSource) {
        self.readingID = readingID
        self.kilograms = kilograms
        self.measuredAt = measuredAt
        self.source = source
    }
}

public struct BodyMassStatePayload: Codable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, asOf, averageKilograms, latest, windowDays, source
    }
    public let schemaVersion: Int
    /// Server time for this resolution, distinct from the raw measurement date.
    public let asOf: Date
    public let averageKilograms: Double
    public let latest: BodyMassLatestPayload?
    public let windowDays: Double
    public let source: BodyMassReading.Source

    public init(schemaVersion: Int = 1, asOf: Date, averageKilograms: Double,
                latest: BodyMassLatestPayload?, windowDays: Double = BodyMass.windowDays,
                source: BodyMassReading.Source) {
        self.schemaVersion = schemaVersion
        self.asOf = asOf
        self.averageKilograms = averageKilograms
        self.latest = latest
        self.windowDays = windowDays
        self.source = source
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(asOf, forKey: .asOf)
        try container.encode(averageKilograms, forKey: .averageKilograms)
        try container.encode(latest, forKey: .latest)
        try container.encode(windowDays, forKey: .windowDays)
        try container.encode(source, forKey: .source)
    }
}

public struct BodyMassReceiptPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let readingID: String
    public let kilograms: Double
    public let measuredAt: Date
    public let source: BodyMassSource
    public let duplicate: Bool
    public let replayed: Bool
    /// Original committed audit; retrying an input never creates another run.
    public let projectionRunID: Int64
    public let state: BodyMassStatePayload

    public init(schemaVersion: Int = 1, readingID: String, kilograms: Double,
                measuredAt: Date, source: BodyMassSource, duplicate: Bool,
                replayed: Bool, projectionRunID: Int64, state: BodyMassStatePayload) {
        self.schemaVersion = schemaVersion
        self.readingID = readingID
        self.kilograms = kilograms
        self.measuredAt = measuredAt
        self.source = source
        self.duplicate = duplicate
        self.replayed = replayed
        self.projectionRunID = projectionRunID
        self.state = state
    }
}
