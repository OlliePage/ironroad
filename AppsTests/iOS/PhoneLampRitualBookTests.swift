import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
private final class Counter { var value = 0 }

@MainActor
@Suite("Lamp ritual book", .serialized)
struct PhoneLampRitualBookTests {
    @Test("A confirmed spend publishes the server's outcome")
    func outcome() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { request in lampResponse(request) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 2)
        let outcome = try #require(book.lastOutcome)
        #expect(outcome.xp == 24)
        #expect(outcome.skill == .chest)
        #expect(book.lastFailure == nil)
        #expect(book.pendingRequest == nil)
    }

    @Test("A proven refusal is .refused and settles the request")
    func refusal() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { _ in throw LampSpendRefusal.insufficientHeld }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.lastFailure == .refused)
        #expect(book.lastOutcome == nil)
        #expect(book.pendingRequest == nil)
    }

    @Test("An unknown result is .unconfirmed and keeps the request for Check result")
    func unknown() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { _ in throw SkillsAPIError.transport }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.lastFailure == .unconfirmed)
        #expect(book.pendingRequest != nil)
    }

    @Test("A missing write key sends nothing")
    func writeKey() async throws {
        let fixture = try LampRecoveryFixture()
        fixture.settings.appWriteKey = ""
        let sent = Counter()
        let book = fixture.book { request in sent.value += 1; return lampResponse(request) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(sent.value == 0)
        #expect(book.lastFailure == .writeKeyMissing)
    }

    @Test("A new spend clears the previous outcome before sending")
    func clears() async throws {
        let fixture = try LampRecoveryFixture()
        let calls = Counter()
        let book = fixture.book { request in
            calls.value += 1
            if calls.value == 2 { throw SkillsAPIError.transport }
            return lampResponse(request)
        }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.lastOutcome != nil)
        await book.spend(grade: .lesser, skill: .back, quantity: 1)
        #expect(book.lastOutcome == nil)
        #expect(book.lastFailure == .unconfirmed)
    }

    @Test("A spend that fails before sending clears the previous outcome")
    func staleOutcome() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { request in lampResponse(request) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.lastOutcome != nil)
        fixture.settings.appWriteKey = ""
        await book.spend(grade: .lesser, skill: .back, quantity: 1)
        #expect(book.lastOutcome == nil)
        #expect(book.lastFailure == .writeKeyMissing)
    }

    @Test("Retrying a lost reply without the write key demands Check result")
    func retryNeedsKey() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { _ in throw SkillsAPIError.transport }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        fixture.settings.appWriteKey = ""
        let attempted = await book.retry()
        #expect(attempted)
        #expect(book.pendingRequest != nil)
        #expect(book.lastFailure == .checkNeedsWriteKey)
        #expect(book.lastFailure?.needsCheckResult == true)
    }

    @Test("spend returns whether it attempted, and a refused call leaves the failure alone")
    func attempted() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { _ in throw SkillsAPIError.transport }
        let first = await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(first)
        #expect(book.lastFailure == .unconfirmed)
        let second = await book.spend(grade: .lesser, skill: .back, quantity: 1)
        #expect(!second)
        #expect(book.lastFailure == .unconfirmed)
        let ok = try LampRecoveryFixture()
        let good = ok.book { request in lampResponse(request) }
        let done = await good.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(done)
    }

    @Test("A storage failure after a success clears the old outcome")
    func storageBlocked() async throws {
        let fixture = try LampRecoveryFixture()
        let flag = FailFlag()
        let storage = LampSpendIntentStorage(directory: fixture.directory, write: { data, url in
            if MainActor.assumeIsolated({ flag.fail }) { throw SkillsAPIError.transport }
            try data.write(to: url)
        })
        let book = fixture.book(storage: storage) { request in lampResponse(request) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.lastOutcome != nil)
        flag.fail = true
        await book.spend(grade: .lesser, skill: .back, quantity: 1)
        #expect(book.lastOutcome == nil)
        #expect(book.lastFailure == .recoveryBlocked)
    }

    @Test("A scope change clears the stored outcome, not just hides it")
    func scopeChange() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { request in lampResponse(request) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.lastOutcome != nil)
        let original = fixture.settings.readKey
        fixture.settings.readKey = "another-read-key"
        book.reload()
        #expect(book.lastOutcome == nil)
        #expect(book.lastFailure == nil)
        fixture.settings.readKey = original
        book.reload()
        #expect(book.lastOutcome == nil)
        #expect(book.lastFailure == nil)
    }
}

@MainActor
private final class FailFlag { var fail = false }
