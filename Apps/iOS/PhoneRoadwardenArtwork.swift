import SwiftUI
import UIKit

/// Both poses retain one source canvas. The shader moves only cloth and the
/// waving left forearm; the right hand, staff, boots and face stay registered.
struct RoadwardenCharacterRig: View {
    var farewell: Bool
    var animated: Bool
    var reduceMotion: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0,
                                paused: !animated || reduceMotion || scenePhase != .active)) { context in
            let clock = animated && !reduceMotion && scenePhase == .active
                ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 120) : 0
            Image(farewell ? "RoadwardenFarewellCharacter" : "RoadwardenCharacter")
                .resizable().scaledToFit()
                .visualEffect { content, proxy in
                    content.distortionEffect(ShaderLibrary.roadwardenCloth(
                        .float2(proxy.size), .float(Float(clock)), .float(farewell ? 1 : 0)),
                        maxSampleOffset: CGSize(width: 8, height: 4),
                        isEnabled: animated && !reduceMotion)
                }
        }.accessibilityHidden(true)
    }
}

/// A registered, illustrated hinge transition. The open source's lower body
/// remains still while its lid unfolds around the photographed rear hinge.
/// Closed/open plates share a canvas; the front plate covers the closed join.
struct RoadwardenCasketRig: View, Animatable {
    nonisolated var progress: Double
    var reduceMotion: Bool
    init(isOpen: Bool, reduceMotion: Bool) {
        self.progress = isOpen ? 1 : 0
        self.reduceMotion = reduceMotion
    }
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    private var opening: Double { min(1, max(0, progress)) }

    /// The art agent's lit variant (`RoadwardenCasketOpenLit`, same 1254 ×
    /// 1254 registration) drops in without a code change once it lands in
    /// the asset catalogue; until then this draws the light over the
    /// existing `RoadwardenCasketOpen` art.
    private var openCasketImageName: String {
        UIImage(named: "RoadwardenCasketOpenLit") != nil ? "RoadwardenCasketOpenLit" : "RoadwardenCasketOpen"
    }

    var body: some View {
        ZStack {
            Image(openCasketImageName).resizable().scaledToFit()
                .mask(CasketHingeRegion(lid: false))
                .opacity(opening)
            // The gold-light reveal (nt-diary-celebration, 28 Sep): reads as
            // full of light rather than an empty interior. Drawn above the
            // open base and below the lid/motes so the light sits inside
            // the box, not floating in front of it. Clipped to the box's
            // own interior opening (Ollie, 28 Sep: "the lights are going
            // the wrong way ... straight through the lid") rather than the
            // view's full square, so it reads as coming from inside the
            // chest instead of floating free of it.
            if opening > 0.05 {
                RewardLightView(isOpen: true, reduceMotion: reduceMotion,
                                openingCenterUnit: RoadwardenCasketGeometry.openingCenterUnit)
                    .opacity(opening)
            }
            Image(openCasketImageName).resizable().scaledToFit()
                .mask(CasketHingeRegion(lid: true))
                // The lid's inner face reads as lit from inside (point C):
                // a warm ellipse, masked to the same lid region and blended
                // additively, brightest near the hinge where it is closest
                // to the opening.
                .overlay {
                    Ellipse()
                        .fill(RadialGradient(colors: [IronroadStyle.levelUp.opacity(0.4 * opening), .clear],
                                             center: UnitPoint(x: 0.5, y: 0.78), startRadius: 4, endRadius: 240))
                        .blendMode(.plusLighter)
                        .mask(CasketHingeRegion(lid: true))
                }
                .rotation3DEffect(.degrees(reduceMotion ? 0 : (1 - opening) * 72),
                                  axis: (x: 1, y: 0.16, z: 0),
                                  anchor: UnitPoint(x: 0.58, y: 0.45), perspective: 0.12)
                .opacity(opening)
            Image("RoadwardenCasketClosed").resizable().scaledToFit()
                .opacity(1 - opening)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// The casket art's own interior opening (`RoadwardenCasketOpen`/`Base`,
/// both registered at the same 1254 × 1254 canvas), measured by eye against
/// the source art rather than pixel-sampled (coordinator review 28 Sep,
/// point C: "measure the polygon from the RoadwardenCasketOpen/Base art at
/// 1254 registration") — an [ASSUMPTION], close enough that
/// `RewardLightView`'s rays and motes rise from the real opening rather
/// than a generic screen fraction, not a pixel-exact trace. Shared by the
/// open-casket rig and the sealed-casket icon, whose base art shares the
/// same framing. Normalized 0–1 unit-square coordinates: the corners trace
/// the visible interior rim (back-left, back-right, front-right, front-left
/// going clockwise from the hinge), and `openingCenterUnit` is their
/// centroid — the point `RewardLightView` actually anchors on.
enum RoadwardenCasketGeometry {
    static let openingCenterUnit = UnitPoint(x: 0.4925, y: 0.455)
}

private struct CasketHingeRegion: Shape {
    var lid: Bool
    func path(in rect: CGRect) -> Path {
        // Normalized source coordinates; complementary masks share the seam.
        let left = CGPoint(x: 0, y: rect.height * 0.335)
        let right = CGPoint(x: rect.width, y: rect.height * 0.535)
        return Path { path in
            path.move(to: left); path.addLine(to: right)
            path.addLine(to: CGPoint(x: rect.maxX, y: lid ? rect.minY : rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: lid ? rect.minY : rect.maxY))
            path.closeSubpath()
        }
    }
}

/// Stable deterministic particles, never gameplay randomness. Paused when the
/// app is inactive and absent under Reduce Motion; no timer advances a visit.
struct RoadwardenMotes: View {
    var reduceMotion: Bool
    var golden = false
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: scenePhase != .active)) { context in
                Canvas { canvas, size in
                    let time = context.date.timeIntervalSinceReferenceDate
                    for index in 0..<9 {
                        let seed = Double(index)
                        let x = size.width * (0.13 + (seed * 0.137).truncatingRemainder(dividingBy: 0.76))
                        let travel = (time * (golden ? 0.06 : 0.016) + seed * 0.113).truncatingRemainder(dividingBy: 1)
                        let y = size.height * (1 - travel)
                        let radius = golden ? 1.7 : 0.8
                        canvas.opacity = sin(travel * .pi) * (golden ? 0.5 : 0.22)
                        canvas.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                                    with: .color(golden ? IronroadStyle.levelUp : IronroadStyle.cream))
                    }
                }
            }.accessibilityHidden(true).allowsHitTesting(false)
        }
    }
}
