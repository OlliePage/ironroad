import Foundation
import IronroadCore
import Logging
import Testing

@testable import IronroadServer

@Suite("Keeping the two XP logs")
struct XPLogServiceTests {
    @Test("After a change they are compared only if the history gained a line, and a failure stops nothing")
    func afterAChange() async throws {
        let logs = XPLogProbe(gains: [false, true, nil, true])
        let service = XPLogService(store: logs, players: EveryPlayer(.owner), now: { Date(timeIntervalSince1970: 100_000) },
                                   // The wait after the stream has ended, which it does not outlive.
                                   sleep: { if $0 == .seconds(60) { throw CancellationError() } })
        try await service.run()
        #expect(await logs.compared == [.change, .change])
    }

    @Test("The start of the server and each new day are compared, straight after their fading is written")
    func startAndDay() async throws {
        let logs = XPLogProbe(gains: [false, false])
        let clock = XPLogClock()
        let service = SkillDecayService(
            interval: .seconds(1), evaluationHourUTC: 0,
            evaluate: { _, _ in SkillDecayBatch(appendedRowCount: 0, totalXPRemoved: 0) },
            keepXPLogs: { await logs.keepAndCompare($0, at: $1, for: $2, logger: Logger(label: "test")) },
            now: { clock.now }, sleep: { _ in try clock.nextDay() })
        try await service.run()
        #expect(await logs.compared == [.start, .day])
    }
}

/// `gains` is what each `keep` answers in turn. Nil throws.
private actor XPLogProbe: XPLogStore {
    struct Failure: Error {}
    private var gains: [Bool?]
    private let changesToTell: Int
    private(set) var compared: [XPCheckOccasion] = []

    init(gains: [Bool?]) {
        self.gains = gains
        changesToTell = gains.count
    }

    func keep(at: Date, for: UserID) throws -> Bool {
        guard let gained = gains.removeFirst() else { throw Failure() }
        return gained
    }

    func keepSent(_: [SkillTotals], at: Date, for: UserID) {}

    func compare(_ occasion: XPCheckOccasion, at: Date, for: UserID) -> [XPDifference] {
        compared.append(occasion)
        return []
    }

    nonisolated func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            for _ in 0..<changesToTell { continuation.yield() }
            continuation.finish()
        }
    }
}

/// Two days, and then the server shuts down.
private final class XPLogClock: @unchecked Sendable {
    private let lock = NSLock()
    private var day = 1

    var now: Date { lock.withLock { Date(timeIntervalSince1970: Double(day) * 86_400 + 43_200) } }

    func nextDay() throws {
        try lock.withLock {
            guard day == 1 else { throw CancellationError() }
            day += 1
        }
    }
}
