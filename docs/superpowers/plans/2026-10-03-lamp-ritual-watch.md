# Lamp Ritual (Watch) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a Watch player rub a lamp with the same ritual: choose a skill with the Digital Crown, hold to rub, and see the light and the skill ring fill. The iPhone performs the spend, so the app write key never leaves the phone.

**Architecture:** The Watch sends a typed, versioned relay request over the existing WatchConnectivity session to the iPhone. The iPhone's `PhoneLampSpendBook` handles it as an ordinary spend whose server request ID comes from the Watch's stable operation ID (`lamp-<operation uuid>`). A lost reply, a duplicate delivery or a restart on either device therefore resolves to the same server request, which the server replays rather than spending again. The Watch keeps its outstanding operation in `UserDefaults` until it is confirmed or proven unsent, and offers Check result for it.

**Tech stack:** Swift 6, SwiftUI for watchOS, WatchConnectivity, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-10-03-lamp-ritual-design.md` (approved 3 October 2026), decisions 2, 3, 8, 11 and 12, and the Watch section. The engineering reference is `design/concepts/items/2026-10-03-lamp-ritual/DEVELOPER-HANDOFF.md`, section 3.

**Prerequisite:** Tasks 1 to 5 of `docs/superpowers/plans/2026-10-03-lamp-ritual-phone.md` are merged on this branch. They provide `LampRitualBar`, `LampRitualCopy`, `LampRitualOrdering`, `LampHoldGate`, `LampRitualOutcome`, `LampRitualFailure` and the book's `lastOutcome` / `lastFailure`. Task 6 of that plan adds `SkillGridViewModel.lampRitualReview()`, which Task 5 here also uses.

## Before you start

Use the same worktree, branch, storage checks, shell variables (`W`, `S`, `DD`, `SPM`), project regeneration rule and commit rules as the iPhone plan's "Before you start" section.

The Watch unit tests run with this command:

```bash
cd $W && xcodebuild test -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'platform=watchOS Simulator,name=Apple Watch Ultra 3 (49mm)' -derivedDataPath $DD -clonedSourcePackagesDirPath $SPM -only-testing:IronroadWatchTests/<Suite>
```

If that simulator is not listed by `xcrun simctl list devices available`, pick any available Apple Watch Ultra.

## Global constraints

- The app write key stays on the iPhone. Never add `writeConfiguration`, a key or a server URL with write rights to anything sent to the Watch.
- The Watch rubs one lamp per hold. The iPhone rejects any relay request whose quantity is not 1.
- The Watch starts a rub only while the iPhone is reachable at that moment. It never queues a fresh rub for later.
- Once a request has been sent, a missing reply shows a pending state with Check result. It never shows "Your lamp is safe and hasn't been rubbed."
- One coordinator: phone and Watch spends both go through `PhoneLampSpendBook`. An unresolved spend on either device blocks new spends on both.
- Only one WatchConnectivity session delegate exists (`ConnectionSettings`). Do not add another.
- On the Watch, skills the lamp would level up come first, each group in `Skill.allCases` order (`LampRitualOrdering.watch`).
- The hold lasts one second (`LampHoldGate`), and the Digital Crown is frozen while holding.
- Copy is UK English, held in `LampRitualCopy`, and passes `DisplayCopyPolicy`.

## Review focus

1. **The same Watch operation delivered twice, before or after the first finishes.** Expect one stock deduction and one award, and a duplicate-confirmed reply. Pinned in Task 2 (`duplicateDelivery`, `concurrentDelivery`).
2. **The reply lost after the phone committed, then the Watch restarted.** Expect the reloaded Watch store to show pending and Check result to confirm the same spend. Pinned in Task 4 (`pendingSurvivesRestart`) and Task 2 (`lostReply`).
3. **A phone spend still unresolved when the Watch asks.** Expect the Watch to be told the phone is busy, with nothing sent to the server. Pinned in Task 2 (`busy`) and Task 4 (`busyClears`).
4. **The account changed while a Watch request was in flight.** Expect the late reply to be ignored on the Watch and a scope mismatch to be refused on the phone. Pinned in Task 2 (`scope`) and Task 4 (`lateReplyAfterAccountChange`).
5. **A garbled or empty reply from the phone.** Expect pending (unknown), never success and never "safe". Pinned in Task 1 (`malformedIsPending`).

---

### Task 1: Relay envelope (`LampRelayRequest`, `LampRelayReply`)

**Files:**
- Create: `Apps/Shared/Orchestration/LampRelay.swift`
- Test: `Tests/IronroadAppOrchestrationTests/LampRelayTests.swift`

**Interfaces:**
- Consumes: `LampSpendConstants.requestIDPrefix`, `LampSpendConstants.isValidRequestID(_:)`, `LampSpendResponse`, `LampGrade(itemID:)` and `ItemID(rawValue:)`.
- Produces:
  - `public struct LampRelayRequest: Codable, Sendable, Equatable`, with:
    - fields `operationID`, `readScope`, `itemID`, `skill` and `quantity`;
    - `serverRequestID: String` and `isValid(expectedScope:) -> Bool`;
    - `message: [String: Any]` and `static func decode(message:) -> LampRelayRequest?`.
  - `public enum LampRelayReply: Codable, Sendable, Equatable { notAccepted(String), pending, refused, confirmed(LampSpendResponse) }`, with `message: [String: Any]` and `static func decode(reply:) -> LampRelayReply`.

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private func request(scope: String = "scope-a", quantity: Int = 1, operationID: String = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2") -> LampRelayRequest {
    LampRelayRequest(operationID: operationID, readScope: scope, itemID: "lamp_lesser", skill: .quads, quantity: quantity)
}

@Suite("Lamp relay envelope")
struct LampRelayTests {
    @Test("The server request ID is derived from the Watch's stable operation")
    func serverID() {
        #expect(request().serverRequestID == "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2")
        #expect(LampSpendConstants.isValidRequestID(request().serverRequestID))
    }

    @Test("Only one lamp, a real lamp, a lowercase UUID and the current scope are valid")
    func validity() {
        #expect(request().isValid(expectedScope: "scope-a"))
        #expect(!request().isValid(expectedScope: "scope-b"))
        #expect(!request(quantity: 2).isValid(expectedScope: "scope-a"))
        #expect(!request(operationID: "8F2B41C0-7E9D-4A65-83BA-1E7C9D05F3A2").isValid(expectedScope: "scope-a"))
        #expect(!LampRelayRequest(operationID: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", readScope: "scope-a",
                                  itemID: "potion_bonus_xp", skill: .quads, quantity: 1).isValid(expectedScope: "scope-a"))
    }

    @Test("Requests and replies survive the WatchConnectivity dictionary")
    func roundTrip() {
        #expect(LampRelayRequest.decode(message: request().message) == request())
        let response = LampSpendResponse(requestID: request().serverRequestID, itemID: "lamp_lesser", skill: .quads,
            quantity: 1, xpByLamp: [412], levelBefore: 27, levelAfter: 28, bag: .empty, duplicate: false)
        for reply in [LampRelayReply.notAccepted("busy"), .pending, .refused, .confirmed(response)] {
            #expect(LampRelayReply.decode(reply: reply.message) == reply)
        }
    }

    @Test("A message with extra keys is not a lamp request")
    func strictMessage() {
        var message = request().message
        message["requestConnectionConfiguration"] = UUID().uuidString
        #expect(LampRelayRequest.decode(message: message) == nil)
    }

    @Test("A garbled or empty reply counts as unknown, never success")
    func malformedIsPending() {
        #expect(LampRelayReply.decode(reply: [:]) == .pending)
        #expect(LampRelayReply.decode(reply: [LampRelayReply.replyKey: Data("nonsense".utf8)]) == .pending)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRelayTests`
