import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Mixed phone progression inbox", .serialized)
@MainActor
struct PhoneCorrectionInboxTests {
    @Test("A correction shares the workout queue and revision across push and poll arrival")
    func correctionSharesWorkoutQueueAndRevision() async throws {
        let workout = try phoneOutcomeFixture()
        let correction = try phoneCorrectionFixture()
        for pollFirst in [false, true] {
            let server = MixedInboxHTTPServer(items: [.outcome(workout), .correction(correction)])
            let client = server.client()
            let inbox = PhoneOutcomeInbox(clientProvider: { client })
            await inbox.handle(userInfo: phonePushPayload(eventID: workout.id), origin: .foreground)
            if pollFirst { await inbox.refresh() }
            await inbox.handle(userInfo: phonePushPayload(eventID: correction.id), origin: .foreground)
            if !pollFirst { await inbox.refresh() }
            #expect(inbox.banner?.id == workout.id)
            #expect(inbox.canonicalRevision == 2)
            inbox.dismissBanner(eventID: workout.id)
            #expect(inbox.banner?.id == correction.id)
            inbox.dismissBanner(eventID: correction.id)
            #expect(inbox.banner == nil)
        }
    }

    @Test("A deletion made in Hevy takes the workout's result out of the bell and stays itself")
    func reportedDeletionTakesTheResult() async throws {
        let deletion = try phoneCorrectionFixture(cause: .hevyDelete, sourceWorkoutID: "workout-1")
        let server = MixedInboxHTTPServer(items: [.outcome(try phoneOutcomeFixture()), .correction(deletion)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.refresh()
        #expect(inbox.notifications == [.correction(deletion)])
    }

    @Test("A sole correction opens on launch using the mixed item count")
    func correctionOnlyLaunch() async throws {
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.refresh(evaluateLaunchRule: true)
        #expect(inbox.unseenCount == 1)
        #expect(inbox.presentedDetail?.id == correction.id)
        #expect(inbox.canonicalRevision == 1)
    }

    @Test("A correction receipt exists on disk before POST and retries after reconstruction")
    func correctionReceiptPersistsBeforePostAndAcrossRestart() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = PhoneOutcomeReceiptPersistence(directory: directory)
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let identity = PhoneOutcomeConnectionIdentity(readScope: "correction-persistence", configurationVersion: 0)
        let inbox = PhoneOutcomeInbox(clientProvider: { client }, identityProvider: { identity }, receiptPersistence: persistence)
        await inbox.refresh(evaluateLaunchRule: true)
        await server.setFailsSeen(true)
        await server.holdNextSeen()
        let captured = inbox.presentationIdentity
        let render = Task { await inbox.didRenderCanonical(.init(item: .correction(correction), identity: captured)) }
        await server.waitForSeen()
        #expect(try persistence.load(scope: identity.readScope) == [correction.id])
        await server.releaseSeen()
        await render.value
        #expect(inbox.receiptSyncMessage != nil)
        await server.setFailsSeen(false)
        let restarted = PhoneOutcomeInbox(clientProvider: { client }, identityProvider: { identity },
            receiptPersistence: PhoneOutcomeReceiptPersistence(directory: directory))
        await restarted.refresh()
        #expect(await server.acknowledgedIDs() == [correction.id, correction.id])
        #expect(try persistence.load(scope: identity.readScope).isEmpty)
        #expect(restarted.receiptSyncMessage == nil && restarted.items.isEmpty)
        #expect(restarted.banner == nil && restarted.presentedDetail == nil)
    }

    @Test("A held correction fetch cannot publish into a replacement scope")
    func heldCorrectionFetchRejectsReplacementScope() async throws {
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await server.holdNextDetail()
        let fetch = Task { await inbox.handle(userInfo: phonePushPayload(eventID: correction.id), origin: .response) }
        await server.waitForDetail()
        inbox.configure(clientProvider: { client }, identityProvider: {
            .init(readScope: "replacement-correction", configurationVersion: 1)
        })
        await server.releaseDetail()
        await fetch.value
        #expect(inbox.banner == nil && inbox.presentedDetail == nil && inbox.items.isEmpty)
        #expect(inbox.canonicalRevision == 0)
        #expect(await server.acknowledgedIDs().isEmpty)
    }

    @Test("A held correction receipt cannot retire the replacement scope's same ID")
    func heldCorrectionReceiptPreservesBothScopes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = PhoneOutcomeReceiptPersistence(directory: directory)
        let correction = try phoneCorrectionFixture()
        let oldServer = MixedInboxHTTPServer(items: [.correction(correction)])
        let newServer = MixedInboxHTTPServer(items: [.correction(correction)])
        let oldClient = oldServer.client(), newClient = newServer.client()
        let oldIdentity = PhoneOutcomeConnectionIdentity(readScope: "old-correction", configurationVersion: 0)
        let newIdentity = PhoneOutcomeConnectionIdentity(readScope: "new-correction", configurationVersion: 1)
        let inbox = PhoneOutcomeInbox(clientProvider: { oldClient }, identityProvider: { oldIdentity }, receiptPersistence: persistence)
        await inbox.refresh(evaluateLaunchRule: true)
        await oldServer.holdNextSeen()
        let captured = inbox.presentationIdentity
        let old = Task { await inbox.didRenderCanonical(.init(item: .correction(correction), identity: captured)) }
        await oldServer.waitForSeen()
        inbox.configure(clientProvider: { newClient }, identityProvider: { newIdentity })
        await inbox.refresh(evaluateLaunchRule: true)
        await newServer.setFailsSeen(true)
        await inbox.didRenderCanonical(.init(item: .correction(correction), identity: inbox.presentationIdentity))
        await oldServer.releaseSeen()
        await old.value
        #expect(try persistence.load(scope: oldIdentity.readScope) == [correction.id])
        #expect(try persistence.load(scope: newIdentity.readScope) == [correction.id])
        #expect(inbox.receiptSyncMessage != nil)
    }

