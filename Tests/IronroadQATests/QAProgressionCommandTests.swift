import Foundation
import Testing
@testable import IronroadQA

@Suite("QA progression command grammar")
struct QAProgressionCommandTests {
    @Test("Progression operations parse before any QA environment is loaded", arguments: [
        ["replay"], ["replay", "--from", "workout-1"],
        ["revise", "bench", "--revision", "edit-1"],
        ["revise", "bench", "--revision", "delete-1", "--delete"],
        ["weigh-in", "80"],
        ["weigh-in", "80", "--at", "2026-09-09T08:00:00Z", "--id", "mass-00000000-0000-0000-0000-000000000001"]
    ])
    func accepted(arguments: [String]) {
        #expect(throws: Never.self) { try QACommandLine.parse(arguments) }
    }

    @Test("Invalid progression commands are refused without side effects", arguments: [
        ["replay", "--from"], ["replay", "--from", ""],
        ["replay", "--from", "a", "--from", "b"],
        ["revise", "bench"], ["revise", "bench", "--revision", "bad/id"],
        ["revise", "bench", "--revision", "a", "--delete", "--delete"],
        ["weigh-in", "nan"], ["weigh-in", "39.9"], ["weigh-in", "250.1"],
        ["weigh-in", "80", "--at", "yesterday"],
        ["weigh-in", "80", "--id", "bad"], ["weigh-in", "80", "--unknown", "x"]
    ])
    func rejected(arguments: [String]) {
        #expect(throws: QACommandLineError.self) { try QACommandLine.parse(arguments) }
    }
}
