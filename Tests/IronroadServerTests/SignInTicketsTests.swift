import Foundation
import Testing

@testable import IronroadServer

@Suite("Sign-in tickets")
struct SignInTicketsTests {
    private let clock = SignInClock()
    private let tickets: SignInTickets

    init() {
        tickets = SignInTickets(now: { [clock] in clock.now })
    }

    @Test("A ticket carries a fresh 32-byte nonce back to the server that made it")
    func issueAndRead() throws {
        let issued = tickets.issue()
        #expect(Base64URL.decode(issued.nonce)?.count == 32)
        #expect(try tickets.read(issued.ticket).nonce == issued.nonce)
        #expect(tickets.issue().nonce != issued.nonce)
    }

    /// Neither the ticket nor its nonce may ever be logged.
    @Test("A ticket does not print itself, whichever way it is asked to")
    func printing() throws {
        let issued = tickets.issue()
        let ticket = try tickets.read(issued.ticket)
        for text in printings(of: issued) + printings(of: ticket) + printings(of: [issued]) {
            #expect(text.contains("<redacted sign-in ticket>"))
            #expect(!text.contains(issued.nonce))
            #expect(!text.contains(issued.ticket))
        }
    }

    @Test("A ticket is good for ten minutes and no longer")
    func expiry() throws {
        let ticket = tickets.issue().ticket
        clock.advance(by: 599)
        _ = try tickets.read(ticket)
        clock.advance(by: 1)
        #expect(throws: SignInFailure.ticketExpired) { try tickets.read(ticket) }
    }

    @Test("A ticket changed in any part is refused")
    func changed() throws {
        let ticket = tickets.issue().ticket
        let parts = ticket.split(separator: ".").map(String.init)
        try #require(parts.count == 3)
        let other = tickets.issue().ticket.split(separator: ".").map(String.init)
        let later = String(try #require(Int64(parts[1])) + 1)

        for changed in [
            [other[0], parts[1], parts[2]], [parts[0], later, parts[2]], [parts[0], parts[1], other[2]],
            [parts[0], parts[1], parts[2] + "="], [parts[0], parts[1], ""], [parts[0], parts[1]],
            parts + ["x"], ["", "", ""], [""]
        ] {
            #expect(throws: SignInFailure.ticketNotOurs) { try tickets.read(changed.joined(separator: ".")) }
        }
        _ = try tickets.read(ticket)
    }

    @Test("A ticket from before the server restarted is refused")
    func restart() {
        let before = SignInTickets(now: { [clock] in clock.now })
        #expect(throws: SignInFailure.ticketNotOurs) { try tickets.read(before.issue().ticket) }
    }

    @Test("Handing out and reading tickets stores nothing")
    func storesNothing() async throws {
        for _ in 0..<1_000 { _ = try tickets.read(tickets.issue().ticket) }
        #expect(await tickets.rememberedCount == 0)
    }

    @Test("A ticket is used once")
    func once() async throws {
        let ticket = try tickets.read(tickets.issue().ticket)
        _ = try await tickets.use(ticket)
        await #expect(throws: SignInFailure.ticketUsed) { try await tickets.use(ticket) }
        // Another ticket is untouched by the first one's mark.
        _ = try await tickets.use(tickets.read(tickets.issue().ticket))
    }

    @Test("Of many uses at the same moment, one gets through")
    func race() async throws {
        for _ in 0..<20 {
            let ticket = try tickets.read(tickets.issue().ticket)
            let marks = await withTaskGroup { group in
                for _ in 0..<50 { group.addTask { try? await tickets.use(ticket) } }
                return await group.reduce(into: 0) { count, mark in count += mark == nil ? 0 : 1 }
            }
            #expect(marks == 1)
        }
    }

    @Test("A mark can be taken back, and only by the one who made it")
    func takeBack() async throws {
        let ticket = try tickets.read(tickets.issue().ticket)
        let first = try await tickets.use(ticket)
        await tickets.takeBack(first)
        _ = try await tickets.use(ticket)

        // Taking the first mark back again must not free the second use.
        await tickets.takeBack(first)
        await #expect(throws: SignInFailure.ticketUsed) { try await tickets.use(ticket) }
    }

    @Test("A used ticket is forgotten once it would have expired")
    func forgotten() async throws {
        _ = try await tickets.use(tickets.read(tickets.issue().ticket))
        clock.advance(by: 599)
        _ = try await tickets.use(tickets.read(tickets.issue().ticket))
        #expect(await tickets.rememberedCount == 2)
        clock.advance(by: 1)
        _ = try await tickets.use(tickets.read(tickets.issue().ticket))
        #expect(await tickets.rememberedCount == 2)
    }

    /// Fetching Apple's keys can take seconds, so a ticket can run out between
    /// being read and being used. By then an earlier copy's mark is forgotten.
    @Test("A ticket that runs out after it was read cannot be used")
    func expiresWhileWaiting() async throws {
        let ticket = try tickets.read(tickets.issue().ticket)
        _ = try await tickets.use(ticket)
        clock.advance(by: 600)
        await #expect(throws: SignInFailure.ticketExpired) { try await tickets.use(ticket) }
    }
}
