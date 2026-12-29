import CoreGraphics
import Foundation
import IronroadCore
import Observation
import QuartzCore
import RealityKit
import simd

/// The 3D road as RealityKit draws it: the ground, everything standing on it,
/// the light, the camera and the traveller.
///
/// Told which stop the traveller has been confirmed at, it shows the way there.
/// It asks nothing of the journey and tells it nothing.
@available(iOS 27.0, *)
@MainActor
@Observable
final class VistaStage {
    /// How dark the picture is: before the first scene, and between the first
    /// steps of a long walk and the last.
    private(set) var veil = 1.0
    private(set) var sky: EnvironmentResource?
    private(set) var fault: String?
    /// Whether the traveller is on the way somewhere, so that a tap may hurry them.
    private(set) var isWalking = false
    /// What the next leg costs, and where in the picture its mark is.
    private(set) var price: Price?
    struct Price: Equatable {
        let tag: String
        let spot: CGPoint
    }

    /// How much of the road is drawn, by how hot the device is.
    private(set) var ease: VistaEase
    /// The picture is finished and stands still: nobody need draw another.
    private(set) var isResting = false

    /// Off the screen or behind a page, nothing moves and nothing is worked out.
    @ObservationIgnored var isActive = true {
        didSet { root.isEnabled = isActive }
    }

    /// Told of every picture, and whether it could be seen, by a measured run.
    @ObservationIgnored var onDrawn: ((_ isSeen: Bool) -> Void)?
    /// Told that no more pictures come until something changes.
    @ObservationIgnored var onRest: (() -> Void)?
    /// Told how many seconds each part took to be ready.
    @ObservationIgnored var onReady: ((_ part: String, _ seconds: Double) -> Void)? {
        didSet { loader.onReady = onReady }
    }

    @ObservationIgnored let root = Entity()
    @ObservationIgnored let camera = Entity()
    @ObservationIgnored private let sun = Entity()
    @ObservationIgnored private let glow = Entity()
    @ObservationIgnored private let traveller = Entity()
    @ObservationIgnored private let cloud = Entity()
    /// The sky, for the renderer that has none of its own.
    @ObservationIgnored private let dome = ModelEntity()
    @ObservationIgnored private var figure: TravellerFigure?
    @ObservationIgnored private var pet: PetFigure?
    @ObservationIgnored private var trail = PetTrail()
    /// Whose pet was asked for last.
    @ObservationIgnored private var chosen: Skill?
    /// Whole days since the player's last workout.
    @ObservationIgnored private var idleDays = 0
    @ObservationIgnored private var lead = PetLead()

    @ObservationIgnored private let loader: VistaMeshLoader
    @ObservationIgnored private var materials: VistaMaterials?
    @ObservationIgnored private var world: VistaWorld?
    @ObservationIgnored private var stop: Int
    @ObservationIgnored private var travel = VistaTravel(standingAtMM: 0)
    @ObservationIgnored private var follow: VistaFollow?
    @ObservationIgnored private var viewport = WorldViewport.approved
    @ObservationIgnored private let clock: () -> VistaHour

    /// The scene around the traveller, and the one a long walk will come out at.
    @ObservationIgnored private var here: VistaWorld.Picture?
    @ObservationIgnored private var ahead: VistaWorld.Picture?
    @ObservationIgnored private var isWorking = false

    private struct Land {
        let entity: Entity
        let water: ModelEntity?
        let ground: ModelEntity
        let growth: [WorldGroundTile.Scatter]
    }

    private struct Standing {
        let entity: Entity
        let thing: WorldThing
        /// The model it is drawn with.
        let asset: String
    }

    @ObservationIgnored private var lands: [WorldGroundTile.ID: Land] = [:]
    @ObservationIgnored private var things: [String: Standing] = [:]
    @ObservationIgnored private var growth: [Entity] = []
    @ObservationIgnored private var look: VistaLook?