Expected: the build fails with "cannot find 'LampRelayRequest' in scope".

- [ ] **Step 3: Implement `LampRelay.swift`**

```swift
import Foundation
import IronroadCore

/// A Watch's request that the iPhone rub one lamp. The operation ID is made
/// once on the Watch and reused for every retry, and the server request ID
/// is derived from it, so a lost reply or a duplicate delivery resolves to
/// the same server request (which the server replays) instead of a new spend.
public struct LampRelayRequest: Codable, Sendable, Equatable {
    public static let messageKey = "lampSpendAction"
    public let operationID: String
    public let readScope: String
    public let itemID: String
    public let skill: Skill
    public let quantity: Int

    public init(operationID: String, readScope: String, itemID: String, skill: Skill, quantity: Int) {
        self.operationID = operationID
        self.readScope = readScope
        self.itemID = itemID
        self.skill = skill
        self.quantity = quantity
    }

    public var serverRequestID: String { LampSpendConstants.requestIDPrefix + operationID }

    public func isValid(expectedScope: String) -> Bool {
        readScope == expectedScope
            && quantity == 1
            && UUID(uuidString: operationID) != nil
            && operationID == operationID.lowercased()
            && LampGrade(itemID: ItemID(rawValue: itemID)) != nil
            && LampSpendConstants.isValidRequestID(serverRequestID)
    }

    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.messageKey: data]
    }

    public static func decode(message: [String: Any]) -> LampRelayRequest? {
        guard message.count == 1, let data = message[messageKey] as? Data else { return nil }
        return try? JSONDecoder().decode(LampRelayRequest.self, from: data)
    }
}

/// What the iPhone knows after handling a relay request. `notAccepted` is
/// sent only when nothing reached the server; anything uncertain is
/// `pending`, including a reply the Watch cannot read.
public enum LampRelayReply: Codable, Sendable, Equatable {
    public static let replyKey = "lampSpendReply"
    case notAccepted(String)
    case pending
    case refused
    case confirmed(LampSpendResponse)

    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.replyKey: data]
    }

    public static func decode(reply: [String: Any]) -> LampRelayReply {
        guard let data = reply[replyKey] as? Data, let decoded = try? JSONDecoder().decode(LampRelayReply.self, from: data) else {
            return .pending
        }
        return decoded
    }
}
```

- [ ] **Step 4: Run to verify the tests pass**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRelayTests`
Expected: 5 tests pass.

- [ ] **Step 5: Commit**

```bash
cd $W && git add Apps/Shared/Orchestration/LampRelay.swift Tests/IronroadAppOrchestrationTests/LampRelayTests.swift
git commit -m "Add the Watch-to-iPhone lamp relay envelope" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: The iPhone handles relay requests through the spend book

**Files:**
- Modify: `Apps/iOS/PhoneLampSpendBook.swift`
  - `spend` gains a `requestID` parameter with a default.
  - A private `storedResponse` is added.
  - `func relay(_:) async -> LampRelayReply` is added.
- Test: `AppsTests/iOS/PhoneLampRelayTests.swift`

**Interfaces:**
- Consumes: `LampRelayRequest` and `LampRelayReply` (Task 1), plus `LampRecoveryFixture` and `lampResponse(_:duplicate:)`, made internal in iPhone plan Task 4.
- Produces: `PhoneLampSpendBook.spend(grade:skill:quantity:requestID:) async -> Bool` (`@discardableResult`; true only when the spend was attempted), where `requestID` defaults to `LampSpendPendingRequests.newRequestID()`, and `PhoneLampSpendBook.relay(_ request: LampRelayRequest) async -> LampRelayReply`.

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// A server that, like the real one, replays a request ID it has already
/// applied before checking stock.
@MainActor
private final class FakeLampServer {
    var stock = 3
    var applied: [String: LampSpendResponse] = [:]
    var sends = 0
    var losesNextReply = false
    var refuses = false

    func send(_ request: LampSpendRequest) throws -> LampSpendResponse {
        sends += 1
        if refuses { throw LampSpendRefusal.insufficientHeld }
        if let earlier = applied[request.requestID] {
            return .init(requestID: earlier.requestID, itemID: earlier.itemID, skill: earlier.skill, quantity: earlier.quantity,
                         xpByLamp: earlier.xpByLamp, levelBefore: earlier.levelBefore, levelAfter: earlier.levelAfter,
                         bag: earlier.bag, duplicate: true)
        }
        stock -= request.quantity
        let response = lampResponse(request)
        applied[request.requestID] = response
        if losesNextReply { losesNextReply = false; throw SkillsAPIError.transport }
        return response
    }
}

