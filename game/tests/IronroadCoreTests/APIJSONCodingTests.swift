import Foundation
import Testing

@testable import IronroadCore

@Suite("API JSON date coding")
struct APIJSONCodingTests {
    private struct Envelope: Codable, Equatable {
        let date: Date
    }

    @Test("Encoding uses UTC RFC 3339 with exactly milliseconds")
    func millisecondEncoding() throws {
        let data = try APIJSONCoding.encode(Envelope(
            date: Date(timeIntervalSince1970: 1_788_336_000.125)
        ))
        #expect(String(decoding: data, as: UTF8.self) == #"{"date":"2026-09-02T08:00:00.125Z"}"#)
    }

    @Test("Decoding accepts milliseconds and whole seconds")
    func acceptedForms() throws {
        let milliseconds = try APIJSONCoding.decode(
            Envelope.self,
            from: Data(#"{"date":"2026-09-02T08:00:00.125Z"}"#.utf8)
        )
        let seconds = try APIJSONCoding.decode(
            Envelope.self,
            from: Data(#"{"date":"2026-09-02T08:00:00Z"}"#.utf8)
        )
        #expect(milliseconds.date.timeIntervalSince1970 == 1_788_336_000.125)
        #expect(seconds.date.timeIntervalSince1970 == 1_788_336_000)
    }

    @Test("Numeric and locale-dependent dates are rejected")
    func rejectedForms() {
        #expect(throws: (any Error).self) {
            _ = try APIJSONCoding.decode(Envelope.self, from: Data(#"{"date":1788336000}"#.utf8))
        }
        #expect(throws: (any Error).self) {
            _ = try APIJSONCoding.decode(Envelope.self, from: Data(#"{"date":"02/09/2026 08:00"}"#.utf8))
        }
    }
}