    @Test("A capped correction-only backlog refills the same mixed page after render")
    func correctionBacklogRefillsAfterRender() async throws {
        let corrections = try (0..<24).map {
            try phoneCorrectionFixture(id: phoneEventID(300 + $0), finalizedAt: Date(timeIntervalSince1970: Double(2_000 + $0)))
        }
        let server = MixedInboxHTTPServer(items: corrections.map(ProgressionInboxItem.correction))
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.refresh(evaluateLaunchRule: true)
        #expect(inbox.isShowingInbox && inbox.items.count == 20 && inbox.unseenCount == 24 && inbox.hasMore)
        inbox.openOldest()
        await inbox.didRenderCanonical(.init(item: .correction(corrections[0]), identity: inbox.presentationIdentity))
        #expect(inbox.items.count == 20 && inbox.unseenCount == 23 && inbox.hasMore)
        #expect(inbox.items.first?.id == corrections[1].id)
        #expect(await server.acknowledgedIDs() == [corrections[0].id])
    }

    @Test("A stable workout ID cannot become a correction or accept its wrong-kind seen reply")
    func wrongKindCannotReplaceOrRetireCanonicalWorkout() async throws {
        let workout = try phoneOutcomeFixture()
        let correction = try phoneCorrectionFixture(id: workout.id)
        let server = MixedInboxHTTPServer(items: [.outcome(workout)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.handle(userInfo: phonePushPayload(eventID: workout.id), origin: .foreground)
        await server.setItems([.correction(correction)])
        await inbox.refresh()
        #expect(inbox.banner == .canonical(workout))
        #expect(inbox.items == [.outcome(workout)] && inbox.canonicalRevision == 1)
        await inbox.didRenderCanonical(.init(outcome: workout, identity: inbox.presentationIdentity))
        #expect(inbox.receiptSyncMessage != nil)
        #expect(inbox.banner == .canonical(workout) && inbox.canonicalRevision == 1)
    }
}

actor MixedInboxHTTPServer {
    private var items: [ProgressionInboxItem]
    private var seenIDs: [String] = []
    private var seenSet: Set<String> = []
    private var failsSeen = false
    private var holdDetail = false
    private var holdSeen = false
    private var detailRelease: CheckedContinuation<Void, Never>?
    private var detailWaiter: CheckedContinuation<Void, Never>?
    private var seenRelease: CheckedContinuation<Void, Never>?
    private var seenWaiter: CheckedContinuation<Void, Never>?

    init(items: [ProgressionInboxItem]) { self.items = items }

    nonisolated func client() -> WorkoutOutcomeClient {
        .init(baseURL: URL(string: "https://mixed-inbox.invalid")!, readKey: "mixed-read",
              notificationWriteKey: "mixed-notification",
              transport: .init(send: { try await self.send($0) }))
    }

    func setFailsSeen(_ value: Bool) { failsSeen = value }
    func setItems(_ value: [ProgressionInboxItem]) { items = value }
    func acknowledgedIDs() -> [String] { seenIDs }
    func holdNextDetail() { holdDetail = true }
    func holdNextSeen() { holdSeen = true }
    func waitForDetail() async {
        if detailRelease == nil { await withCheckedContinuation { detailWaiter = $0 } }
    }
    func waitForSeen() async {
        if seenRelease == nil { await withCheckedContinuation { seenWaiter = $0 } }
    }
    func releaseDetail() { detailRelease?.resume(); detailRelease = nil }
    func releaseSeen() { seenRelease?.resume(); seenRelease = nil }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url!
        var status = 200
        let data: Data
        if url.lastPathComponent == "outcomes" {
            let unseen = items.filter { !seenSet.contains($0.id) && $0.seenAt == nil }
            data = try correctionPageData(Array(unseen.prefix(20)), unseenCount: unseen.count)
        } else {
            let seen = url.lastPathComponent == "seen"
            let id = seen ? url.deletingLastPathComponent().lastPathComponent : url.lastPathComponent
            let item = try #require(items.first(where: { $0.id == id }))
            if seen {
                seenIDs.append(id)
                let fails = failsSeen
                if holdSeen {
                    holdSeen = false
                    await withCheckedContinuation { continuation in
                        seenRelease = continuation; seenWaiter?.resume(); seenWaiter = nil
                    }
                }
                if fails { status = 503 }
                else { seenSet.insert(id) }
            } else if holdDetail {
                holdDetail = false
                await withCheckedContinuation { continuation in
                    detailRelease = continuation; detailWaiter?.resume(); detailWaiter = nil
                }
            }
            switch item {
            case .outcome(let outcome):
                data = try APIJSONCoding.encode(seen ? phoneOutcomeCopy(outcome, seenAt: outcome.finalizedAt.addingTimeInterval(10)) : outcome)
            case .correction(let correction):
                let value = seen ? CorrectionOutcomePayload(id: correction.id, cause: correction.cause,
                    sourceWorkoutID: correction.sourceWorkoutID, occurredAt: correction.occurredAt,
                    finalizedAt: correction.finalizedAt, skills: correction.skills, presentation: correction.presentation,
                    seenAt: correction.finalizedAt.addingTimeInterval(10)) : correction
                data = try APIJSONCoding.encode(value)
            case .decayDigest(let digest):
                let value = seen ? DecayDigestOutcomePayload(id: digest.id,
                    occurredAt: digest.occurredAt, finalizedAt: digest.finalizedAt, forecastAt: digest.forecastAt,
                    skills: digest.skills, presentation: digest.presentation,
                    seenAt: digest.finalizedAt.addingTimeInterval(10)) : digest
                data = try APIJSONCoding.encode(value)
            }
        }
        return (data, try #require(HTTPURLResponse(url: url, statusCode: status,
            httpVersion: "HTTP/2", headerFields: ["Content-Type": "application/json"])))
    }
}
