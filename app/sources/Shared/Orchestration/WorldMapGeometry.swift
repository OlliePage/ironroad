import Foundation

/// Dependency-free geometry for the world map.
///
/// These exist rather than `CGSize`/`CGPoint` because this target is shared
/// with the server-side package and must not import CoreGraphics. Conversion
/// to CoreGraphics happens at the SwiftUI boundary and nowhere else.
public struct MapSize: Sendable, Equatable, Codable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct MapPoint: Sendable, Equatable, Codable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = MapPoint(x: 0, y: 0)
}
