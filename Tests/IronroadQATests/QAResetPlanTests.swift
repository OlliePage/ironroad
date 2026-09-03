import Foundation
import Testing

@testable import IronroadQA

/// `QAResetPlan` is the pure decision logic behind `ironroad-qa reset`: which
/// names under a data directory are safe to delete, and whether a given
/// directory is even the right one to be touching at all. Transport (the
/// actual `FileManager` calls, printing, exit codes) lives in the untested
/// `ironroad-qa` executable's `ResetCommand`; this is the part that can — and
/// must — be unit-tested, per this task's own governing rule that "what is
/// safe to delete is a decision, not a transport concern".
@Suite("QA reset plan")
struct QAResetPlanTests {

    @Test("Deletion targets are exactly the six named entries, derived from QAServerConfiguration.Defaults")
    func deletionTargetsAreTheSixNamedEntries() {
        #expect(QAResetPlan.deletionTargets() == [
            "qa.sqlite",
            "qa.sqlite-wal",
            "qa.sqlite-shm",
            "clock.json",
            "stash",
            "webhook-archive"
        ])
    }

    @Test("A renamed server default is reflected without restating it")
    func renamedServerDefaultIsReflected() {
        var defaults = QAServerConfiguration.Defaults.default
        defaults.databaseFileName = "renamed.sqlite"
        defaults.clockFileName = "renamed-clock.json"

        let targets = QAResetPlan.deletionTargets(serverDefaults: defaults)
        #expect(targets.contains("renamed.sqlite"))
        #expect(targets.contains("renamed.sqlite-wal"))
        #expect(targets.contains("renamed.sqlite-shm"))
        #expect(targets.contains("renamed-clock.json"))
        #expect(!targets.contains("qa.sqlite"))
    }

    @Test("Recognised entries are the deletion targets plus qa.env")
    func recognisedEntriesIncludeEnvironmentFile() {
        let recognised = QAResetPlan.recognisedEntries()
        #expect(recognised == Set(QAResetPlan.deletionTargets() + ["qa.env"]))
    }

    @Test("A directory that does not exist is accepted — nothing to refuse")
    func nonExistentDirectoryIsAccepted() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/does/not/exist", isDirectory: true),
            entries: { _ in nil }
        )
        #expect(reason == nil)
    }

    @Test("An empty directory is accepted")
    func emptyDirectoryIsAccepted() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
            entries: { _ in [] }
        )
        #expect(reason == nil)
    }

    @Test("A directory containing only recognised entries is accepted, in any subset or order")
    func directoryOfOnlyRecognisedEntriesIsAccepted() {
        let subsets: [[String]] = [
            Array(QAResetPlan.recognisedEntries()),
            ["qa.sqlite", "qa.env"],
            ["clock.json"],
            ["stash", "webhook-archive", "qa.sqlite-wal"]
        ]
        for entries in subsets {
            let reason = QAResetPlan.refusalReason(
                for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
                entries: { _ in entries }
            )
            #expect(reason == nil, "expected \(entries) to be accepted")
        }
    }

    @Test("A directory that also contains one unrecognised entry is refused, and names it")
    func oneUnrecognisedEntryIsRefused() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
            entries: { _ in ["qa.sqlite", "clock.json", "Package.swift"] }
        )
        #expect(reason == .unrecognisedEntries(path: "/tmp/qa-data", entries: ["Package.swift"]))
    }

    @Test("A repository root — the exact shape a misconfigured QA_DATA_DIR takes — is refused")
    func repositoryRootIsRefused() {
        let repositoryRootEntries = [
            ".git", "Package.swift", "Sources", "Tests", "docs", "qa", "scripts", "README.md"
        ]
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/Users/ollie/Developer/fitscape/repo", isDirectory: true),
            entries: { _ in repositoryRootEntries }
        )
        guard case let .unrecognisedEntries(path, entries) = reason else {
            Issue.record("expected a refusal, got \(String(describing: reason))")
            return
        }
        #expect(path == "/Users/ollie/Developer/fitscape/repo")
        // Every one of these names is unrecognised — none is a QA data
        // directory member — so all eight are named, not merely one.
        #expect(entries.sorted() == repositoryRootEntries.sorted())
    }

    @Test("A home directory — the other realistic misconfiguration shape — is refused")
    func homeDirectoryIsRefused() {
        let homeDirectoryEntries = [".zshrc", ".ssh", "Documents", "Desktop", "Library"]
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/Users/ollie", isDirectory: true),
            entries: { _ in homeDirectoryEntries }
        )
        #expect(reason != nil)
    }

    @Test("The current working directory — root — is refused")
    func rootDirectoryIsRefused() {
        let rootEntries = ["Users", "System", "Library", "Applications", "bin", "etc"]
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/", isDirectory: true),
            entries: { _ in rootEntries }
        )
        #expect(reason != nil)
    }

    @Test("The refusal message names the directory and the unrecognised entries")
    func refusalDescriptionNamesPathAndEntries() {
        let reason = QAResetPlan.RefusalReason.unrecognisedEntries(
            path: "/tmp/qa-data",
            entries: ["Package.swift", "Sources"]
        )
        #expect(reason.description.contains("/tmp/qa-data"))
        #expect(reason.description.contains("Package.swift"))
        #expect(reason.description.contains("Sources"))
    }

    @Test("Unrecognised entries are reported sorted, regardless of input order")
    func unrecognisedEntriesAreSorted() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
            entries: { _ in ["zeta", "alpha", "qa.sqlite", "mid"] }
        )
        #expect(reason == .unrecognisedEntries(path: "/tmp/qa-data", entries: ["alpha", "mid", "zeta"]))
    }
}
