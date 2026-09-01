import FitnessXPCore
import Testing

@testable import HevyKit

@Suite("Hevy set type mapping")
struct SetKindMappingTests {

    @Test("The four documented types map straight across")
    func documentedTypes() {
        #expect(HevySetType.normal.liftingSetKind == .normal)
        #expect(HevySetType.warmup.liftingSetKind == .warmup)
        #expect(HevySetType.dropset.liftingSetKind == .dropSet)
        #expect(HevySetType.failure.liftingSetKind == .failure)
    }

    @Test("An unknown type keeps its raw label")
    func unknownKeepsLabel() {
        // The raw string is what makes this fixable: it names exactly what
        // needs adding.
        #expect(HevySetType.unknown("cluster").liftingSetKind == .unrecognised("cluster"))
    }

    @Test("An unknown type never becomes a normal set")
    func unknownNeverScoresAsNormal() {
        // The whole point. XP is append-only, so crediting an unfamiliar label
        // as working volume would be permanent if the guess were wrong.
        for raw in ["cluster", "myorep_match", "amrap", "partial", ""] {
            #expect(HevySetType.unknown(raw).liftingSetKind != .normal)
        }
    }

    @Test("A type Hevy adds decodes to unknown rather than failing")
    func decodesLeniently() {
        // A closed enum would crash the moment a new type shipped, losing the
        // whole workout instead of one set.
        #expect(HevySetType(rawValue: "cluster") == .unknown("cluster"))
        #expect(HevySetType(rawValue: "cluster").liftingSetKind == .unrecognised("cluster"))
    }
}
