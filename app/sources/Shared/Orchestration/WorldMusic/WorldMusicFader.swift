import IronroadCore

/// Brings the music in, lets it go, and leans it from one mix to another too
/// slowly to catch happening.
public struct WorldMusicFader: Sendable, Equatable {
    /// From silence to all of it.
    static let openingSeconds = 4.0
    /// And back.
    static let closingSeconds = 1.2
    /// How long one layer would take from nothing to its fullest.
    static let leaningSeconds = 20.0

    private var layers: [WorldMusicLayer: Double] = [:]
    private var opening = 0.0

    public init() {}

    public var isSilent: Bool { opening == 0 }

    public func loudness(of layer: WorldMusicLayer) -> Double { (layers[layer] ?? 0) * opening }

    /// One step on. Nil is silence. True while there is still some way to go.
    @discardableResult
    public mutating func move(towards mix: WorldMusicMix?, seconds: Double) -> Bool {
        guard let mix else {
            opening = max(0, opening - seconds / Self.closingSeconds)
            return opening > 0
        }
        // Nobody hears a change made in silence.
        let furthest = isSilent ? 1 : seconds / Self.leaningSeconds
        opening = min(1, opening + seconds / Self.openingSeconds)
        var isThere = opening == 1
        for layer in WorldMusicLayer.allCases {
            let now = layers[layer] ?? 0, target = mix.loudness(of: layer)
            let next = now < target ? min(target, now + furthest) : max(target, now - furthest)
            layers[layer] = next
            if next != target { isThere = false }
        }
        return !isThere
    }
}
