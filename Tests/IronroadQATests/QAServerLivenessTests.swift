import Foundation
import Testing

@testable import IronroadQA

/// `QAServerLiveness` composes `reset`'s refusal *message* only, in its
/// third and current role (Task 24 review, Critical 1, round 3):
/// `QADatabaseLock` — not this type — decides whether `reset` may proceed.
/// See this type's own documentation for the full history of why.
@Suite("QA server liveness")
struct QAServerLivenessTests {

    private func encode(_ file: QAServerPidFile) -> Data {
        try! JSONEncoder().encode(file)
    }

    @Test("No pidfile at all is notRunning")
    func noPidFileIsNotRunning() {
        let liveness = QAServerLiveness.interpret(pidFileRead: .doesNotExist, isAlive: { _ in
            Issue.record("isAlive should never be consulted when there is no file")
            return true
        })
        #expect(liveness == .notRunning)
    }

    @Test("An unreadable pidfile is distinct from notRunning — could not tell is not confirmed absent")
    func unreadablePidFileIsDistinctFromNotRunning() {
        let liveness = QAServerLiveness.interpret(pidFileRead: .unreadable, isAlive: { _ in
            Issue.record("isAlive should never be consulted when the file could not be read")
            return true
        })
        #expect(liveness == .unreadable)
        #expect(liveness != .notRunning)
    }

    @Test("A pidfile naming a live process is running")
    func liveProcessIsRunning() {
        let contents = encode(QAServerPidFile(processID: 4242, port: 8443))
        let liveness = QAServerLiveness.interpret(pidFileRead: .contents(contents), isAlive: { pid in pid == 4242 })
        #expect(liveness == .running(pid: 4242, port: 8443))
    }

    @Test("A pidfile naming a dead process is a stale file, not notRunning")
    func deadProcessIsStaleFile() {
        let contents = encode(QAServerPidFile(processID: 4242, port: 8443))
        let liveness = QAServerLiveness.interpret(pidFileRead: .contents(contents), isAlive: { _ in false })
        #expect(liveness == .staleFile(pid: 4242, port: 8443))
        // Distinct from notRunning: a caller must be able to tell "nothing
        // to report" apart from "found and will remove a stale file".
        #expect(liveness != .notRunning)
    }

    @Test("Unparseable pidfile contents are malformed, never treated as safe")
    func unparseableContentsAreMalformed() {
        let liveness = QAServerLiveness.interpret(
            pidFileRead: .contents(Data("not json at all".utf8)),
            isAlive: { _ in
                Issue.record("isAlive should never be consulted for unparseable contents")
                return true
            }
        )
        #expect(liveness == .malformed)
    }

    @Test("Empty pidfile contents are malformed")
    func emptyContentsAreMalformed() {
        let liveness = QAServerLiveness.interpret(pidFileRead: .contents(Data()), isAlive: { _ in true })
        #expect(liveness == .malformed)
    }

    @Test("Valid JSON of the wrong shape is malformed")
    func wrongShapeJSONIsMalformed() {
        let contents = Data(#"{"unrelated": "shape"}"#.utf8)
        let liveness = QAServerLiveness.interpret(pidFileRead: .contents(contents), isAlive: { _ in true })
        #expect(liveness == .malformed)
    }

    @Test("isAlive is asked about exactly the pid the file names")
    func isAliveReceivesTheNamedPid() {
        let contents = encode(QAServerPidFile(processID: 777, port: 9999))
        var askedPid: Int32?
        _ = QAServerLiveness.interpret(pidFileRead: .contents(contents), isAlive: { pid in
            askedPid = pid
            return true
        })
        #expect(askedPid == 777)
    }

    // Historically the regression this type existed to prevent, when it was
    // still the authoritative gate (round 2): liveness must never depend on
    // which port a CALLER expected. Kept as a test of the message-composition
    // rule this type still embodies, even though `QADatabaseLock` is what
    // actually authorises `reset` now.
    @Test("A running server is reported regardless of what port a caller might have expected")
    func runningIsIndependentOfAnyExpectedPort() {
        let contents = encode(QAServerPidFile(processID: 1, port: 8445))
        let liveness = QAServerLiveness.interpret(pidFileRead: .contents(contents), isAlive: { _ in true })
        #expect(liveness == .running(pid: 1, port: 8445))
    }

    @Test("Descriptions name the pid and port where relevant")
    func descriptionsNamePidAndPort() {
        #expect(QAServerLiveness.running(pid: 10, port: 8443).description.contains("10"))
        #expect(QAServerLiveness.running(pid: 10, port: 8443).description.contains("8443"))
        #expect(QAServerLiveness.staleFile(pid: 11, port: 8444).description.contains("11"))
        #expect(QAServerLiveness.staleFile(pid: 11, port: 8444).description.contains("8444"))
        #expect(!QAServerLiveness.notRunning.description.isEmpty)
        #expect(!QAServerLiveness.malformed.description.isEmpty)
        #expect(!QAServerLiveness.unreadable.description.isEmpty)
    }

    @Test("QAServerPidFile round-trips through JSON")
    func pidFileRoundTrips() throws {
        let original = QAServerPidFile(processID: 55, port: 8443)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(QAServerPidFile.self, from: data)
        #expect(decoded == original)
    }
}
