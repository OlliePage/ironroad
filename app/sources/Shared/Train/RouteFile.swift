import Foundation
import IronroadCore

/// Where a run began, in degrees. It is written nowhere but in the route's own
/// file, which leaves this device only as the route in Apple Health.
struct RoutePlace: Codable, Equatable, Sendable {
    let latitude: Double
    let longitude: Double

    /// Metres to a degree here. The earth is a little flat, and a kilometre
    /// measured on a ball would be up to three metres out.
    private var scale: (north: Double, east: Double) {
        let angle = latitude * .pi / 180
        return (111_132.92 - 559.82 * cos(2 * angle) + 1.175 * cos(4 * angle), 111_412.84 * cos(angle) - 93.5 * cos(3 * angle))
    }

    func metres(to place: RoutePlace) -> (east: Double, north: Double) {
        ((place.longitude - longitude) * scale.east, (place.latitude - latitude) * scale.north)
    }

    func place(of fix: RouteFix) -> RoutePlace {
        RoutePlace(latitude: latitude + fix.north / scale.north, longitude: longitude + fix.east / scale.east)
    }
}

/// A run's route while Apple Health does not have it: Apple loses an unfinished
/// one when the app closes. The first line is where it began, then a line for
/// each fix that was used.
struct RouteFile: Sendable {
    let url: URL

    /// Nil when there is none, or its first line is not whole.
    func read() -> (start: RoutePlace, fixes: [RouteFix])? {
        guard let lines = try? Data(contentsOf: url).split(separator: UInt8(ascii: "\n")), let first = lines.first,
              let start = try? JSONDecoder().decode(RoutePlace.self, from: first) else { return nil }
        // The last line may be half written.
        return (start, lines.dropFirst().compactMap { try? JSONDecoder().decode(RouteFix.self, from: $0) })
    }

    func begin(_ start: RoutePlace) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (JSONEncoder().encode(start) + [UInt8(ascii: "\n")]).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = url
        try url.setResourceValues(values)
    }

    func add(_ fix: RouteFix) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: JSONEncoder().encode(fix) + [UInt8(ascii: "\n")])
    }
}
