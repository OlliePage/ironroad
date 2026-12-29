import Foundation
import Testing
@testable import IronroadAppOrchestration

/// A celebration keeps its place while an iPad is turned or its window resized:
/// the view may be drawn afresh, and these are what it is drawn from.
@Suite("Diary celebration: what the page on show is in the middle of")
struct DiaryCelebrationShowTests {
    private let now = Date(timeIntervalSince1970: 1_792_000_000)
    private let page = "tier.road.medium"

    private func playing() -> DiaryCelebrationShow {
        var show = DiaryCelebrationShow()
        let began = show.begin(page, at: now)
        #expect(began)
        return show
    }

    @Test("A page asked to start again keeps the moment it started")
    func beginsOnce() {
        var show = playing()
        let again = show.begin(page, at: now.addingTimeInterval(2))
        #expect(!again)
        #expect(show.elapsedMS(on: page, at: now.addingTimeInterval(2)) == 2_000)
    }

    @Test("The next page starts from its own first moment, with nothing carried over")
    func nextPage() {
        var show = playing()
        show.showChest()
        let skipped = show.skip(page, toMS: 5_000, at: now)
        #expect(skipped)
        let next = show.begin("task.1.a", at: now.addingTimeInterval(9))
        #expect(next)
        #expect(show.chest == nil)
        #expect(!show.skipped)
        #expect(show.elapsedMS(on: "task.1.a", at: now.addingTimeInterval(9)) == 0)
    }

    @Test("A tap ends an opening once, and does nothing to a page that has settled")
    func skip() {
        var show = playing()
        let first = show.skip(page, toMS: 5_000, at: now.addingTimeInterval(1))
        #expect(first)
        #expect(show.skipped)
        #expect(show.elapsedMS(on: page, at: now.addingTimeInterval(1)) == 5_000)
        let second = show.skip(page, toMS: 5_000, at: now.addingTimeInterval(1))
        #expect(!second)
    }

    @Test("Leaving the app ends the page, and coming back does not play it again")
    func leave() {
        var show = playing()
        show.leave(page)
        let again = show.begin(page, at: now.addingTimeInterval(60))
        #expect(!again)
        #expect(show.elapsedMS(on: page, at: now.addingTimeInterval(60)) == DiaryCelebrationStart.settledMS)
    }

    @Test("A chest is claimed once, however often its button is pressed")
    func claimsOnce() {
        var show = playing()
        let tooSoon = show.beginChestClaim()
        #expect(!tooSoon, "there is no chest yet")
        show.showChest()
        let first = show.beginChestClaim()
        #expect(first)
        let second = show.beginChestClaim()
        #expect(!second, "the answer is still on its way")
        show.showChest()
        #expect(show.chest == .claiming, "asking for the chest again does not shut it")
        show.endChestClaim(on: page, succeeded: true, at: now)
        #expect(show.chest == .opened(now))
        let whenOpen = show.beginChestClaim()
        #expect(!whenOpen, "it is open")
        show.endChestClaim(on: page, succeeded: true, at: now.addingTimeInterval(3))
        #expect(show.chest == .opened(now), "a second answer does not lift the lid again")
    }

    @Test("A chest that could not be claimed stays shut and says so")
    func claimFails() {
        var show = playing()
        show.showChest()
        let first = show.beginChestClaim()
        #expect(first)
        show.endChestClaim(on: page, succeeded: false, at: now)
        #expect(show.chest == .failed(now))
        let second = show.beginChestClaim()
        #expect(!second)
    }

    @Test("An answer that comes after the player has moved on changes nothing")
    func lateAnswer() {
        var show = playing()
        show.showChest()
        let first = show.beginChestClaim()
        #expect(first)
        let next = show.begin("tier.hills.easy", at: now)
        #expect(next)
        show.showChest()
        let second = show.beginChestClaim()
        #expect(second)
        show.endChestClaim(on: page, succeeded: true, at: now)
        #expect(show.chest == .claiming)
    }

    @Test("Claim all may be tried again after it failed, and not after it worked")
    func claimAll() {
        var show = playing()
        let first = show.beginClaimAll()
        #expect(first)
        let whileWaiting = show.beginClaimAll()
        #expect(!whileWaiting)
        show.endClaimAll(on: page, succeeded: false)
        let afterFailing = show.beginClaimAll()
        #expect(afterFailing)
        show.endClaimAll(on: page, succeeded: true)
        #expect(show.claimAll == .claimed)
        let afterClaiming = show.beginClaimAll()
        #expect(!afterClaiming)
    }
}
