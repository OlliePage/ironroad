import IronroadCore
import RealityKit
import SwiftUI

/// The 3D road. Closed to players: only a test build opened for review shows
/// it (`VistaReview`), and it is never offered in place of the iron door.
@available(iOS 27.0, *)
struct VistaView: View {
    let region: WorldRegion
    /// For a region with no music of its own, which the first is.
    let music: WorldMusicMix
    /// The stop the server has the traveller at.
    let stop: Int
    /// Off the screen or behind a page, nothing moves.
    let isActive: Bool
    /// A tap on the road when the traveller is standing still.
    let onTapRoad: () -> Void

    @State private var stage: VistaStage

    init(region: WorldRegion, music: WorldMusicMix, stop: Int, isActive: Bool, onTapRoad: @escaping () -> Void) {
        self.region = region
        self.music = music
        self.stop = stop
        self.isActive = isActive
        self.onTapRoad = onTapRoad
        _stage = State(initialValue: VistaStage(stop: stop, clock: VistaReview.clock))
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
            Color.black.opacity(stage.veil).allowsHitTesting(false)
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
        .onTapGesture { if !stage.hurry() { onTapRoad() } }
        .onGeometryChange(for: CGSize.self, of: \.size) { stage.show(size: $0) }
        .onChange(of: isActive, initial: true) { stage.isActive = $1 }
        .onChange(of: stop) { stage.show(stop: $1) }
        .task { await stage.open(region) }
        .accessibilityIdentifier("phone.vista")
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
