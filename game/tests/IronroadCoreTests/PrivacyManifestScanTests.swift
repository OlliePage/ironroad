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
        var products: [String] = []
    }

    /// Each target of `app/project.yml` with the sources it lists and the parts of
    /// this repository's own package it links.
    private func targets() throws -> [Target] {
        var targets: [Target] = []
        var isTargets = false
        for line in try SwiftLiteralMask.source("app/project.yml").components(separatedBy: "\n") {
            if !line.hasPrefix(" "), line.hasSuffix(":") { isTargets = line == "targets:" }
            guard isTargets else { continue }
            let words = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("  "), !line.hasPrefix("   "), words.hasSuffix(":") {
                targets.append(Target(name: String(words.dropLast())))
            } else if words == "type: application" || words == "type: app-extension" {
                targets[targets.count - 1].isBundleOfItsOwn = true
            } else if words.hasPrefix("- path: ") {
                // The project names its files from its own folder.
                let path = String(words.dropFirst("- path: ".count))
                targets[targets.count - 1].paths.append(path.hasPrefix("../") ? String(path.dropFirst(3)) : "app/" + path)
            } else if words.hasPrefix("product: ") {
                targets[targets.count - 1].products.append(String(words.dropFirst("product: ".count)))
            }
        }
        return targets.filter(\.isBundleOfItsOwn)
    }

    /// Every file that `paths` name or hold.
    private func files(in paths: [String]) throws -> [String] {
        try paths.flatMap { path -> [String] in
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
        "NSPrivacyAccessedAPICategoryFileTimestamp": [".creationDate", "odificationDate", "getattrlist"],
        "NSPrivacyAccessedAPICategoryDiskSpace": ["volumeAvailableCapacity", "volumeTotalCapacity", "systemFreeSize", "systemSize",
                                                  "statfs", "statvfs"],
        "NSPrivacyAccessedAPICategoryActiveKeyboards": ["activeInputModes"],
    ]

    /// The Swift among `files` that gives one of those names away, without its
    /// comments and quoted words.
    private func code(in files: [String]) throws -> [String] {
        let names = Self.interfaces.values.flatMap { $0 }
        return try files.filter { $0.hasSuffix(".swift") }.map(SwiftLiteralMask.source)
            .filter { text in names.contains(where: text.contains) }
            .map { SwiftLiteralMask.maskedLines($0).joined(separator: "\n") }
    }

    /// The kinds a manifest gives at least one reason for.
    private func explained(by manifest: String) throws -> Set<String> {
        let list = try PropertyListSerialization.propertyList(from: Data(manifest.utf8), format: nil) as? [String: Any]
        let kinds = list?["NSPrivacyAccessedAPITypes"] as? [[String: Any]] ?? []
        return Set(kinds.compactMap { kind in
            let reasons = kind["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? []
            return reasons.isEmpty ? nil : kind["NSPrivacyAccessedAPIType"] as? String
        })
    }

    /// The kinds that `code` uses and no manifest gives a reason for.
    private func unexplained(in code: [String], by manifests: [String]) throws -> [String] {
        let explained = try Set(manifests.flatMap(explained(by:)))
        return Self.interfaces.filter { kind, names in
            !explained.contains(kind) && code.contains { text in names.contains(where: text.contains) }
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

    @Test("Each app that reads Apple Health says it collects Health and Fitness data, for the app alone", arguments: ["iOS", "watchOS"])
    func eachAppSaysItReadsHealth(folder: String) throws {
        let manifest = try SwiftLiteralMask.source("app/sources/\(folder)/PrivacyInfo.xcprivacy")
        let list = try PropertyListSerialization.propertyList(from: Data(manifest.utf8), format: nil) as? [String: Any]
        let collected = list?["NSPrivacyCollectedDataTypes"] as? [[String: Any]] ?? []
        for kind in ["Health", "Fitness"] {
            let entry = try #require(collected.first {
                $0["NSPrivacyCollectedDataType"] as? String == "NSPrivacyCollectedDataType" + kind
            }, "\(folder) does not say it collects \(kind) data")
            #expect(entry["NSPrivacyCollectedDataTypeLinked"] as? Bool == true)
            #expect(entry["NSPrivacyCollectedDataTypeTracking"] as? Bool == false)
            #expect(entry["NSPrivacyCollectedDataTypePurposes"] as? [String] == ["NSPrivacyCollectedDataTypePurposeAppFunctionality"])
        }
    }

    @Test("Every app and extension that uses one of Apple's listed interfaces says why")
    func eachBundleSaysWhy() throws {
        let targets = try targets()
        #expect(targets.count == 6)
        var shared: [String: [String]] = [:]
        var unsaid: [String] = []
        for target in targets {
            let files = try files(in: target.paths)
            #expect(files.contains { $0.hasSuffix(".swift") }, "\(target.name) has no code")
            // A Release build puts all of a linked product into the bundle,
            // the parts it never calls included.
            #expect(!target.products.isEmpty, "\(target.name) links nothing from the package")
            for product in target.products where shared[product] == nil {
                shared[product] = try code(in: self.files(in: ["game/sources/" + product]))
            }
            let code = try code(in: files) + target.products.flatMap { shared[$0] ?? [] }
            let manifests = try files.filter { $0.hasSuffix("/PrivacyInfo.xcprivacy") }.map { try SwiftLiteralMask.source($0) }
            unsaid += try unexplained(in: code, by: manifests).map { "\(target.name): \($0)" }
        }
        #expect(unsaid == [])
    }
}
