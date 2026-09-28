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
    /// A lid part-way open, for a caller that drives the swing from its own
    /// clock (the diary celebration's reward chest).
    init(progress: Double, reduceMotion: Bool) {
        self.progress = progress
        self.reduceMotion = reduceMotion
    }

    /// The closed casket. Only this one closed image exists today; when
    /// closed-state art matching the lit casket arrives, swap it here.
    static let closedImageName = "RoadwardenCasketClosed"
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    private var opening: Double { min(1, max(0, progress)) }

    /// The art agent's lit variant (`RoadwardenCasketOpenLit`, same 1254 ×
    /// 1254 registration) replaces the drawn interior light once it lands
    /// in the asset catalogue; the haze and motes still rise over it.
    private static let hasLitArt = UIImage(named: "RoadwardenCasketOpenLit") != nil
    private var openCasketImageName: String { Self.hasLitArt ? "RoadwardenCasketOpenLit" : "RoadwardenCasketOpen" }
    private var lidAngle: Double { reduceMotion ? 0 : (1 - opening) * 72 }

    /// Back to front: the open body; the molten-gold interior and the glow
    /// spilling over its front rim; the lid, whose inner face is warmed by
    /// the light; then the haze and motes, which may drift over the lid's
    /// inner face but are cut away from its outer face, so no light ever
    /// crosses the outside of the lid (Ollie, 28 Sep: "looks like the
    /// lights are going straight through the lid"). No disc or glow sits
    /// behind the chest.
    var body: some View {
        ZStack {
            Image(openCasketImageName).resizable().scaledToFit()
                .mask(CasketHingeRegion(lid: false))
                .opacity(opening)
            if opening > 0.05, !Self.hasLitArt {
                RewardLightView(opening: .roadwardenOpen, layer: .interior, isOpen: true, reduceMotion: reduceMotion)
                    .opacity(opening)
            }
            lid
                .opacity(opening)
            if opening > 0.05 {
                RewardLightView(opening: .roadwardenOpen, layer: .haze, isOpen: true, reduceMotion: reduceMotion)
                    .mask {
                        ZStack {
                            Rectangle()
                            lidOuterFace.blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                    .opacity(opening)
            }
            Image(Self.closedImageName).resizable().scaledToFit()
                .opacity(1 - opening)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func hinged<Content: View>(_ content: Content) -> some View {
        content.rotation3DEffect(.degrees(lidAngle), axis: (x: 1, y: 0.16, z: 0),
                                 anchor: UnitPoint(x: 0.58, y: 0.45), perspective: 0.12)
    }

    /// The lid, its inner face warmed from below by an additive glow that
    /// is brightest at the hinge line, nearest the light.
    private var lid: some View {
        hinged(
            Image(openCasketImageName).resizable().scaledToFit()
                .mask(CasketHingeRegion(lid: true))
                .overlay {
                    if !Self.hasLitArt {
                        LinearGradient(stops: [
                            .init(color: Color(celebrationHex: 0xFFE93F, opacity: 0.05), location: 0.18),
                            .init(color: Color(celebrationHex: 0xFFD23F, opacity: 0.55), location: 0.48)
                        ], startPoint: .top, endPoint: .bottom)
                        .mask(CasketPolygonShape(polygon: CasketOpening.roadwardenLidInnerFace).blur(radius: 3))
                        .blendMode(.plusLighter)
                    }
                }
        )
    }

    /// The lid's outside (its strapped top band and the right end's disc):
    /// the lid's own pixels minus its inner face.
    private var lidOuterFace: some View {
        hinged(
            ZStack {
                Image(openCasketImageName).resizable().scaledToFit()
                    .mask(CasketHingeRegion(lid: true))
                CasketPolygonShape(polygon: CasketOpening.roadwardenLidInnerFace)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
        )
    }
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
