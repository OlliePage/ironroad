import Foundation
import Testing

/// Apple asks each bundle that reads the player's defaults or the time since
/// start-up to say why, in a privacy manifest of its own.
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

    @Test("Every app and extension that uses one of Apple's listed interfaces says why")
    func eachBundleSaysWhy() throws {
        let interfaces = [("NSPrivacyAccessedAPICategoryUserDefaults", ["UserDefaults", "AppStorage"]),
                          ("NSPrivacyAccessedAPICategorySystemBootTime", ["systemUptime", "mach_absolute_time"])]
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
            for (category, names) in interfaces where code.contains(where: { text in names.contains(where: text.contains) }) {
                if !manifests.contains(where: { $0.contains(category) }) { unsaid.append("\(target.name): \(category)") }
            }
        }
        #expect(unsaid == [])
    }
}
