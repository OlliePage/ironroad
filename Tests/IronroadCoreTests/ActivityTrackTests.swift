import Foundation
import Testing

@testable import IronroadCore

@Suite("A run's distance every ten seconds")
struct ActivityTrackTests {
    private static let start = Date(timeIntervalSince1970: 1_798_000_000)

    private static let pausedHalfWay = (1...192).map { Double($0 <= 90 ? $0 : max(90, $0 - 12)) * 5_000 / 180 }

    private static func track(active: Double = 1_800, distance: Double = 5_000, step: Int = 10, elapsed: Double? = nil,
                              metres: [Double]? = nil) -> ActivityTrackSubmission {
        let even = (1...180).map { Double($0) * 5_000 / 180 }
        return ActivityTrackSubmission(
            recordID: "health-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", runID: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", activity: .running,
            startedAt: start, endedAt: start.addingTimeInterval(elapsed ?? active), activeSeconds: active, distanceMetres: distance,
            isIndoor: false, distanceSource: .gps, stepSeconds: step, metres: metres ?? even)
    }

    @Test("Each fault is named, and a run with none is taken", arguments: [
        (track(), nil as String?), (track(distance: 0, metres: []), nil), (track(active: 1_795), nil),
        (track(step: 5), "invalid_step"), (track(metres: Array(repeating: 1, count: 4_321)), "too_many_points"),
        (track(active: .infinity, elapsed: 60), "invalid_figures"), (track(active: 1_802, elapsed: 1_800), "invalid_figures"),
        (track(distance: .nan), "invalid_figures"), (track(active: 10, metres: [-1]), "invalid_figures"),
        (track(active: 30, metres: [10, 9, 20]), "not_rising"), (track(active: 1_780), "wrong_length"),
        (track(distance: 4_700), "past_the_distance"),
        // Two minutes paused are twelve more points, and leaving them out is refused.
        (track(elapsed: 1_920, metres: pausedHalfWay), nil), (track(elapsed: 1_920), "wrong_length"),
    ])
    func faults(sent: ActivityTrackSubmission, reason: String?) {
        #expect(sent.validate() == reason)
    }

    @Test("Twelve hours fit in a body, however many places the phone's figures have")
    func theLongest() throws {
        let longest = Self.track(active: 43_200, distance: 300_000, metres: (1...4_320).map { 200_000 + Double($0) / 0.3 })
        #expect(longest.validate() == nil)
        let body = try APIJSONCoding.encode(longest)
        #expect(body.count < ActivityTrackSubmission.maximumBodyBytes)
        #expect(try APIJSONCoding.decode(ActivityTrackSubmission.self, from: body) == longest)
    }
}
