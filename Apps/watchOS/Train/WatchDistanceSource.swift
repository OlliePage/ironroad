import Foundation
import IronroadCore

/// How far this run has gone, by Apple's own total for the workout. It is the
/// one distance there is on the wrist: shown, raced, saved, paid and tracked.
@MainActor
final class WatchDistanceSource: RaceDistanceSource {
    let kind = ActivityDistanceSource.watch
    /// Seconds with nothing new before it is said that the figure stands still.
    static let lostAfter = 15.0
    /// Seconds from START in which something should have been measured. After
    /// them the road goes by without a distance, until there is one.
    static let givesUpAfter = 45.0

    private let session: any WatchWorkoutKeeping
    private let route: (any WatchRouteReading)?
    private let now: () -> Date
    private let (stream, voice) = AsyncStream.makeStream(of: DistanceReading.self)
    private var listening: [Task<Void, Never>] = []
    private var metres = 0.0
    private var heardAt: Date?
    private var beganAt = Date.distantPast
    private var signal: DistanceReading.Signal?
    private var isPaused = false

    init(session: any WatchWorkoutKeeping, route: (any WatchRouteReading)? = nil, now: @escaping () -> Date = Date.init) {
        self.session = session
        self.route = route
        self.now = now
    }

    func readings() -> AsyncStream<DistanceReading> { stream }

    func start(from metres: Double, at: Date) async {
        (self.metres, beganAt) = (metres, at)
        let readings = session.distances()
        listening = [
            Task { [weak self] in for await reading in readings { self?.hear(reading) } },
            // When the figures stop, nothing else would say so.
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    self?.look()
                }
            },
        ]
        route?.start()
    }

    func pause(at: Date) {
        isPaused = true
        route?.pause()
    }

    func resume(at: Date) {
        isPaused = false
        // The time standing still is not a silence.
        if heardAt != nil { heardAt = at }
        route?.resume(at: at)
    }

    func stop() {
        listening.forEach { $0.cancel() }
        listening = []
        route?.stop()
        voice.finish()
    }

    private func hear(_ reading: DistanceReading) {
        guard reading.signal != .refused else { return say(.refused, at: reading.at) }
        // Apple's total is for the whole workout, and is put right now and then.
        metres = max(metres, reading.metres)
        heardAt = reading.at
        say(.good, at: reading.at)
    }

    /// Every five seconds.
    func look() {
        let now = now()
        guard !isPaused, signal != .refused else { return }
        if let heardAt {
            if signal != .lost, now.timeIntervalSince(heardAt) >= Self.lostAfter { say(.lost, at: now) }
        } else if now.timeIntervalSince(beganAt) >= Self.givesUpAfter {
            say(.refused, at: now)
        }
    }

    private func say(_ signal: DistanceReading.Signal, at: Date) {
        self.signal = signal
        voice.yield(DistanceReading(metres: metres, at: at, signal: signal))
    }
}
