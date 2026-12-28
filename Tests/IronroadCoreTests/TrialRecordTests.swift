import Foundation
import Testing
@testable import IronroadCore

@Suite("The trial record")
struct TrialRecordTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private static func header(_ kind: String, _ startedAt: Date = TrialRecordTests.start) -> TrialRecordHeader {
        .init(build: "3700", device: "iPhone18,1", system: "27.0", kind: kind, startedAt: startedAt)
    }

    @Test("It opens with a header that says what was used, and comes back from its file")
    func roundTrip() throws {
        var record = TrialRecord()
        record.begin(Self.header("running"))
        record.add(.session(.started), at: Self.start, of: Self.start)
        record.add(.gap(.distance, seconds: 17), at: Self.start + 84.04, of: Self.start)
        let back = TrialRecord(record.text)
        #expect(back == record && back.lines.dropFirst() == ["0.0, session started", "84.0, gap distance 17"])
        #expect(TrialRecord.header(try #require(back.lines.first)) == Self.header("running"))
    }

    @Test("The oldest event goes first, and a header with its last one")
    func trims() throws {
        let next = Self.start + 3_600
        var record = TrialRecord()
        record.begin(Self.header("running"))
        record.add(.app(.asleep), at: Self.start + 1, of: Self.start)
        record.add(.app(.awake), at: Self.start + 2, of: Self.start)
        record.begin(Self.header("walking", next))
        for second in 0..<(TrialRecord.mostLines - 4) { record.add(.linkDropped, at: next + Double(second), of: next) }
        #expect(record.lines.count == TrialRecord.mostLines)
        record.add(.linkDropped, at: next + 9_000, of: next)
        #expect(record.lines[1] == "2.0, app awake" && TrialRecord.header(record.lines[0])?.kind == "running")
        record.add(.linkDropped, at: next + 9_001, of: next)
        #expect(TrialRecord.header(record.lines[0])?.kind == "walking" && record.lines[1] == "0.0, link dropped")
        #expect(record.lines.count == TrialRecord.mostLines - 1 && record.lines.last == "9001.0, link dropped")
    }

    @Test("What comes late goes under its own workout, and nowhere once that has gone")
    func late() {
        // START has a fraction, and its header has not.
        let first = Self.start + 0.7, second = Self.start + 600.2
        var record = TrialRecord()
        record.begin(Self.header("running", first))
        record.add(.session(.finished), at: first + 300, of: first)
        record.begin(Self.header("walking", second))
        record.add(.session(.started), at: second, of: second)
        record.add(.save(.submission, .ok), at: first + 900, of: first)
        record.add(.app(.asleep), at: second + 20, of: second)
        record.add(.save(.track, .ok), at: second, of: Self.start - 86_400)
        let told = record.lines.map { TrialRecord.header($0)?.kind ?? $0 }
        #expect(told == ["running", "300.0, session finished", "900.0, save submission ok", "walking", "0.0, session started", "20.0, app asleep"])
    }

    @Test("A file that is something else is begun again")
    func damaged() {
        #expect(TrialRecord("half a line\n").lines.isEmpty)
    }
}