    /// Seconds the road has been looked at. What moves by itself goes by this
    /// and nothing else, so it stops when nobody is looking.
    @ObservationIgnored private var lived = 0.0
    @ObservationIgnored private var fades = VistaFades()
    @ObservationIgnored private var blazes: [VistaBlaze] = []
    @ObservationIgnored private var rain: VistaRain?

    @ObservationIgnored private var cooling: VistaCooling
    @ObservationIgnored private var finish = VistaFinish()

    @ObservationIgnored private var purse: VistaPurse?
    @ObservationIgnored private var stops = VistaStops()
    /// One of each mark, to be copied onto the road.
    @ObservationIgnored private var dies: [VistaMark: Entity] = [:]
    @ObservationIgnored private var steps: [VistaStep] = []
    @ObservationIgnored private var marks: [Entity] = []

    /// A new scene is asked for each time the traveller has gone this far.
    private static let refreshMM = 2_000
    /// Beyond this the ground in view may not have been drawn yet.
    private static let coverMM = 6_000

    init(stop: Int, load: VistaLoad? = nil, clock: @escaping () -> VistaHour = { VistaHour(Date()) }) {
        self.stop = stop
        self.clock = clock
        loader = VistaMeshLoader(load: load)
        let cooling = VistaCooling(VistaReview.ease())
        self.cooling = cooling
        ease = cooling.ease
        for entity in [camera, sun, glow, traveller, cloud, dome] { root.addChild(entity) }
        // `VistaLook.film` of claude/wd-lowlands-light goes on the camera too, here.
        camera.components.set(PerspectiveCameraComponent(
            near: 0.5, far: 140, fieldOfViewInDegrees: 40, fieldOfViewOrientation: .vertical))
        dome.components.set(DynamicLightShadowComponent(castsShadow: false))
        dome.isEnabled = ease != .whole
    }

    // MARK: From outside

    /// Models that were listed but would not load.
    var modelFaults: [String] { loader.faults.values.sorted() }

    /// Something that draws the road could not.
    func failed(_ error: any Error) { fault = "\(error)" }

    private func timed<Value>(_ part: String, _ work: @MainActor () async throws -> Value) async rethrows -> Value {
        let begun = CACurrentMediaTime()
        defer { onReady?(part, CACurrentMediaTime() - begun) }
        return try await work()
    }

    /// Lays the region out. Everything after this follows from `show(stop:)`.
    func open(_ region: WorldRegion) async {
        guard world == nil else { return }
        do {
            let world = try await timed("the road laid out") {
                try await Task.detached(priority: .userInitiated) { try VistaWorld(region: region) }.value
            }
            travel = VistaTravel(standingAtMM: world.route.alongMM(stop: stop))
            self.world = world
        } catch {
            fault = "\(error)"
        }
    }

    /// The traveller is now confirmed at a stop.
    func show(stop: Int) {
        self.stop = stop
        guard let world else { return }
        let isCut = travel.go(toMM: world.route.alongMM(stop: stop))
        // Nobody saw a walk begin while something else was on the screen.
        let isUnseen = !isActive && travel.hurry()
        if isCut || isUnseen { cut() }
        stir()
    }

    /// The body the player's levels have made, and what they have on, as a fight
    /// shows them. Until it is ready the traveller is as they were.
    func show(looks: TravellerLooks) async {
        do {
            let figure: TravellerFigure
            if let known = self.figure {
                figure = known
            } else {
                let made = try await timed("the traveller read") { try await TravellerFigure(TravellerFigure.wardrobe()) }
                figure = self.figure ?? made
                if self.figure == nil { figure.stay(in: camp) }
                self.figure = figure
            }
            soak()
            let equipped = looks.equipped.compactMap { ItemCatalog.item($0) }
            let dress = figure.wardrobe.dress(channels: looks.channels, equipped: equipped)
            try await timed("the traveller dressed") { try await figure.wear(dress) }
            if figure.entity.parent == nil { traveller.addChild(figure.entity) }
            stir()
        } catch {
            fault = "\(error)"
        }
    }

