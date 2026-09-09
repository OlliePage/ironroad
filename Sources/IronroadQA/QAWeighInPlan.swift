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
        // Canonicalise default clock precision once. Explicit dates must
        // survive the API's millisecond representation without losing data.
        let dateJSON = try APIJSONCoding.encode(date)
        let resolvedDate = try APIJSONCoding.decode(Date.self, from: dateJSON)
        guard measuredAt == nil || date == resolvedDate else {
            throw BodyMassValidationError.invalidMeasuredAt
        }
        let id = readingID ?? BodyMassReadings.readingIDPrefix + makeID().uuidString.lowercased()
        request = BodyMassReadingRequest(readingID: id, kilograms: kilograms,
            measuredAt: resolvedDate, source: .manual)
        try BodyMassReadings.validate(request, now: now)
        let wireDate = try JSONDecoder().decode(String.self, from: dateJSON)
        retryArguments = ["weigh-in", String(kilograms), "--at", wireDate, "--id", id]
    }
}
