import IronroadCore
import Testing

struct SetComparisonTests {
    private static func lift(_ kilograms: Double?, _ repetitions: Int) -> LoggedSet {
        .init(kind: "normal", weightKilograms: kilograms, repetitions: repetitions)
    }

    private static func hold(_ seconds: Double) -> LoggedSet { .init(kind: "normal", durationSeconds: seconds) }

    @Test("Only what went up is said", arguments: [
        (lift(80, 9), lift(80, 8), LiftEntryKind.weighted, "+1 rep"),
        (lift(80, 10), lift(80, 8), .weighted, "+2 reps"),
        (lift(82.5, 8), lift(80, 8), .weighted, "+2.5 kg"),
        (lift(82.5, 9), lift(80, 8), .weighted, "+2.5 kg"),
        (lift(82.5, 6), lift(80, 8), .weighted, nil),
        (lift(80, 7), lift(80, 8), .weighted, nil),
        (lift(80, 8), lift(80, 8), .weighted, nil),
        (lift(75, 12), lift(80, 8), .weighted, nil),
        (lift(nil, 13), lift(nil, 11), .bodyweight, "+2 reps"),
        (lift(10, 8), lift(nil, 8), .weightedBodyweight, "+10 kg"),
        (lift(15, 8), lift(20, 8), .assisted, "5 kg less help"),
        (lift(25, 8), lift(20, 8), .assisted, nil),
        (hold(50), hold(45), .timed, "+5 s"),
        (hold(40), hold(45), .timed, nil),
        (lift(80, 8), nil, .weighted, nil),
    ] as [(LoggedSet, LoggedSet?, LiftEntryKind, String?)])
    func line(set: LoggedSet, last: LoggedSet?, kind: LiftEntryKind, expected: String?) {
        #expect(SetComparison.line(set, last: last, kind: kind) == expected)
    }

    @Test("Failure uses up a number; warm-ups and drop sets do not")
    func marks() {
        #expect(SetComparison.marks(["warmup", "normal", "normal", "failure", "normal", "dropset"])
            == ["W", "1", "2", "F", "4", "D"])
    }
}
