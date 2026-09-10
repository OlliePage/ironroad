import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Current Stats receipt acceptance", .serialized)
@MainActor
struct PhoneOutcomeProgressionInboxTests {
    @Test("Banner acknowledgement preserves the first forge, but completed receipts do not replay")
    func forgeLifecycle() async throws {
        let outcome = try phoneOutcomeFixture(kinetics: Kinetics.forge(xp: 497.562, bankedUnits: 0))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0), outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        #expect(inbox.pendingForgeIDs.contains(outcome.id))
        await inbox.didRenderCanonical(.init(outcome: outcome, identity: inbox.presentationIdentity))
        inbox.selectBanner()
        #expect(inbox.presentedDetail?.item?.seenAt != nil)
        #expect(inbox.pendingForgeIDs.contains(outcome.id))
        inbox.finishForge(outcome.id, identity: inbox.presentationIdentity)
        #expect(!inbox.pendingForgeIDs.contains(outcome.id))
        await inbox.refresh()
        #expect(!inbox.pendingForgeIDs.contains(outcome.id))
    }

    @Test("An earlier held legacy list cannot downgrade a newer direct schema-two receipt")
    func heldLegacyListCannotReplaceCurrentSchema() async throws {
        let upgraded = try phoneProgressionOutcomeFixture()
        let legacy = try phoneOutcomeFixture(id: upgraded.id)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([legacy], unseenCount: 1),
                                     outcomes: [upgraded.id: upgraded])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await api.holdNextList()
        let old = Task { await inbox.refresh() }
        await api.waitForListRequest()
        await inbox.handle(userInfo: phonePushPayload(eventID: upgraded.id), origin: .response)
        await api.releaseList()
        await old.value
        #expect(inbox.presentedDetail == .canonical(upgraded))
        #expect(inbox.outcomes == [upgraded])
        #expect(inbox.canonicalRevision == 1)
    }

    @Test("An older held seen reply confirms the stable ID without downgrading newer Stats")
    func heldLegacyReceiptCannotReplaceCurrentSchema() async throws {
        let upgraded = try phoneProgressionOutcomeFixture()
        let legacy = try phoneOutcomeFixture(id: upgraded.id)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [legacy.id: legacy])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: legacy.id), origin: .foreground)
        await api.holdNextSeen()
        let old = Task { await inbox.didRenderCanonical(.init(outcome: legacy, identity: inbox.presentationIdentity)) }
        await api.waitForSeenRequest()
        await api.setOutcome(upgraded)
        await inbox.handle(userInfo: phonePushPayload(eventID: upgraded.id), origin: .response)
        await api.releaseSeen()
        await old.value
        #expect(inbox.presentedDetail == .canonical(upgraded))
        #expect(inbox.canonicalRevision == 2)
        #expect(inbox.receiptSyncMessage == nil)
    }

    @Test("Same-ID progression upgrades replace visible banner and detail and refresh Stats once")
    func visibleCanonicalUpgradeRefreshesOnce() async throws {
        for origin in [PhoneOutcomeDeliveryOrigin.foreground, .response] {
            let upgraded = try phoneProgressionOutcomeFixture()
            let legacy = try phoneOutcomeFixture(id: upgraded.id)
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                         outcomes: [legacy.id: legacy])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            await inbox.handle(userInfo: phonePushPayload(eventID: legacy.id), origin: origin)
            #expect(inbox.canonicalRevision == 1)
            await api.setUnseen(try phoneOutcomeList([upgraded], unseenCount: 1))
            await inbox.refresh()
            if origin == .foreground { #expect(inbox.banner == .canonical(upgraded)) }
            else { #expect(inbox.presentedDetail == .canonical(upgraded)) }
            #expect(inbox.canonicalRevision == 2)
            await inbox.refresh()
            #expect(inbox.canonicalRevision == 2)
        }
    }

    @Test("Queued canonical upgrades keep current content and sort with the other waiting result")
    func queuedCanonicalUpgradeKeepsOrderAndDoesNotDuplicate() async throws {
        let active = try phoneOutcomeFixture()
        let upgraded = try phoneProgressionOutcomeFixture()
        let legacy = try phoneOutcomeFixture(id: upgraded.id, finalizedAt: Date(timeIntervalSince1970: 200))
        let middle = try phoneOutcomeFixture(id: phoneEventID(92), finalizedAt: Date(timeIntervalSince1970: 500))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomes: [active.id: active, legacy.id: legacy, middle.id: middle])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        for outcome in [active, legacy, middle] {
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        }
        await api.setUnseen(try phoneOutcomeList([upgraded], unseenCount: 1))
        await inbox.refresh()
        #expect(inbox.banner == .canonical(active))
        inbox.dismissBanner(eventID: active.id)
        #expect(inbox.banner == .canonical(middle))
        inbox.dismissBanner(eventID: middle.id)
        #expect(inbox.banner == .canonical(upgraded))
        inbox.dismissBanner(eventID: upgraded.id)
        #expect(inbox.banner == nil)
        #expect(inbox.canonicalRevision == 4)
    }

    @Test("A dismissed result can refresh its Stats evidence without replaying its celebration")
    func dismissedUpgradeDoesNotReopen() async throws {
        let upgraded = try phoneProgressionOutcomeFixture()
        let legacy = try phoneOutcomeFixture(id: upgraded.id)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [legacy.id: legacy])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: legacy.id), origin: .foreground)
        inbox.dismissBanner(eventID: legacy.id)
        await api.setUnseen(try phoneOutcomeList([upgraded], unseenCount: 1))
        await inbox.refresh()
        #expect(inbox.canonicalRevision == 2)
        #expect(inbox.banner == nil && inbox.presentedDetail == nil)
    }

    @Test("An upgraded seen response publishes current Stats while retaining one stable receipt ID")
    func seenResponseUpgradeUpdatesVisibleFacts() async throws {
        let upgraded = try phoneProgressionOutcomeFixture()
        let legacy = try phoneOutcomeFixture(id: upgraded.id)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [legacy.id: legacy])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: legacy.id), origin: .foreground)
        await api.setOutcome(upgraded)
        await inbox.didRenderCanonical(.init(outcome: legacy, identity: inbox.presentationIdentity))
        #expect(inbox.canonicalRevision == 2)
        #expect(inbox.banner == .canonical(phoneOutcomeCopy(upgraded, seenAt: Date(timeIntervalSince1970: 2_000))))
        #expect(await api.markedEventIDs() == [legacy.id])
        #expect(inbox.receiptSyncMessage == nil)
        inbox.dismissBanner(eventID: legacy.id)
        await inbox.refresh()
        #expect(inbox.canonicalRevision == 2)
        #expect(inbox.banner == nil)
    }

    @Test("A seen timestamp alone does not change the canonical Stats revision")
    func unchangedSeenResponseDoesNotRefreshStats() async throws {
        let outcome = try phoneProgressionOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        await inbox.didRenderCanonical(.init(outcome: outcome, identity: inbox.presentationIdentity))
        #expect(inbox.canonicalRevision == 1)
        #expect(await api.markedEventIDs() == [outcome.id])
        inbox.selectBanner()
        #expect(inbox.presentedDetail == .canonical(phoneOutcomeCopy(outcome, seenAt: Date(timeIntervalSince1970: 2_000))))
    }
}
