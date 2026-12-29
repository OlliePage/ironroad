import Foundation

public struct BodyMassSample: Sendable, Equatable {
    public let readingID: String
    public let kilograms: Double
    public let measuredAt: Date

    public init(readingID: String, kilograms: Double, measuredAt: Date) {
        self.readingID = readingID
        self.kilograms = kilograms
        self.measuredAt = measuredAt
    }
}

/// Dated scoring input. A stale measurement remains a valid last-known
/// fallback; the badge evaluator has its own independent freshness rule.
public enum BodyMass {
    public static let windowDays: Double = 7
    /// What lifts are counted at for a player who deleted every weigh-in: the
    /// weight a fight already takes for someone it knows none of.
    public static let neutralKilograms: Double = 80
    public static let windowSeconds: TimeInterval = windowDays * 86_400
    /// Original S2 assumption; rejected inputs are never clamped.
    public static let minimumKilograms: Double = 40
    public static let maximumKilograms: Double = 250
    public static let maximumFutureSkewSeconds: TimeInterval = 300
    public static let maximumBodyBytes = 2_048

    public struct Summary: Sendable, Equatable {
        public let averageKilograms: Double
        public let latest: BodyMassSample
    }

    public static func validate(kilograms: Double) -> Bool {
        kilograms.isFinite && (minimumKilograms...maximumKilograms).contains(kilograms)
    }

    /// The API uses four-digit ISO8601 years. Bounding finite dates to that
    /// representable range also prevents epoch-day integer conversion traps.
    public static func isRepresentable(_ date: Date) -> Bool {
        let seconds = date.timeIntervalSince1970
        return seconds.isFinite && (-62_135_596_800...253_402_300_799.999).contains(seconds)
    }

    public static func average(readings: [BodyMassSample], endingAt: Date) -> Double? {
        summary(readings: readings, endingAt: endingAt)?.averageKilograms
    }

    public static func summary(readings: [BodyMassSample], endingAt: Date) -> Summary? {
        guard isRepresentable(endingAt) else { return nil }
        // Fixed summation order makes shuffled arrivals give exactly the
        // same floating-point result. The store uses this same pure fold.
        let eligible = readings.filter {
            validate(kilograms: $0.kilograms) && isRepresentable($0.measuredAt) && $0.measuredAt <= endingAt
        }.sorted {
            ($0.measuredAt, $0.readingID) < ($1.measuredAt, $1.readingID)
        }
        guard let latest = eligible.last else { return nil }
        let lowerBound = endingAt.addingTimeInterval(-windowSeconds)
        let window = eligible.filter { $0.measuredAt > lowerBound }
        let average = window.isEmpty ? latest.kilograms
            : window.reduce(0.0) { $0 + $1.kilograms } / Double(window.count)
        return Summary(averageKilograms: average, latest: latest)
    }
}

public enum BodyMassValidationError: String, Error, Equatable, Sendable {
    case malformedReadingID = "malformed_reading_id"
    case kilogramsOutOfRange = "kilograms_out_of_range"
    case unknownSource = "unknown_source"
    case invalidMeasuredAt = "invalid_measured_at"
    case measuredInTheFuture = "measured_in_the_future"
    case invalidServerTime = "invalid_server_time"
}

public enum BodyMassReadings {
    public static let readingIDPrefix = "mass-"
    public static func newReadingID() -> String { readingIDPrefix + UUID().uuidString.lowercased() }
    public static let readingIDPattern = #"\Amass-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z"#

    public static func validate(_ request: BodyMassReadingRequest, now: Date) throws(BodyMassValidationError) {
        guard let match = request.readingID.range(of: readingIDPattern, options: .regularExpression),
              match == request.readingID.startIndex..<request.readingID.endIndex else {
            throw .malformedReadingID
        }
        guard BodyMass.validate(kilograms: request.kilograms) else { throw .kilogramsOutOfRange }
        guard BodyMass.isRepresentable(now) else { throw .invalidServerTime }
        guard BodyMass.isRepresentable(request.measuredAt) else { throw .invalidMeasuredAt }
        guard request.measuredAt.timeIntervalSince(now) <= BodyMass.maximumFutureSkewSeconds else {
            throw .measuredInTheFuture
        }
    }
}
