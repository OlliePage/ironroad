import CoreHaptics
import os
import UIKit

/// The forge in the player's hand and, when they have sounds on, in their ears.
@MainActor
final class ForgeFeedback: ForgeSenses {
    private let haptics = ForgeHaptics()
    private var sound: ForgeSoundPlayer?

    func start(sounds: Bool) {
        // The sounds first: they set up the session that the rumbles then start in.
        if sounds, sound == nil { sound = ForgeSoundPlayer() }
        sound?.start()
        haptics.start()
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

/// A knock is one of the iPhone's own taps, which needs neither an engine nor a
/// sound session: with both, the forge stayed still in the hand on an iPhone 17
/// Pro (30 December 2026). Only a rumble has no such tap. Each has a player of
/// its own, because a curve that swells one would swell the others with it.
@MainActor
final class ForgeHaptics {
    private static let log = Logger(subsystem: "uk.co.ollie.ironroad", category: "haptics")
    private let rigid = UIImpactFeedbackGenerator(style: .rigid), heavy = UIImpactFeedbackGenerator(style: .heavy)
    private var knocks: [Task<Void, Never>] = []
    private var engine: CHHapticEngine?
    private var playing: [(player: CHHapticPatternPlayer, ends: Date)] = []
    /// The system stopped it, and what is felt next starts it again.
    private var wasStopped = false

    func start() {
        wasStopped = false
        rigid.prepare()
        heavy.prepare()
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
                    do { try engine.start() } catch { Self.log.error("The haptic engine did not come back: \(error, privacy: .public)") }
                }
            }
            try engine.start()
            self.engine = engine
        } catch {
            Self.log.error("The haptic engine did not start: \(error, privacy: .public)")
        }
    }

    func play(_ feel: ForgeFeel) {
        guard Vibration.isOn() else { return }
        guard feel.duration > 0 else { return knock(feel) }
        if wasStopped { start() }
        guard let engine else { return }
        do {
            let player = try engine.makePlayer(with: Self.pattern(for: feel))
            try player.start(atTime: CHHapticTimeImmediate)
            let now = Date()
            playing.removeAll { $0.ends < now }
            playing.append((player, now.addingTimeInterval(feel.delay + feel.duration + 0.2)))
        } catch {
            Self.log.error("A rumble was not played: \(error, privacy: .public)")
        }
    }

    private func knock(_ feel: ForgeFeel) {
        let tap = feel.sharpness > 0.5 ? rigid : heavy
        func land() {
            tap.impactOccurred(intensity: feel.intensity)
            tap.prepare()
        }
        guard feel.delay > 0 else { return land() }
        knocks.append(Task {
            try? await Task.sleep(for: .seconds(feel.delay))
            if !Task.isCancelled { land() }
        })
    }

    static func pattern(for feel: ForgeFeel) throws -> CHHapticPattern {
        let parameters = [CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(feel.intensity)),
                          CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(feel.sharpness))]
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
        knocks.forEach { $0.cancel() }
        knocks = []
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
