import Foundation
import Testing

@testable import IronroadQA

/// `CaptureFixtureName` is `capture --as <name>`'s own character policy —
/// stricter than, and separate from, `FixtureCodec.fixtureURL(named:in:)`'s
/// shared blank/reserved-name guard. Pinned here as pure data-in/text-out
/// logic, per the lesson Task 20's review established: this is exactly the
/// kind of check the (untested-by-design) `ironroad-qa` executable must not
/// be the only thing exercising.
@Suite("Capture fixture name")
struct CaptureFixtureNameTests {

    @Test("A plain alphanumeric name is accepted")
    func plainNameAccepted() throws {
        try CaptureFixtureName.validate("heavylegs")
    }

    @Test("Every individually-allowed character class is accepted", arguments: [
        "heavy-legs", "heavy_legs", "heavy.legs", "HeavyLegs123", "2026-09-01-push-day"
    ])
    func allowedCharacterClassesAccepted(name: String) throws {
        try CaptureFixtureName.validate(name)
    }

    @Test(
        "A name containing a disallowed character is rejected, naming the whole value",
        arguments: ["bad name", "a/b", "a\\b", "café", "name!", "a,b", "\t"]
    )
    func disallowedCharacterRejected(name: String) {
        #expect(throws: CaptureFixtureNameError.invalidCharacters(name)) {
            try CaptureFixtureName.validate(name)
        }
    }

    @Test("An empty name is rejected, not silently accepted as zero disallowed characters")
    func emptyNameRejected() {
        // `"".unicodeScalars.allSatisfy(...)` is vacuously true for any
        // predicate, so the emptiness check must be explicit and separate —
        // a `validate` that dropped the `!name.isEmpty` guard and relied on
        // `allSatisfy` alone would not throw at all for "", and this test
        // already catches that: `#expect(throws:)` requires a throw to
        // occur, so a silently-accepted "" fails this test regardless of
        // which error shape is checked. Asserting the concrete
        // `.invalidCharacters("")` value, rather than just
        // `throws: (any Error).self`, instead catches a narrower
        // regression: a `validate` that still throws for "" but reports
        // the wrong reason.
        #expect(throws: CaptureFixtureNameError.invalidCharacters("")) {
            try CaptureFixtureName.validate("")
        }
    }

    @Test("A bare path separator is rejected — the carried 'capture w1 --as /' case")
    func bareSlashRejected() {
        #expect(throws: CaptureFixtureNameError.invalidCharacters("/")) {
            try CaptureFixtureName.validate("/")
        }
    }

    @Test("'exercise-templates' passes this check — the reserved-name rule belongs to FixtureCodec, not here")
    func exerciseTemplatesPassesCharacterCheck() throws {
        // This is deliberately a non-throwing assertion: `CaptureFixtureName`
        // only judges character shape. Refusing "exercise-templates" is
        // `FixtureCodec.fixtureURL(named:in:)`'s own, separately-tested job
        // (`FixtureCodecTests.fixtureURLsRejectReservedName`) — if this type
        // also refused it, the two guards would silently duplicate one
        // invariant while leaving the other (character shape) unenforced
        // for every other reserved-adjacent name.
        try CaptureFixtureName.validate("exercise-templates")
    }

    @Test("A custom character set can be configured")
    func customAllowedCharacters() throws {
        let constants = CaptureFixtureName.Constants(allowedCharacters: "xyz")
        try CaptureFixtureName.validate("xyz", constants: constants)
        #expect(throws: CaptureFixtureNameError.invalidCharacters("abc")) {
            try CaptureFixtureName.validate("abc", constants: constants)
        }
    }

    @Test("The description names the exact value that was rejected")
    func descriptionNamesValue() {
        let error = CaptureFixtureNameError.invalidCharacters("bad name")
        #expect(error.description == "'bad name' is not a valid fixture name: use only letters, digits, '.', '_' and '-'.")
    }
}
