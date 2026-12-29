import Foundation
import Testing

@testable import IronroadCore

struct WorkoutSourcesTests {
    /// Seconds after 18:05, when it was switched off. On again at 20:00.
    private static let off = Date(timeIntervalSince1970: 1_798_000_000)
    private static let hevy = HevySwitch([.init(at: off.addingTimeInterval(6_900), isOn: true), .init(at: off, isOn: false)])

    @Test("A change counts from its own instant", arguments: [(-1.0, true), (0, false), (6_899, false), (6_900, true), (90_000, true)])
    func wasOn(seconds: Double, isOn: Bool) {
        #expect(Self.hevy.wasOn(at: Self.off.addingTimeInterval(seconds)) == isOn)
    }

    @Test("It is on until somebody switches it off")
    func neverSwitched() {
        #expect(HevySwitch().isOn && HevySwitch().changedAt == nil && HevySwitch().wasOn(at: .distantPast))
        #expect(Self.hevy.isOn && Self.hevy.changedAt == Self.off.addingTimeInterval(6_900))
    }
}
