import Foundation
import Testing

/// Where a player has been never leaves their device. Only three files can ask
/// Apple where that is, one more reads back what they saved, and the package, which the server is built from, has no
/// word for it.
@Suite("Location scan")
struct LocationScanTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func files(in folder: String, naming word: String) throws -> Set<String> {
        let all = try #require(FileManager.default.enumerator(at: Self.root.appendingPathComponent(folder), includingPropertiesForKeys: nil))
        var found: Set<String> = []
        for case let url as URL in all where url.pathExtension == "swift" {
            if try String(contentsOf: url, encoding: .utf8).contains(word) { found.insert(url.lastPathComponent) }
        }
        return found
    }

    @Test("Only the run recorder, its GPS, the Watch's own route and the map of an old one know Apple's places")
    func location() throws {
        #expect(try files(in: "Apps", naming: "import CoreLocation") == ["AppleWorkoutRecorder.swift", "GPSDistanceSource.swift", "HealthRouteReader.swift", "WatchRouteReader.swift"])
        #expect(try files(in: "Sources", naming: "atitude").isEmpty)
        #expect(try files(in: "Sources", naming: "CoreLocation").isEmpty)
    }

    @Test("A place in degrees goes nowhere but into the route's own file and Apple's route, and comes back only as metres")
    func degrees() throws {
        #expect(try files(in: "Apps", naming: "atitude") == ["AppleWorkoutRecorder.swift", "GPSDistanceSource.swift", "HealthRouteReader.swift", "RouteFile.swift", "WatchRouteReader.swift"])
    }
}
