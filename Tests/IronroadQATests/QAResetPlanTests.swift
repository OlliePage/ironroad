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

    @Test("Deletion targets are exactly the seven named entries, derived from QAServerConfiguration.Defaults")
    func deletionTargetsAreTheSevenNamedEntries() {
        #expect(QAResetPlan.deletionTargets() == [
            "qa.sqlite",
            "qa.sqlite-wal",
            "qa.sqlite-shm",
            "clock.json",
            "stash",
            "webhook-archive",
            "server.pid"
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

    @Test("Identity markers are exactly qa.sqlite and qa.env")
    func identityMarkersAreDatabaseAndEnvironmentFile() {
        #expect(QAResetPlan.identityMarkerNames() == ["qa.sqlite", "qa.env"])
    }

    @Test("A directory that does not exist is accepted — nothing to refuse")
    func nonExistentDirectoryIsAccepted() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/does/not/exist", isDirectory: true),
            listing: { _ in .doesNotExist }
        )
        #expect(reason == nil)
    }

    @Test("An empty existing directory is accepted — nothing to lose")
    func emptyDirectoryIsAccepted() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
            listing: { _ in .entries([]) }
        )
        #expect(reason == nil)
    }

    @Test("A directory containing both identity markers, plus any other recognised entries, is accepted")
    func directoryWithBothIdentityMarkersIsAccepted() {
        let subsets: [[String]] = [
            Array(QAResetPlan.recognisedEntries()),
            ["qa.sqlite", "qa.env"],
            ["qa.env", "clock.json", "stash"],
            ["qa.sqlite", "webhook-archive"]
        ]
        for entries in subsets {
            let reason = QAResetPlan.refusalReason(
                for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
                listing: { _ in .entries(entries) }
            )
            #expect(reason == nil, "expected \(entries) to be accepted")
        }
    }

    // Regression test for Task 24 review Critical 2: a directory whose
    // contents are a *subset* of the recognised names, but which proves
    // nothing about being a real QA data directory, must be REFUSED — not
    // accepted, which is what the plain allowlist this type used to be did.
    // The reviewer's own reproduction was a directory containing nothing but
    // a folder named `stash`; every case below is exactly that shape.
    @Test("A directory containing only recognised names but no identity marker is refused")
    func recognisedButUnprovenDirectoryIsRefused() {
        let subsets: [[String]] = [
            ["stash"],
            ["clock.json"],
            ["stash", "webhook-archive", "qa.sqlite-wal"],
            ["qa.sqlite-wal", "qa.sqlite-shm"]
        ]
        for entries in subsets {
            let reason = QAResetPlan.refusalReason(
                for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
                listing: { _ in .entries(entries) }
            )
            guard case let .missingIdentityMarker(path, requiredAny) = reason else {
                Issue.record("expected a missingIdentityMarker refusal for \(entries), got \(String(describing: reason))")
                continue
            }
            #expect(path == "/tmp/qa-data")
            #expect(requiredAny == ["qa.env", "qa.sqlite"])
        }
    }

    @Test("A directory that also contains one unrecognised entry is refused, and names it")
    func oneUnrecognisedEntryIsRefused() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
            listing: { _ in .entries(["qa.sqlite", "clock.json", "Package.swift"]) }
        )
        #expect(reason == .unrecognisedEntries(path: "/tmp/qa-data", entries: ["Package.swift"]))
    }

    // An unrecognised entry is refused even when an identity marker is ALSO
    // present — the allowlist check and the identity-marker check are both
    // required, neither substitutes for the other.
    @Test("An unrecognised entry is refused even alongside a genuine identity marker")
    func unrecognisedEntryRefusedDespiteIdentityMarker() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
            listing: { _ in .entries(["qa.sqlite", "qa.env", ".DS_Store"]) }
        )
        #expect(reason == .unrecognisedEntries(path: "/tmp/qa-data", entries: [".DS_Store"]))
    }

    @Test("A repository root — the exact shape a misconfigured QA_DATA_DIR takes — is refused")
    func repositoryRootIsRefused() {
        let repositoryRootEntries = [
            ".git", "Package.swift", "Sources", "Tests", "docs", "qa", "scripts", "README.md"
        ]
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/Users/ollie/Developer/fitscape/repo", isDirectory: true),
            listing: { _ in .entries(repositoryRootEntries) }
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
            listing: { _ in .entries(homeDirectoryEntries) }
        )
        #expect(reason != nil)
    }

    @Test("The current working directory — root — is refused")
    func rootDirectoryIsRefused() {
        let rootEntries = ["Users", "System", "Library", "Applications", "bin", "etc"]
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/", isDirectory: true),
            listing: { _ in .entries(rootEntries) }
        )
        #expect(reason != nil)
    }

    // Regression test for Task 24 review Important 3: an unreadable
    // directory (reproduced live at mode 0311, where `contentsOfDirectory`
    // fails while the directory genuinely exists) must be REFUSED, not
    // treated as if it did not exist.
    @Test("An unreadable directory is refused, not treated as absent")
    func unreadableDirectoryIsRefused() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
            listing: { _ in .unreadable }
        )
        #expect(reason == .directoryUnreadable(path: "/tmp/qa-data"))
    }

    @Test("The unrecognisedEntries message names the directory and the unrecognised entries")
    func unrecognisedEntriesDescriptionNamesPathAndEntries() {
        let reason = QAResetPlan.RefusalReason.unrecognisedEntries(
            path: "/tmp/qa-data",
            entries: ["Package.swift", "Sources"]
        )
        #expect(reason.description.contains("/tmp/qa-data"))
        #expect(reason.description.contains("Package.swift"))
        #expect(reason.description.contains("Sources"))
    }

    @Test("The missingIdentityMarker message names the directory and the required names")
    func missingIdentityMarkerDescriptionNamesPathAndRequirement() {
        let reason = QAResetPlan.RefusalReason.missingIdentityMarker(
            path: "/tmp/qa-data",
            requiredAny: ["qa.env", "qa.sqlite"]
        )
        #expect(reason.description.contains("/tmp/qa-data"))
        #expect(reason.description.contains("qa.env"))
        #expect(reason.description.contains("qa.sqlite"))
    }

    @Test("The directoryUnreadable message names the directory")
    func directoryUnreadableDescriptionNamesPath() {
        let reason = QAResetPlan.RefusalReason.directoryUnreadable(path: "/tmp/qa-data")
        #expect(reason.description.contains("/tmp/qa-data"))
    }

    @Test("Unrecognised entries are reported sorted, regardless of input order")
    func unrecognisedEntriesAreSorted() {
        let reason = QAResetPlan.refusalReason(
            for: URL(fileURLWithPath: "/tmp/qa-data", isDirectory: true),
            listing: { _ in .entries(["zeta", "alpha", "qa.sqlite", "mid"]) }
        )
        #expect(reason == .unrecognisedEntries(path: "/tmp/qa-data", entries: ["alpha", "mid", "zeta"]))
    }
}
