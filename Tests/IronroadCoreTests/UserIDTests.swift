@testable import IronroadCore
import Foundation
import Testing

@Suite("User identity")
struct UserIDTests {
    @Test("The owner identity is stable and must never change")
    func ownerIsStable() {
        // This value is written into every row of a live database. Changing it
        // orphans every record the owner has ever earned.
        #expect(UserID.owner.rawValue == "owner")
    }

    @Test("A valid identity round-trips")
    func validIdentityRoundTrips() throws {
        let id = try UserID("abc123")
        #expect(id.rawValue == "abc123")
        #expect(id.description == "abc123")
    }

    @Test("An empty identity is rejected")
    func emptyIsRejected() {
        #expect(throws: UserID.ValidationError.empty) {
            try UserID("")
        }
    }

    @Test("Characters outside the safe alphabet are rejected")
    func unsafeCharactersAreRejected() {
        for raw in ["a b", "a'b", "a;b", "a\"b", "a/b", "a%b"] {
            #expect(throws: UserID.ValidationError.unsupportedCharacters) {
                try UserID(raw)
            }
        }
    }

    @Test("An over-long identity is rejected")
    func overLongIsRejected() {
        #expect(throws: UserID.ValidationError.tooLong) {
            try UserID(String(repeating: "a", count: 65))
        }
    }

    @Test("Hyphens and underscores are allowed")
    func separatorsAreAllowed() throws {
        _ = try UserID("a-b_c")
    }

    @Test("Identity round-trips through JSON")
    func isCodable() throws {
        let data = try JSONEncoder().encode(UserID.owner)
        #expect(try JSONDecoder().decode(UserID.self, from: data) == UserID.owner)
    }

    @Test("Two identities with the same raw value are equal and hash alike")
    func equalityIsByValue() throws {
        let first = try UserID("same")
        let second = try UserID("same")
        #expect(first == second)
        #expect(Set([first, second]).count == 1)
    }

    @Test("A decoded identity is validated, not trusted")
    func decodingValidates() {
        // The wire is not a trusted source: a raw value that would be rejected
        // by init must not slip in through Codable and reach a SQL predicate.
        let hostile = Data(#""a b""#.utf8)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(UserID.self, from: hostile)
        }
    }
}
