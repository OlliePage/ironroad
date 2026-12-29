import IronroadCore
import Testing

struct SetComparisonTests {
    private static func lift(_ kilograms: Double?, _ repetitions: Int) -> LoggedSet {
        .init(kind: "normal", weightKilograms: kilograms, repetitions: repetitions)
    }

    private static func hold(_ seconds: Double) -> LoggedSet { .init(kind: "normal", durationSeconds: seconds) }

    @Test("What went up", arguments: [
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

    @Test("What fell, and nothing where one went up and the other down", arguments: [
        (lift(80, 7), lift(80, 8), LiftEntryKind.weighted, "\u{2212}1 rep"),
        (lift(80, 5), lift(80, 8), .weighted, "\u{2212}3 reps"),
        (lift(77.5, 8), lift(80, 8), .weighted, "\u{2212}2.5 kg"),
        (lift(75, 6), lift(80, 8), .weighted, "\u{2212}5 kg"),
        (lift(75, 12), lift(80, 8), .weighted, nil),
        (lift(82.5, 6), lift(80, 8), .weighted, nil),
        (lift(80, 8), lift(80, 8), .weighted, nil),
        (lift(nil, 9), lift(nil, 11), .bodyweight, "\u{2212}2 reps"),
        (lift(nil, 8), lift(10, 8), .weightedBodyweight, "\u{2212}10 kg"),
        (lift(25, 8), lift(20, 8), .assisted, "5 kg more help"),
        (lift(15, 6), lift(20, 8), .assisted, nil),
        (hold(40), hold(45), .timed, "\u{2212}5 s"),
        (hold(50), hold(45), .timed, nil),
        (.init(kind: "warmup", weightKilograms: 40, repetitions: 8), lift(40, 10), .weighted, nil),
        (lift(80, 8), nil, .weighted, nil),
    ] as [(LoggedSet, LoggedSet?, LiftEntryKind, String?)])
    func fall(set: LoggedSet, last: LoggedSet?, kind: LiftEntryKind, expected: String?) {
        #expect(SetComparison.fall(set, last: last, kind: kind) == expected)
        #expect(expected == nil || SetComparison.line(set, last: last, kind: kind) == nil)
    }

    @Test("Failure uses up a number; warm-ups and drop sets do not")
    func marks() {
        #expect(SetComparison.marks(["warmup", "normal", "normal", "failure", "normal", "dropset"])
            == ["W", "1", "2", "F", "4", "D"])
    }
}
