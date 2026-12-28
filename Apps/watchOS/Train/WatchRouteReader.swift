import CoreLocation
import Foundation
import HealthKit
import IronroadCore

/// The line on Apple's map, and nothing else. No distance is made from it, and
/// a run without it is the same run.
@MainActor
protocol WatchRouteReading: AnyObject {
    func start()
    func pause()
    func resume(at: Date)
    func stop()
}

/// Reads where the player goes during an outdoor run, into the run's own file.
/// The file leaves this Watch only as the route in Apple Health.
@MainActor
final class WatchRouteReader: WatchRouteReading {
    private let file: RouteFile
    private var filter = RunDistanceFilter()
    private var began: RoutePlace?
    private var background: CLBackgroundActivitySession?
    private var listening: Task<Void, Never>?

    init(file: URL) { self.file = RouteFile(url: file) }

    /// The player has said no, or may not say yes.
    static var isRefused: Bool { [.denied, .restricted].contains(CLLocationManager().authorizationStatus) }

    /// Asks once, before the first outdoor run's clock starts. A no is an answer too.
    static func ask() async {
        guard CLLocationManager().authorizationStatus == .notDetermined else { return }
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        do {
            for try await _ in session.diagnostics where CLLocationManager().authorizationStatus != .notDetermined { return }
        } catch {}
    }

    func start() {
        if let route = file.read() {
            began = route.start
            filter = RunDistanceFilter(metres: 0, from: route.fixes.last)
        }
        // Before the updates: with it they go on while the wrist is down.
        background = CLBackgroundActivitySession()
        listening = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.fitness) {
                    guard let self else { return }
                    if let location = update.location { hear(location) }
                }
            } catch {}
        }
    }

    func pause() { filter.pause() }
    func resume(at: Date) { filter.resume(at: at) }

    func stop() {
        listening?.cancel()
        listening = nil
        background?.invalidate()
        background = nil
    }

    private func hear(_ location: CLLocation) {
        let place = RoutePlace(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        let start = began ?? place, metres = start.metres(to: place)
        let fix = RouteFix(at: location.timestamp, east: metres.east, north: metres.north, accuracy: location.horizontalAccuracy,
                           speed: location.speed >= 0 ? location.speed : nil)
        // The same rule as on the iPhone for which of them are to be believed.
        _ = filter.take(fix, heardAt: Date())
        guard filter.usedLast else { return }
        do {
            if began == nil {
                try file.begin(start)
                began = start
            }
            try file.add(fix)
        } catch {}
    }

    /// Gives a finished run its line. Any no costs only that.
    nonisolated static func add(_ file: URL, to builder: HKWorkoutBuilder, of store: HKHealthStore, until end: Date) async {
        guard let route = RouteFile(url: file).read(), !route.fixes.isEmpty,
              store.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized,
              let line = builder.seriesBuilder(for: HKSeriesType.workoutRoute()) as? HKWorkoutRouteBuilder else { return }
        try? await line.insertRouteData(route.fixes.filter { $0.at <= end }.map { fix in
            let place = route.start.place(of: fix)
            return CLLocation(coordinate: .init(latitude: place.latitude, longitude: place.longitude), altitude: 0,
                              horizontalAccuracy: fix.accuracy, verticalAccuracy: -1, course: -1, speed: fix.speed ?? -1, timestamp: fix.at)
        })
    }
}
