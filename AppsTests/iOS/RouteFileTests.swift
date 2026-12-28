import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// The places here are made up: the middle of the North Sea.
@Suite("A run's route on disk")
@MainActor
struct RouteFileTests {
    private let file = RouteFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("route-\(UUID().uuidString)/route.jsonl"))
    private let start = RoutePlace(latitude: 56, longitude: 3)

    private func fix(_ second: Double, _ east: Double, _ north: Double) -> RouteFix {
        RouteFix(at: Date(timeIntervalSince1970: 1_798_394_400 + second), east: east, north: north, accuracy: 5, speed: 3)
    }

    @Test("It comes back, without the half line of an app that closed while it wrote")
    func roundTrip() throws {
        try file.begin(start)
        try file.add(fix(1, 0, 0))
        try file.add(fix(4, 3, 9))
        let handle = try FileHandle(forWritingTo: file.url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"at":12"#.utf8))
        try handle.close()
        let read = try #require(file.read())
        #expect(read.start == start && read.fixes == [fix(1, 0, 0), fix(4, 3, 9)])
        #expect(try file.url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test("Metres and degrees turn into each other, and a degree north is as long as it is")
    func projection() {
        let there = start.place(of: fix(0, 4_000, -7_000)), back = start.metres(to: there)
        #expect(abs(back.east - 4_000) < 0.001 && abs(back.north + 7_000) < 0.001)
        // One degree of latitude at 56 degrees north is 111.34 km, and of longitude 62.40 km.
        let far = start.metres(to: RoutePlace(latitude: 57, longitude: 4))
        #expect(abs(far.north - 111_340) < 20 && abs(far.east - 62_395) < 20)
    }
}
