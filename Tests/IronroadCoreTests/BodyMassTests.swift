import Foundation
import Testing

@testable import IronroadCore

@Suite("Dated body mass rules")
struct BodyMassTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let id = "mass-00000000-0000-0000-0000-000000000001"

    private func sample(_ kg: Double, daysAgo: Double, id: String = "a") -> BodyMassSample {
        .init(readingID: id, kilograms: kg, measuredAt: now.addingTimeInterval(-daysAgo * 86_400))
    }

    @Test("The mean includes every reading, using a left-open right-closed week")
    func exactWindow() {
        let readings = [sample(250, daysAgo: 7), sample(70, daysAgo: 7 - 1.0 / 86_400),
                        sample(80, daysAgo: 1), sample(90, daysAgo: 0), sample(200, daysAgo: -1)]
        #expect(BodyMass.average(readings: readings, endingAt: now) == 80)
    }

    @Test("Last-known fallback remains valid long after seven days")
    func indefiniteFallback() {
        #expect(BodyMass.average(readings: [sample(80, daysAgo: 900), sample(90, daysAgo: 800)], endingAt: now) == 90)
        #expect(BodyMass.average(readings: [], endingAt: now) == nil)
        #expect(BodyMass.average(readings: [sample(80, daysAgo: -1)], endingAt: now) == nil)
    }

    @Test("Ties and floating accumulation are independent of arrival order")
    func deterministicTiesAndMean() {
        let readings = [sample(70.1, daysAgo: 1, id: "a"), sample(80.2, daysAgo: 1, id: "c"),
                        sample(90.3, daysAgo: 1, id: "b")]
        let first = BodyMass.summary(readings: readings, endingAt: now)
        #expect(first == BodyMass.summary(readings: Array(readings.reversed()), endingAt: now))
        #expect(first?.latest.readingID == "c")
        #expect(BodyMass.summary(readings: readings, endingAt: now.addingTimeInterval(30 * 86_400))?.averageKilograms == 80.2)
    }

    @Test("Finite inclusive mass bounds reject invalid readings rather than clamp", arguments: [39.9, 250.1, .nan, .infinity, -.infinity])
    func invalidMass(_ mass: Double) {
        #expect(!BodyMass.validate(kilograms: mass))
        #expect(throws: BodyMassValidationError.kilogramsOutOfRange) {
            try BodyMassReadings.validate(.init(readingID: id, kilograms: mass, measuredAt: now, source: .manual), now: now)
        }
    }

    @Test("40 and 250 kg are accepted; five-minute skew does not make a future reading current")
    func boundaryAndFuture() throws {
        for mass in [40.0, 250.0] {
            let date = now.addingTimeInterval(300)
            try BodyMassReadings.validate(.init(readingID: id, kilograms: mass, measuredAt: date, source: .manual), now: now)
            let reading = BodyMassSample(readingID: id, kilograms: mass, measuredAt: date)
            #expect(BodyMass.average(readings: [reading], endingAt: now) == nil)
            #expect(BodyMass.average(readings: [reading], endingAt: date) == mass)
        }
        #expect(throws: BodyMassValidationError.measuredInTheFuture) {
            try BodyMassReadings.validate(.init(readingID: id, kilograms: 80, measuredAt: now.addingTimeInterval(300.001), source: .manual), now: now)
        }
    }

    @Test("The ID grammar rejects prefixes, uppercase and trailing line terminators", arguments: ["\n", "\r\n", "\u{2028}", " "])
    func strictID(_ suffix: String) {
        for badID in [id + suffix, "derived-" + id, id.uppercased()] {
            #expect(throws: BodyMassValidationError.malformedReadingID) {
                try BodyMassReadings.validate(.init(readingID: badID, kilograms: 80, measuredAt: now, source: .manual), now: now)
            }
        }
    }

    @Test("Nonfinite and out-of-codec-range dates fail before epoch-day conversion", arguments: [Double.nan, .infinity, -.infinity, -1e25, 1e25])
    func invalidDate(_ value: Double) {
        #expect(throws: BodyMassValidationError.invalidMeasuredAt) {
            try BodyMassReadings.validate(.init(readingID: id, kilograms: 80, measuredAt: Date(timeIntervalSince1970: value), source: .manual), now: now)
        }
    }

    @Test("The stable wire retains source, original measured time and current as-of time")
    func wireRoundTrip() throws {
        let request = BodyMassReadingRequest(readingID: id, kilograms: 80.4, measuredAt: now, source: .healthKit)
        let encoded = try APIJSONCoding.encode(request)
        #expect(String(decoding: encoded, as: UTF8.self).contains("\"source\":\"healthkit\""))
        #expect(try APIJSONCoding.decode(BodyMassReadingRequest.self, from: encoded) == request)
        let state = BodyMassStatePayload(asOf: now.addingTimeInterval(86_400), averageKilograms: 80.4,
            latest: .init(readingID: id, kilograms: 80.4, measuredAt: now, source: .healthKit), source: .measured)
        let receipt = BodyMassReceiptPayload(readingID: id, kilograms: 80.4, measuredAt: now,
            source: .healthKit, duplicate: true, replayed: false, projectionRunID: 14, state: state)
        #expect(try APIJSONCoding.decode(BodyMassReceiptPayload.self, from: APIJSONCoding.encode(receipt)) == receipt)
        #expect(throws: BodyMassValidationError.unknownSource) {
            try APIJSONCoding.decode(BodyMassSource.self, from: Data("\"smart-scale\"".utf8))
        }
    }
}
