import Foundation
import Testing
@testable import IronroadCore

@Suite("The trial record")
struct TrialRecordTests {
    private static func header(_ kind: String) -> TrialRecordHeader {
        .init(build: "3700", device: "iPhone18,1", system: "27.0", kind: kind, startedAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test("It opens with a header that says what was used, and comes back from its file")
    func roundTrip() throws {
        var record = TrialRecord()
        record.begin(Self.header("running"))
        record.add(.session(.started), seconds: 0)
        record.add(.gap(.distance, seconds: 17), seconds: 84.04)
        let back = TrialRecord(record.text)
        #expect(back == record && back.lines.dropFirst() == ["0.0, session started", "84.0, gap distance 17"])
        #expect(TrialRecord.header(try #require(back.lines.first)) == Self.header("running"))
        // What the next event's time is counted from, once the app has been closed and opened again.
        #expect(back.startedAt == Self.header("running").startedAt && TrialRecord().startedAt == nil)
    }

    @Test("The oldest event goes first, and a header with its last one")
    func trims() throws {
        var record = TrialRecord()
        record.begin(Self.header("running"))
        record.add(.app(.asleep), seconds: 1)
        record.add(.app(.awake), seconds: 2)
        record.begin(Self.header("walking"))
        for second in 0..<(TrialRecord.mostLines - 4) { record.add(.linkDropped, seconds: Double(second)) }
        #expect(record.lines.count == TrialRecord.mostLines)
        record.add(.linkDropped, seconds: 9_000)
        #expect(record.lines[1] == "2.0, app awake" && TrialRecord.header(record.lines[0])?.kind == "running")
        record.add(.linkDropped, seconds: 9_001)
        #expect(TrialRecord.header(record.lines[0])?.kind == "walking" && record.lines[1] == "0.0, link dropped")
        #expect(record.lines.count == TrialRecord.mostLines - 1 && record.lines.last == "9001.0, link dropped")
    }

    @Test("A file that is something else is begun again")
    func damaged() {
        #expect(TrialRecord("half a line\n").lines.isEmpty)
    }
}
