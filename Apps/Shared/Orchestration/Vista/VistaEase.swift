import Foundation
import IronroadCore

/// How much of the road is drawn. A device that is hot gets half the pictures
/// and less in each of them; one that is too hot gets one picture that stands
/// still.
enum VistaEase: Int, Codable, Sendable, CaseIterable, Comparable {
    case whole, simpler, still

    static func < (one: Self, other: Self) -> Bool { one.rawValue < other.rawValue }

    /// Apple asks for it in these words: at `serious` go from 60 pictures a
    /// second to 30 and draw less in each, at `critical` leave out whatever the
    /// person does not need.
    /// https://developer.apple.com/documentation/foundation/processinfo/thermalstate-swift.enum/serious
    /// Somebody who has asked for less power is given the same as at `serious`.
    static func wanted(heat: ProcessInfo.ThermalState, isLowPower: Bool) -> VistaEase {
        switch heat {
        case .nominal, .fair: isLowPower ? .simpler : .whole
        case .serious: .simpler
        case .critical: .still
        @unknown default: .simpler
        }
    }

    // MARK: What is left out

    /// Until it stands still, one that will is drawn like the simpler one.
    var picturesPerSecond: Int { self == .whole ? 60 : 30 }
    /// How many of the screen's own points are drawn, along each side of the picture.
    var sharpness: Double { self == .whole ? 1 : 2.0 / 3 }
    /// The sun's and the moon's. The traveller keeps the dark patch under their feet.
    var castsShadows: Bool { self == .whole }
    /// Every so many plants, one is drawn.
    var plants: Int { self == .whole ? 1 : 2 }
    var fires: Int { self == .whole ? VistaFirelight.most : 1 }
    var hasSparks: Bool { self == .whole }
    var raindrops: Float { self == .whole ? 1 : 0.4 }

    /// The same plants every time it is asked, so that none comes and goes as
    /// the road is walked.
    static func keeps(_ place: WorldPoint, oneIn count: Int) -> Bool {
        count <= 1 || ((place.x &* 31 &+ place.z) % count + count) % count == 0
    }
}

/// Which of them it is now.
///
/// It gives way at once. It comes back one step at a time, and only when less
/// ease has been enough for the whole of a pause, so that heat going to and fro
/// at a border does not take the picture with it.
struct VistaCooling: Sendable, Equatable {
    static let pause = 20.0

    private(set) var ease: VistaEase
    private var coolerSince: Double?

    init(_ ease: VistaEase = .whole) { self.ease = ease }

    /// Told every so often what is wanted, in seconds of a clock that only goes on.
    mutating func turn(to wanted: VistaEase, at now: Double) {
        guard wanted < ease else {
            (ease, coolerSince) = (wanted, nil)
            return
        }
        let since = coolerSince ?? now
        coolerSince = since
        guard now - since >= Self.pause else { return }
        ease = VistaEase(rawValue: ease.rawValue - 1) ?? wanted
        coolerSince = ease > wanted ? now : nil
    }
}

/// When a picture that is to stand still is finished: everything has been in its
/// place for a while without a break. RealityKit gets its shaders ready while it
/// draws, and what waits for one is missing until then.
struct VistaFinish: Sendable, Equatable {
    static let seconds = 2.0

    private var ready = 0.0
    var isFinished: Bool { ready >= Self.seconds }

    mutating func advance(isReady: Bool, seconds: Double) { ready = isReady ? ready + seconds : 0 }
}

/// The sky on the inside of a ball around the camera, for a renderer that has no
/// sky of its own.
enum VistaDome {
    /// Nearer than the camera's furthest, and further than any ground.
    static let radius: Float = 130
    private static let columns = 32
    private static let rows = 16

    /// Where in the world a part of the sky picture is: its middle is straight
    /// ahead of a camera that has not been turned (−Z), and its right is that
    /// camera's right (+X).
    static func way(across: Float, down: Float) -> SIMD3<Float> {
        let (turn, fall) = (across * 2 * .pi, down * .pi)
        return SIMD3(-sin(turn) * sin(fall), cos(fall), cos(turn) * sin(fall))
    }

    /// Seen from inside. `onPicture` counts down from the top.
    static let mesh: (positions: [SIMD3<Float>], onPicture: [SIMD2<Float>], triangles: [UInt32]) = {
        var positions: [SIMD3<Float>] = []
        var onPicture: [SIMD2<Float>] = []
        var triangles: [UInt32] = []
        for row in 0...rows {
            for column in 0...columns {
                let place = SIMD2(Float(column) / Float(columns), Float(row) / Float(rows))
                onPicture.append(place)
                positions.append(way(across: place.x, down: place.y) * radius)
                guard row < rows, column < columns else { continue }
                let first = UInt32(row * (columns + 1) + column)
                let below = first + UInt32(columns + 1)
                triangles += [first, below, first + 1, first + 1, below, below + 1]
            }
        }
        return (positions, onPicture, triangles)
    }()
}
