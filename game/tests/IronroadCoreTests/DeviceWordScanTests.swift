import Foundation
import Testing

@testable import IronroadCore

/// Source scan over the iPhone and iPad app: no sentence calls the device in
/// the player's hands a phone. The same binary runs on both, so the words come
/// from `DeviceWords`.
///
/// Words about the *other* device are right on both and are not matched here:
/// the Watch's own sentences live in `app/sources/watchOS` and `app/sources/Shared`.
@Suite("Device words")
struct DeviceWordScanTests {
    private static var appURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("app/sources/iOS")
    }

    private static let literal = try! NSRegularExpression(
        pattern: #""(?:[^"\\\n]|\\.)*\b(?:(?:this|the|your) (?:phone|iPhone|iPad)|on iPhone)\b(?:[^"\\\n]|\\.)*""#,
        options: .caseInsensitive)

    static func literals(in line: String) -> [String] {
        guard !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") else { return [] }
        return literal.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap {
            Range($0.range, in: line).map { String(line[$0]) }
        }
    }

    @Test("No sentence in the app names the device itself")
    func sentences() throws {
        let walker = FileManager.default.enumerator(at: Self.appURL, includingPropertiesForKeys: nil)
        var offenders: [String] = []
        for file in (walker?.allObjects as? [URL] ?? []) where file.pathExtension == "swift" {
            for (index, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                offenders += Self.literals(in: line).map { "\(file.lastPathComponent):\(index + 1) \($0)" }
            }
        }
        #expect(offenders.isEmpty, "Use DeviceWords:\n\(offenders.joined(separator: "\n"))")
    }

    @Test("The scan sees a sentence, and lets through a comment and a word from DeviceWords")
    func scan() {
        #expect(Self.literals(in: #"    Text("Readings stay on this phone.")"#).count == 1)
        #expect(Self.literals(in: #"    Text("This iPhone")"#).count == 1)
        #expect(Self.literals(in: #"    // "this phone" is what it used to say"#).isEmpty)
        #expect(Self.literals(in: #"    Text("This \(DeviceWords.kind)")"#).isEmpty)
        #expect(Self.literals(in: #"    let id = "phone.settings.screen""#).isEmpty)
    }
}
