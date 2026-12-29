import Foundation
import IronroadCore
import Logging
import ServiceLifecycle

/// Where a planner nudge is kept once decided, so it is sent at most once
/// per kind and day, and queued for every enabled device.
public protocol XPForecastNudgeStore: Sendable {
    /// Whether this kind of nudge has already been decided for that day.
    func hasRecorded(kind: XPForecastNudgeKind, day: String, for user: UserID) async throws -> Bool
    /// Records the nudge and queues its deliveries, due now and expiring at
    /// `expiresAt`. False when another tick recorded it first.
    func record(_ nudge: XPForecastNudge, at date: Date, expiresAt: Date, for user: UserID) async throws -> Bool
}

/// Works out which board 8 nudges are due at an instant, from the service's
/// `nudgeForecast`, which never counts a session whose time has passed. A
/// nudge is due from its send time until `window` later; a server that was
/// down longer than that skips it rather than sending a stale one.
public struct XPForecastNudgePlanner: Sendable {
    public static let window: TimeInterval = 2 * 3_600
    public static let defaultTimeZone = "Europe/London"

    public typealias AlreadyRecorded = @Sendable (XPForecastNudgeKind, String) async throws -> Bool

    private let forecasts: XPForecastService

    public init(forecasts: XPForecastService) {
        self.forecasts = forecasts
    }

    public func due(at now: Date, for user: UserID,
                    alreadyRecorded: AlreadyRecorded = { _, _ in false }) async throws -> [XPForecastNudge] {
        let plans = try await forecasts.plans(timeZone: nil, for: user).plans
        guard !plans.isEmpty else { return [] }
        // The zone the player last planned in; the server has no other.
        let zoneName = plans.max { $0.updatedAt < $1.updatedAt }.map(\.timeZone) ?? Self.defaultTimeZone
        let zone = TimeZone(identifier: zoneName) ?? TimeZone(identifier: Self.defaultTimeZone)!
        let calendar = XPForecastCalendar(timeZone: zone)
        let today = calendar.day(containing: now)
        let todayKey = XPForecastNudges.dayString(today)
        let tomorrow = calendar.end(of: today)
        func open(_ sendAt: Date) -> Bool { sendAt <= now && now < sendAt.addingTimeInterval(Self.window) }
        func forecast(_ from: Date, _ to: Date, moving: (planID: String, to: Date)? = nil, only: Set<String>? = nil) async throws -> XPForecastPayload {
            // Energy is only known on the phone; the nudge assumes Normal.
            try await forecasts.nudgeForecast(from: from, to: to, timeZone: zone.identifier, energy: nil, moving: moving,
                                              only: only, for: user)
        }
        var due: [XPForecastNudge] = []

        // Sunday evening: the week ahead.
        if calendar.calendar.component(.weekday, from: now) == 1,
           open(XPForecastNudges.at(XPForecastNudges.weekAheadTime, on: today, calendar: calendar)),
           let next = calendar.week(containing: tomorrow).last {
            let monday = XPForecastNudges.dayString(calendar.day(containing: tomorrow))
            if try await !alreadyRecorded(.weekAhead, monday),
               plans.contains(where: { $0.plannedAt >= tomorrow && $0.plannedAt < calendar.end(of: next) }),
               let nudge = XPForecastNudges.weekAhead(week: try await forecast(tomorrow, calendar.end(of: next)),
                                                      calendar: calendar) {
                due.append(nudge)
            }
        }

        // A training day, or the day Power rises. Once today has been trained,
        // only for what the screens still have ahead.
        if plans.contains(where: { $0.plannedAt >= now && $0.plannedAt < tomorrow }),
           try await !alreadyRecorded(.trainingDay, todayKey), try await !alreadyRecorded(.powerDay, todayKey) {
            var day = try await forecast(today.start, tomorrow), waiting: Set<String> = []
            if !day.actualDays.isEmpty {
                waiting = Set(try await forecasts.stillAhead(at: now, calendar: calendar, for: user).map(\.plan.id))
                day = try await forecast(today.start, tomorrow, only: waiting)
            }
            if let nudge = XPForecastNudges.sessionDay(today: day, waiting: waiting, at: now, calendar: calendar), open(nudge.sendAt) {
                due.append(nudge)
            }
        }

        // Yesterday's session slipped. Not when today has its own session:
        // the training-day nudge already speaks for today.
        let yesterday = calendar.day(containing: today.start.addingTimeInterval(-3_600))
        let missed = plans.filter { $0.plannedAt >= yesterday.start && $0.plannedAt < today.start }
        if let slipped = missed.last,
           open(XPForecastNudges.at(XPForecastNudges.slippedTime, on: today, calendar: calendar)),
           !plans.contains(where: { $0.plannedAt >= today.start && $0.plannedAt < tomorrow }),
           try await !alreadyRecorded(.sessionSlipped, todayKey),
           let week = calendar.week(containing: now).first, let weekLast = calendar.week(containing: now).last {
            let trained = try await forecast(yesterday.start, tomorrow).actualDays
                .contains { $0.day == XPForecastNudges.dayString(yesterday) }
            // Finished after midnight, its XP is today's.
            let late = try await forecasts.store.pastSessions(from: today.start, to: now, for: user).contains { $0.planID == slipped.id }
            if !trained, !late {
                let weekEnd = calendar.end(of: weekLast)
                let movedTo = XPForecastNudges.movedInstant(of: slipped.plannedAt, to: now, calendar: calendar)
                let without = try await forecast(week.start, weekEnd)
                let with = try await forecast(week.start, weekEnd, moving: (slipped.id, movedTo))
                if let nudge = XPForecastNudges.slipped(planID: slipped.id, title: slipped.routineTitle,
                                                        missedOn: slipped.plannedAt, with: with, without: without,
                                                        at: now, calendar: calendar) {
                    due.append(nudge)
                }
            }
        }
        return due
    }
}

