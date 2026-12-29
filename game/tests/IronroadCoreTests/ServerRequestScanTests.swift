import Foundation
import Testing

/// Source scan over the apps: every request to an Ironroad server goes through
/// `URLSession.serverData`, so that a sign-in the server has ended is noticed
/// whichever screen asked.
@Suite("Requests to an Ironroad server")
struct ServerRequestScanTests {
    private static var appsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("app/sources")
    }

    @Test("Nothing in the apps sends one past it")
    func shared() throws {
        let walker = FileManager.default.enumerator(at: Self.appsURL, includingPropertiesForKeys: nil)
        let files = (walker?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        #expect(files.count > 100, "The scan found the apps.")
        let offenders = try files.filter { try String(contentsOf: $0, encoding: .utf8).contains("URLSession.shared.data(for:") }
        #expect(offenders.isEmpty, "Use URLSession.shared.serverData(for:): \(offenders.map(\.lastPathComponent))")
    }
}
