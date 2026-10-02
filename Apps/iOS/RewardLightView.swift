import IronroadCore
import SwiftUI

/// Where a casket's opening sits in its 1254 × 1254 source art, as a
/// polygon in unit-square coordinates (the art is drawn `scaledToFit` in a
/// square, so the same numbers place the light at any size).
///
/// How the polygons were derived (nt-diary-celebration, 28 Sep 2026): each
/// vertex was traced on a 2× nearest-neighbour crop of the source PNG with
/// a 20 px grid, following the inner edge of the rim — the line where each
/// light rim-top strip meets the dark inner wall — and the polygon was then
/// drawn back over the art to check it covers the inner planks and none of
/// the rim tops (`tools/design/diary_celebration_compare.py casket-overlay`
/// redraws those overlays). The front-left corner of each opening sits
/// under the iron corner cap, so the polygon follows the cap's inner edge
/// there. Colour and alpha analysis alone could not separate the inner
/// walls from the rim tops (both are the same wood), so the trace is by
/// hand.
struct CasketOpening {
    /// Clockwise from the left rim at the corner cap: back-left, back-right,
    /// front-right, front-left.
    let polygon: [CGPoint]
    /// Index pairs of the rim edges that face the viewer, where light
    /// spills over.
    let frontEdges: [(Int, Int)]
    /// How far above the rim the haze rises before it has faded: a quarter
    /// of the chest body's height, as a fraction of the square.
    let hazeRise: CGFloat

    private static func unit(_ points: [(CGFloat, CGFloat)]) -> [CGPoint] {
        points.map { CGPoint(x: $0.0 / 1254, y: $0.1 / 1254) }
    }

    /// `RoadwardenCasketOpen` (base and lid on one canvas). The chest body
    /// runs from the rim at about y 528 to its foot at 1216, so a quarter of
    /// it is about 0.14 of the square.
    static let roadwardenOpen = CasketOpening(
        polygon: unit([(235, 587), (400, 528), (1040, 645), (848, 757), (245, 625)]),
        frontEdges: [(0, 4), (4, 3), (3, 2)],
        hazeRise: 0.14)

    /// `RoadwardenCasketBase` (the lidless body used by the sealed casket
    /// icon), registered differently from the open art. The body runs from
    /// y 440 to 1243, so a quarter is about 0.16 of the square.
    static let roadwardenBase = CasketOpening(
        polygon: unit([(208, 556), (472, 440), (1088, 590), (808, 712), (224, 568)]),
        frontEdges: [(0, 4), (4, 3), (3, 2)],
        hazeRise: 0.16)

    /// The open lid's inner face in `RoadwardenCasketOpen` (the planked
    /// hollow, both curved ends' insides included; the strapped top band
    /// and the right end's outer disc excluded), traced the same way.
    static let roadwardenLidInnerFace = unit([(345, 248), (420, 262), (1003, 360), (1045, 392),
                                              (1052, 592), (432, 492), (372, 470)])

    func path(in size: CGSize) -> Path { Self.path(polygon, in: size) }

    static func path(_ polygon: [CGPoint], in size: CGSize) -> Path {
        Path { path in
            guard let first = polygon.first else { return }
            path.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
            for vertex in polygon.dropFirst() {
                path.addLine(to: CGPoint(x: vertex.x * size.width, y: vertex.y * size.height))
            }
            path.closeSubpath()
        }
    }

    func point(_ unit: CGPoint, _ size: CGSize) -> CGPoint { CGPoint(x: unit.x * size.width, y: unit.y * size.height) }

    /// A point inside the opening: `u` runs left to right, `v` front to back.
    func interior(u: CGFloat, v: CGFloat) -> CGPoint {
        let frontLeft = polygon[4], frontRight = polygon[3], backLeft = polygon[1], backRight = polygon[2]
        let front = CGPoint(x: frontLeft.x + (frontRight.x - frontLeft.x) * u, y: frontLeft.y + (frontRight.y - frontLeft.y) * u)
        let back = CGPoint(x: backLeft.x + (backRight.x - backLeft.x) * u, y: backLeft.y + (backRight.y - backLeft.y) * u)
        return CGPoint(x: front.x + (back.x - front.x) * v, y: front.y + (back.y - front.y) * v)
    }
}

/// A casket polygon as a SwiftUI shape (masks for the lid's inner face).
struct CasketPolygonShape: Shape {
    let polygon: [CGPoint]
    func path(in rect: CGRect) -> Path { CasketOpening.path(polygon, in: rect.size) }
}

/// Which part of the casket light a `RewardLightView` draws, so a casket
/// can put its lid between them.
enum CasketLightLayer {
    /// The molten-gold fill inside the opening, its shimmer, and the glow
    /// spilling over the front rim: drawn above the body, below the lid.
    case interior
    /// The soft haze rising out of the opening and the gold motes: drawn on
    /// top, kept off the lid's outer face by its caller.
    case haze
    /// Both, from one timeline, for a casket with no lid in the way (the
    /// opened sealed-casket icon).
    case all
}

