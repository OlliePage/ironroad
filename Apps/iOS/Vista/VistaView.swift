import IronroadCore
import RealityKit
import SwiftUI

/// The 3D road. Closed to players: only a test build opened for review shows
/// it (`VistaReview`), and it is never offered in place of the iron door.
@available(iOS 27.0, *)
struct VistaView: View {
    let region: WorldRegion
    /// For a region whose document has no music, as the first one's has none.
    let music: WorldMusicMix
    /// The ways taken at its forks, each by its first stop.
    let ways: Set<String>
    /// The stop the server has the traveller at.
    let stop: Int
    /// What the server says there is to spend; nil until it has said.
    let purse: VistaPurse?
    /// What has been done at the stops.
    let stops: VistaStops
    /// What the player's levels and kit have made of the traveller.
    let dress: TravellerDress
    /// How long the player has been away, as the camp shows it.
    let camp: CampState
    /// The pet the player shows off, by its skill; nil with none.
    let pet: Skill?
    /// Off the screen or behind a page, nothing moves.
    let isActive: Bool
    /// A tap on the road when the traveller is standing still, with the stop
    /// whose mark it was on, if it was on one.
    let onTapRoad: (Int?) -> Void
    /// Handed the way to ask whether the walk to a stop is over.
    let onOpen: (@escaping @MainActor (Int) -> Bool) -> Void

    @State private var stage: VistaStage

    init(
        region: WorldRegion, music: WorldMusicMix, ways: Set<String> = [], stop: Int, purse: VistaPurse?, stops: VistaStops,
        dress: TravellerDress, camp: CampState, pet: Skill?, isActive: Bool, stage: VistaStage? = nil,
        onTapRoad: @escaping (Int?) -> Void, onOpen: @escaping (@escaping @MainActor (Int) -> Bool) -> Void
    ) {
        self.region = region
        self.music = music
        self.ways = ways
        self.stop = stop
        self.purse = purse
        self.stops = stops
        self.dress = dress
        self.camp = camp
        self.pet = pet
        self.isActive = isActive
        self.onTapRoad = onTapRoad
        self.onOpen = onOpen
        _stage = State(initialValue: stage ?? VistaStage(stop: stop, clock: VistaReview.clock))
    }

    @State private var frames: EventSubscription?

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            content.renderingEffects.motionBlur = .disabled
            content.renderingEffects.depthOfField = .disabled
            content.renderingEffects.cameraGrain = .disabled
            content.renderingEffects.antialiasing = .multisample4X
            content.renderingEffects.dynamicRange = .standard
            content.add(stage.root)
            frames = content.subscribe(to: SceneEvents.Update.self) { [stage] event in
                stage.tick(event.deltaTime)
            }
        } update: { content in
            if let sky = stage.sky { content.environment = .skybox(sky) }
        }
        .overlay {
            if let price = stage.price {
                VistaPriceTag(tag: price.tag).position(x: price.spot.x + 46, y: price.spot.y).allowsHitTesting(false)
            }
        }
        .overlay {
            Color.black.opacity(stage.veil).allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            if let purse { VistaPlaque(purse: purse).padding(8).allowsHitTesting(false) }
        }
        .overlay(alignment: .bottom) {
            if let fault = stage.fault {
                Text(fault).font(IronroadStyle.font(.body, size: 12)).foregroundStyle(.red).padding(6).background(.black)
            }
        }
        .background {
            WorldMusic(mix: region.music.isEmpty ? music : WorldMusicMix(region: region), isInFront: isActive)
        }
        .contentShape(.rect)
        .onTapGesture { touch in if !stage.hurry() { onTapRoad(stage.stop(at: touch)) } }
        .onGeometryChange(for: CGSize.self, of: \.size) { stage.show(size: $0) }
        .onChange(of: isActive, initial: true) { stage.isActive = $1 }
        .onChange(of: ways, initial: true) { stage.show(ways: $1) }
        .onChange(of: purse, initial: true) { stage.show(purse: $1) }
        .onChange(of: stops, initial: true) { stage.show(stops: $1) }
        .onChange(of: camp, initial: true) { stage.show(camp: $1) }
        .onChange(of: stop) {
            stage.show(ways: ways)
            stage.show(stop: $1)
        }
        .onAppear { onOpen { [stage] in stage.hasArrived(at: $0) } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            stage.letGo()
        }
        .task(id: dress) { await stage.show(dress: dress) }
        .task(id: pet) { await stage.show(pet: pet) }
        .task { await stage.open(region) }
        .accessibilityIdentifier("phone.vista")
    }
}

/// The price of the next leg, beside its mark.
private struct VistaPriceTag: View {
    let tag: String

    var body: some View {
        IronroadStyle.numberText(tag, size: 14)
            .foregroundStyle(IronroadStyle.cream)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(IronroadStyle.background.opacity(0.88), in: .rect(cornerRadius: 3))
            .overlay { RoundedRectangle(cornerRadius: 3).stroke(IronroadStyle.phoneBronze, lineWidth: 1) }
            .fixedSize()
            .accessibilityIdentifier("phone.vista.price")
    }
}

/// How many Move Points there are, and what each leg takes.
private struct VistaPlaque: View {
    let purse: VistaPurse

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 10) {
                Text(VistaPurse.title).ironroadText(.label)
                IronroadStyle.numberText("\(purse.balance)", size: 20)
            }
            if let line = purse.priceLine { Text(line).ironroadText(.label) }
        }
        .foregroundStyle(IronroadStyle.cream)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 5, seed: 8_104)
        .accessibilityIdentifier("phone.vista.purse")
    }
}

/// How a review opens the 3D road. In a build that players get there is no way in.
enum VistaReview {
    static var isRequested: Bool {
        #if DEBUG
            CommandLine.arguments.contains("--ironroad-journey-view")
        #else
            false
        #endif
    }

    /// `--ironroad-journey-kit` puts iron and a spear on the traveller, whatever is worn.
    static func dress(levels: [Skill: Int], worn: [String: String]) -> TravellerDress {
        var worn = worn
        #if DEBUG
            if CommandLine.arguments.contains("--ironroad-journey-kit") {
                worn = ["body": "cuirass_iron", "weapon": "spear_ash"]
            }
        #endif
        return TravellerDress(channels: AvatarChannels(levels: levels), worn: worn)
    }

    /// `--ironroad-journey-pet=/path/to/fox.glb` has a pet follow that is not in
    /// the app yet, to be judged on the road beside the traveller.
    static var petFile: URL? {
        #if DEBUG
            let name = "--ironroad-journey-pet="
            return CommandLine.arguments.first { $0.hasPrefix(name) }.map { URL(filePath: String($0.dropFirst(name.count))) }
        #else
            return nil
        #endif
    }

    /// `--ironroad-journey-hour=21` and `--ironroad-journey-day=20450` hold the
    /// light and the weather still, to compare one picture with another.
    static func clock() -> VistaHour {
        let now = VistaHour(Date())
        #if DEBUG
            func number(_ name: String) -> Int? {
                CommandLine.arguments.first { $0.hasPrefix(name) }.flatMap { Int($0.dropFirst(name.count)) }
            }
            return VistaHour(
                day: number("--ironroad-journey-day=") ?? now.day, hour: number("--ironroad-journey-hour=") ?? now.hour)
        #else
            return now
        #endif
    }
}
