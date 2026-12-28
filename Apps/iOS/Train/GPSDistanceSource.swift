import CoreLocation
import Foundation
import IronroadCore

/// Distance from this iPhone's own GPS, outdoors. It goes on with the screen
/// locked, and keeps the route in the run's own file.
@MainActor
final class GPSDistanceSource: RaceDistanceSource {
    let kind = ActivityDistanceSource.gps

    private let file: RouteFile
    private let (stream, voice) = AsyncStream.makeStream(of: DistanceReading.self)
    private let topSpeed: Double
    private var filter: RunDistanceFilter
    private var began: RoutePlace?
    private var background: CLBackgroundActivitySession?
    private var listening: [Task<Void, Never>] = []
    private var said: DistanceReading.Signal?
    private var isRefused = false

    /// `topSpeed` in metres a second: what is faster is a fault of the GPS.
    init(routeFile: URL, topSpeed: Double) {
        file = RouteFile(url: routeFile)
        self.topSpeed = topSpeed
        filter = RunDistanceFilter(topSpeed: topSpeed)
    }

    /// The player has said no, or may not say yes.
    static var isRefused: Bool { [.denied, .restricted].contains(CLLocationManager().authorizationStatus) }

    /// Asks once, before the first run's clock starts. A no is an answer too.
    static func ask() async {
        guard CLLocationManager().authorizationStatus == .notDetermined else { return }
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        do {
            for try await _ in session.diagnostics where CLLocationManager().authorizationStatus != .notDetermined { return }
        } catch {}
    }

    func readings() -> AsyncStream<DistanceReading> { stream }

    func start(from metres: Double, at: Date) async {
        if let route = file.read() {
            began = route.start
            filter = RunDistanceFilter(metres: metres, from: route.fixes.last, topSpeed: topSpeed)
        } else if metres > 0 {
            filter = RunDistanceFilter(metres: metres, from: nil, topSpeed: topSpeed)
        }
        // Before the updates: with it they go on while the iPhone is locked.
        background = CLBackgroundActivitySession()
        listening = [
            Task { [weak self] in
                do {
                    for try await update in CLLocationUpdate.liveUpdates(.fitness) {
                        guard let self else { return }
                        hear(update)
                    }
                } catch { self?.refuse() }
            },
            // When the fixes stop, nothing else would say so.
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    self?.sayIfLost()
                }
            },
        ]
    }

    func pause(at: Date) { filter.pause() }
    func resume(at: Date) { filter.resume(at: at) }

    func stop() {
        listening.forEach { $0.cancel() }
        listening = []
        background?.invalidate()
        background = nil
        voice.finish()
    }

    private func hear(_ update: CLLocationUpdate) {
        if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted || update.accuracyLimited
            || update.insufficientlyInUse { return refuse() }
        isRefused = false
        guard let location = update.location else { return }
        let place = RoutePlace(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        let start = began ?? place, metres = start.metres(to: place)
        let fix = RouteFix(at: location.timestamp, east: metres.east, north: metres.north, accuracy: location.horizontalAccuracy,
                           speed: location.speed >= 0 ? location.speed : nil)
        let reading = filter.take(fix, heardAt: Date())
        if filter.usedLast { keep(fix, start) }
        say(reading)
    }

    /// A route that will not write costs the picture of it, never the distance.
    private func keep(_ fix: RouteFix, _ start: RoutePlace) {
        do {
            if began == nil {
                try file.begin(start)
                began = start
            }
            try file.add(fix)
        } catch {}
    }

    private func refuse() {
        guard !isRefused else { return }
        isRefused = true
        say(DistanceReading(metres: filter.metres, at: Date(), signal: .refused))
    }

    private func sayIfLost() {
        guard !isRefused else { return }
        let reading = filter.reading(at: Date())
        if reading.signal != said { say(reading) }
    }

    private func say(_ reading: DistanceReading) {
        said = reading.signal
        voice.yield(reading)
    }
}
