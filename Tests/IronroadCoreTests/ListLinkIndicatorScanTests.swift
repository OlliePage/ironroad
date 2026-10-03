import Foundation
import Testing

/// Source scan over the phone app: a `NavigationLink` whose row sits in a `List`
/// draws a system chevron outside the row's own card (audit finding F43), so it
/// must hide it with `navigationLinkIndicatorVisibility(.hidden)` and let the
/// card carry the affordance.
///
/// Limits: "in a List" is decided per file (the file contains `List {`, `List(`
/// or `Form {`), not per link, so a link in a `ScrollView` inside such a file
/// needs an allowlist entry saying so. The modifier must appear between the
/// link's opening line and the next `NavigationLink` (at most 60 lines on); a
/// modifier applied to a container further out is not seen.
@Suite("List link indicator scan")
struct ListLinkIndicatorScanTests {
    /// File -> (link line, then the line after it, trimmed and joined by " | ") -> reason.
    /// May only shrink.
    private static let allowlist: [String: [String: String]] = [
        "PhoneAdventureLogScreen.swift": [
            "NavigationLink { | PhoneEquipmentDiscoveryDestination(settings: settings, workoutID: summary.id)":
                "inside the workout detail ScrollView/LazyVStack, which draws no system chevron",
            "NavigationLink { | PhoneExerciseDetailScreen(":
                "inside the workout detail ScrollView/LazyVStack, which draws no system chevron",
            "NavigationLink { | PhoneSetDetailScreen(":
                "inside the exercise detail ScrollView/LazyVStack, which draws no system chevron",
        ],
        "PhoneInventoryScreen.swift": [
            "NavigationLink { | PhoneInventoryItemDetail(viewModel: viewModel, copyID: item.id)":
                "stock List in the overflow sheet: rows are plain text with no card, so the system chevron is their only affordance",
            "NavigationLink { | PhoneBagItemDetail(stack: stack, embedded: true)":
                "stock List in the overflow sheet: rows are plain text with no card, so the system chevron is their only affordance",
        ],
        "SettingsScreen.swift": [
            "NavigationLink(destination: destination) { | HStack(spacing: 13) {":
                "Settings is a stock grouped list, where the chevron is correct iOS behaviour",
        ],
    ]

    private static var iosURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Apps/iOS")
    }

    private static let listContainer = try! NSRegularExpression(pattern: #"\b(List|Form)\s*(\{|\()"#)

    /// Returns "link line | next line" keys for every link missing the modifier.
    static func unhiddenLinks(in lines: [String]) -> [(number: Int, key: String)] {
        var out: [(Int, String)] = []
        for (index, line) in lines.enumerated() where line.contains("NavigationLink") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("//"), !trimmed.hasPrefix("///"), trimmed.contains("NavigationLink {")
                    || trimmed.contains("NavigationLink(") else { continue }
            var window = [String]()
            var next = index + 1
            while next < lines.count, window.count < 60, !lines[next].contains("NavigationLink") {
                window.append(lines[next]); next += 1
            }
            if !window.joined(separator: "\n").contains("navigationLinkIndicatorVisibility(.hidden)") {
                let after = index + 1 < lines.count ? lines[index + 1].trimmingCharacters(in: .whitespaces) : ""
                out.append((index + 1, "\(trimmed) | \(after)"))
            }
        }
        return out
    }

    @Test("every NavigationLink in a List file hides the system chevron or is allowlisted")
    func listLinksHideTheChevron() throws {
        let walker = FileManager.default.enumerator(at: Self.iosURL, includingPropertiesForKeys: nil)
        var offenders: [String] = []
        for file in (walker?.allObjects as? [URL] ?? []) where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            guard Self.listContainer.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
            else { continue }
            let lines = text.components(separatedBy: "\n")
            for link in Self.unhiddenLinks(in: lines)
            where Self.allowlist[file.lastPathComponent]?[link.key] == nil {
                offenders.append("\(file.lastPathComponent):\(link.number)")
            }
        }
        #expect(offenders.isEmpty, "add .navigationLinkIndicatorVisibility(.hidden), or allowlist with a reason: \(offenders)")
    }

    @Test("the matcher distinguishes hidden and bare links")
    func matcherFixtures() {
        let bare = ["NavigationLink {", "    Destination()", "} label: {", "    Row()", "}", ".buttonStyle(.plain)"]
        #expect(Self.unhiddenLinks(in: bare).count == 1)
        let hidden = bare + [".navigationLinkIndicatorVisibility(.hidden)"]
        #expect(Self.unhiddenLinks(in: hidden).isEmpty)
        // The modifier of a later link does not rescue an earlier bare one.
        let two = bare + ["NavigationLink {", "} label: {", "}", ".navigationLinkIndicatorVisibility(.hidden)"]
        #expect(Self.unhiddenLinks(in: two).count == 1)
    }
}