    /// Whole days since the last workout: the camp the traveller has made by
    /// then, and the dust that lies on them. Nothing says a word about it.
    func show(idleDays: Int) {
        self.idleDays = idleDays
        soak()
        stir()
    }

    private var camp: CampState { CampState(idleDays: idleDays) }

    /// The days and the rain, on whoever is out in them.
    private func soak() {
        let wet = here?.scene.air.wetness ?? 0
        figure?.treatment = .world(wet: wet, dust: VistaDust.lies(after: idleDays))
        pet?.wet = wet
    }

    /// The pet the player shows off, by its skill; nil with none. One that has
    /// no model of its own yet is not seen on the road.
    func show(pet skill: Skill?) async {
        chosen = skill
        do {
            let new: PetFigure? = if let file = VistaReview.petFile {
                try await PetFigure(file: file)
            } else if let skill {
                try await PetFigure.pet(of: skill)
            } else {
                nil
            }
            guard chosen == skill else { return }
            pet?.entity.removeFromParent()
            pet = new
            trail.startAfresh()
            if let new { root.addChild(new.entity) }
            soak()
            stir()
        } catch {
            fault = "\(error)"
        }
    }

    /// What the road's marks say, or nil until the server has been heard from.
    func show(purse: VistaPurse?) {
        self.purse = purse
        stir()
    }

    /// What the player has done at the stops.
    func show(stops: VistaStops) {
        self.stops = stops
        stir()
    }

    /// Whether the walk to a stop is over. A road that cannot be drawn keeps nobody waiting.
    func hasArrived(at stop: Int) -> Bool {
        fault != nil || world == nil || self.stop == stop && travel.walk == nil
    }

    /// The stop whose mark was touched, if one was.
    func stop(at touch: CGPoint) -> Int? {
        VistaSteps.touched(SIMD2(Float(touch.x), Float(touch.y)), steps) { step in
            spot(of: step).map { SIMD2(Float($0.x), Float($0.y)) }
        }
    }

    func show(size: CGSize) {
        guard size.width >= 1, size.height >= 1 else { return }
        viewport = WorldViewport(width: Int(size.width), height: Int(size.height))
        stir()
    }

    /// Ends the walk at once. Returns whether there was one.
    @discardableResult
    func hurry() -> Bool {
        guard travel.hurry() else { return false }
        cut()
        return true
    }

    /// The phone is short of memory: keep only what is drawn.
    func letGo() { loader.letGo(inUse: assets, sparingNothing: true) }

    /// The next picture has nothing to do with the last.
    private func cut() {
        follow = nil
        fades.startAfresh()
        pet?.startAfresh()
        trail.startAfresh()
        lead.startAfresh()
        if travel.walk == nil { figure?.stay(in: camp) }
    }

    // MARK: A hot device

