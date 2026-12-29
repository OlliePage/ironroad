import IronroadCore

/// What the music is heard through. The app's is `WorldMusicSpeaker`.
@MainActor
public protocol WorldMusicOutput: AnyObject {
    /// The player is listening to something of their own. That comes first.
    var isGivingWay: Bool { get }
    /// Sets all four layers going together, if they are not. False while they
    /// cannot be: they are still being made, or a call has the speaker.
    func start() -> Bool
    func set(_ loudness: [WorldMusicLayer: Double])
    func stop()
}

/// Carries out the mix. It is told what should be heard, and nil for nothing;
/// until it is first told of a mix it touches no sound at all.
@MainActor
public final class WorldMusicConductor {
    private let output: any WorldMusicOutput
    private var fader = WorldMusicFader()
    private var wanted: WorldMusicMix?
    private var playing: Task<Void, Never>?

    public init(output: any WorldMusicOutput) {
        self.output = output
    }

    public func play(_ mix: WorldMusicMix?) {
        guard want(mix) else { return }
        playing?.cancel()
        playing = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                let now = ContinuousClock.now
                // After a long rest between steps the next one is still a small one.
                let seconds = min(0.1, (now - last) / Duration.seconds(1))
                last = now
                guard let rest = self?.step(seconds: seconds) else { return }
                try? await Task.sleep(for: rest)
            }
        }
    }

    /// False when that is what was wanted already.
    func want(_ mix: WorldMusicMix?) -> Bool {
        guard mix != wanted else { return false }
        wanted = mix
        return true
    }

    /// One step, and how long to rest before the next. Nil once it is over.
    func step(seconds: Double) -> Duration? {
        let mix = output.isGivingWay ? nil : wanted
        if mix != nil, !output.start() { return .seconds(1) }
        let isMoving = fader.move(towards: mix, seconds: seconds)
        if mix == nil, fader.isSilent {
            output.stop()
            // Their own music may end while the world is still in front.
            return wanted == nil ? nil : .seconds(2)
        }
        output.set(Dictionary(uniqueKeysWithValues: WorldMusicLayer.allCases.map { ($0, fader.loudness(of: $0)) }))
        return isMoving ? .milliseconds(40) : .seconds(1)
    }
}
