import IronroadCore
import UIKit

/// Time the system lets the app run once it has left the screen.
@MainActor
protocol AwakeHolding: AnyObject {
    var secondsLeft: Double { get }
    /// `expired` is called if the system wants the time back before `release`,
    /// and is the last thing the app does.
    func hold(expired: @escaping () -> Void)
    func release()
}

@MainActor
final class AppAwake: AwakeHolding {
    /// The system gives about this long. Until the app has asked for time once
    /// it says that there is no end to it, which is not so.
    private static let usual = 30.0
    private var id = UIBackgroundTaskIdentifier.invalid
    private var expired: (() -> Void)?

    var secondsLeft: Double { min(UIApplication.shared.backgroundTimeRemaining, Self.usual) }

    func hold(expired: @escaping () -> Void) {
        release()
        self.expired = expired
        id = UIApplication.shared.beginBackgroundTask(withName: RestAlert.request) { [weak self] in
            self?.expired?()
            self?.release()
        }
    }

    func release() {
        expired = nil
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Says that rest is over once, in one voice (`RestEndVoice`). The store tells
/// it of a rest only while the player is away, and takes it back when they
/// return, undo, save or discard. A Watch that is heard just before the end taps
/// the wrist instead. Until then this stands ready, because the app may be asleep
/// when a Watch is lost, and a notice once set needs nobody awake.
@MainActor
final class RestEndAnnouncer: RestAlerting {
    private let notice: any RestAlerting
    private let panel: TrainPanelController
    private let awake: any AwakeHolding
    private let now: () -> Date
    private let wait: @MainActor (TimeInterval) async throws -> Void
    /// For the trial record: what was said of the rest that ends then.
    var said: (_ event: TrialEvent, _ endsAt: Date) -> Void = { _, _ in }
    /// Whether what the Watch last said is still fresh at an instant (`WatchBeside`).
    var watchIsHeard: (Date) -> Bool = { _ in false }
    /// The rest to be told of, whoever tells it.
    private var wanted: (endsAt: Date, title: String, body: String)?
    private var voice = RestEndVoice.none
    /// There while the panel is to say it.
    private var waiting: Task<Void, Never>?

    init(notice: any RestAlerting, panel: TrainPanelController, awake: any AwakeHolding, now: @escaping () -> Date = Date.init,
         wait: @escaping @MainActor (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.notice = notice
        self.panel = panel
        self.awake = awake
        self.now = now
        self.wait = wait
    }

    func set(endsAt: Date, title: String, body: String) {
        wanted = (endsAt, title, body)
        choose()
    }

    /// The Watch has said something, or cannot be heard any more.
    func watchChanged() {
        // One that is over has been told of already, and one whose voice stands is left alone.
        guard let wanted, wanted.endsAt > now(), watchIsHeard(wanted.endsAt) != (voice == .none) else { return }
        choose()
    }

    private func choose() {
        beQuiet()
        guard let (endsAt, title, body) = wanted else { return }
        voice = RestEndVoice.choose(endsAt: endsAt, now: now(), appIsActive: false, panelIsShown: panel.isShown, awakeFor: awake.secondsLeft,
                                    watchIsHeard: watchIsHeard(endsAt))
        switch voice {
        case .none: if endsAt > now() { said(.rest(.leftToWatch), endsAt) }
        case .notice: leaveToNotice(endsAt: endsAt, title: title, body: body)
        case .panel:
            awake.hold { [weak self] in
                // Once the panel is speaking the notice would be a second voice.
                guard let self, let waiting = self.waiting else { return }
                waiting.cancel()
                self.waiting = nil
                leaveToNotice(endsAt: endsAt, title: title, body: body)
            }
            waiting = Task { await speak(at: endsAt, title: title, body: body) }
        }
    }

    func cancel() {
        wanted = nil
        beQuiet()
    }

    private func beQuiet() {
        notice.cancel()
        waiting?.cancel()
        waiting = nil
        awake.release()
    }

    private func leaveToNotice(endsAt: Date, title: String, body: String) {
        notice.set(endsAt: endsAt, title: title, body: body)
        said(.rest(.leftToNotice), endsAt)
    }

    private func speak(at endsAt: Date, title: String, body: String) async {
        try? await wait(endsAt.timeIntervalSince(now()))
        guard !Task.isCancelled else { return }
        waiting = nil
        if await panel.restIsOver(.init(title: title, body: body)) {
            said(.restIsOver(by: .panel, endsAt: endsAt, now: now()), endsAt)
        } else {
            // Swiped away meanwhile: the notice comes at once instead.
            leaveToNotice(endsAt: endsAt, title: title, body: body)
        }
        // A rest begun as this one was spoken of holds the app for itself.
        if waiting == nil { awake.release() }
    }
}
