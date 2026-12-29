import IronroadCore
import RealityKit
import SwiftUI

/// What a traveller looks like: the body the player has built and what they
/// have equipped, now or on another day.
struct TravellerLooks: Equatable, Sendable {
    let channels: AvatarChannels
    let equipped: [ItemID]
}

extension TravellerLooks {
    /// The player as they were on the day a former self comes from. Nil for one
    /// met before a fight kept what it looked like.
    init?(_ former: FormerSelf) {
        guard let body = former.body, let kit = former.kit else { return nil }
        self.init(channels: body, equipped: kit)
    }
}

extension EnvironmentValues {
    /// Set by whoever knows the player's levels and kit. Without it a fight
    /// keeps the drawing it had.
    @Entry var travellerLooks: TravellerLooks?
    /// Told of every picture of them, and whether it could be seen, by a measured run.
    @Entry var onTravellerDrawn: (@MainActor @Sendable (_ isSeen: Bool) -> Void)?
}

/// The player's own traveller in a fight: the one from the road, drawn as an
/// illustrated card (decision 37). Its middle is the ground between their feet.
struct FightTraveller: View {
    /// The enemy's own colour.
    let rim: SIMD3<Float>
    let reel: FightReel
    /// How high somebody of 1.8 metres is to be drawn.
    let standing: CGFloat

    @Environment(\.travellerLooks) private var looks
    @Environment(\.onTravellerDrawn) private var onDrawn
    @State private var stage = FightTravellerStage()

    var body: some View {
        FightTravellerPicture(stage: stage, standing: standing, onDrawn: onDrawn)
            .background {
                if !stage.isReady {
                    Image("WorldMapAvatar").resizable().interpolation(.none).scaledToFit()
                        .frame(height: standing)
                        .offset(y: -standing / 2)
                }
            }
            .allowsHitTesting(false)
            .onChange(of: reel.number, initial: true) { stage.reel = reel }
            .task(id: Subject(looks: looks, rim: rim)) {
                if let looks { await stage.show(looks, rim: rim) }
            }
    }

    private struct Subject: Equatable {
        let looks: TravellerLooks?
        let rim: SIMD3<Float>
    }
}

/// What a stage's camera sees, with nothing behind it. Its middle is the ground
/// between their feet, and it is empty until they are ready.
struct FightTravellerPicture: View {
    let stage: FightTravellerStage
    /// How high somebody of 1.8 metres is to be drawn.
    let standing: CGFloat
    /// Told of every picture, for the player's own traveller alone.
    var onDrawn: (@MainActor @Sendable (_ isSeen: Bool) -> Void)?

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            content.renderingEffects.motionBlur = .disabled
            content.renderingEffects.depthOfField = .disabled
            content.renderingEffects.cameraGrain = .disabled
            content.renderingEffects.antialiasing = .multisample4X
            content.renderingEffects.dynamicRange = .standard
            content.add(stage.root)
            stage.onDrawn = onDrawn
            stage.frames = content.subscribe(to: SceneEvents.Update.self) { [stage] event in
                stage.tick(event.deltaTime)
            }
        }
        .opacity(stage.isReady ? 1 : 0)
        // Room for a weapon held overhead, and for a body lying at full length.
        .frame(width: standing * 2.06, height: standing * FightTravellerStage.pictureHeight / 1.8)
        .offset(y: -standing * FightTravellerStage.feetBelowMiddle / 1.8)
        .allowsHitTesting(false)
    }
}

/// The figure, the camera that never moves, and the clock they breathe by.
@MainActor
@Observable
final class FightTravellerStage {
    /// In metres, as the camera has it.
    static let pictureHeight = 3.428
    static let feetBelowMiddle = 0.926

    /// Whose mark they stand on. The one opposite faces the camera.
    let fighter: FightActor
    /// What is happening to them. Without one they hold what they last took.
    @ObservationIgnored var reel: FightReel?
    private(set) var isReady = false
    @ObservationIgnored var onDrawn: (@MainActor @Sendable (_ isSeen: Bool) -> Void)?
    @ObservationIgnored let root = Entity()
    @ObservationIgnored var frames: EventSubscription?
    @ObservationIgnored private(set) var figure: TravellerFigure?
    @ObservationIgnored private var build: TravellerBuild?
    @ObservationIgnored private var seconds = 0.0
    @ObservationIgnored private var bearing = FightMoment.Bearing.guarding
    @ObservationIgnored private var tookAt = 0.0

