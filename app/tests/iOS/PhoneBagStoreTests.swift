import Combine
import Foundation
import IronroadCore
import Testing
@testable import Ironroad

// A regression in the store's guards leaves a gated fake call waiting for ever;
// the limit makes that a failure, because the release's test run is the only gate.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PhoneBagStoreTests {
    @Test func canonicalRewardsRestoreOfflineAndDisappearImmediatelyOnAccountChange() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = "account-a"
        let cache = ReadSnapshotCache<BagPayload>(kind: "bag-test", rootURL: root) {
            _ = try BagInventoryProjection.rows($0)
        }
        let received = BagPayload(stacks: [.init(itemID: "lamp_lesser", quantity: 2)], worn: [], coins: 0)
        let first = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in received })
        await first.refresh()
        #expect(first.ready && first.items == received.stacks)
        let restored = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in throw SkillsAPIError.transport })
        await restored.refresh()
        #expect(restored.ready && restored.isLastKnown && restored.items == received.stacks)
        settings.readKey = "account-b"
        #expect(restored.items.isEmpty && !restored.ready && restored.snapshot == nil)
        await restored.refresh()
        #expect(restored.items.isEmpty && !restored.ready)
    }

    private final class Switch: @unchecked Sendable { var fails = false }

    @Test func readStartTimeIsRecordedOnlyByASuccessfulRead() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = "account-a"
        let cache = ReadSnapshotCache<BagPayload>(kind: "bag-test", rootURL: root) {
            _ = try BagInventoryProjection.rows($0)
        }
        let gate = Switch()
        let store = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in
            if gate.fails { throw SkillsAPIError.transport }
            try await Task.sleep(for: .milliseconds(50))
            return BagPayload(stacks: [], worn: [], coins: 0)
        })
        #expect(store.lastSuccessfulReadStartedAt == nil)
        let before = Date()
        await store.refresh()
        let after = Date()
        let recorded = try #require(store.lastSuccessfulReadStartedAt)
        #expect(recorded >= before && recorded <= after.addingTimeInterval(-0.04))
        gate.fails = true
        await store.refresh()
        #expect(store.lastSuccessfulReadStartedAt == recorded)
    }

    /// Lets a test decide when a fake server call returns, so it can change
    /// the world while the call is in flight.
    private actor Gate {
        private var continuation: CheckedContinuation<Void, Never>?
        private var opened = false
        private(set) var entered = false

        func pass() async {
            entered = true
            if opened { return }
            await withCheckedContinuation { continuation = $0 }
        }

        func open() {
            opened = true
            continuation?.resume()
            continuation = nil
        }
    }

    private final class Calls: @unchecked Sendable { var count = 0 }

    nonisolated private static let boots = ItemStack(itemID: "wayfarer_boots", quantity: 1)

    private func wearingStore(
        readKey: String = "account-a", writeKey: String = "write-a",
        fetchBag: @escaping PhoneBagStore.FetchBag = { _, _ in
            BagPayload(stacks: [PhoneBagStoreTests.boots], worn: [], coins: 0)
        },
        wearItem: @escaping PhoneBagStore.WearItem,
        feedback: CelebrationFeedbackPlaying = CelebrationFeedbackRecorder()
    ) -> (PhoneBagStore, ConnectionSettings, ReadSnapshotCache<BagPayload>, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = readKey
        settings.appWriteKey = writeKey
        let cache = ReadSnapshotCache<BagPayload>(kind: "bag-wear-test", rootURL: root) {
            _ = try BagInventoryProjection.rows($0)
        }
        let store = PhoneBagStore(settings: settings, cache: cache, fetchBag: fetchBag, wearItem: wearItem, feedback: feedback)
        return (store, settings, cache, root)
    }

    nonisolated private static func bag(wearing itemID: ItemID?, in slot: WornSlot) -> BagPayload {
        BagPayload(stacks: [boots],
                   worn: itemID.map { [WornItemPayload(slot: slot.rawValue, itemID: $0.rawValue)] } ?? [],
                   coins: 0)
    }

    private func settle(_ gate: Gate) async {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while ContinuousClock.now < deadline {
            if await gate.entered { return }
            await Task.yield()
        }
        Issue.record("fake server never called")
    }

    @Test func wearingAndTakingOffLandTheServersBagAndSaveIt() async throws {
        let feedback = CelebrationFeedbackRecorder()
        let (store, settings, cache, root) = wearingStore(wearItem: { _, readKey, writeKey, itemID, slot in
            guard readKey == "account-a", writeKey == "write-a" else { throw SkillsAPIError.unauthorised }
            return Self.bag(wearing: itemID, in: slot)
        }, feedback: feedback)
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        #expect(store.items == [Self.boots] && store.worn.isEmpty)
        #expect(store.lastSmallCelebration == nil)

        let wore = await store.wear("wayfarer_boots", in: .feet)
        #expect(wore && store.wearErrorMessage == nil && !store.isUpdating)
        #expect(store.worn == [.feet: "wayfarer_boots"])
        let toast = try #require(store.lastSmallCelebration)
        #expect(toast.text == "Equipped: Wayfarer's Boots")
        _ = await store.wear("wayfarer_boots", in: .feet)
        #expect(store.lastSmallCelebration == toast)
        #expect(feedback.sizes == [.small])
        // The one copy is on the traveller now, not in the bag grid.
        #expect(store.items.isEmpty)
        let scope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        #expect(try cache.load(scope: scope)?.value.worn.count == 1)

        let removed = await store.wear(nil, in: .feet)
        #expect(removed && store.worn.isEmpty && store.items == [Self.boots])
        #expect(store.lastSmallCelebration == toast)
        #expect(try cache.load(scope: scope)?.value.worn.isEmpty == true)
    }

    @Test func acceptedWearOutranksASkillsReadStartedWhileItWasInFlight() async throws {
        let gate = Gate()
        let (store, _, _, root) = wearingStore(wearItem: { _, _, _, itemID, slot in
            await gate.pass()
            return Self.bag(wearing: itemID, in: slot)
        })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let previous = try #require(store.wardrobeOutfit)
        let wear = Task { await store.wear("wayfarer_boots", in: .feet) }
        await settle(gate)
        let skillsReadStartedAt = Date()
        #expect(store.wardrobeOutfit?.readAt == previous.readAt)

        await gate.open()
        #expect(await wear.value)
        let outfit = try #require(store.wardrobeOutfit)
        let wearStartedAt = try #require(store.lastSuccessfulReadStartedAt)
        #expect(outfit.worn == [.feet: "wayfarer_boots"])
        #expect(wearStartedAt <= skillsReadStartedAt)
        #expect(outfit.readAt >= skillsReadStartedAt)
        #expect(outfit.readAt > wearStartedAt)
    }

    @Test func restoredWardrobeKeepsWearAheadOfAnOlderSkillsOutfitSavedLater() async throws {
        let wearGate = Gate()
        let skillsGate = Gate()
        let (bag, settings, bagCache, root) = wearingStore(wearItem: { _, _, _, itemID, slot in
            await wearGate.pass()
            return Self.bag(wearing: itemID, in: slot)
        })
        defer { try? FileManager.default.removeItem(at: root) }
        let skillsCache = ReadSnapshotCache<SkillsPayload>.skills(rootURL: root)
        let skills = SkillGridViewModel(settings: settings, cache: skillsCache, request: { _, _ in
            let oldOutfit = SkillsPayload(skills: [], totalLevel: 1, worn: [])
            await skillsGate.pass()
            return oldOutfit
        })
        let wear = Task { await bag.wear("wayfarer_boots", in: .feet) }
        await settle(wearGate)
        let read = Task { await skills.refresh() }
        await settle(skillsGate)

        await wearGate.open()
        let wore = await wear.value
        await skillsGate.open()
        await read.value
        #expect(wore)

        let restoredBag = PhoneBagStore(settings: settings, cache: bagCache)
        let restoredSkills = SkillGridViewModel(settings: settings, cache: skillsCache)
        let outfit = try #require(restoredBag.wardrobeOutfit)
        let stale = try #require(restoredSkills.acceptedRead)
        #expect(outfit.worn == [.feet: "wayfarer_boots"])
        #expect(stale.payload.wornBySlot == [:])
        #expect(stale.outfitObservedAt < outfit.readAt)
        #expect(restoredSkills.ownBody(bag: outfit)?.worn == [.feet: "wayfarer_boots"])
        #expect(stale.updatedAt > outfit.readAt)
        #expect(restoredSkills.lastSuccessfulUpdate == stale.updatedAt)
        #expect(restoredSkills.lastSuccessfulReadStartedAt == nil)
    }

    /// The plan on Home prices what is worn, so it is read again after a
    /// change, and not after a read or a write that changed nothing.
    @Test func onlyAChangeInWhatIsWornAsksForThePlanAgain() async {
        let (store, _, _, root) = wearingStore(wearItem: { _, _, _, itemID, slot in Self.bag(wearing: itemID, in: slot) })
        defer { try? FileManager.default.removeItem(at: root) }
        var asked = 0
        store.onPayChanged = { asked += 1 }
        await store.refresh()
        await store.refresh()
        #expect(asked == 0)
        _ = await store.wear("wayfarer_boots", in: .feet)
        #expect(asked == 1)
        _ = await store.wear("wayfarer_boots", in: .feet)
        #expect(asked == 1)
        _ = await store.wear(nil, in: .feet)
        #expect(asked == 2)
    }

    @Test func aRefusalShowsTheServersSentenceAndKeepsTheOldBag() async throws {
        let (store, _, _, root) = wearingStore(wearItem: { _, _, _, _, _ in
            throw WearRefusal(code: "requirement_not_met", message: "Needs Endurance 25.")
        })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let before = store.snapshot

        let wore = await store.wear("wayfarer_boots", in: .feet)
        #expect(!wore && !store.isUpdating)
        #expect(store.wearErrorMessage == "Needs Endurance 25.")
        #expect(store.snapshot == before && store.items == [Self.boots] && store.worn.isEmpty)
        #expect(store.lastSmallCelebration == nil)
    }

    // MARK: Repairs

    private final class Forge: @unchecked Sendable {
        enum Answer { case done, doneButLost, refused }
        var answers: [Answer] = []
        private(set) var sent: [GearRepairRequest] = []
        private var isRepaired = false

        var bag: BagPayload {
            BagPayload(stacks: [.init(itemID: "leather_hood", quantity: 1)], worn: [], coins: 0,
                       gear: isRepaired ? nil : GearPayload(kineticsThousandths: 5_000, pieces: [
                           .init(itemID: "leather_hood", left: 0, repairThousandths: 3_000)]))
        }

        func repair(_ request: GearRepairRequest) throws -> BagPayload {
            sent.append(request)
            switch answers.removeFirst() {
            case .refused: throw WearRefusal(code: "gear_not_enough_kinetics", message: "You do not have enough Kinetics.")
            case .doneButLost: throw SkillsAPIError.transport
            case .done:
                isRepaired = true
                return bag
            }
        }
    }

    private func repairingStore(_ forge: Forge) -> (PhoneBagStore, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = "account-a"
        settings.appWriteKey = "write-a"
        let cache = ReadSnapshotCache<BagPayload>(kind: "bag-repair-test", rootURL: root) { _ = try BagInventoryProjection.rows($0) }
        return (PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in forge.bag },
                              repairItem: { _, _, _, request in try forge.repair(request) }), root)
    }

    @Test func aRefusedRepairSaysWhyAndLeavesThePieceBroken() async throws {
        let forge = Forge()
        forge.answers = [.refused, .done]
        let (store, root) = repairingStore(forge)
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        #expect(store.gear?.condition(of: "leather_hood")?.left == 0)
        #expect(await store.repair("leather_hood", for: 3_000) == "You do not have enough Kinetics.")
        #expect(!store.isUpdating && store.gear?.condition(of: "leather_hood")?.left == 0)
        #expect(await store.repair("leather_hood", for: 3_000) == nil)
        #expect(store.gear == nil)
        #expect(Set(forge.sent.map(\.transactionID)).count == 2, "A refusal ends that repair, so the next is a new one.")
    }

    @Test func aRepairWhoseAnswerWasLostIsSentAgainAsTheSameOne() async throws {
        let forge = Forge()
        forge.answers = [.doneButLost, .done]
        let (store, root) = repairingStore(forge)
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        #expect(await store.repair("leather_hood", for: 3_000) == GearWearCopy.unconfirmed)
        #expect(await store.repair("leather_hood", for: 3_000) == nil)
        #expect(store.gear == nil && forge.sent.count == 2)
        #expect(forge.sent.first == forge.sent.last, "The server charges one id once.")
    }

    @Test func anOldRefusalIsClearedWhenTheNextWearStarts() async throws {
        let gate = Gate()
        let calls = Calls()
        let (store, _, _, root) = wearingStore(wearItem: { _, _, _, itemID, slot in
            calls.count += 1
            if calls.count == 1 { throw WearRefusal(code: "requirement_not_met", message: "Needs Endurance 25.") }
            await gate.pass()
            return Self.bag(wearing: itemID, in: slot)
        })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        _ = await store.wear("wayfarer_boots", in: .feet)
        #expect(store.wearErrorMessage == "Needs Endurance 25.")

        let second = Task { await store.wear("wayfarer_boots", in: .feet) }
        await settle(gate)
        #expect(store.isUpdating && store.wearErrorMessage == nil)
        await gate.open()
        #expect(await second.value)
    }

    @Test func aReadWaitsOutAWearInFlightUntilTheConnectionChanges() async throws {
        let gate = Gate()
        let fetches = Calls()
        let (store, settings, _, root) = wearingStore(
            fetchBag: { _, _ in
                fetches.count += 1
                return BagPayload(stacks: [PhoneBagStoreTests.boots], worn: [], coins: 0)
            },
            wearItem: { _, _, _, itemID, slot in
                await gate.pass()
                return Self.bag(wearing: itemID, in: slot)
            })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        #expect(fetches.count == 1)

        let wear = Task { await store.wear("wayfarer_boots", in: .feet) }
        await settle(gate)
        await store.refresh()
        #expect(fetches.count == 1 && store.isUpdating)

        settings.readKey = "account-b"
        await store.refresh()
        #expect(fetches.count == 2)
        await gate.open()
        #expect(await wear.value == false)
        #expect(store.lastSmallCelebration == nil)
    }

    @Test func aSuccessfulReplyWithoutTheRequestedWornItemDoesNotCelebrate() async throws {
        let (store, _, _, root) = wearingStore(wearItem: { _, _, _, _, _ in .empty })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        _ = await store.wear("wayfarer_boots", in: .feet)
        #expect(store.lastSmallCelebration == nil)
    }

    @Test func aWriteKeyReplacementDuringAcceptedBagPublicationDoesNotCelebrate() async throws {
        let calls = Calls()
        let feedback = CelebrationFeedbackRecorder()
        let (store, settings, _, root) = wearingStore(wearItem: { _, _, _, itemID, slot in
            calls.count += 1
            return Self.bag(wearing: itemID, in: slot)
        }, feedback: feedback)
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let observation = store.objectWillChange.sink {
            if calls.count == 1 {
                calls.count += 1
                settings.appWriteKey = "replacement-write-key"
            }
        }
        defer { observation.cancel() }
        _ = await store.wear("wayfarer_boots", in: .feet)
        #expect(settings.appWriteKey == "replacement-write-key")
        #expect(store.lastSmallCelebration == nil && feedback.sizes.isEmpty)
    }

    @Test func anyOtherFailureGetsOnePlainSentence() async throws {
        let (store, _, _, root) = wearingStore(wearItem: { _, _, _, _, _ in throw SkillsAPIError.transport })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let wore = await store.wear("wayfarer_boots", in: .feet)
        #expect(!wore && store.wearErrorMessage == "Couldn't change your kit. Try again.")
    }

    @Test func aSuccessfulWearReportsNothingAndReadsNothingMore() async throws {
        let reads = Calls()
        let (store, _, _, root) = wearingStore(
            fetchBag: { _, _ in reads.count += 1; return Self.bag(wearing: nil, in: .feet) },
            wearItem: { _, _, _, itemID, slot in Self.bag(wearing: itemID, in: slot) })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let notice = await store.wearAndCatchUp("wayfarer_boots", in: .feet)
        #expect(notice == nil && reads.count == 1 && store.worn == [.feet: "wayfarer_boots"])
    }

    /// `wear` can return at an early guard (here, a cancelled task) before it clears the
    /// last refusal, so the catch-up must clear it itself or the old sentence is shown again.
    @Test func anEarlyGuardFailureDoesNotReplayAnOldRefusal() async throws {
        let (store, _, _, root) = wearingStore(wearItem: { _, _, _, _, _ in
            throw WearRefusal(code: "requirement_not_met", message: "Needs Endurance 25.")
        })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let first = await store.wearAndCatchUp("wayfarer_boots", in: .feet)
        #expect(first == "Needs Endurance 25.")

        let second = Task { () -> String? in
            while !Task.isCancelled { await Task.yield() }
            return await store.wearAndCatchUp("wayfarer_boots", in: .feet)
        }
        second.cancel()
        #expect(await second.value == nil)
    }

    @Test func aRefusalReportsTheServersSentenceWithoutAnotherRead() async throws {
        let reads = Calls()
        let (store, _, _, root) = wearingStore(
            fetchBag: { _, _ in reads.count += 1; return Self.bag(wearing: nil, in: .feet) },
            wearItem: { _, _, _, _, _ in
                throw WearRefusal(code: "requirement_not_met", message: "Needs Endurance 25.")
            })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let notice = await store.wearAndCatchUp("wayfarer_boots", in: .feet)
        #expect(notice == "Needs Endurance 25." && reads.count == 1)
    }

    /// The server may have applied a wear whose answer never arrived, so the
    /// bag is read again rather than left showing the old kit.
    @Test func aFailureThatIsNotARefusalReadsTheBagAgain() async throws {
        let reads = Calls()
        let (store, _, _, root) = wearingStore(
            fetchBag: { _, _ in
                reads.count += 1
                return reads.count == 1 ? Self.bag(wearing: nil, in: .feet) : Self.bag(wearing: "wayfarer_boots", in: .feet)
            },
            wearItem: { _, _, _, _, _ in throw SkillsAPIError.transport })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        #expect(store.worn.isEmpty)
        let notice = await store.wearAndCatchUp("wayfarer_boots", in: .feet)
        #expect(notice == "Couldn't change your kit. Try again.")
        #expect(reads.count == 2 && store.worn == [.feet: "wayfarer_boots"])
    }

    @Test func wearingWithoutTheWriteKeyRefusesWithoutAskingTheServer() async throws {
        let calls = Calls()
        let (store, _, _, root) = wearingStore(writeKey: "", wearItem: { _, _, _, _, _ in
            calls.count += 1
            return .empty
        })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let wore = await store.wear("wayfarer_boots", in: .feet)
        #expect(!wore && calls.count == 0)
        #expect(store.wearErrorMessage == SkillsAPIError.writeNotConfigured.errorDescription)
    }

    @Test func aWearAnsweredAfterTheAccountChangedIsDiscarded() async throws {
        let gate = Gate()
        let (store, settings, cache, root) = wearingStore(wearItem: { _, _, _, itemID, slot in
            await gate.pass()
            return Self.bag(wearing: itemID, in: slot)
        })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let first = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        let savedBefore = try cache.load(scope: first)?.value

        let wear = Task { await store.wear("wayfarer_boots", in: .feet) }
        await settle(gate)
        settings.readKey = "account-b"
        await gate.open()
        let wore = await wear.value

        #expect(!wore)
        #expect(store.snapshot == nil && store.worn.isEmpty && store.items.isEmpty)
        #expect(store.wearErrorMessage == nil && !store.isUpdating)
        #expect(try cache.load(scope: first)?.value == savedBefore)
        let second = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        #expect(try cache.load(scope: second) == nil)
    }

    @Test func aReadStartedBeforeAWearCannotUndoIt() async throws {
        let readGate = Gate()
        let calls = Calls()
        let (store, _, _, root) = wearingStore(
            fetchBag: { _, _ in
                // The first read (priming the store) answers at once; the second is held
                // and answers with the bag as it was before the wear.
                calls.count += 1
                if calls.count == 2 { await readGate.pass() }
                return BagPayload(stacks: [Self.boots], worn: [], coins: 0)
            },
            wearItem: { _, _, _, itemID, slot in Self.bag(wearing: itemID, in: slot) })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()

        let staleRead = Task { await store.refresh() }
        await settle(readGate)
        let wore = await store.wear("wayfarer_boots", in: .feet)
        #expect(wore && store.worn == [.feet: "wayfarer_boots"])
        await readGate.open()
        await staleRead.value

        #expect(store.worn == [.feet: "wayfarer_boots"] && store.items.isEmpty)
        #expect(!store.isLoading)
    }

    @Test func aCancelledWearDiscardsTheServersAnswer() async throws {
        let gate = Gate()
        let (store, _, _, root) = wearingStore(wearItem: { _, _, _, itemID, slot in
            await gate.pass()
            return Self.bag(wearing: itemID, in: slot)
        })
        defer { try? FileManager.default.removeItem(at: root) }
        await store.refresh()
        let before = store.snapshot

        let wear = Task { await store.wear("wayfarer_boots", in: .feet) }
        await settle(gate)
        wear.cancel()
        await gate.open()
        let wore = await wear.value

        #expect(!wore && store.snapshot == before && store.worn.isEmpty && !store.isUpdating)
    }
}
