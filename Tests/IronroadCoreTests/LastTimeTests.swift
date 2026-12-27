import IronroadCore
import Testing

struct LastTimeTests {
    private static func sets(_ kind: String, _ weights: Double?...) -> [LoggedSet] {
        weights.map { LoggedSet(kind: kind, weightKilograms: $0, repetitions: 8) }
    }

    private let planned = sets("warmup", 60, 60) + sets("normal", 80, 80, 80, 80)
    private let last = sets("warmup", 40) + sets("normal", 82.5, 82.5, 85)

    @Test("Warm-ups are offered last time's warm-ups, and the other sets last time's others")
    func offered() {
        #expect(LastTime.offeredWeights(planned, last: last) == [40, 40, 82.5, 82.5, 85, 85])
        // A drop set or a set to failure is one of the others.
        let mixed = Self.sets("normal", 80) + Self.sets("dropset", 60) + Self.sets("failure", nil)
        #expect(LastTime.offeredWeights(mixed, last: Self.sets("failure", 90, 91, 92)) == [90, 91, 92])
    }

    @Test("A set there was no partner for last time has none to be compared with")
    func pairs() {
        #expect((0..<6).map { LastTime.set($0, of: planned, in: last)?.weightKilograms } == [40, nil, 82.5, 82.5, 85, nil])
    }

    @Test("With no last time the routine's weight stands, and with neither there is none")
    func nothingToOffer() {
        #expect(LastTime.offeredWeights(planned, last: []) == [60, 60, 80, 80, 80, 80])
        #expect(LastTime.offeredWeights(Self.sets("normal", 80, nil), last: Self.sets("normal", nil)) == [80, nil])
        #expect(LastTime.offeredWeights(Self.sets("normal", nil), last: Self.sets("warmup", 40)) == [nil])
    }
}
