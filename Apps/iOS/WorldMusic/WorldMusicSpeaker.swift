import AVFoundation
import IronroadCore
import SwiftUI

/// The world's music, for as long as this is on screen and in front. It keeps
/// to the app's one Sound switch, and there is nothing to see.
///
/// It belongs inside the world, never beside it: while the world is closed
/// there is none of it anywhere, so nothing is made and nothing can be heard.
struct WorldMusic: View {
    let mix: WorldMusicMix
    let isInFront: Bool
    @StateObject private var player = Player()
    @AppStorage(AppSoundPreferenceStore.enabledKey) private var soundIsOn = false
    @Environment(\.scenePhase) private var scenePhase

    @MainActor
    private final class Player: ObservableObject {
        let conductor = WorldMusicConductor(output: WorldMusicSpeaker())
    }

    private var heard: WorldMusicMix? {
        isInFront && soundIsOn && scenePhase == .active ? mix : nil
    }

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .onChange(of: heard, initial: true) { _, mix in player.conductor.play(mix) }
            .onDisappear { player.conductor.play(nil) }
    }
}

/// Four loops on one clock, each with its own loudness, in one room. They mix
/// with other sound and follow the silent switch, as the forge's do.
@MainActor
final class WorldMusicSpeaker: WorldMusicOutput {
    private static let format = AVAudioFormat(standardFormatWithSampleRate: Double(WorldMusicScore.rate), channels: 1)!
    private var engine: AVAudioEngine?
    private var voices: [WorldMusicLayer: AVAudioPlayerNode] = [:]
    private var loops: [WorldMusicLayer: AVAudioPCMBuffer] = [:]
    private var making: Task<Void, Never>?

    var isGivingWay: Bool { AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint }

    func start() -> Bool {
        guard !loops.isEmpty else {
            makeLoops()
            return false
        }
        let engine = self.engine ?? makeEngine()
        // A call or a pulled headphone lead stops it, and the next step comes through here again.
        guard !engine.isRunning else { return true }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
            try AVAudioSession.sharedInstance().setActive(true)
            try engine.start()
        } catch {
            return false
        }
        let together = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.1))
        for (layer, voice) in voices {
            guard let loop = loops[layer] else { continue }
            voice.stop()
            voice.scheduleBuffer(loop, at: nil, options: .loops)
            voice.play(at: together)
        }
        return true
    }

    func set(_ loudness: [WorldMusicLayer: Double]) {
        for (layer, voice) in voices { voice.volume = Float(loudness[layer] ?? 0) }
    }

    func stop() {
        voices.values.forEach { $0.stop() }
        engine?.pause()
    }

    private func makeEngine() -> AVAudioEngine {
        let made = AVAudioEngine(), room = AVAudioUnitReverb(), mixer = AVAudioMixerNode()
        room.loadFactoryPreset(.largeHall)
        room.wetDryMix = 18
        made.attach(room)
        made.attach(mixer)
        made.connect(room, to: made.mainMixerNode, format: nil)
        made.connect(mixer, to: room, format: nil)
        for layer in WorldMusicLayer.allCases {
            let voice = AVAudioPlayerNode()
            voice.volume = 0
            made.attach(voice)
            made.connect(voice, to: mixer, format: Self.format)
            voices[layer] = voice
        }
        engine = made
        return made
    }

    private func makeLoops() {
        guard making == nil else { return }
        making = Task { [weak self] in
            let made = await Task.detached(priority: .utility) { WorldMusicScore.all() }.value
            self?.loops = made.compactMapValues(Self.buffer)
        }
    }

    private static func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }
}