    init(_ fighter: FightActor = .character) {
        self.fighter = fighter
        // Two of them never breathe as one.
        if fighter == .enemy { seconds = 1.7 }
        // From behind and to their left, with no perspective: they face up and
        // to the right, where the enemy stands. It is the same for the enemy,
        // who is turned round instead.
        let camera = Entity()
        var lens = OrthographicCameraComponent()
        lens.near = 0.05
        lens.far = 20
        // Half the height of the picture, in metres.
        lens.scale = Float(Self.pictureHeight / 2)
        lens.scaleDirection = .vertical
        camera.components.set(lens)
        camera.look(at: SIMD3(0, 0.95, 0), from: SIMD3(-2.2, 2.0, -4), relativeTo: nil)
        root.addChild(camera)
    }

    /// Any fault leaves what was there before, on the first turn the drawing.
    func show(_ looks: TravellerLooks, rim: SIMD3<Float>) async {
        do {
            if figure == nil {
                let made = try TravellerFigure(await TravellerFigure.wardrobe())
                if figure == nil {
                    figure = made
                    root.addChild(made.entity)
                }
            }
            guard let figure else { return }
            switch fighter {
            case .character: figure.treatment = .fight(rim: rim)
            case .enemy: figure.treatment = .opposite(rim: rim, inShadow: !figure.wardrobe.hasFace)
            }
            let equipped = looks.equipped.compactMap { ItemCatalog.item($0) }
            let dress = figure.wardrobe.dress(channels: looks.channels, equipped: equipped)
            try await figure.wear(dress)
            build = dress.build
            // Weapon in hand, and the pack put by.
            figure.show(["weapon", "shield"])
            try hold(figure, at: .now)
            isReady = true
        } catch {}
    }

    /// How they hold themself while there is no fight to follow. They take a
    /// moment to get there.
    func take(_ posture: FightPosture) {
        guard posture != bearing.to else { return }
        bearing = FightMoment.Bearing(from: bearing.to, to: posture, part: 0)
        tookAt = seconds
    }

    func tick(_ passed: Double, at now: Date = .now) {
        defer { onDrawn?(isReady) }
        guard isReady, let figure else { return }
        // A clock that stops while nobody is looking, and starts where it stopped.
        seconds += min(passed, 0.1)
        try? hold(figure, at: now)
    }

    private func hold(_ figure: TravellerFigure, at now: Date) throws {
        guard let build, reel != nil || bearing != .guarding else { return try figure.stayOnGuard(at: seconds) }
        let rig = figure.wardrobe.rig
        if let reel { return figure.hold(try rig.fighting(reel.moment(at: now), as: fighter, at: seconds, build: build)) }
        let part = FightEase.settling.along(min(1, (seconds - tookAt) / 0.25))
        let taking = FightMoment.Bearing(from: bearing.from, to: bearing.to, part: part)
        figure.hold(try rig.holding(taking, at: seconds, build: build))
    }
}

extension Species {
    /// What a traveller throws on whoever faces them, a former self too: plain
    /// daylight. Neither has a colour of their own.
    static let travellerRim = SIMD3<Float>(0.95, 0.85, 0.65)

    /// The colour a creature throws on whoever faces it: the one thing that
    /// ties the two into one scene.
    var rim: SIMD3<Float> {
        switch kind {
        case "Construct", "Golem", "Sovereign": SIMD3(1.0, 0.45, 0.12)
        case "Wizard": SIMD3(0.60, 0.38, 1.0)
        case "Witch", "Sprite": SIMD3(0.55, 0.85, 0.35)
        case "Revenant", "Zombie", "Ghoul": SIMD3(0.35, 0.80, 0.70)
        case "Wight": SIMD3(0.50, 0.70, 1.0)
        default: Self.travellerRim
        }
    }
}