@MainActor
@Suite("Lamp relay on iPhone", .serialized)
struct PhoneLampRelayTests {
    private func relayRequest(_ fixture: LampRecoveryFixture, operation: String = UUID().uuidString.lowercased()) -> LampRelayRequest {
        LampRelayRequest(operationID: operation, readScope: fixture.scope, itemID: "lamp_lesser", skill: .quads, quantity: 1)
    }

    @Test("A relayed rub spends once under the derived request ID")
    func confirms() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        let book = fixture.book { try server.send($0) }
        let request = relayRequest(fixture)
        guard case .confirmed(let response) = await book.relay(request) else { Issue.record("not confirmed"); return }
        #expect(response.requestID == request.serverRequestID)
        #expect(server.stock == 2)
    }

    @Test("Delivering the same operation again replays instead of spending")
    func duplicateDelivery() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        let book = fixture.book { try server.send($0) }
        let request = relayRequest(fixture)
        _ = await book.relay(request)
        guard case .confirmed(let again) = await book.relay(request) else { Issue.record("not confirmed"); return }
        #expect(again.duplicate)
        #expect(server.stock == 2)
    }

    @Test("A second delivery while the first is in flight does not send again")
    func concurrentDelivery() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        let gate = AsyncStream<Void>.makeStream()
        let book = fixture.book { request in
            for await _ in gate.stream { break }
            return try server.send(request)
        }
        let request = relayRequest(fixture)
        async let first = book.relay(request)
        await Task.yield()
        #expect(await book.relay(request) == .pending)
        gate.continuation.yield()
        guard case .confirmed = await first else { Issue.record("first not confirmed"); return }
        #expect(server.sends == 1)
    }

    @Test("A lost reply is pending; asking again confirms the same spend")
    func lostReply() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        server.losesNextReply = true
        let book = fixture.book { try server.send($0) }
        let request = relayRequest(fixture)
        #expect(await book.relay(request) == .pending)
        #expect(book.pendingRequest?.requestID == request.serverRequestID)
        guard case .confirmed = await book.relay(request) else { Issue.record("not confirmed"); return }
        #expect(server.stock == 2)
    }

    @Test("An unresolved phone spend makes the Watch wait, sending nothing")
    func busy() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        server.losesNextReply = true
        let book = fixture.book { try server.send($0) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        let sendsBefore = server.sends
        #expect(await book.relay(relayRequest(fixture)) == .notAccepted("busy"))
        #expect(server.sends == sendsBefore)
    }

    @Test("A request from another account or for two lamps is refused unsent")
    func scope() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        let book = fixture.book { try server.send($0) }
        let foreign = LampRelayRequest(operationID: UUID().uuidString.lowercased(), readScope: "other", itemID: "lamp_lesser", skill: .quads, quantity: 1)
        let two = LampRelayRequest(operationID: UUID().uuidString.lowercased(), readScope: fixture.scope, itemID: "lamp_lesser", skill: .quads, quantity: 2)
        #expect(await book.relay(foreign) == .notAccepted("connectionChanged"))
        #expect(await book.relay(two) == .notAccepted("connectionChanged"))
        #expect(server.sends == 0)
    }

    @Test("A proven refusal is relayed as refused")
    func refused() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        server.refuses = true
        let book = fixture.book { try server.send($0) }
        #expect(await book.relay(relayRequest(fixture)) == .refused)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run the iOS unit command (iPhone plan) with `-only-testing:IronroadTests/PhoneLampRelayTests`.
Expected: the build fails with "value of type 'PhoneLampSpendBook' has no member 'relay'".

- [ ] **Step 3: Implement in `PhoneLampSpendBook.swift`**

Change the `spend` signature and its request construction:

```swift
    @discardableResult
    func spend(grade: LampGrade, skill: Skill, quantity: Int,
               requestID: String = LampSpendPendingRequests.newRequestID()) async -> Bool {
        ...
        let request = LampSpendRequest(requestID: requestID, itemID: grade.itemID.rawValue, skill: skill, quantity: quantity)
```

Add `@Published private var storedResponse: LampSpendResponse?`. Clear it in `perform` with the others, and set it next to `storedOutcome = LampRitualOutcome(response: response)`.

Add the relay:

```swift
    /// A Watch's rub, spent here because the write key never leaves the
    /// iPhone. `notAccepted` only when nothing was sent; a retried operation
    /// resumes its own pending request; anyone else's pending request makes
    /// the Watch wait.
    func relay(_ request: LampRelayRequest) async -> LampRelayReply {
        synchronize()
        guard let identity, isCurrent, request.isValid(expectedScope: identity.scope),
              let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)) else { return .notAccepted("connectionChanged") }
        let requestID = request.serverRequestID
        if let pending = storedRequest {
            guard pending.requestID == requestID else { return .notAccepted("busy") }
            guard await retry() else { return .pending }
        } else {
            if storageBlocked { return .notAccepted("recoveryBlocked") }
            if isSpending { return .notAccepted("busy") }
            guard await spend(grade: grade, skill: request.skill, quantity: 1, requestID: requestID) else {
                return .notAccepted("busy")
            }
        }
        if let response = storedResponse, response.requestID == requestID { return .confirmed(response) }
        switch storedFailure {
        case .refused: return .refused
        case .writeKeyMissing: return .notAccepted("writeNotConfigured")
        case .recoveryBlocked where storedRequest?.requestID != requestID: return .notAccepted("recoveryBlocked")
        default: return .pending
        }
    }
```

- [ ] **Step 4: Run the relay, book and recovery suites**

Run the iOS unit command with `-only-testing:IronroadTests/PhoneLampRelayTests -only-testing:IronroadTests/PhoneLampRitualBookTests -only-testing:IronroadTests/PhoneLampSpendRecoveryTests`.
Expected: all pass. If `concurrentDelivery` hangs, the gate stream was never yielded. Check that `Task.yield()` let `first` reach the `for await` before the second relay, and add a second `await Task.yield()` if needed.

