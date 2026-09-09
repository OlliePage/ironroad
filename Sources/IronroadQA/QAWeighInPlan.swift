import Foundation
import IronroadCore

/// Freezes the complete write before transport. The printed retry command
/// reproduces the identical body, even after the QA clock has moved.
public struct QAWeighInPlan: Sendable, Equatable {
    public let request: BodyMassReadingRequest
    public let retryArguments: [String]

    public init(kilograms: Double, measuredAt: Date?, readingID: String?, now: Date,
        makeID: @Sendable () -> UUID = UUID.init) throws {
        let date = measuredAt ?? now
        guard BodyMass.isRepresentable(date) else { throw BodyMassValidationError.invalidMeasuredAt }
        // QA's ISO8601 clock codec represents whole seconds. Freeze to that
        // precision before POST, so displayed retry data is lossless.
        let resolvedDate = Date(timeIntervalSince1970: floor(date.timeIntervalSince1970))
        let id = readingID ?? BodyMassReadings.readingIDPrefix + makeID().uuidString.lowercased()
        request = BodyMassReadingRequest(readingID: id, kilograms: kilograms,
            measuredAt: resolvedDate, source: .manual)
        try BodyMassReadings.validate(request, now: now)
        let formatter = ISO8601DateFormatter()
        retryArguments = ["weigh-in", String(kilograms), "--at", formatter.string(from: resolvedDate), "--id", id]
    }
}
