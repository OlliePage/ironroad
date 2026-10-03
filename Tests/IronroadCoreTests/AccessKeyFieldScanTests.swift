import Foundation
import Testing

/// Connection keys are API keys, not passwords. Settings marked its three
/// key fields as passwords (`SecureField` with `.textContentType(.password)`),
/// and three password fields in a row read to iOS as a sign-up form: it drew
/// "Use Strong Password?" over the key field and offered to replace the key
/// with a generated one (app audit F11, 3 October 2026).
///
/// This reads the app sources straight off disk, the same root-finding
/// approach `ReleaseLogFileTests` uses, because the iOS app belongs to no
/// SwiftPM target and this is the free gate (`./scripts/test.sh`).
@Suite("Access key fields are not password fields")
struct AccessKeyFieldScanTests {
    /// `Tests/IronroadCoreTests/AccessKeyFieldScanTests.swift` -> up three
    /// components reaches the repo root.
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// Ironroad has no account password anywhere, so no field in the apps
    /// should ever invite password AutoFill or a generated password.
    private static let passwordContentType = try! NSRegularExpression(
        pattern: #"textContentType\(\s*(?:UITextContentType)?\.(?:password|newPassword)\s*\)"#
    )

    @Test("No field in Apps/ asks iOS for a password or a new password")
    func noPasswordContentTypeInApps() throws {
        let appsRoot = Self.repositoryRoot.appendingPathComponent("Apps")
        let enumerator = try #require(
            FileManager.default.enumerator(at: appsRoot, includingPropertiesForKeys: nil),
            "Could not enumerate \(appsRoot.path)"
        )
        var scanned = 0
        var offenders: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            scanned += 1
            let contents = try String(contentsOf: url, encoding: .utf8)
            let range = NSRange(contents.startIndex..., in: contents)
            if Self.passwordContentType.firstMatch(in: contents, range: range) != nil {
                offenders.append(url.path.replacingOccurrences(of: Self.repositoryRoot.path + "/", with: ""))
            }
        }
        #expect(scanned > 100, "the scan found almost no Swift files, so it is not looking at Apps/")
        #expect(offenders.isEmpty, "password content type on a key field: \(offenders)")
    }

    @Test("The Connection page's key fields are plain fields, not secure ones")
    func settingsHasNoSecureField() throws {
        let url = Self.repositoryRoot.appendingPathComponent("Apps/iOS/SettingsScreen.swift")
        let contents = try String(contentsOf: url, encoding: .utf8)
        // A SecureField is what iOS's sign-up heuristic keys on, with or
        // without a content type.
        #expect(!contents.contains("SecureField("),
                "SettingsScreen.swift uses SecureField again; key fields must not read as passwords")
        // And the fields must still exist, or this test proves nothing.
        for identifier in ["phone.settings.read-key", "phone.settings.app-write-key",
                           "phone.settings.notification-write-key"] {
            #expect(contents.contains("\"\(identifier)\""), "missing key field \(identifier)")
        }
    }
}