- [ ] **Step 5: Commit**

```bash
cd $W && git add Apps/iOS/PhoneLampSpendBook.swift AppsTests/iOS/PhoneLampRelayTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Spend Watch lamp requests through the iPhone's spend book" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Carry the relay over the existing WatchConnectivity session

**Files:**
- Modify: `Apps/Shared/ConnectionSettings.swift`.
  - Add an iOS-only `lampRelayHandler` property near `writeConfiguration` (around line 1068).
  - Add a new branch at the top of the iOS part of `session(_:didReceiveMessage:replyHandler:)` (line 1823), before the `equipmentDiscoveryAction` branch.
  - Add `relayLampSpend(_:)` and `LampRelayTransportError` in the watchOS extension (after line 1943).
- Modify: `Apps/iOS/PhoneRootScreen.swift`, to install the handler.

**Interfaces:**
- Consumes: `LampRelayRequest.decode(message:)`, `.message` and `LampRelayReply.decode(reply:)` (Task 1), and `PhoneLampSpendBook.relay(_:)` (Task 2).
- Produces:
  - iOS: `var lampRelayHandler: (@MainActor (LampRelayRequest) async -> LampRelayReply)?` on `ConnectionSettings`.
  - watchOS: `func relayLampSpend(_ request: LampRelayRequest) async throws -> LampRelayReply` on `ConnectionSettings`. It throws `LampRelayTransportError.phoneUnavailable` only when nothing was sent.

- [ ] **Step 1: Phone side**

Near `writeConfiguration`, inside `#if os(iOS)`:

```swift
    /// Installed by the phone shell. The handler lives with the spend book,
    /// not with this session delegate, so a Watch rub uses the same journal.
    var lampRelayHandler: (@MainActor (LampRelayRequest) async -> LampRelayReply)?
```

Insert this right after `let reply = WatchConfigurationReply(replyHandler)` (line 1824):

```swift
            if let lampRequest = LampRelayRequest.decode(message: message) {
                Task { @MainActor [weak self] in
                    guard let handler = self?.lampRelayHandler else {
                        reply.send(LampRelayReply.notAccepted("phoneNotReady").message)
                        return
                    }
                    reply.send(await handler(lampRequest).message)
                }
                return
            }
```

In `PhoneRootScreen.body`, on the outermost view, install the handler once:

```swift
        .task {
            settings.lampRelayHandler = { [weak lampSpends] request in
                await lampSpends?.relay(request) ?? .notAccepted("phoneNotReady")
            }
        }
```

- [ ] **Step 2: Watch side** (in the `#if os(watchOS)` extension)

```swift
enum LampRelayTransportError: Error, Equatable {
    /// The iPhone was unreachable before anything was sent.
    case phoneUnavailable
}

extension ConnectionSettings {
    /// Sends one rub to the iPhone. Throws only when nothing left the Watch;
    /// once sent, an error handler or an unreadable reply is `.pending`,
    /// because the iPhone may already have spent the lamp.
    func relayLampSpend(_ request: LampRelayRequest) async throws -> LampRelayReply {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable, configuration != nil else {
            throw LampRelayTransportError.phoneUnavailable
        }
        let message = request.message
        guard !message.isEmpty else { throw LampRelayTransportError.phoneUnavailable }
        return await withCheckedContinuation { continuation in
            session.sendMessage(message, replyHandler: { reply in
                continuation.resume(returning: LampRelayReply.decode(reply: reply))
            }, errorHandler: { _ in
                continuation.resume(returning: .pending)
            })
        }
    }
}
```

- [ ] **Step 3: Build both apps**

```bash
cd $W && xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination 'generic/platform=iOS Simulator' -derivedDataPath $DD -clonedSourcePackagesDirPath $SPM CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' -derivedDataPath $DD -clonedSourcePackagesDirPath $SPM CODE_SIGNING_ALLOWED=NO build
```