/// Asks the planner every few minutes and records what is due. Scoped to
/// the deployment's single owner, like the decay sweep.
public struct XPForecastNudgeService: Service {
    public static let defaultInterval: Duration = .seconds(5 * 60)
    /// How long a queued nudge stays sendable after its send time.
    public static let lifetime: TimeInterval = 3 * 3_600

    typealias Tick = @Sendable (Date, UserID) async throws -> Int
    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let interval: Duration
    private let players: EveryPlayer
    private let tick: Tick
    private let now: @Sendable () -> Date
    private let sleep: Sleep
    private let logger: Logger

    public init(planner: XPForecastNudgePlanner, store: any XPForecastNudgeStore, players: EveryPlayer,
                interval: Duration = Self.defaultInterval, now: @escaping @Sendable () -> Date = Date.init,
                logger: Logger = Logger(label: "ironroad.xp-forecast-nudges")) {
        self.init(interval: interval, players: players, tick: { instant, player in
            try await Self.tick(at: instant, planner: planner, store: store, user: player)
        }, now: now, sleep: { try await Task.sleep(for: $0) }, logger: logger)
    }

    init(interval: Duration, players: EveryPlayer, tick: @escaping Tick, now: @escaping @Sendable () -> Date, sleep: @escaping Sleep,
         logger: Logger = Logger(label: "ironroad.xp-forecast-nudges")) {
        precondition(interval > .zero)
        self.interval = interval
        self.players = players
        self.tick = tick
        self.now = now
        self.sleep = sleep
        self.logger = logger
    }

    /// One pass: every due nudge not yet recorded is recorded and queued.
    /// Returns how many were newly recorded.
    @discardableResult
    public static func tick(at instant: Date, planner: XPForecastNudgePlanner, store: any XPForecastNudgeStore,
                            user: UserID) async throws -> Int {
        let due = try await planner.due(at: instant, for: user) { kind, day in
            try await store.hasRecorded(kind: kind, day: day, for: user)
        }
        var recorded = 0
        for nudge in due where try await store.record(
            nudge, at: instant, expiresAt: nudge.sendAt.addingTimeInterval(lifetime), for: user) {
            recorded += 1
        }
        return recorded
    }

    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    try Task.checkCancellation()
                    // A failed pass is retried on the next tick; it must never
                    // stop the server.
                    let instant = now()
                    try await players.each("Could not work out planner nudges", logger) { player in
                        let recorded = try await tick(instant, player)
                        if recorded > 0 {
                            logger.info("Queued planner nudges", metadata: ["count": .stringConvertible(recorded)])
                        }
                    }
                    try await sleep(interval)
                }
            }
        } catch is CancellationError {
            return
        }
    }
}