/// The shared "reward light" reveal (nt-diary-celebration, owner feedback
/// 28 Sep 2026: "needs way more light", "still looks completely empty",
/// "the lights are going straight through the lid"): an opened casket reads
/// as brimming with molten gold light, in the manner of RuneScape:
/// Dragonwilds' reward chests. The interior is filled completely — a
/// radial gradient from white-gold at the centre through gold to amber at
/// the inner walls, masked to the opening's traced polygon so no plank
/// shows through — with a gentle shimmer; light spills over the front rim;
/// a wide, heavily blurred haze rises from the opening and has faded a
/// quarter of the chest's height above the rim; gold motes rise out of it.
/// There are no ray stripes and no disc behind the chest. Reduce Motion
/// keeps the still fill, spill and haze, without shimmer or motes
/// (`RewardLightState`).
struct RewardLightView: View {
    var opening: CasketOpening
    var layer: CasketLightLayer
    var isOpen: Bool
    var reduceMotion: Bool
    /// Keep shimmering and releasing motes for as long as the casket is on
    /// screen (the Roadwarden reveal); a list icon settles after its reveal
    /// so a column of opened caskets does not animate forever.
    var animatesContinuously = true
    /// A fixed instant for previews/screenshots; nil drives from real time.
    var previewElapsedMS: Int? = nil
    @Environment(\.scenePhase) private var scenePhase
    @State private var openedAt: Date?
    /// Set once a settling reveal has finished, which stops the timeline.
    @State private var settled = false

    private static let settleAfterMS = 2_400.0

