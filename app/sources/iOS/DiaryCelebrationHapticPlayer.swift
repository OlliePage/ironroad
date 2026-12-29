import CoreHaptics
import IronroadCore
import UIKit

/// Plays a `DiaryCelebrationHapticBeat` list against wall-clock time
/// (DESIGN.md §4, "Native implementation"). Starts a `CHHapticEngine` when
/// the celebration appears and stops it on dismissal, backgrounding or
/// skip — which also cancels whatever of the pattern has not fired yet.
/// Falls back to `UIImpactFeedbackGenerator`/`UINotificationFeedbackGenerator`
/// when the hardware has no haptics, or the engine fails to start. Neither
/// plays with Vibration switched off in Settings.
@MainActor
final class DiaryCelebrationHapticPlayer {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?
    private var fallbackTimers: [Timer] = []
    private let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    func start() {
        guard supportsHaptics, engine == nil else { return }
        do {
            let engine = try CHHapticEngine()
            // CoreHaptics calls these handlers from its own queue, not
            // necessarily the main thread, and their closure types carry no
            // actor isolation of their own — each hop to `@MainActor`
            // explicitly before touching `engine`, rather than assume the
            // ambient context.
            // A superseded engine stopping late must not clear its successor.
            engine.stoppedHandler = { [weak self, weak engine] _ in
                Task { @MainActor in
                    guard let self, let engine, self.engine === engine else { return }
                    self.engine = nil
                }
            }
            engine.resetHandler = { [weak self, weak engine] in
                Task { @MainActor in
                    guard let self, let engine, self.engine === engine else { return }
                    try? engine.start()
                }
            }
            try engine.start()
            self.engine = engine
        } catch {
            engine = nil
        }
    }

    /// `elapsed` lets a mid-pattern start (a session page resuming) skip
    /// beats already in the past, same as `DiaryCelebrationHaptics.remaining`.
    func play(_ beats: [DiaryCelebrationHapticBeat], fromElapsedMS elapsed: Int = 0) {
        stop()
        guard Vibration.isOn() else { return }
        let remaining = DiaryCelebrationHaptics.remaining(beats, afterElapsedMS: elapsed)
        guard !remaining.isEmpty else { return }
        if let engine, playWithEngine(remaining, engine: engine, baseElapsed: elapsed) { return }
        playWithFallback(remaining, baseElapsed: elapsed)
    }

    /// One success tap only (Reduce Motion, or Claim's single transient).
    func playSingleTap(intensity: Float = 0.7) {
        guard Vibration.isOn() else { return }
        guard supportsHaptics, let engine else {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return
        }
        do {
            let event = CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
            ], relativeTime: 0)
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    /// Stops playback and cancels every beat not yet fired (skip, dismiss,
    /// backgrounding: DESIGN.md §4, "Skipping cancels the rest of the pattern").
    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        for timer in fallbackTimers { timer.invalidate() }
        fallbackTimers.removeAll()
    }

    func shutdown() {
        stop()
        engine?.stop()
        engine = nil
    }

    private func playWithEngine(_ beats: [DiaryCelebrationHapticBeat], engine: CHHapticEngine, baseElapsed: Int) -> Bool {
        do {
            let events: [CHHapticEvent] = beats.map { beat in
                let relative = Double(beat.atMS - baseElapsed) / 1000.0
                let parameters = [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(beat.intensity)),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(beat.sharpness))
                ]
                switch beat.kind {
                case .transient:
                    return CHHapticEvent(eventType: .hapticTransient, parameters: parameters, relativeTime: max(0, relative))
                case .continuous(let durationMS):
                    return CHHapticEvent(eventType: .hapticContinuous, parameters: parameters,
                                         relativeTime: max(0, relative), duration: Double(durationMS) / 1000.0)
                }
            }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            self.player = player
            return true
        } catch {
            return false
        }
    }

    /// Coarser, but still timed: a `UIImpactFeedbackGenerator` per transient,
    /// scaled by the beat's intensity, scheduled with plain timers.
    private func playWithFallback(_ beats: [DiaryCelebrationHapticBeat], baseElapsed: Int) {
        for beat in beats {
            let delay = max(0, Double(beat.atMS - baseElapsed)) / 1000.0
            let style: UIImpactFeedbackGenerator.FeedbackStyle = beat.intensity >= 0.8 ? .heavy
                : beat.intensity >= 0.5 ? .medium : .light
            let intensity = CGFloat(beat.intensity)
            let timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in
                Task { @MainActor in UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity) }
            }
            fallbackTimers.append(timer)
        }
    }
}