    /// Looks once a second for how hot the device is, for as long as the road
    /// is in front.
    func keepCool() async {
        while !Task.isCancelled {
            cooling.turn(to: VistaReview.ease(), at: CACurrentMediaTime())
            show(ease: cooling.ease)
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func show(ease new: VistaEase) {
        guard new != ease else { return }
        ease = new
        dome.isEnabled = new != .whole
        shade()
        blazes.forEach { $0.entity.removeFromParent() }
        blazes = []
        kindle()
        pour()
        stir()
        Task {
            do { try await regrow() } catch { fault = "\(error)" }
            stir()
        }
    }

    /// Something has changed, so a picture that stood still has to be made again.
    /// Nothing is seen moving to its place: it is there.
    private func stir() {
        finish = VistaFinish()
        if isResting { isResting = false }
        guard ease == .still else { return }
        travel.hurry()
        cut()
    }

    // MARK: Each frame

    func tick(_ delta: TimeInterval) {
        defer { onDrawn?(isActive && veil < 1) }
        guard isActive, let world else { return }
        // After a pause the world goes on from where it was.
        let seconds = ease == .still ? 0 : min(max(delta, 0), 0.1)
        let farEndIsReady = ahead != nil && ahead?.alongMM == travel.walk?.resumesAtMM
        // They get up before they go.
        let jumped = travel.advance(seconds: isUp ? seconds : 0, farEndIsReady: farEndIsReady)
        let moment = travel.moment
        lived += seconds
        if jumped { cut() }
        if jumped || !covers(here, moment), covers(ahead, moment) {
            here = ahead
            ahead = nil
            clearAway()
        }
        if place(moment, in: world, seconds: Float(seconds)) {
            see(moment, in: world, seconds: Float(seconds))
            mark(moment, in: world)
            work(moment, in: world)
        }
        // Not before there is somebody to see on it.
        let isReady = covers(here, moment) && (fault != nil || figure?.entity.parent != nil)
        let dark = isReady ? moment.veil : 1
        if dark != veil { veil = dark }
        if isWalking != (travel.walk != nil) { isWalking.toggle() }
        guard ease == .still else { return }
        finish.advance(isReady: isReady && !isWorking, seconds: min(max(delta, 0), 0.1))
        if finish.isFinished, !isResting {
            isResting = true
            onRest?()
        }
    }

    /// Whether a picture shows everything that can be seen from here.
    private func covers(_ picture: VistaWorld.Picture?, _ moment: VistaWalk.Moment) -> Bool {
        picture.map { abs($0.alongMM - moment.alongMM) <= Self.coverMM } ?? false
    }

    private func place(_ moment: VistaWalk.Moment, in world: VistaWorld, seconds: Float) -> Bool {
        let place = world.route.place(alongMM: moment.alongMM)
        guard let standing = try? world.composer.traveller(leg: place.leg, sMM: place.sMM),
              let wanted = try? world.composer.camera(leg: place.leg, sMM: place.sMM)
        else {
            fault = "nowhere to stand at \(moment.alongMM)"
            return false
        }
        traveller.transform = Transform(matrix: VistaMeshLoader.place(standing.position, standing.facing))
        move(moment, in: world, seconds: Double(seconds))

        var follow = follow ?? VistaFollow(at: wanted)
        follow.advance(to: wanted, seconds: seconds)
        self.follow = follow
        camera.look(at: follow.aim, from: follow.eye, relativeTo: nil)
        dome.position = follow.eye
        return true
    }

    // MARK: What moves

    private func see(_ moment: VistaWalk.Moment, in world: VistaWorld, seconds: Float) {
        guard let follow else { return }
        let way = follow.aim - follow.eye
        let onward = simd_normalize(SIMD3(way.x, 0, way.z))
        let right = SIMD3(-onward.z, 0, onward.x)
        let foot = traveller.position
        let body = VistaSight.body(at: foot, right: right)
        let road = stride(from: 2_000, through: 12_000, by: 2_000).compactMap { try? world.point(alongMM: moment.alongMM + $0) }
        // Where time stands still nothing could fade in.
        if ease == .still { fades.startAfresh() }
        let wanted = things.mapValues { VistaSight.opacity(of: $0.thing, from: follow.eye, body: body, road: road) }
        for (id, opacity) in fades.advance(to: wanted, seconds: seconds) {
            guard let entity = things[id]?.entity else { continue }
            if opacity < 1 {
                entity.components.set(OpacityComponent(opacity: opacity))
            } else {
                entity.components.remove(OpacityComponent.self)
            }
        }
        for blaze in blazes { blaze.flicker(at: lived) }
        if rain != nil { cloud.position = foot + onward * 5 + SIMD3(0, VistaRain.dropMetres, 0) }
    }

    private func pour() {
        let new = (here?.scene.air).flatMap { VistaRain($0, share: ease.raindrops) }
        guard new != rain else { return }
        rain = new
        if let new {
            cloud.components.set(new.emitter())
        } else {
            cloud.components.remove(ParticleEmitterComponent.self)
        }
    }

    /// The nearest fires burn.
    private func kindle() {
        guard let scene = here?.scene else { return }
        let lit = VistaFirelight.lit(scene.things, most: ease.fires)
        guard lit.map(\.id) != blazes.map(\.thing.id) else { return }
        blazes.forEach { $0.entity.removeFromParent() }
        blazes = lit.map { VistaBlaze($0, wind: wind, hasSparks: ease.hasSparks) }
        blazes.forEach { root.addChild($0.entity) }
    }

    // MARK: The marks on the road

    private func mark(_ moment: VistaWalk.Moment, in world: VistaWorld) {
        let wanted = VistaSteps.around(alongMM: moment.alongMM, on: world.route, purse)
        if wanted != steps || marks.isEmpty, !dies.isEmpty {
            marks.forEach { $0.removeFromParent() }
            steps = wanted
            marks = wanted.compactMap { step in
                guard let die = dies[step.mark], let lie = try? world.lie(alongMM: step.alongMM) else { return nil }
                let entity = Entity()
                entity.transform = Transform(matrix: VistaMeshLoader.place(lie))
                entity.addChild(die.clone(recursive: true))
                root.addChild(entity)
                return entity
            }
        }
        let next = VistaSteps.priced(steps)
        let fresh = next.flatMap { spot(of: $0) }.flatMap { spot in purse?.priceTag.map { Price(tag: $0, spot: spot) } }
        if fresh != price { price = fresh }
    }

    /// Where a mark is in the picture, to half a point.
    private func spot(of step: VistaStep) -> CGPoint? {
        guard let follow, let position = (try? world?.lie(alongMM: step.alongMM))?.position else { return nil }
        let size = SIMD2(Float(viewport.width), Float(viewport.height))
        let lens = VistaLens(eye: follow.eye, aim: follow.aim, verticalFOVDegrees: 40)
        guard let spot = lens.spot(of: position, aspect: size.x / size.y), spot.isInPicture else { return nil }
        return CGPoint(
            x: CGFloat((spot.across * size.x * 2).rounded() / 2), y: CGFloat((spot.down * size.y * 2).rounded() / 2))
    }

    // MARK: The scene around

    /// One piece of work at a time, the far end of a walk before anything near.
    private func work(_ moment: VistaWalk.Moment, in world: VistaWorld) {
        guard !isWorking else { return }
        let time = clock()
        let farEnd = travel.walk.flatMap { walk in
            walk.cutSeconds.map { travel.elapsed < $0 } == true ? walk.resumesAtMM : nil
        }
        let wantsFarEnd = farEnd != nil && ahead?.alongMM != farEnd
        let isStale = here.map {
            abs($0.alongMM - moment.alongMM) >= Self.refreshMM || $0.time != time || $0.look != look
                || $0.stops != done(alongMM: moment.alongMM, in: world)
        } ?? true
        guard wantsFarEnd || isStale else { return }
        isWorking = true
        let along = wantsFarEnd ? farEnd ?? moment.alongMM : moment.alongMM
        let (drawn, viewport, stops) = (Set(lands.keys), viewport, done(alongMM: along, in: world))
        Task {
            defer { isWorking = false }
            do {
                let picture = try await timed("a scene worked out") {
                    try await world.picture(alongMM: along, time: time, viewport: viewport, stops: stops, without: drawn)
                }
                // The far end is in the same air until the picture is there.
                if !wantsFarEnd || materials == nil { try await light(picture.look) }
                try await timed("a scene put up") { try await draw(picture) }
                if wantsFarEnd {
                    ahead = picture
                } else {
                    // Out of the dark, everything is there at once.
                    if !covers(here, travel.moment) { fades.startAfresh() }
                    here = picture
                    pour()
                    soak()
                }
                clearAway()
                try await regrow()
            } catch {
                fault = "\(error)"
            }
        }
    }

    /// What has been done, seen from a place on the road.
    private func done(alongMM: Int, in world: VistaWorld) -> VistaStops {
        var stops = stops
        stops.reached = world.route.reached(alongMM: alongMM)
        return stops
    }

    private func draw(_ picture: VistaWorld.Picture) async throws {
        guard let materials else { return }
        for ground in picture.ground where lands[ground.tile.id] == nil {
            let entity = Entity()
            entity.position = ground.tile.origin
            let land = ModelEntity(mesh: try ground.land.resource(), materials: [materials.land])
            entity.addChild(land)
            let water = try ground.water.map { ModelEntity(mesh: try $0.resource(), materials: [materials.water]) }
            if let water {
                water.components.set(DynamicLightShadowComponent(castsShadow: false))
                entity.addChild(water)
            }
            root.addChild(entity)
            lands[ground.tile.id] = Land(entity: entity, water: water, ground: land, growth: ground.tile.scatter)
        }
        for thing in picture.scene.things {
            let asset = loader.register.asset(for: thing)
            if let standing = things[thing.id], standing.asset == asset {
                things[thing.id] = Standing(entity: standing.entity, thing: thing, asset: asset)
            } else {
                let entity = await loader.entity(for: thing, materials: materials)
                things[thing.id]?.entity.removeFromParent()
                root.addChild(entity)
                things[thing.id] = Standing(entity: entity, thing: thing, asset: asset)
            }
        }
    }

    /// Takes away what neither the scene here nor the one ahead has any use for.
    private func clearAway() {
        let pictures = [here, ahead].compactMap { $0?.scene }
        guard !pictures.isEmpty else { return }
        for id in VistaChange(from: Set(lands.keys), to: pictures.flatMap(\.tiles)).remove { lands.removeValue(forKey: id)?.entity.removeFromParent() }
        for id in VistaChange(from: Set(things.keys), to: pictures.flatMap(\.things).map(\.id)).remove { things.removeValue(forKey: id)?.entity.removeFromParent() }
        kindle()
        loader.letGo(inUse: assets)
    }

    private var assets: Set<String> {
        Set(things.values.map(\.asset)).union(growth.map(\.name)).union(VistaMark.allCases.map(\.asset))
    }

    private struct Grown: Equatable {
        var tiles: Set<WorldGroundTile.ID> = []
        /// One plant in how many.
        var plants = 1
    }

    @ObservationIgnored private var grown = Grown()

    /// Growth is drawn a kind at a time over all the ground there is, so it is
    /// made again whenever the ground changes, or how much of it there is to be.
    private func regrow() async throws {
        let wanted = Grown(tiles: Set(lands.keys), plants: ease.plants)
        guard grown != wanted, let materials else { return }
        grown = wanted
        var fresh: [Entity] = []
        let places = lands.values.flatMap(\.growth).filter { VistaEase.keeps($0.position, oneIn: wanted.plants) }
        for (asset, places) in Dictionary(grouping: places, by: \.asset) {
            if let entity = try await loader.growth(asset, places, materials: materials) { fresh.append(entity) }
        }
        // Asked for something else in the meantime, which is on its way.
        guard grown == wanted else { return }
        growth.forEach { $0.removeFromParent() }
        fresh.forEach { root.addChild($0) }
        growth = fresh
    }

    // MARK: Light

    private func light(_ new: VistaLook) async throws {
        guard new != look else { return }
        var key = DirectionalLightComponent()
        key.color = .init(cgColor: new.keyColour.cgColor)
        key.intensity = new.keyLux
        sun.components.set(key)
        sun.look(at: new.keyDirection, from: .zero, relativeTo: nil)
        let picture = try new.skyPicture()
        let environment = try await timed("the sky") {
            try await EnvironmentResource(equirectangular: picture, options: .init())
        }
        if dome.model == nil { dome.model = ModelComponent(mesh: try VistaDome.resource(), materials: []) }
        dome.model?.materials = [try VistaDome.material(picture)]
        glow.components.set(VirtualEnvironmentProbeComponent(
            source: .single(.init(environment: environment, intensityExponent: new.skyExponent))))
        sky = environment
        if materials == nil || look?.haze != new.haze { try await redress(VistaMaterials(haze: new.haze)) }
        look = new
        shade()
    }

    private func shade() {
        if look?.castsShadows == true, ease.castsShadows {
            // As far as the picture reaches; it never sees the edge of it.
            sun.components.set(DirectionalLightComponent.Shadow(
                shadowProjection: .automatic(maximumDistance: 45), depthBias: 1))
        } else {
            sun.components.remove(DirectionalLightComponent.Shadow.self)
        }
    }

    private func redress(_ new: VistaMaterials) async throws {
        materials = new
        for mark in VistaMark.allCases {
            if let die = dies[mark] {
                loader.redress(die, asset: mark.asset, materials: new, plain: new.mark)
            } else {
                dies[mark] = try await loader.entity(for: mark, materials: new)
            }
        }
        // Laid again from the new ones at the next frame.
        marks.forEach { $0.removeFromParent() }
        marks = []
        for land in lands.values {
            land.ground.model?.materials = [new.land]
            land.water?.model?.materials = [new.water]
        }
        for standing in things.values {
            loader.redress(standing.entity, asset: standing.asset, materials: new, sways: standing.thing.kind.sways)
        }
        for entity in growth {
            loader.redress(entity, asset: entity.name, materials: new, sways: !entity.name.hasPrefix("pebble"))
        }
    }

    // MARK: The traveller and the pet

    /// The traveller goes by the road they have covered, and the pet by its own.
    private func move(_ moment: VistaWalk.Moment, in world: VistaWorld, seconds: Double) {
        // Whoever sets off has broken camp first.
        let wanted = travel.walk == nil ? camp : .standing
        let told = lead.advance(to: wanted, hasPet: pet != nil, seconds: seconds)
        do {
            if let figure {
                try figure.advance(.init(
                    seconds: seconds, stepped: moment.steppedMetres, speed: moment.metresPerSecond, camp: told,
                    wind: figure.feels(wind)))
            }
            if let pet, let place = try trail.advance(behindMM: moment.alongMM, seconds: seconds, in: world, rig: pet.rig) {
                pet.entity.transform = Transform(matrix: VistaMeshLoader.place(place))
                pet.advance(.init(seconds: seconds, place: place, camp: wanted))
            }
        } catch {
            fault = "\(error)"
        }
    }

    /// Whether everybody is on their feet, and so whether a walk can go on.
    private var isUp: Bool { fault != nil || (figure?.isUp ?? true) && (pet?.isUp ?? true) }

    /// Metres a second, across the world.
    private var wind: SIMD3<Float> {
        guard let air = here?.scene.air else { return .zero }
        let way: SIMD3<Float> = SIMD3(Float(air.windToward.xE6), 0, Float(air.windToward.zE6)) / 1_000_000
        return way * Float(air.windMMPerSecond) / 1_000
    }
}

extension WorldTint {
    var cgColor: CGColor {
        CGColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }
}

extension VistaLook {
    enum PictureFault: Error { case notMade }

    /// The whole sky as one small picture, wrapped round the world.
    func skyPicture() throws -> CGImage {
        let (width, height) = (64, 32)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * height * 4)
        for row in 0..<height {
            let tint = sky(at: cos(Double.pi * (Double(row) + 0.5) / Double(height)))
            for _ in 0..<width { bytes += [UInt8(tint.red), UInt8(tint.green), UInt8(tint.blue), 255] }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil,
                shouldInterpolate: true, intent: .defaultIntent)
        else { throw PictureFault.notMade }
        return image
    }
}