    private func elapsedMS(now: Date) -> Double {
        if let previewElapsedMS { return Double(previewElapsedMS) }
        guard let openedAt else { return 0 }
        return max(0, now.timeIntervalSince(openedAt) * 1000)
    }

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation(minimumInterval: 1.0 / 30.0,
                                    paused: !isOpen || reduceMotion || settled || scenePhase != .active
                                        || previewElapsedMS != nil)) { context in
                let raw = elapsedMS(now: context.date)
                let elapsed = animatesContinuously ? raw : min(raw, Self.settleAfterMS)
                let stage = RewardLightState.stage(isOpen: isOpen, elapsedMS: Int(raw), reduceMotion: reduceMotion)
                if stage != .sealed {
                    // The light floods in over the first quarter second.
                    let strength = reduceMotion ? 1 : min(1, raw / 250)
                    let animated = !reduceMotion && (animatesContinuously || raw < Self.settleAfterMS)
                    ZStack {
                        if layer != .haze {
                            interior(size: proxy.size, elapsed: elapsed, strength: strength, animated: animated)
                        }
                        if layer != .interior {
                            haze(size: proxy.size, elapsed: elapsed, strength: strength, animated: animated)
                        }
                    }
                    .onChange(of: !animatesContinuously && raw >= Self.settleAfterMS) { _, done in
                        if done { settled = true }
                    }
                }
            }
        }
        .onChange(of: isOpen) { _, open in
            openedAt = open ? (openedAt ?? Date()) : nil
            if !open { settled = false }
        }
        .onAppear { if isOpen && openedAt == nil { openedAt = Date() } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Interior

    private func interior(size: CGSize, elapsed: Double, strength: Double, animated: Bool) -> some View {
        let side = min(size.width, size.height)
        let path = opening.path(in: size)
        let bounds = path.boundingRect
        let centre = CGPoint(x: bounds.midX, y: bounds.midY - bounds.height * 0.05)
        let time = elapsed / 1000
        let opening = opening
        return ZStack {
            // The fill: opaque molten gold, planks invisible under it. The
            // gradient is squashed to the opening's own proportions so the
            // amber reaches every inner wall.
            Canvas { context, _ in
                var fill = context
                fill.clip(to: path)
                fill.translateBy(x: centre.x, y: centre.y)
                fill.scaleBy(x: 1, y: max(0.25, bounds.height / bounds.width) * 1.5)
                let radius = bounds.width * 0.52
                fill.fill(Path(ellipseIn: CGRect(x: -radius * 1.5, y: -radius * 1.5, width: radius * 3, height: radius * 3)),
                          with: .radialGradient(Gradient(stops: [
                              .init(color: Color(celebrationHex: 0xFFFBE6), location: 0),
                              .init(color: Color(celebrationHex: 0xFFF3B0), location: 0.22),
                              .init(color: Color(celebrationHex: 0xFFE93F), location: 0.5),
                              .init(color: Color(celebrationHex: 0xE0A82E), location: 1)
                          ]), center: .zero, startRadius: 0, endRadius: radius))
            }
            .opacity(strength)

            // Shimmer, spill over the rim and bloom, all additive.
            Canvas { context, _ in
                if animated {
                    context.drawLayer { shimmer in
                        shimmer.clip(to: path)
                        shimmer.addFilter(.blur(radius: side * 0.03))
                        let drift = CGFloat(sin(time * 0.9)) * bounds.width * 0.16
                        let pulse = 0.28 + 0.1 * sin(time * 2.3)
                        let w = bounds.width * 0.42, h = bounds.height * 0.55
                        shimmer.fill(Path(ellipseIn: CGRect(x: centre.x + drift - w / 2, y: centre.y - h / 2, width: w, height: h)),
                                     with: .color(.white.opacity(pulse)))
                        for index in 0..<7 {
                            let seed = Double(index)
                            let glint = opening.point(opening.interior(
                                u: 0.12 + CGFloat((seed * 0.37).truncatingRemainder(dividingBy: 0.76)),
                                v: 0.2 + CGFloat((seed * 0.53).truncatingRemainder(dividingBy: 0.6))), size)
                            let twinkle = max(0, sin(time * (1.7 + seed * 0.3) + seed * 2.1))
                            let r = side * 0.012
                            shimmer.fill(Path(ellipseIn: CGRect(x: glint.x - r, y: glint.y - r, width: r * 2, height: r * 2)),
                                         with: .color(.white.opacity(0.7 * twinkle)))
                        }
                    }
                }
                // Light spilling over the front rim edges.
                var spill = Path()
                for (a, b) in opening.frontEdges {
                    spill.move(to: opening.point(opening.polygon[a], size))
                    spill.addLine(to: opening.point(opening.polygon[b], size))
                }
                context.drawLayer { glow in
                    glow.addFilter(.blur(radius: side * 0.03))
                    glow.stroke(spill, with: .color(Color(celebrationHex: 0xFFD23F, opacity: 0.75)),
                                style: StrokeStyle(lineWidth: side * 0.06, lineCap: .round, lineJoin: .round))
                }
                context.drawLayer { line in
                    line.addFilter(.blur(radius: side * 0.006))
                    line.stroke(spill, with: .color(Color(celebrationHex: 0xFFF6C2, opacity: 0.8)),
                                style: StrokeStyle(lineWidth: side * 0.012, lineCap: .round, lineJoin: .round))
                }
                // A soft bloom a little past the rim all the way round.
                context.drawLayer { bloom in
                    bloom.addFilter(.blur(radius: side * 0.035))
                    bloom.fill(path, with: .color(Color(celebrationHex: 0xFFE93F, opacity: 0.45)))
                }
            }
            .blendMode(.plusLighter)
            .opacity(strength)
        }
    }

    // MARK: Haze and motes

    private func haze(size: CGSize, elapsed: Double, strength: Double, animated: Bool) -> some View {
        let side = min(size.width, size.height)
        let path = opening.path(in: size)
        let bounds = path.boundingRect
        let rise = opening.hazeRise * side
        let time = elapsed / 1000
        let breathe = animated ? 0.9 + 0.1 * sin(time * 1.3) : 1
        let opening = opening
        return Canvas { context, _ in
            // Stacked copies of the opening, each a little higher and
            // fainter, blurred into one soft column of warm air that has
            // faded out `rise` above the rim.
            context.drawLayer { column in
                column.addFilter(.blur(radius: side * 0.05))
                let steps = 10
                for step in 0..<steps {
                    let k = Double(step) / Double(steps)
                    var lifted = column
                    lifted.translateBy(x: 0, y: -rise * CGFloat(k))
                    lifted.fill(path, with: .color(Color(celebrationHex: 0xFFE27A, opacity: 0.27 * (1 - k) * breathe)))
                }
            }
            guard animated else { return }
            // Gold motes rising out of the opening, each on its own cycle.
            context.drawLayer { motes in
                for index in 0..<22 {
                    let seed = Double(index)
                    let period = 1.6 + (seed * 0.29).truncatingRemainder(dividingBy: 0.9)
                    let phase = ((time + seed * 0.37) / period).truncatingRemainder(dividingBy: 1)
                    let start = opening.point(opening.interior(
                        u: 0.08 + CGFloat((seed * 0.411).truncatingRemainder(dividingBy: 0.84)),
                        v: CGFloat((seed * 0.257).truncatingRemainder(dividingBy: 0.9))), size)
                    let height = (rise * 1.8 + bounds.height * 0.3) * CGFloat(0.7 + (seed * 0.13).truncatingRemainder(dividingBy: 0.5))
                    let x = start.x + CGFloat(sin(phase * 5 + seed)) * side * 0.012
                    let y = start.y - height * CGFloat(phase)
                    let alpha = sin(phase * .pi) * 0.95
                    let r = max(0.7, side * (0.004 + 0.002 * seed.truncatingRemainder(dividingBy: 3)))
                    motes.fill(Path(ellipseIn: CGRect(x: x - r * 1.8, y: y - r * 1.8, width: r * 3.6, height: r * 3.6)),
                               with: .color(Color(celebrationHex: 0xE0A82E, opacity: alpha * 0.35)))
                    motes.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                               with: .color(Color(celebrationHex: 0xFFE27A, opacity: alpha)))
                }
            }
        }
        .blendMode(.plusLighter)
        .opacity(strength)
    }
}
