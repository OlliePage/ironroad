import Foundation
import Testing

/// Apple asks each bundle that uses one of five kinds of interface, such as the
/// saved settings, to say why, in a privacy manifest of its own.
@Suite("Privacy manifests")
struct PrivacyManifestScanTests {
    private struct Target {
        let name: String
        var isBundleOfItsOwn = false
        var paths: [String] = []
    }

    /// Each target of `project.yml` with the sources it lists.
    private func targets() throws -> [Target] {
        var targets: [Target] = []
        var isTargets = false
        for line in try SwiftLiteralMask.source("project.yml").components(separatedBy: "\n") {
            if !line.hasPrefix(" "), line.hasSuffix(":") { isTargets = line == "targets:" }
            guard isTargets else { continue }
            let words = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("  "), !line.hasPrefix("   "), words.hasSuffix(":") {
                targets.append(Target(name: String(words.dropLast())))
            } else if words == "type: application" || words == "type: app-extension" {
                targets[targets.count - 1].isBundleOfItsOwn = true
            } else if words.hasPrefix("- path: ") {
                targets[targets.count - 1].paths.append(String(words.dropFirst("- path: ".count)))
            }
        }
        return targets.filter(\.isBundleOfItsOwn)
    }

    /// Every file a target's sources hold.
    private func files(of target: Target) throws -> [String] {
        try target.paths.flatMap { path -> [String] in
            let url = SwiftLiteralMask.repositoryRoot.appendingPathComponent(path)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { return [path] }
            return try FileManager.default.subpathsOfDirectory(atPath: url.path).map { path + "/" + $0 }
        }
    }

    /// The kinds of interface that Apple wants a reason for, with names that
    /// give each away.
    private static let interfaces = [
        "NSPrivacyAccessedAPICategoryUserDefaults": ["UserDefaults", "AppStorage"],
        "NSPrivacyAccessedAPICategorySystemBootTime": ["systemUptime", "mach_absolute_time"],
    ]

    /// The kinds that `code` uses and no manifest gives a reason for.
    private func unexplained(in code: [String], by manifests: [String]) throws -> [String] {
        Self.interfaces.filter { kind, names in
            code.contains { text in names.contains(where: text.contains) } && !manifests.contains { $0.contains(kind) }
        }.keys.sorted()
    }

    @Test("Each kind of listed interface needs a reason of its own", arguments: [
        ("UserDefaults", "@AppStorage(\"key\") private var isOpen = false"),
        ("SystemBootTime", "let start = ProcessInfo.processInfo.systemUptime"),
        ("FileTimestamp", "let values = try url.resourceValues(forKeys: [.contentModificationDateKey])"),
        ("DiskSpace", "let values = try url.resourceValues(forKeys: [.volumeAvailableCapacityKey])"),
        ("ActiveKeyboards", "let modes = UITextInputMode.activeInputModes"),
    ])
    func eachKindNeedsAReason(kind: String, code: String) throws {
        let kind = "NSPrivacyAccessedAPICategory" + kind
        func manifest(_ reasons: String) -> String {
            """
            <?xml version="1.0" encoding="UTF-8"?>
            <plist version="1.0"><dict><key>NSPrivacyAccessedAPITypes</key><array><dict>
            <key>NSPrivacyAccessedAPIType</key><string>\(kind)</string>
            <key>NSPrivacyAccessedAPITypeReasons</key><array>\(reasons)</array>
            </dict></array></dict></plist>
            """
        }
        #expect(try unexplained(in: [code], by: []) == [kind])
        #expect(try unexplained(in: [code], by: [manifest("")]) == [kind])
        #expect(try unexplained(in: [code], by: [manifest("<string>CA92.1</string>")]) == [])
        #expect(try unexplained(in: ["let modes = 3"], by: []) == [])
    }

    @Test("Every app and extension that uses one of Apple's listed interfaces says why")
    func eachBundleSaysWhy() throws {
        let targets = try targets()
        #expect(targets.count == 6)
        var unsaid: [String] = []
        for target in targets {
            let files = try files(of: target)
            let code = try files.filter { $0.hasSuffix(".swift") }.map {
                try SwiftLiteralMask.maskedLines(SwiftLiteralMask.source($0)).joined(separator: "\n")
            }
            #expect(!code.isEmpty, "\(target.name) has no code")
            let manifests = try files.filter { $0.hasSuffix("/PrivacyInfo.xcprivacy") }.map { try SwiftLiteralMask.source($0) }
            unsaid += try unexplained(in: code, by: manifests).map { "\(target.name): \($0)" }
        }
        #expect(unsaid == [])
    }
}
