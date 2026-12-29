import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// What the Watch wrote down about its runs, on its way to the iPhone.
@MainActor
@Suite("The trial record leaves the Watch")
struct WatchTrialRecordSendingTests {
    private static let start = Date(timeIntervalSince1970: 1_798_394_640)
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("record-\(UUID().uuidString)", isDirectory: true)
    private var copies: URL { folder.appendingPathComponent("copies", isDirectory: true) }
    private var kept: [URL] { (try? FileManager.default.contentsOfDirectory(at: copies, includingPropertiesForKeys: nil)) ?? [] }

    @Test("The whole record goes, once, and again when there is more; the app may have been closed between")
    func onceForEachChange() throws {
        let record = TrialRecordFile(directory: folder)
        var posted: [String] = []
        func post(_ copy: URL) -> Bool {
            posted.append((try? String(contentsOf: copy, encoding: .utf8)) ?? "")
            return true
        }
        WatchTrialRecordSending(record, folder: copies, post: post).send()
        #expect(posted.isEmpty, "there is nothing to send")
        record.begin(kind: "running", startedAt: Self.start)
        record.add(.session(.started), at: Self.start, of: Self.start)
        WatchTrialRecordSending(record, folder: copies, post: post).send()
        WatchTrialRecordSending(TrialRecordFile(directory: folder), folder: copies, post: post).send()
        #expect(posted == [record.text])
        record.add(.session(.finished), at: Self.start + 600, of: Self.start)
        WatchTrialRecordSending(record, folder: copies, post: post).send()
        #expect(posted.count == 2 && posted.last == record.text && kept.count == 1)
        let first = try #require(posted.last?.split(separator: "\n").first)
        #expect(TrialRecord.header(String(first))?.kind == "running")
    }

    @Test("With a deleted account the record and its copy go, and there is nothing more to send")
    func goesWithAccount() throws {
        let train = folder.appendingPathComponent("Train", isDirectory: true), suite = "record-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        // By the name it has in the app.
        let copies = train.appendingPathComponent(WatchTrialRecordSending.folder.lastPathComponent, isDirectory: true)
        let record = TrialRecordFile(directory: train)
        record.begin(kind: "running", startedAt: Self.start)
        record.add(.session(.started), at: Self.start, of: Self.start)
        var posted = 0
        let sending = WatchTrialRecordSending(record, folder: copies) { _ in
            posted += 1
            return true
        }
        sending.send()
        #expect(posted == 1 && FileManager.default.fileExists(atPath: copies.path))

        #expect(PlayerTraces(folder: folder, defaults: defaults).clear("a-player", withTrialRecords: true))
        #expect(!FileManager.default.fileExists(atPath: copies.path) && record.toShare == nil)
        sending.send()
        #expect(posted == 1)
    }

    @Test("What could not be sent, or never arrived, goes the next time")
    func again() throws {
        let record = TrialRecordFile(directory: folder)
        record.begin(kind: "walking", startedAt: Self.start)
        record.add(.session(.started), at: Self.start, of: Self.start)
        var canSend = false, posted = 0
        let sending = WatchTrialRecordSending(record, folder: copies) { _ in
            if canSend { posted += 1 }
            return canSend
        }
        sending.send()
        #expect(posted == 0 && kept.isEmpty)
        canSend = true
        sending.send()
        #expect(posted == 1)
        let copy = try #require(kept.first)
        // The system names its own place for the file.
        WatchTrialRecordSending.forget(URL(fileURLWithPath: "/elsewhere").appendingPathComponent(copy.lastPathComponent), in: copies)
        sending.send()
        #expect(posted == 2)
        // An older one that failed says nothing about this one.
        WatchTrialRecordSending.forget(copy, in: copies)
        sending.send()
        #expect(posted == 2)
    }
}
