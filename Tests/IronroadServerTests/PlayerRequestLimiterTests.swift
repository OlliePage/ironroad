import Foundation
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("How often a player may ask")
struct PlayerRequestLimiterTests {
    private static let friend = try! UserID("friend")

    private let clock = SignInClock()
    private let limiter: PlayerRequestLimiter

    init() {
        limiter = PlayerRequestLimiter(now: { [clock] in clock.now })
    }

    /// How many of this many requests in a row are let through.
    private func allowed(_ requests: Int, _ cost: RequestCost = .ordinary, for user: UserID = .owner) async -> Int {
        var allowed = 0
        for _ in 0..<requests where await limiter.allows(cost, for: user) { allowed += 1 }
        return allowed
    }

    /// The same with a Watch's own key.
    private func allowedToAWatch(_ requests: Int, _ cost: WatchCost = .ordinary, for user: UserID = .owner) async -> Int {
        var allowed = 0
        for _ in 0..<requests where await limiter.allowsWatch(cost, for: user) { allowed += 1 }
        return allowed
    }

    @Test("300 requests a minute, and the minute begins with the first of them")
    func aMinute() async {
        #expect(await allowed(1) == 1)
        clock.advance(by: 59)
        #expect(await allowed(400) == 299)
        clock.advance(by: 0.75)
        #expect(await allowed(1) == 0)
        clock.advance(by: 0.25)
        #expect(await allowed(400) == 300)
    }

    @Test("Replays stop at 30 a minute, and the player's other requests carry on")
    func replaysInAMinute() async {
        #expect(await allowed(40, .replay) == 30)
        // The 30 count towards the 300. The ten that were turned away do not.
        #expect(await allowed(400) == 270)
        clock.advance(by: 60)
        #expect(await allowed(40, .replay) == 30)
    }

    @Test("Replays stop at 300 a day, and the day begins with the first of them")
    func replaysInADay() async {
        for _ in 0..<10 {
            #expect(await allowed(40, .replay) == 30)
            clock.advance(by: 60)
        }
        #expect(await allowed(1, .replay) == 0)
        #expect(await allowed(1) == 1)
        clock.advance(by: 24 * 60 * 60 - 10 * 60 - 1)
        #expect(await allowed(1, .replay) == 0)
        clock.advance(by: 1)
        #expect(await allowed(40, .replay) == 30)
    }

    @Test("One player's requests never use up another's")
    func playersApart() async {
        #expect(await allowed(400) == 300)
        #expect(await allowed(400, for: Self.friend) == 300)
    }

    /// Otherwise a clock put right by an hour would shut a player out for one.
    @Test("A clock that goes backwards starts a new count", arguments: [1.0, 60, 3_600, 7_776_000])
    func clockPutBack(seconds: TimeInterval) async {
        #expect(await allowed(400) == 300)
        clock.advance(by: -seconds)
        #expect(await allowed(400) == 300)
        #expect(await allowed(1) == 0)
    }

    // MARK: A Watch's own key

    @Test("A Watch gets 60 requests a minute, of which 10 may be replays and 2 may read the plans from Hevy")
    func aWatchsMinute() async {
        #expect(await allowedToAWatch(15, .replay) == 10)
        #expect(await allowedToAWatch(5, .hevy) == 2)
        // Those count towards the 60. The ones that were turned away do not.
        #expect(await allowedToAWatch(100) == 48)
        #expect(await allowedToAWatch(1, .replay) == 0)
        clock.advance(by: 60)
        #expect(await allowedToAWatch(100) == 60)
    }

    @Test("A Watch's replays stop at 60 a day and its reads from Hevy at 30, and it may still do the rest",
          arguments: [(WatchCost.replay, 10, 60), (.hevy, 2, 30)])
    func aWatchsDay(cost: WatchCost, inAMinute: Int, inADay: Int) async {
        let minutes = inADay / inAMinute
        for _ in 0..<minutes {
            #expect(await allowedToAWatch(15, cost) == inAMinute)
            clock.advance(by: 60)
        }
        #expect(await allowedToAWatch(1, cost) == 0)
        #expect(await allowedToAWatch(1) == 1)
        clock.advance(by: 24 * 60 * 60 - Double(minutes) * 60 - 1)
        #expect(await allowedToAWatch(1, cost) == 0)
        clock.advance(by: 1)
        #expect(await allowedToAWatch(15, cost) == inAMinute)
    }

    @Test("What a Watch does is the player's as well, and at its own limit it leaves them the rest")
    func aWatchLeavesTheRest() async {
        #expect(await allowedToAWatch(15, .replay) == 10)
        #expect(await allowedToAWatch(100) == 50)
        #expect(await allowed(40, .replay) == 20)
        // The 40 that the Watch was turned away for count towards nothing.
        #expect(await allowed(400) == 220)
    }

    @Test("A player with nothing left has nothing left for the Watch, and that uses none of the Watch's own")
    func aWatchWithinThePlayersLimit() async {
        #expect(await allowed(30, .replay) == 30)
        #expect(await allowedToAWatch(5, .replay) == 0)
        #expect(await allowedToAWatch(5) == 5)
        #expect(await allowed(400) == 265)
        #expect(await allowedToAWatch(1) == 0)
        clock.advance(by: 60)
        #expect(await allowedToAWatch(15, .replay) == 10)
        #expect(await allowedToAWatch(100) == 50)
    }

    @Test("One player's Watch never uses up another's")
    func watchesApart() async {
        #expect(await allowedToAWatch(100) == 60)
        #expect(await allowedToAWatch(100, for: Self.friend) == 60)
    }
}
