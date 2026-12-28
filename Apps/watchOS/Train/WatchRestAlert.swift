import Foundation
import IronroadCore
import Observation

/// The alert at the end of a rest, or of the time a run was set to, for a Watch that will be asleep by then.
/// While Apple's session keeps the app awake it taps the wrist itself, and an
/// alert as well would tap it twice.
@MainActor
final class WatchRestAlert: RestAlerting {
    private let local: any RestAlerting
    private let isAwake: () -> Bool
    private let now: () -> Date
    /// For the trial record: what was said of the rest that ends then.
    var said: (_ event: TrialEvent, _ endsAt: Date) -> Void = { _, _ in }
    private var wanted: (endsAt: Date, title: String, body: String)?

    init(local: any RestAlerting, isAwake: @escaping () -> Bool, now: @escaping () -> Date = Date.init) {
        self.local = local
        self.isAwake = isAwake
        self.now = now
    }

    func set(endsAt: Date, title: String, body: String) {
        wanted = (endsAt, title, body)
        apply()
    }

    func cancel() {
        wanted = nil
        local.cancel()
    }

    /// Asked again when the session begins, or is lost before the end.
    func apply() {
        guard let wanted else { return }
        guard !isAwake(), wanted.endsAt > now() else { return local.cancel() }
        local.set(endsAt: wanted.endsAt, title: wanted.title, body: wanted.body)
        said(.rest(.leftToNotice), wanted.endsAt)
    }
}

/// The alert of a finished rest, or of a run whose time is up, was tapped, so the workout opens.
@MainActor @Observable
final class WatchRestSelection {
    static let shared = WatchRestSelection()
    var tappedAt: Date?
}