Expected: `** BUILD SUCCEEDED **` twice. The delegate itself has no unit test in this project (see the handoff's section 5). Its routing is covered by Task 1's strict `decode(message:)` tests and by Task 6's simulator check.

- [ ] **Step 4: Commit**

```bash
cd $W && git add Apps/Shared/ConnectionSettings.swift Apps/iOS/PhoneRootScreen.swift
git commit -m "Carry Watch lamp rubs to the iPhone over the existing session" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Watch store for one outstanding rub (`WatchLampRitualStore`)

**Files:**
- Create: `Apps/watchOS/WatchLampRitualStore.swift`
- Modify: `Apps/Shared/Orchestration/LampRitualCopy.swift`. Add `watchPhoneBusy` and include it in `staticCopy`.
- Modify: `Apps/watchOS/WatchWorkoutHub.swift`, near line 238. Create `let lampRitual: WatchLampRitualStore`.
- Test: `AppsTests/watchOS/WatchLampRitualStoreTests.swift`

**Interfaces:**
- Consumes: `LampRelayRequest`, `LampRelayReply`, `ConnectionSettings.relayLampSpend(_:)`, `LampRelayTransportError` and `ReadRequestIdentity.current(_:)`.
- Produces: `@MainActor final class WatchLampRitualStore: ObservableObject`, with:
  - `enum Status: Equatable { idle, sending, confirmed(LampSpendResponse), refused, phoneAway, pending, busy }`
  - `status` and `outstanding: LampRelayRequest?`
  - `init(settings:defaults:send:)`, where `send` is `@MainActor (LampRelayRequest) async throws -> LampRelayReply`
  - `rub(grade:skill:) async`, `checkResult() async` and `acknowledge()`
- Adds `LampRitualCopy.watchPhoneBusy = "Your iPhone is finishing another lamp. Try again in a moment."`.

- [ ] **Step 1: Add the copy line**

Add `public static let watchPhoneBusy = "Your iPhone is finishing another lamp. Try again in a moment."` to `LampRitualCopy`, and append it to `staticCopy`. Then run `./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRitualCopyTests` and expect it to pass.

- [ ] **Step 2: Write the failing tests**

```swift
import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
private func makeSettings() -> ConnectionSettings {
    let settings = ConnectionSettings.preview()
    settings.serverURLString = "https://lamp-watch-test.invalid"
    settings.readKey = "secret-read"
    return settings
}

private func response(for request: LampRelayRequest, duplicate: Bool = false) -> LampSpendResponse {
    .init(requestID: request.serverRequestID, itemID: request.itemID, skill: request.skill, quantity: 1,
          xpByLamp: [412], levelBefore: 27, levelAfter: 28, bag: .init(stacks: [], worn: [], coins: 0), duplicate: duplicate)
}

@MainActor
@Suite("Watch lamp ritual store", .serialized)
struct WatchLampRitualStoreTests {
    private let defaults = UserDefaults(suiteName: "lamp-ritual-\(UUID().uuidString)")!

    @Test("An unreachable iPhone before sending is phoneAway and keeps nothing")
    func phoneAway() async {
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in throw LampRelayTransportError.phoneUnavailable }
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.status == .phoneAway)
        #expect(store.outstanding == nil)
    }

    @Test("An unknown result survives a restart and Check result resends the same operation")
    func pendingSurvivesRestart() async {
        let settings = makeSettings()
        var sent: [LampRelayRequest] = []
        let first = WatchLampRitualStore(settings: settings, defaults: defaults) { sent.append($0); return .pending }
        await first.rub(grade: .lesser, skill: .quads)
        #expect(first.status == .pending)
        let reloaded = WatchLampRitualStore(settings: settings, defaults: defaults) { sent.append($0); return .confirmed(response(for: $0)) }
        #expect(reloaded.status == .pending)
        #expect(reloaded.outstanding == sent.first)
        await reloaded.checkResult()
        #expect(sent.count == 2)
        #expect(sent[0].operationID == sent[1].operationID)
        guard case .confirmed = reloaded.status else { Issue.record("not confirmed"); return }
        #expect(reloaded.outstanding == nil)
    }

    @Test("A new rub cannot start while an earlier one is unresolved")
    func blocksNewRub() async {
        var sends = 0
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in sends += 1; return .pending }
        await store.rub(grade: .lesser, skill: .quads)
        await store.rub(grade: .lesser, skill: .chest)
        #expect(sends == 1)
        #expect(store.status == .pending)
    }

    @Test("A busy iPhone clears the unsent operation")
    func busyClears() async {
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in .notAccepted("busy") }
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.status == .busy)
        #expect(store.outstanding == nil)
    }

    @Test("A sent rub that then cannot reach the iPhone stays pending on Check result")
    func checkWhileAway() async {
        var calls = 0
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in
            calls += 1
            if calls == 1 { return .pending }
            throw LampRelayTransportError.phoneUnavailable
        }
        await store.rub(grade: .lesser, skill: .quads)
        await store.checkResult()
        #expect(store.status == .pending)
        #expect(store.outstanding != nil)
    }

    @Test("A reply that arrives after an account change is ignored")
    func lateReplyAfterAccountChange() async {
        let settings = makeSettings()
        let store = WatchLampRitualStore(settings: settings, defaults: defaults) { request in
            settings.readKey = "another-account"
            return .confirmed(response(for: request))
        }
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.status == .idle)
    }
}
```

If `ConnectionSettings` on watchOS exposes `serverURLString` and `readKey` differently, read the watchOS branch of `ConnectionSettings`. Use whatever makes `configuration` non-nil, and change only the test helper.

- [ ] **Step 3: Run to verify failure**

Run the Watch unit command with `-only-testing:IronroadWatchTests/WatchLampRitualStoreTests`.
Expected: the build fails with "cannot find 'WatchLampRitualStore' in scope".

- [ ] **Step 4: Implement `WatchLampRitualStore.swift`**

```swift
import Foundation
import IronroadCore
import SwiftUI

/// The Watch's one outstanding lamp rub. It is saved before sending and
/// cleared only when the iPhone confirms it, refuses it, or proves it never
/// reached the server, so a restart or a lost reply leaves Check result and
/// never a second, different spend.
@MainActor
final class WatchLampRitualStore: ObservableObject {
    enum Status: Equatable { case idle, sending, confirmed(LampSpendResponse), refused, phoneAway, pending, busy }
    typealias Send = @MainActor (LampRelayRequest) async throws -> LampRelayReply

    @Published private(set) var status: Status = .idle
    @Published private(set) var outstanding: LampRelayRequest?
    private let settings: ConnectionSettings
    private let defaults: UserDefaults
    private let send: Send
    private static let key = "ironroad.lampRelay.outstanding.v1"

    init(settings: ConnectionSettings, defaults: UserDefaults = .standard, send: Send? = nil) {
        self.settings = settings
        self.defaults = defaults
        self.send = send ?? { [weak settings] request in
            guard let settings else { throw LampRelayTransportError.phoneUnavailable }
            return try await settings.relayLampSpend(request)
        }
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(LampRelayRequest.self, from: data),
           saved.readScope == ReadRequestIdentity.current(settings).scope {
            outstanding = saved
            status = .pending
        }
    }

    func rub(grade: LampGrade, skill: Skill) async {
        guard outstanding == nil else { status = .pending; return }
        guard status != .sending else { return }
        let request = LampRelayRequest(operationID: UUID().uuidString.lowercased(),
                                       readScope: ReadRequestIdentity.current(settings).scope,
                                       itemID: grade.itemID.rawValue, skill: skill, quantity: 1)
        save(request)
        await deliver(request, isRetry: false)
    }

    func checkResult() async {
        guard let request = outstanding, status != .sending else { return }
        await deliver(request, isRetry: true)
    }

    /// After the result has been shown, the screen returns to choosing.
    func acknowledge() {
        guard outstanding == nil else { return }
        status = .idle
    }

