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

    // The lid is cut from the painted open pose, so it only reads as the same
    // lid near that pose: turned further it floats as a flat card above the
    // closed dome. The closed plate therefore hands over to the lit open
    // master early, behind the rising light, and the lid swings only through
    // its last few degrees (it-loot-casket-art; no closed-pose or separate
    // lid art exists yet). Tunable.
    private static let handoverStart = 0.3
    private static let handoverLength = 0.3
    private static let swingDegrees = 24.0
    private var handover: Double {
        min(1, max(0, (opening - Self.handoverStart) / Self.handoverLength))
    }
    private var swing: Double {
        min(1, max(0, (opening - Self.handoverStart) / (1 - Self.handoverStart)))
    }
    private var lidAngle: Double { reduceMotion ? 0 : (1 - swing) * Self.swingDegrees }

    /// Back to front: the lit open body; the lid; then the haze and motes,
    /// which may drift over the lid's inner face but are cut away from its
    /// outer face, so no light ever crosses the outside of the lid (Ollie,
    /// 28 Sep: "looks like the lights are going straight through the lid").
    /// No disc or glow sits behind the chest. The closed plate fades out as
    /// the open pose takes over.
    var body: some View {
        ZStack {
            Image(LootCasketArt.open).resizable().scaledToFit()
                .mask(CasketHingeRegion(lid: false))
                .opacity(handover)
            lid
                .opacity(handover)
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
                .opacity(1 - handover)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func hinged<Content: View>(_ content: Content) -> some View {
        content.rotation3DEffect(.degrees(lidAngle), axis: (x: 1, y: 0.16, z: 0),
                                 anchor: UnitPoint(x: 0.58, y: 0.45), perspective: 0.12)
    }

    private var lid: some View {
        hinged(
            Image(LootCasketArt.open).resizable().scaledToFit()
                .mask(CasketHingeRegion(lid: true))
        )
    }

    /// The lid's outside (its strapped top band and the right end's disc):
    /// the lid's own pixels minus its inner face.
    private var lidOuterFace: some View {
        hinged(
            ZStack {
                Image(LootCasketArt.open).resizable().scaledToFit()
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

/// The owner-approved canonical loot casket (AD-038, 28 Sep 2026), the way
/// loot is shown to the player. The lit open state is a lighting-only edit
/// of `RoadwardenCasketOpen`, so the reveal's hinge seam, lid pivot and scale
/// carry over unchanged; the lidless state shares its body pixel for pixel.
/// The closed plate predates it but lands within about 18 px of the same
/// body, so it stands in for the closed state until matching closed and
/// separate-lid art exists (docs/art/2026-09-28-loot-casket-closed-and-lid-brief.md).
/// The older lidless base and separate lid are a different drawing and are
/// never paired with the lit art.
enum LootCasketArt {
    static let closed = "RoadwardenCasketClosed"
    static let open = "RoadwardenCasketOpenLit"
    static let lidless = "RoadwardenCasketBaseLit"
}

#if DEBUG
import IronroadCore

/// Static review of the canonical loot casket (it-loot-casket-art), with no
/// network: the Roadwarden reveal's rig held at a chosen point of its swing
/// (`--loot-casket-progress=0…1`, default 1), and the workout's sealed casket
/// sealed and opened at its real 54 pt size. `--loot-casket-reduce-motion`
/// renders the rig as Reduce Motion does. Launched with
/// `--ironroad-loot-casket-review`; release builds contain none of it.
struct LootCasketReviewScreen: View {
    static let launchArgument = "--ironroad-loot-casket-review"
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains(launchArgument) }

    private let progress: Double
    private let reduceMotion: Bool

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        let raw = arguments.first { $0.hasPrefix("--loot-casket-progress=") }?
            .dropFirst("--loot-casket-progress=".count)
        progress = raw.flatMap { Double($0) }.map { min(1, max(0, $0)) } ?? 1
        reduceMotion = arguments.contains("--loot-casket-reduce-motion")
    }

    private var rig: RoadwardenCasketRig {
        var rig = RoadwardenCasketRig(isOpen: false, reduceMotion: reduceMotion)
        rig.progress = progress
        return rig
    }

    private static func reveal(opened: Bool) -> SealedRewardReveal {
        var reveal = SealedRewardReveal(reward: .sealed(dropID: "review-casket", clueCasket: false))!
        guard opened else { return reveal }
        _ = reveal.beginOpening()
        reveal.finish(OpenDropsResponse(
            workoutID: "review-casket",
            items: [SessionDropItemPayload(itemID: "fragment_iron_frame", quantity: 1),
                    SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)],
            opened: true, duplicate: false))
        return reveal
    }

    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("--loot-casket-animate") {
            LootCasketRevealReplay(reduceMotion: reduceMotion)
        } else {
            board
        }
    }

    private var board: some View {
        VStack(spacing: 12) {
            Text("LOOT CASKET · REVIEW · DEBUG · progress \(progress, specifier: "%.2f")\(reduceMotion ? " · reduce motion" : "")")
                .font(.system(size: 9, weight: .heavy)).tracking(0.6)
                .foregroundStyle(IronroadStyle.levelUp)
            rig.frame(height: 300)
            PhoneSealedRewardView(reveal: Self.reveal(opened: false), canOpen: true, open: {})
            PhoneSealedRewardView(reveal: Self.reveal(opened: true), canOpen: false, open: {})
            HStack(spacing: 18) {
                PhoneDropCasketIcon(isOpen: false).frame(width: 29, height: 29)
                PhoneDropCasketIcon(isOpen: false).frame(width: 54, height: 54)
                PhoneDropCasketIcon(isOpen: true).frame(width: 54, height: 54)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IronroadStyle.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

/// The real Roadwarden encounter, sealed casket first, turning to its
/// opening stage 2.5 s after launch so the reveal's own animation can be
/// recorded after the launch fade has finished.
private struct LootCasketRevealReplay: View {
    let reduceMotion: Bool
    @State private var stage: RandomEventPresentationStage = .casket
    private let configuration = RoadwardenProofConfiguration(arguments: [])

    var body: some View {
        PhoneRandomEventEncounter(notice: configuration.notice(for: .opening), stage: stage,
                                  advance: {}, skip: {},
                                  reduceMotionOverride: reduceMotion ? true : nil,
                                  referenceDate: configuration.now)
            .preferredColorScheme(.dark)
            .task {
                try? await Task.sleep(for: .seconds(2.5))
                stage = .opening
            }
    }
}
#endif
