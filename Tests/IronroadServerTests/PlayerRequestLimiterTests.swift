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
}