    private func deliver(_ request: LampRelayRequest, isRetry: Bool) async {
        let identity = ReadRequestIdentity.current(settings)
        status = .sending
        let reply: LampRelayReply
        do {
            reply = try await send(request)
        } catch LampRelayTransportError.phoneUnavailable {
            if isRetry { status = .pending } else { save(nil); status = .phoneAway }
            return
        } catch {
            status = .pending
            return
        }
        guard identity == ReadRequestIdentity.current(settings) else { status = .idle; return }
        switch reply {
        case .confirmed(let response) where response.requestID == request.serverRequestID:
            save(nil)
            status = .confirmed(response)
        case .confirmed, .pending:
            status = .pending
        case .refused:
            save(nil)
            status = .refused
        case .notAccepted:
            save(nil)
            status = .busy
        }
    }

    private func save(_ request: LampRelayRequest?) {
        outstanding = request
        if let request, let data = try? JSONEncoder().encode(request) {
            defaults.set(data, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}
```

In `WatchWorkoutHub.swift`, add `let lampRitual: WatchLampRitualStore`. Initialise it with `WatchLampRitualStore(settings: settings)` next to `self.bag = …` at line 238. Then add the DEBUG review fake:

```swift
        #if DEBUG
        if CommandLine.arguments.contains("--watch-lamp-ritual-review") {
            self.lampRitual = WatchLampRitualStore(settings: settings, defaults: UserDefaults(suiteName: "lamp-ritual-review")!) { request in
                try await Task.sleep(for: .milliseconds(500))
                return .confirmed(LampSpendResponse(requestID: request.serverRequestID, itemID: request.itemID, skill: request.skill,
                    quantity: 1, xpByLamp: [412], levelBefore: 27, levelAfter: request.skill == .quads ? 28 : 27,
                    bag: .init(stacks: [], worn: [], coins: 0), duplicate: false))
            }
        } else {
            self.lampRitual = WatchLampRitualStore(settings: settings)
        }
        #else
        self.lampRitual = WatchLampRitualStore(settings: settings)
        #endif
```

- [ ] **Step 5: Run the store tests**

Run the Watch unit command with `-only-testing:IronroadWatchTests/WatchLampRitualStoreTests`.
Expected: 6 tests pass.

- [ ] **Step 6: Commit**

```bash
cd $W && git add Apps/watchOS/WatchLampRitualStore.swift Apps/watchOS/WatchWorkoutHub.swift Apps/Shared/Orchestration/LampRitualCopy.swift AppsTests/watchOS/WatchLampRitualStoreTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Keep the Watch's outstanding lamp rub until the iPhone settles it" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: Watch ritual screens and the inventory entry point

**Files:**
- Create: `Apps/watchOS/WatchLampRitualScreen.swift`, covering W1 choose, W2 hold, W3 ring reward and W4 phone away, plus the pending, busy and refused states.
- Modify: `Apps/watchOS/WatchEquipmentScreens.swift`. In `WatchInventoryScreen`, add a lamp tap at lines 182–187 and a `navigationDestination`, and add a `lampRitual` parameter.
- Modify: `Apps/watchOS/IronroadWatchApp.swift:123-125`, to pass `workouts.lampRitual`, and the preview call site at `Apps/watchOS/WatchSkillGridScreen.swift:1798`.
- Modify, DEBUG review: in the Watch app's skills-model creation, use `SkillGridViewModel.lampRitualReview()` when `--watch-lamp-ritual-review` is present. Find where `viewModel` is created in `IronroadWatchApp.swift`.

**Interfaces:**
- Consumes:
  - `WatchLampRitualStore` (Task 4) and `LampRitualOrdering.watch`.
  - `LampRitualBar.preview`, `LampRitualCopy`, `LampHoldGate` and `LampSpendPresentation.options` / `levelsAreLive`.
  - `WatchBagReadModel.quantity(for:)`, `SkillGridViewModel` and `SkillIcon`.
  - `WKInterfaceDevice.current().play(_:)` for haptics.
- Produces `WatchLampRitualScreen(grade:skills:bag:store:refresh:)`, with the accessibility identifiers `watch.lamp`, `watch.lamp.card`, `watch.lamp.hold`, `watch.lamp.reward`, `watch.lamp.phone-away`, `watch.lamp.check-result` and `watch.lamp.try-again`.

- [ ] **Step 1: Write the screen**

```swift
import IronroadCore
import SwiftUI
import WatchKit

struct WatchLampRitualScreen: View {
    let grade: LampGrade
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var bag: WatchBagReadModel
    @ObservedObject var store: WatchLampRitualStore
    let refresh: () async -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var crown = 0.0
    @State private var gate = LampHoldGate()
    @State private var holding = false
    @State private var levelsNeededSince = Date()

    private var totals: [Skill: Double] { Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.totalXP) }) }
    private var ordered: [LampSpendPresentation.SkillOption] {
        guard LampSpendPresentation.levelsAreLive(lastReadStartedAt: skills.lastSuccessfulReadStartedAt, neededSince: levelsNeededSince) else { return [] }
        return LampRitualOrdering.watch(LampSpendPresentation.options(grade: grade, quantity: 1, totalXPBySkill: totals))
    }
    private var held: Int? { bag.quantity(for: grade.itemID) }
    private var index: Int { min(max(0, Int(crown.rounded())), max(0, ordered.count - 1)) }

    var body: some View {
        Group {
            switch store.status {
            case .idle, .sending: chooser
            case .confirmed(let response): reward(response)
            case .phoneAway: message(LampRitualCopy.watchPhoneAway, detail: LampRitualCopy.watchPhoneAwayDetail,
                                     button: LampRitualCopy.tryAgain, id: "watch.lamp.phone-away") { store.acknowledgeAway() }
            case .pending: message(LampRitualCopy.unconfirmed, detail: nil, button: LampRitualCopy.checkResult,
                                   id: "watch.lamp.check-result") { Task { await store.checkResult() } }
            case .busy: message(LampRitualCopy.watchPhoneBusy, detail: nil, button: LampRitualCopy.tryAgain,
                                id: "watch.lamp.try-again") { store.acknowledgeAway() }
            case .refused: message(LampSpendPresentation.failureNotApplied, detail: nil, button: LampRitualCopy.tryAgain,
                                   id: "watch.lamp.try-again") { store.acknowledgeAway() }
            }
        }
        .navigationTitle("\(LampSpendPresentation.lampName(grade)) ×\(held.map(String.init) ?? "–")")
        .accessibilityIdentifier("watch.lamp")
        .task { levelsNeededSince = Date(); await skills.refresh() }
    }

    @ViewBuilder private var chooser: some View {
        if ordered.isEmpty {
            ProgressView(LampSpendPresentation.levelsLoading)
        } else {
            let option = ordered[index]
            VStack(spacing: 6) {
                ItemArtwork(itemID: grade.itemID, fit: .slot).frame(width: 80, height: 50)
                    .rotationEffect(.degrees(holding ? -7 : 0))
                    .shadow(color: IronroadStyle.figure.opacity(holding ? 0.9 : 0.3), radius: holding ? 12 : 6)
                card(option)
                Text(String(repeating: "· ", count: min(7, ordered.count))).font(.system(size: 8)).foregroundStyle(IronroadStyle.muted)
                holdButton(option)
            }
            .focusable(!holding)
            .digitalCrownRotation($crown, from: 0, through: Double(ordered.count - 1), by: 1, sensitivity: .low, isContinuous: false)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: crown = min(Double(ordered.count - 1), crown + 1)
                case .decrement: crown = max(0, crown - 1)
                @unknown default: break
                }
            }
        }
    }

    private func card(_ option: LampSpendPresentation.SkillOption) -> some View {
        HStack(spacing: 8) {
            SkillIcon(skill: option.skill).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(option.skill.displayName) \(option.level.map(String.init) ?? "–")").font(IronroadStyle.gameFont(size: 15))
                Text(option.preview.map(LampRitualCopy.watchCardDetail) ?? option.detail).font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.figure)
                LampRitualWatchBar(bar: LampRitualBar.preview(totalXP: totals[option.skill] ?? 0, outcome: option.preview))
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).stroke(IronroadStyle.figure))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("watch.lamp.card")
    }

    private func holdButton(_ option: LampSpendPresentation.SkillOption) -> some View {
        TimelineView(.animation(paused: !holding)) { context in
            let progress = gate.progress(at: ProcessInfo.processInfo.systemUptime)
            Text(holding || store.status == .sending ? LampRitualCopy.rubbing : LampRitualCopy.holdToRub)
                .font(IronroadStyle.gameFont(size: 15)).frame(maxWidth: .infinity, minHeight: 36)
                .background(GeometryReader { proxy in
                    Capsule().fill(Color(white: 0.17))
                    Capsule().fill(IronroadStyle.figure).frame(width: proxy.size.width * progress)
                })
                .clipShape(Capsule())
                .onChange(of: context.date) { _, _ in
                    if gate.shouldSubmit(at: ProcessInfo.processInfo.systemUptime) { submit(option) }
                }
        }
        .disabled(!option.isAvailable || store.status == .sending)
        .onLongPressGesture(minimumDuration: LampHoldGate.duration, maximumDistance: 20, perform: {
            if gate.confirm() { submit(option) }
        }, onPressingChanged: { pressing in
            holding = pressing
            if pressing { gate.begin(at: ProcessInfo.processInfo.systemUptime); WKInterfaceDevice.current().play(.start) }
            else { gate.cancel() }
        })
        .accessibilityElement()
        .accessibilityLabel(LampRitualCopy.holdToRub)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: LampRitualCopy.accessibleRub) { if gate.confirm() { submit(option) } }
        .accessibilityIdentifier("watch.lamp.hold")
    }

    private func submit(_ option: LampSpendPresentation.SkillOption) {
        holding = false
        Task {
            await store.rub(grade: grade, skill: option.skill)
            gate.reset()
            if case .confirmed = store.status { WKInterfaceDevice.current().play(.success) }
            levelsNeededSince = Date()
            await refresh()
            await skills.refresh()
        }
    }

    private func reward(_ response: LampSpendResponse) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color(white: 0.15), lineWidth: 8)
                Circle().trim(from: 0, to: reduceMotion ? 1 : 1).stroke(IronroadStyle.figure, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                SkillIcon(skill: response.skill).frame(width: 40, height: 40)
            }
            .frame(width: 96, height: 96)
            Text(LampRitualCopy.gain(response.xp)).font(IronroadStyle.gameFont(size: 24))
            Text(LampRitualCopy.watchReached(skill: response.skill, xp: response.xp, levelBefore: response.levelBefore,
                                             levelAfter: response.levelAfter)).font(.system(size: 11)).foregroundStyle(IronroadStyle.muted)
            if response.duplicate { Text(LampRitualCopy.earlierRubConfirmed).font(.system(size: 10)) }
            if LampRitualFlow.offersRubAnother(left: held), let held {
                Button(LampRitualCopy.rubAnother(left: held)) { store.acknowledge() }.accessibilityIdentifier("watch.lamp.rub-another")
            }
        }
        .background(RadialGradient(colors: [Color(red: 1, green: 0.96, blue: 0.84).opacity(0.5), .clear], center: .center, startRadius: 0, endRadius: 140))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch.lamp.reward")
    }

    private func message(_ text: String, detail: String?, button: String, id: String, action: @escaping () -> Void) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "iphone").font(.system(size: 36)).foregroundStyle(IronroadStyle.phoneBronze)
                Text(text).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center)
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(IronroadStyle.muted).multilineTextAlignment(.center) }
                Button(button, action: action).accessibilityIdentifier(id)
            }
        }
    }
}

private struct LampRitualWatchBar: View {
    let bar: LampRitualBar
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(IronroadStyle.phoneBevelDark)
                Capsule().fill(Color(red: 0.43, green: 0.54, blue: 0.23)).frame(width: width * bar.current)
                if bar.gain > 0 {
                    Capsule().fill(IronroadStyle.figure).frame(width: 3, height: 8)
                        .shadow(color: IronroadStyle.figure, radius: 3)
                        .offset(x: min(width - 3, width * (bar.current + bar.gain) - 1.5))
                }
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}
```

`store.acknowledgeAway()` is used above. Add it to `WatchLampRitualStore` with a test in `WatchLampRitualStoreTests`. It returns `.phoneAway`, `.busy` and `.refused` to `.idle`, and leaves `.pending` alone.

```swift
    func acknowledgeAway() {
        guard outstanding == nil else { return }
        if status == .phoneAway || status == .busy || status == .refused { status = .idle }
    }
```

```swift
    @Test("Dismissing a known failure returns to choosing, but never hides a pending rub")
    func acknowledgeAway() async {
        let away = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in throw LampRelayTransportError.phoneUnavailable }
        await away.rub(grade: .lesser, skill: .quads)
        away.acknowledgeAway()
        #expect(away.status == .idle)
        let pending = WatchLampRitualStore(settings: makeSettings(), defaults: UserDefaults(suiteName: UUID().uuidString)!) { _ in .pending }
        await pending.rub(grade: .lesser, skill: .quads)
        pending.acknowledgeAway()
        #expect(pending.status == .pending)
    }
```

The reward ring's `trim` shows the filled ring once confirmed. Without a reliable fresh total-XP figure, it does not animate a partial level span, because the response has no total-XP field. This is the handoff's section 5 rule: never infer progress from a stale preview.

- [ ] **Step 2: Wire the inventory**

In `WatchInventoryScreen`:
- add `@ObservedObject var lampRitual: WatchLampRitualStore` and `@State private var rubbingLamp: LampGrade?`;
- in the tap handler at lines 182–187, before `selectedItem = item?.id`, add:

```swift
                    if let id = arrangement.slots[index], let itemID = BagInventoryProjection.stackItemID(fromBagID: id),
                       let grade = LampGrade(itemID: itemID) {
                        rubbingLamp = grade
                        return
                    }
```

Use the screen's actual slot-ID lookup. The code map shows `stackQuantity(forBagID:)` using `BagInventoryProjection.stackItemID(fromBagID:)`. Read lines 100–190 for the variable that holds the slot's ID, and use it.

- next to the existing `.navigationDestination(item: $selectedItem)`, add:

```swift
        .navigationDestination(item: $rubbingLamp) { grade in
            WatchLampRitualScreen(grade: grade, skills: skills, bag: bag, store: lampRitual, refresh: refresh)
        }
```

Pass `lampRitual: workouts.lampRitual` at `IronroadWatchApp.swift:124`. At the preview call site in `WatchSkillGridScreen.swift:1798`, pass `WatchLampRitualStore(settings: .preview(), defaults: UserDefaults(suiteName: "preview")!) { _ in .pending }`.

- [ ] **Step 3: Build and run the Watch tests**

Run the Watch build from Task 3 Step 3, then the Watch unit command with `-only-testing:IronroadWatchTests/WatchLampRitualStoreTests -only-testing:IronroadWatchTests/WatchBagArtTests -only-testing:IronroadWatchTests/WatchEquipmentReadTests`.
Expected: `** BUILD SUCCEEDED **`, and all tests pass.

- [ ] **Step 4: Commit**

```bash
cd $W && git add Apps/watchOS Apps/Shared AppsTests/watchOS Ironroad.xcodeproj/project.pbxproj
git commit -m "Add the Watch lamp ritual: crown, hold, ring and phone-away states" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Simulator verification across both devices, release note and push

**Files:**
- Modify: `Apps/Shared/releases.json`
- Create: `design/reviews/<London date>-lamp-ritual-watch-native/README.md`, plus PNG captures.

- [ ] **Step 1: Release note**

Add to today's London-dated entry:

`"Rub lamps from your Apple Watch while your iPhone is nearby."`

It must be 100 characters or fewer.

- [ ] **Step 2: Watch review captures**

Boot an Apple Watch Ultra simulator. Launch the Watch app with `--watch-master-proof inventory --watch-lamp-ritual-review`. The inventory proof seeds a Lesser Lamp stack (`WatchMasterProof.swift:58-69`). Tap the lamp and capture W1. Turn the crown and check the order: level-ups come first. Hold, then capture the reward. Save each with `xcrun simctl io <watch-udid> screenshot <path>`.

To see W4, launch without `--watch-lamp-ritual-review` and with no paired phone. The real relay then throws `phoneUnavailable` before sending. Capture it. Record each capture in the README.

- [ ] **Step 3: Paired relay check**

If a paired iPhone and Watch simulator pair is available (`xcrun simctl list pairs`), run both apps with the same review server configuration and rub from the Watch. Confirm in the iPhone app that the lamp count fell by one. Then rub again with the same operation by killing the Watch app mid-send and choosing Check result, and confirm the count did not fall twice. If no pair is available, say so in the report. Do not claim this check.

- [ ] **Step 4: All gates**

```bash
cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch
python3 tools/art/validate_art.py
git diff --check origin/master...HEAD
```

Then run the iOS unit command and the Watch unit command without `-only-testing`, and the iOS UI tests for `IronroadLampRitualTests`.
Expected: everything passes, except failures you prove also occur on unmodified `origin/master`. Record that proof.

- [ ] **Step 5: Commit, update the roadmap note, push**

```bash
cd $W && git add Apps/Shared/releases.json design/reviews
git commit -m "Record the Watch lamp ritual release note and captures" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
python3 tools/roadmap/claim.py it-lamp-ritual "iPhone and Watch lamp ritual built; simulator-verified; device acceptance pending"
git add docs/roadmap && git commit -m "Roadmap: it-lamp-ritual built on both devices" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
git push
```

Do not run `--release`, `push_roadmap_to_master.sh`, `gh pr ready` or `gh pr merge`.

- [ ] **Step 6: Report**

Report:
- the files changed;
- the gate outputs;
- the capture paths;
- whether the paired relay check ran;
- internal and SSD free space before and after;
- any deviation from this plan.

State plainly that physical iPhone and Watch Ultra acceptance has not been done.
