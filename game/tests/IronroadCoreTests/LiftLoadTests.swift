import IronroadCore
import Testing

struct LiftLoadTests {
    @Test("The kilograms a set worked against, for a player of 82 kg", arguments: [
        (LiftEntryKind.weighted, 80, 80), (.weighted, 0, nil), (.weighted, nil, nil),
        (.bodyweight, nil, 82),
        (.weightedBodyweight, 10, 92), (.weightedBodyweight, nil, 82), (.weightedBodyweight, -5, nil),
        (.assisted, 20, 62), (.assisted, 82, nil), (.assisted, nil, 82),
        (.timed, nil, 82), (.timed, 10, 82),
        (.distance, 10, nil),
        (.weighted, .infinity, nil),
    ] as [(LiftEntryKind, Double?, Double?)])
    func load(kind: LiftEntryKind, entered: Double?, expected: Double?) {
        #expect(LiftLoad.kilograms(kind, entered: entered, bodyMass: 82) == expected)
    }
}
