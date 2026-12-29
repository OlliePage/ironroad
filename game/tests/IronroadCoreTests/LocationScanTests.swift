import Foundation
import Testing

/// Where a player has been never leaves their device. Only three files can ask
/// Apple where that is, one more reads back what they saved, and the package, which the server is built from, has no
/// word for it.
@Suite("Location scan")
struct LocationScanTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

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
        #expect(try files(in: "app/sources", naming: "import CoreLocation") == ["AppleWorkoutRecorder.swift", "GPSDistanceSource.swift", "HealthRouteReader.swift", "WatchRouteReader.swift"])
        #expect(try files(in: "game/sources", naming: "atitude").isEmpty)
        #expect(try files(in: "game/sources", naming: "CoreLocation").isEmpty)
    }

    @Test("A place in degrees goes nowhere but into the route's own file and Apple's route, and comes back only as metres")
    func degrees() throws {
        // The last makes up a route in the sea for the drawings to be compared with, and no released app has it.
        #expect(try files(in: "app/sources", naming: "atitude") == [
            "AppleWorkoutRecorder.swift", "GPSDistanceSource.swift", "HealthRouteReader.swift", "RouteFile.swift", "WatchRouteReader.swift",
            "TrainRunProof.swift"
        ])
        let madeUp = try String(contentsOf: Self.root.appendingPathComponent("app/sources/iOS/Train/TrainRunProof.swift"), encoding: .utf8)
        #expect(madeUp.hasPrefix("#if DEBUG\n") && madeUp.hasSuffix("\n#endif\n"))
        #expect(madeUp.components(separatedBy: "\n#").count == 2, "the whole file is inside the one #if")
        #expect(madeUp.components(separatedBy: "atitude").count == 2 && madeUp.contains("RoutePlace(latitude: 56, longitude: 3)"))
    }
}
