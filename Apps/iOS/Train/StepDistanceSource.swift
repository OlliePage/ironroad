import CoreMotion
import Foundation
import IronroadCore

/// What counts the player's steps, and says how far they went.
@MainActor
protocol StepCounting: AnyObject {
    /// The metres since `date`, each time they grow.
    func begin(from date: Date, _ hear: @escaping @MainActor (Double) -> Void)
    func end()
    /// The same for a time that is over. Nil where it cannot be told.
    func metres(from: Date, to: Date) async -> Double?
}

/// Distance on a treadmill with no machine joined, by the steps of whoever carries this iPhone, in a pocket or on an arm
/// (Ollie, 29 December 2026). It is Apple's estimate, so the player may put it right at the finish (`RunBody.isEstimate`).
///
/// Apple goes on counting while the app sleeps behind a locked screen, and each reading is of the whole stretch, so nothing
/// is missed. An iPhone on the treadmill's shelf counts nothing, and then the player says how far, as before.
@MainActor
final class StepDistanceSource: RaceDistanceSource {
    let kind = ActivityDistanceSource.steps
    /// Looks, five seconds apart, with nothing new before the figure is said to stand still. Looks and not seconds: with the
    /// screen locked there are none, and that is no silence.
    static let lostAfter = 3
    /// Looks with nothing at all before the run goes on without a distance, until there is one.
    static let givesUpAfter = 9

    private let steps: any StepCounting
    private let now: () -> Date
    private let (stream, voice) = AsyncStream.makeStream(of: DistanceReading.self)
    private var looking: Task<Void, Never>?
    /// What was gone before this stretch, and in it. A pause ends a stretch.
    private var before = 0.0, stretch = 0.0
    /// When this stretch began. Nil in a pause.
    private var since: Date?
    private var goesOnFrom: Date?
    private var quiet = 0
    private var signal: DistanceReading.Signal?

    init(steps: any StepCounting = AppleStepCounter(), now: @escaping () -> Date = Date.init) {
        self.steps = steps
        self.now = now
    }

    /// It counts steps, and the player has not said no.
    static var isAllowed: Bool { CMPedometer.isDistanceAvailable() && ![.denied, .restricted].contains(CMPedometer.authorizationStatus()) }
    static var isRefused: Bool { CMPedometer.isDistanceAvailable() && [.denied, .restricted].contains(CMPedometer.authorizationStatus()) }

    /// Asks once, before the first treadmill run's clock starts. A no is an answer too, and one left standing for a minute is none.
    static func ask() async {
        guard CMPedometer.isDistanceAvailable(), CMPedometer.authorizationStatus() == .notDetermined else { return }
        let pedometer = CMPedometer(), end = Date().addingTimeInterval(60)
        // Nothing asks by itself. The first use of it does.
        pedometer.queryPedometerData(from: Date().addingTimeInterval(-1), to: Date()) { _, _ in }
        while CMPedometer.authorizationStatus() == .notDetermined, Date() < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
        // Let go of, it takes its question with it.
        withExtendedLifetime(pedometer) {}
    }

    func readings() -> AsyncStream<DistanceReading> { stream }

    func tookUp(from last: Date) { goesOnFrom = last }

    func start(from metres: Double, at: Date) async {
        before = metres
        begin(from: goesOnFrom ?? at)
        looking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                await self?.look()
            }
        }
    }

    func pause(at: Date) {
        guard let since else { return }
        steps.end()
        let heard = stretch
        (self.since, before, stretch) = (nil, before + stretch, 0)
        // The last steps are told a moment late.
        Task { [weak self, steps] in
            guard let all = await steps.metres(from: since, to: at), all > heard else { return }
            self?.before += all - heard
        }
    }

    func resume(at: Date) {
        guard since == nil else { return }
        begin(from: at)
    }

    func stop() {
        looking?.cancel()
        looking = nil
        steps.end()
        voice.finish()
    }

    private func begin(from date: Date) {
        (since, stretch, quiet) = (date, 0, 0)
        steps.begin(from: date) { [weak self] in self?.hear($0, of: date) }
    }

    private func hear(_ metres: Double, of stretch: Date) {
        guard since == stretch, metres > self.stretch else { return }
        // The look that comes next is of the time before this.
        (self.stretch, quiet) = (metres, -1)
        say(.good)
    }

    /// Asked for as well as listened to: whoever unlocks the iPhone having stopped takes no step that would tell of the others.
    func look() async {
        guard let since else { return }
        if let metres = await steps.metres(from: since, to: now()), metres > stretch { return hear(metres, of: since) }
        guard self.since == since else { return }
        quiet += 1
        if before + stretch > 0 {
            if quiet >= Self.lostAfter, signal != .lost { say(.lost) }
        } else if quiet >= Self.givesUpAfter, signal != .refused {
            say(.refused)
        }
    }

    private func say(_ signal: DistanceReading.Signal) {
        self.signal = signal
        voice.yield(DistanceReading(metres: before + stretch, at: now(), signal: signal))
    }
}

/// Apple's own, from the motion of the iPhone.
@MainActor
final class AppleStepCounter: StepCounting {
    private let pedometer = CMPedometer()

    func begin(from date: Date, _ hear: @escaping @MainActor (Double) -> Void) {
        pedometer.startUpdates(from: date) { data, _ in
            guard let metres = data?.distance?.doubleValue else { return }
            Task { @MainActor in hear(metres) }
        }
    }

    func end() { pedometer.stopUpdates() }

    func metres(from: Date, to: Date) async -> Double? {
        guard to > from else { return nil }
        return await withCheckedContinuation { answer in
            pedometer.queryPedometerData(from: from, to: to) { data, _ in answer.resume(returning: data?.distance?.doubleValue) }
        }
    }
}
