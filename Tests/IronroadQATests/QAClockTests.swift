import Foundation
import Testing

@testable import IronroadQA

/// A wall clock a test can move by hand. Guarded by a lock because
/// `QAClock`'s own `wallClock` closure is `@Sendable` and swift-testing can
/// run suites concurrently.
final class MutableWall: @unchecked Sendable {
    private let lock = NSLock()
    private var storedValue: Date

    init(_ value: Date) {
        self.storedValue = value
    }

    var value: Date {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedValue
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            storedValue = newValue
        }
    }
}

@Suite("QAClock")
struct QAClockTests {

    /// A fresh, empty temporary directory for one test's state file, removed
    /// automatically at the end of the test process by the OS's temporary
    /// directory cleanup — each test uses its own subdirectory so tests
    /// cannot see one another's state files.
    private func temporaryStateFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QAClockTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("clock.json")
    }

    @Test("A fresh clock reads the wall clock and writes its state file")
    func freshClockReadsWallAndWritesState() throws {
        let stateFile = temporaryStateFile()
        let wall = MutableWall(Date(timeIntervalSince1970: 1_000))

        let clock = try QAClock(stateFile: stateFile, wallClock: { wall.value })

        #expect(clock.offsetSeconds == 0)
        #expect(clock.current() == wall.value)
        #expect(FileManager.default.fileExists(atPath: stateFile.path))

        let data = try Data(contentsOf: stateFile)
        let decoded = try JSONDecoder().decode([String: TimeInterval].self, from: data)
        #expect(decoded["offsetSeconds"] == 0)
    }

    @Test("Advancing adds to the offset and persists it")
    func advancingAddsToOffsetAndPersists() throws {
        let stateFile = temporaryStateFile()
        let wall = MutableWall(Date(timeIntervalSince1970: 1_000))

        let clock = try QAClock(stateFile: stateFile, wallClock: { wall.value })
        let returned = try clock.advance(by: 172_800)

        #expect(clock.offsetSeconds == 172_800)
        #expect(returned == wall.value.addingTimeInterval(172_800))

        let reloaded = try QAClock(stateFile: stateFile, wallClock: { wall.value })
        #expect(reloaded.current() == clock.current())
        #expect(reloaded.offsetSeconds == 172_800)
    }

    @Test("Setting moves the instant to exactly the requested time")
    func settingMovesToExactInstant() throws {
        let stateFile = temporaryStateFile()
        let wall = MutableWall(Date(timeIntervalSince1970: 1_000))

        let clock = try QAClock(stateFile: stateFile, wallClock: { wall.value })
        let target = wall.value.addingTimeInterval(86_400)
        let returned = try clock.set(to: target)

        #expect(returned == target)
        #expect(clock.current() == target)
        #expect(clock.offsetSeconds == 86_400)
    }

    @Test("A backwards set is refused and changes nothing")
    func backwardsSetIsRefused() throws {
        let stateFile = temporaryStateFile()
        let wall = MutableWall(Date(timeIntervalSince1970: 1_000))

        let clock = try QAClock(stateFile: stateFile, wallClock: { wall.value })
        try clock.advance(by: 3_600)

        let bytesBefore = try Data(contentsOf: stateFile)

        #expect(throws: QAClock.ClockError.wouldMoveBackwards(
            current: wall.value.addingTimeInterval(3_600),
            requested: wall.value
        )) {
            try clock.set(to: wall.value)
        }

        #expect(clock.offsetSeconds == 3_600)
        let bytesAfter = try Data(contentsOf: stateFile)
        #expect(bytesAfter == bytesBefore)
    }

    @Test("A negative advance is refused")
    func negativeAdvanceIsRefused() throws {
        let stateFile = temporaryStateFile()
        let wall = MutableWall(Date(timeIntervalSince1970: 1_000))

        let clock = try QAClock(stateFile: stateFile, wallClock: { wall.value })

        #expect(throws: QAClock.ClockError.self) {
            try clock.advance(by: -1)
        }
        #expect(clock.offsetSeconds == 0)
    }

    @Test("A malformed state file refuses to load")
    func malformedStateFileRefusesToLoad() throws {
        let stateFile = temporaryStateFile()
        try FileManager.default.createDirectory(
            at: stateFile.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("not json".utf8).write(to: stateFile)

        #expect(throws: QAClock.ClockError.self) {
            _ = try QAClock(stateFile: stateFile, wallClock: { Date(timeIntervalSince1970: 1_000) })
        }
    }

    @Test("The clock stays monotone across a restart with a moving wall clock")
    func monotoneAcrossRestartWithMovingWall() throws {
        let stateFile = temporaryStateFile()
        let wall = MutableWall(Date(timeIntervalSince1970: 1_000))

        let clock = try QAClock(stateFile: stateFile, wallClock: { wall.value })
        _ = try clock.advance(by: 500)
        #expect(clock.current() == Date(timeIntervalSince1970: 1_500))

        wall.value = Date(timeIntervalSince1970: 1_010)
        let restarted = try QAClock(stateFile: stateFile, wallClock: { wall.value })
        #expect(restarted.current() == Date(timeIntervalSince1970: 1_510))
    }
}
