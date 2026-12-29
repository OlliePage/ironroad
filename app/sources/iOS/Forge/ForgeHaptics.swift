import CoreHaptics
import UIKit

/// The forge in the player's hand and, when they have sounds on, in their ears.
@MainActor
final class ForgeFeedback: ForgeSenses {
    private let haptics = ForgeHaptics()
    private var sound: ForgeSoundPlayer?

    func start(sounds: Bool) {
        haptics.start()
        if sounds, sound == nil { sound = ForgeSoundPlayer() }
        sound?.start()
    }

    func feel(_ feel: ForgeFeel) { haptics.play(feel) }
    func play(_ sound: ForgeSound) { self.sound?.play(sound) }

    func stop() {
        haptics.stop()
        sound?.stop()
    }

    func shutdown() {
        haptics.shutdown()
        sound?.stop()
        sound = nil
    }
}

/// Each knock and rumble has a player of its own, because a curve that swells
/// one rumble would swell everything else in its pattern with it.
@MainActor
final class ForgeHaptics {
    private var engine: CHHapticEngine?
    private var playing: [(player: CHHapticPatternPlayer, ends: Date)] = []
    /// The system stopped it, and what is felt next starts it again.
    private var wasStopped = false

    func start() {
        wasStopped = false
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics, engine == nil else { return }
        do {
            let engine = try CHHapticEngine()
            // Haptics alone, so the player's music is never touched.
            engine.playsHapticsOnly = true
            // Both arrive on a queue of Core Haptics' own.
            engine.stoppedHandler = { [weak self, weak engine] _ in
                Task { @MainActor in
                    guard let self, let engine, self.engine === engine else { return }
                    self.engine = nil
                    self.playing = []
                    self.wasStopped = true
                }
            }
            engine.resetHandler = { [weak self, weak engine] in
                Task { @MainActor in
                    guard let self, let engine, self.engine === engine else { return }
                    self.playing = []
                    try? engine.start()
                }
            }
            try engine.start()
            self.engine = engine
        } catch {
            engine = nil
        }
    }

    func play(_ feel: ForgeFeel) {
        guard Vibration.isOn() else { return }
        if wasStopped { start() }
        guard let engine else {
            // Plain taps when the engine will not start. A rumble has no such tap.
            if feel.duration == 0, feel.delay == 0 {
                Vibration.tap(feel.sharpness > 0.5 ? .rigid : .heavy, intensity: feel.intensity)
            }
            return
        }
        guard let pattern = try? Self.pattern(for: feel), let player = try? engine.makePlayer(with: pattern) else { return }
        try? player.start(atTime: CHHapticTimeImmediate)
        let now = Date()
        playing.removeAll { $0.ends < now }
        playing.append((player, now.addingTimeInterval(feel.delay + feel.duration + 0.2)))
    }

    static func pattern(for feel: ForgeFeel) throws -> CHHapticPattern {
        let parameters = [CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(feel.intensity)),
                          CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(feel.sharpness))]
        guard feel.duration > 0 else {
            return try CHHapticPattern(events: [.init(eventType: .hapticTransient, parameters: parameters, relativeTime: feel.delay)],
                                       parameters: [])
        }
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: parameters, relativeTime: feel.delay, duration: feel.duration)
        guard feel.shape != .flat else { return try CHHapticPattern(events: [event], parameters: []) }
        let points = (0...8).map { index in
            let p = Double(index) / 8
            return CHHapticParameterCurve.ControlPoint(relativeTime: p * feel.duration,
                                                       value: Float(feel.shape == .swell ? 0.18 + 0.82 * p * p : pow(1 - p, 1.7)))
        }
        return try CHHapticPattern(events: [event], parameterCurves: [
            CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: points, relativeTime: feel.delay)
        ])
    }

    /// Cuts off everything still to come, as well as what is playing.
    func stop() {
        for item in playing { try? item.player.stop(atTime: CHHapticTimeImmediate) }
        playing = []
    }

    func shutdown() {
        stop()
        engine?.stop()
        engine = nil
        wasStopped = false
    }
}
