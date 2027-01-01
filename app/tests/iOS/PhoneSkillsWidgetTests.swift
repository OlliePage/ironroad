import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Phone skills widget", .serialized)
struct PhoneSkillsWidgetTests {
    @Test("Widget links open Skills repeatedly and dismiss only presentation; unrelated URLs do nothing")
    func idempotentSkillsRouting() {
        for initial in [nil, ShellDestination.home, .skills] {
            var shell = ShellOverlayPresentation()
            if let initial { shell.select(initial) }
            var dismissals = 0
            for _ in 0..<2 {
                #expect(PhoneSkillsWidgetRoute.open(SkillsWidgetContract.url, shell: &shell) { dismissals += 1 })
                #expect(shell.openDestination == .skills)
            }
            #expect(dismissals == 2)
            let before = shell
            #expect(!PhoneSkillsWidgetRoute.open(URL(string: "ironroad://widget/skills?account=old")!, shell: &shell) {
                dismissals += 1
            })
            #expect(shell == before && dismissals == 2)
        }
    }

    @Test("Seed and preview levels never leave the phone")
    func missingAndPreview() throws {
        let f = try WidgetReadFixture()
        let skills = f.skills()
        let equipment = PhoneEquipmentViewModel.preview()
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            store: f.store, reload: {})
        publisher.synchronize()
        #expect(f.store.load() == nil)
        #expect(skills.acceptedRead == nil)
        #expect(SkillGridViewModel.preview().acceptedRead == nil)
        #expect(equipment.acceptedRead == nil)
    }

    @Test("Validated reads publish current total, stable lowest five and no connection secrets")
    func validReadAndStableTies() async throws {
        let f = try WidgetReadFixture()
        // Wire total is deliberately inconsistent: the phone derives this headline.
        let payload = widgetSkillsPayload(total: 1485)
        let skills = f.skills(payload: payload)
        let equipment = PhoneEquipmentViewModel(settings: f.settings, request: { _, _ in .empty })
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            store: f.store, reload: {})
        await skills.refresh()
        await equipment.refresh()
        publisher.synchronize()
        let saved = try #require(f.store.load())
        #expect(saved.totalLevel == skills.totalLevel)
        #expect(saved.totalLevel == 300)
        #expect(saved.lowestSkills.map(\.skill) == Array(Skill.gridOrder.prefix(5)))
        #expect(saved.portrait(at: Date()) == .unarmed)
        let bytes = try Data(contentsOf: f.store.directory.appendingPathComponent("snapshot.json"))
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(!text.contains("account-a") && !text.contains("widget-a.invalid") && !text.contains("write-secret"))
    }

    @Test("Failed and malformed refreshes preserve the last reading and its date")
    func sameAccountFailure() async throws {
        let f = try WidgetReadFixture()
        let invalid = SkillsPayload(skills: Array(repeating: widgetSkillsPayload().skills[0], count: 15), totalLevel: 300)
        let replies = WidgetReplyQueue<SkillsPayload>([.success(widgetSkillsPayload()), .failure(URLError(.notConnectedToInternet)), .success(invalid)])
        let skills = SkillGridViewModel(settings: f.settings, cache: .skills(rootURL: f.cache), request: { _, _ in try await replies.next() })
        let equipment = PhoneEquipmentViewModel(settings: f.settings, request: { _, _ in .empty })
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            store: f.store, reload: {})
        await skills.refresh()
        publisher.synchronize()
        let first = try #require(f.store.load())
        for _ in 0..<2 {
            await skills.refresh()
            publisher.synchronize()
            #expect(f.store.load() == first)
            #expect(skills.errorMessage != nil)
        }
        #expect(first.isStale(at: first.updatedAt.addingTimeInterval(3600)))
    }

    @Test("An account switch removes both old skills and portrait before the next equipment read")
    func accountSwitchAndDisconnect() async throws {
        let f = try WidgetReadFixture()
        let skills = f.skills()
        let equipment = PhoneEquipmentViewModel(settings: f.settings, request: { _, _ in widgetEquipment() })
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            store: f.store, reload: {})
        await skills.refresh(); await equipment.refresh(); publisher.synchronize()
        let first = try #require(f.store.load())
        #expect(first.portrait(at: Date()) == .ironbound)
        f.settings.readKey = "account-b"
        publisher.synchronize()
        #expect(f.store.load() == nil)
        await skills.refresh()
        publisher.synchronize()
        let second = try #require(f.store.load())
        #expect(second.generation != first.generation)
        #expect(second.equipment == nil)
        f.settings.readKey = ""
        publisher.synchronize()
        #expect(f.store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: f.store.directory.appendingPathComponent("snapshot.json").path))
    }

    @Test("The workout that holds most of what fades is saved with the skills, and goes with the account")
    func holdingWorkout() async throws {
        let f = try WidgetReadFixture()
        let plain = widgetSkillsPayload()
        let skills = f.skills(payload: .init(skills: plain.skills.map { row in
            .init(skill: row.skill, displayName: row.displayName, level: row.level, earnedXP: row.earnedXP, grantedXP: row.grantedXP,
                  totalXP: row.totalXP, xpToNextLevel: row.xpToNextLevel, progress: row.progress, decayed: 0, peakLevel: row.level + 1,
                  decayStartsAt: [Skill.back, .biceps].map(\.rawValue).contains(row.skill) ? .distantPast : .distantFuture)
        }, totalLevel: plain.totalLevel))
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills,
            equipment: PhoneEquipmentViewModel(settings: f.settings), store: f.store, reload: {})
        await skills.refresh()
        publisher.share(holding: [.init(id: "routine:a", title: "Push A", skills: [.chest], lastDoneAt: nil),
                                  .init(id: "routine:b", title: "Pull B", skills: [.back, .biceps, .forearms], lastDoneAt: nil)])
        publisher.synchronize()
        let saved = try #require(f.store.load())
        #expect(saved.fadingSkills.map(\.skill) == [.back, .biceps])
        #expect(saved.holding == .init(title: "Pull B", count: 2))

        f.settings.readKey = "account-b"
        publisher.synchronize()
        await skills.refresh()
        publisher.synchronize()
        #expect(try #require(f.store.load()).holding == nil)
    }

    @Test("Failed generation activation revokes old data and retries without a new skills read")
    func revocationFailureRetries() async throws {
        let f = try WidgetReadFixture()
        let skills = f.skills()
        let equipment = PhoneEquipmentViewModel(settings: f.settings)
        var fails = false
        var attempts = 0
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            store: f.store, activate: { store, generation in
                attempts += 1
                if fails { throw CocoaError(.fileWriteNoPermission) }
                try store.activate(generation)
            }, reload: {})
        await skills.refresh(); publisher.synchronize()
        #expect(f.store.load() != nil)
        fails = true
        f.settings.readKey = ""
        publisher.synchronize()
        #expect(f.store.load() == nil)
        #expect(f.store.currentGeneration() == nil)
        #expect(publisher.errorMessage != nil)
        let before = attempts
        fails = false
        publisher.synchronize()
        #expect(attempts == before + 1)
        #expect(f.store.currentGeneration() != nil)
        #expect(f.store.load() == nil)
        #expect(publisher.errorMessage == nil)
    }

    @Test("A late old-account skill or equipment response cannot republish")
    func lateReadResponses() async throws {
        let f = try WidgetReadFixture()
        let skillsGate = WidgetReplyGate<SkillsPayload>()
        let equipmentGate = WidgetReplyGate<EquipmentStatePayload>()
        let skills = SkillGridViewModel(settings: f.settings, cache: .skills(rootURL: f.cache),
            request: { _, _ in await skillsGate.read() })
        let equipment = PhoneEquipmentViewModel(settings: f.settings, request: { _, _ in await equipmentGate.read() })
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            store: f.store, reload: {})
        let skillsTask = Task { await skills.refresh() }
        let equipmentTask = Task { await equipment.refresh() }
        await skillsGate.waitUntilStarted(); await equipmentGate.waitUntilStarted()
        f.settings.readKey = "account-b"
        publisher.synchronize()
        await skillsGate.release(widgetSkillsPayload()); await equipmentGate.release(widgetEquipment())
        await skillsTask.value; await equipmentTask.value
        publisher.synchronize()
        #expect(skills.acceptedRead == nil)
        #expect(equipment.acceptedRead == nil)
        #expect(f.store.load() == nil)
    }

    @Test("Equipment freshness is independent; malformed equipment cannot replace an accepted portrait")
    func independentEquipmentTimestamp() async throws {
        let f = try WidgetReadFixture()
        let invalid = EquipmentStatePayload(items: widgetEquipment().items + widgetEquipment().items)
        let replies = WidgetReplyQueue<EquipmentStatePayload>([.success(widgetEquipment()), .success(invalid), .failure(URLError(.timedOut))])
        let skills = f.skills()
        let equipment = PhoneEquipmentViewModel(settings: f.settings, request: { _, _ in try await replies.next() })
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            store: f.store, reload: {})
        await skills.refresh(); await equipment.refresh(); publisher.synchronize()
        let first = try #require(f.store.load())
        let date = try #require(first.equipment?.updatedAt)
        for _ in 0..<2 {
            await equipment.refresh(); await skills.refresh(); publisher.synchronize()
            let saved = try #require(f.store.load())
            #expect(saved.equipment?.updatedAt == date)
            #expect(saved.portrait(at: date.addingTimeInterval(604800)) == .ironbound)
            #expect(equipment.errorMessage != nil)
        }
    }

    @Test("The widget and Train agree on a newer outfit, an empty outfit and a missing read")
    func newestOutfit() async throws {
        let f = try WidgetReadFixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        let replies = WidgetReplyQueue<SkillsPayload>([
            .success(widgetSkillsPayload(worn: nil)),
            .success(widgetSkillsPayload(worn: [.init(slot: "weapon", itemID: "wood_axe")])),
            .success(widgetSkillsPayload(worn: [])),
            .success(widgetSkillsPayload(worn: nil))
        ])
        let skills = SkillGridViewModel(settings: f.settings, cache: .skills(rootURL: f.cache),
            request: { _, _ in try await replies.next() })
        let equipment = PhoneEquipmentViewModel(settings: f.settings, request: { _, _ in widgetEquipment() })
        let cache = ReadSnapshotCache<BagPayload>(kind: "widget-kit", rootURL: f.cache) {
            _ = try BagInventoryProjection.rows($0)
        }
        let bag = PhoneBagStore(settings: f.settings, cache: cache, fetchBag: { _, _ in
            .init(stacks: [.init(itemID: "wayfarer_boots", quantity: 1)],
                  worn: [.init(slot: "feet", itemID: "wayfarer_boots")], coins: 0)
        })
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            bag: bag, store: f.store, reload: {})
        await equipment.refresh()
        await skills.refresh()
        publisher.synchronize()
        let unknown = try #require(f.store.load())
        #expect(unknown.equippedSlots(at: Date()) == nil)
        #expect(publisher.portraitWorn == nil)
        await bag.refresh()
        publisher.synchronize()
        let boots = ["feet": "wayfarer_boots", "weapon": "ironbound_barbell"]
        #expect(f.store.load()?.equippedSlots(at: Date()) == boots)
        #expect(publisher.portraitWorn == [.feet: "wayfarer_boots", .weapon: "ironbound_barbell"])

        await skills.refresh()
        publisher.synchronize()
        #expect(skills.ownBody(bag: bag.wardrobeOutfit)?.worn == [.weapon: "wood_axe"])
        #expect(publisher.portraitWorn == [.weapon: "wood_axe"])
        #expect(f.store.load()?.equippedSlots(at: Date()) == ["weapon": "wood_axe"])
        await skills.refresh()
        publisher.synchronize()
        // Taking the axe off does not equip the Barbell again.
        #expect(f.store.load()?.equippedSlots(at: Date()) == [:])
        #expect(publisher.portraitWorn == [:])
        let removedAt = try #require(skills.acceptedRead?.outfitObservedAt)
        // A successful skills response can omit kit if the server could
        // not read the bag. The older boots must stay off, even offline.
        await skills.refresh()
        publisher.synchronize()
        #expect(skills.errorMessage == nil)
        #expect(skills.acceptedRead?.outfitObservedAt == removedAt)
        #expect(f.store.load()?.equippedSlots(at: Date()) == [:])
        let restored = f.skills()
        #expect(restored.acceptedRead?.outfitObservedAt == removedAt)
        #expect(restored.ownBody(bag: bag.wardrobeOutfit)?.worn == [:])

        await equipment.refresh()
        publisher.synchronize()
        #expect(f.store.load()?.equippedSlots(at: Date()) == ["weapon": "ironbound_barbell"])
    }

    @Test("Offline restart restores the resolved Barbell only for the same player and outfit")
    func coldWidgetAppearance() async throws {
        let f = try WidgetReadFixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        let cache = ReadSnapshotCache<SkillsWidgetPortrait>(kind: "widget-appearance", rootURL: f.cache, validate: { _ in })
        let boots = widgetSkillsPayload(worn: [.init(slot: "feet", itemID: "wayfarer_boots")])
        let skills = f.skills(payload: boots)
        let equipment = PhoneEquipmentViewModel(settings: f.settings, request: { _, _ in widgetEquipment() })
        await skills.refresh()
        await equipment.refresh()
        do {
            let first = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
                store: f.store, appearanceCache: cache, reload: {})
            first.synchronize()
        }
        let live = try #require(f.store.load())
        let restored = f.skills(payload: widgetSkillsPayload(worn: []))
        let offline = PhoneSkillsWidgetPublisher(settings: f.settings, skills: restored,
            equipment: PhoneEquipmentViewModel(settings: f.settings), store: f.store, appearanceCache: cache, reload: {})
        let again = try #require(f.store.load())
        #expect(again.generation != live.generation)
        #expect(again.equipment?.updatedAt == live.equipment?.updatedAt)
        #expect(again.equippedSlots(at: Date()) == ["feet": "wayfarer_boots", "weapon": "ironbound_barbell"])
        #expect(offline.portraitWorn?[.weapon] == "ironbound_barbell")
        await restored.refresh()
        offline.synchronize()
        #expect(f.store.load()?.equipment == nil)
        f.settings.readKey = "account-b"
        await restored.refresh()
        offline.synchronize()
        let other = try #require(f.store.load())
        #expect(other.equipment == nil)
    }

    @Test("Only equipped slots follow the traveller, even when the same items stay in inventory")
    func equipmentSlots() async throws {
        let f = try WidgetReadFixture()
        let skills = f.skills()
        let equipment = PhoneEquipmentViewModel(settings: f.settings, request: { _, _ in widgetEquipment(equipped: false) })
        let inventory = [ItemStack(itemID: "wayfarer_boots", quantity: 1)]
        let cache = ReadSnapshotCache<BagPayload>(kind: "widget-kit", rootURL: f.cache) {
            _ = try BagInventoryProjection.rows($0)
        }
        let bag = PhoneBagStore(settings: f.settings, cache: cache, fetchBag: { _, _ in
            BagPayload(stacks: inventory, worn: [], coins: 0)
        }, wearItem: { _, _, _, item, slot in
            BagPayload(stacks: inventory, worn: item.map { [.init(slot: slot.rawValue, itemID: $0.rawValue)] } ?? [], coins: 0)
        }, feedback: CelebrationFeedbackRecorder())
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            bag: bag, store: f.store, reload: {})
        await skills.refresh()
        await equipment.refresh()
        await bag.refresh()
        publisher.synchronize()
        #expect(f.store.load()?.equippedSlots(at: Date()) == [:])
        #expect(await bag.wear("wayfarer_boots", in: .feet))
        publisher.synchronize()
        #expect(f.store.load()?.equippedSlots(at: Date().addingTimeInterval(604800)) == ["feet": "wayfarer_boots"])
        #expect(await bag.wear(nil, in: .feet))
        publisher.synchronize()
        #expect(bag.items == inventory)
        #expect(f.store.load()?.equippedSlots(at: Date()) == [:])
    }

    @Test("Successful equipment mutation publishes immediately; late mutation after account switch is ignored")
    func equipmentMutations() async throws {
        let f = try WidgetReadFixture()
        let gate = WidgetReplyGate<EquipmentStatePayload>()
        let skills = f.skills()
        let equipment = PhoneEquipmentViewModel(settings: f.settings, request: { _, _ in widgetEquipment(equipped: false) }, transport: { request in
            let payload = await gate.read()
            return (try JSONEncoder().encode(payload), HTTPURLResponse(url: request.url!, statusCode: 200,
                httpVersion: "HTTP/1.1", headerFields: nil)!)
        })
        let publisher = PhoneSkillsWidgetPublisher(settings: f.settings, skills: skills, equipment: equipment,
            store: f.store, reload: {})
        await skills.refresh(); await equipment.refresh(); publisher.synchronize()
        #expect(f.store.load()?.portrait(at: Date()) == .unarmed)
        let equip = Task { await equipment.equip(copyID: widgetEquipment().items[0].copyID) }
        await gate.waitUntilStarted()
        await gate.release(widgetEquipment())
        await equip.value
        publisher.synchronize()
        #expect(f.store.load()?.portrait(at: Date()) == .ironbound)
        let unequip = Task { await equipment.unequip(slot: .weapon) }
        await gate.waitUntilStarted()
        f.settings.readKey = "account-b"
        publisher.synchronize()
        await gate.release(.empty)
        await unequip.value
        publisher.synchronize()
        #expect(f.store.load() == nil)
        #expect(equipment.acceptedRead?.identity != ReadRequestIdentity.current(f.settings))
    }

    @Test("Both saved portraits survive inactivity and a fresh store reader")
    func persistedAppearanceDoesNotExpire() throws {
        let f = try WidgetReadFixture()
        let generation = UUID(), now = Date()
        let rows = Skill.allCases.map { SkillsWidgetRow(skill: $0, level: 20, progress: 0.5) }
        try f.store.activate(generation)
        for portrait in [SkillsWidgetPortrait.unarmed, .ironbound] {
            let snapshot = SkillsWidgetSnapshot(generation: generation, updatedAt: now,
                totalLevel: 300, skills: rows,
                equipment: .init(generation: generation, updatedAt: now, portrait: portrait))
            try f.store.save(snapshot)
            for age: TimeInterval in [3599, 3600, 6060, 86400, 604800] {
                let later = now.addingTimeInterval(age)
                let reader = SkillsWidgetStore(directory: f.store.directory)
                let saved = try #require(reader.load(at: later))
                #expect(saved.portrait(at: later) == portrait)
                #expect(saved.isStale(at: later) == (age >= 3600))
            }
        }
        try f.store.revoke()
        #expect(f.store.load(at: now.addingTimeInterval(604800)) == nil)
    }

    @Test("Saved snapshots reject mixed portraits, wrong totals, corrupt JSON and future readings")
    func persistedValidation() throws {
        let f = try WidgetReadFixture()
        let generation = UUID(), now = Date()
        let rows = Skill.allCases.map { SkillsWidgetRow(skill: $0, level: 20, progress: 0.5) }
        let mixed = SkillsWidgetSnapshot(generation: generation, updatedAt: now, totalLevel: 300, skills: rows,
            equipment: .init(generation: UUID(), updatedAt: now, portrait: .ironbound))
        #expect(mixed.portrait(at: now) == nil)
        #expect(mixed.equippedSlots(at: now) == nil)
        #expect(SkillsWidgetPortrait.resolve(equippedIDs: ["unknown-outfit"]) == nil)
        #expect(SkillsWidgetPortrait.resolve(equippedIDs: nil) == nil)
        let inconsistent = SkillsWidgetSnapshot(generation: generation, updatedAt: now, totalLevel: 1485, skills: rows, equipment: nil)
        #expect(!inconsistent.isValid)
        try f.store.activate(generation)
        #expect(throws: (any Error).self) { try f.store.save(inconsistent) }
        try Data("broken".utf8).write(to: f.store.directory.appendingPathComponent("snapshot.json"))
        #expect(f.store.load() == nil)
        let future = SkillsWidgetSnapshot(generation: generation, updatedAt: now.addingTimeInterval(301), totalLevel: 300, skills: rows, equipment: nil)
        try f.store.save(future)
        #expect(f.store.load(at: now) == nil)
        try f.store.save(mixed)
        try f.store.activate(UUID())
        #expect(f.store.load() == nil)
        #expect(throws: (any Error).self) { try f.store.save(mixed) }
    }
}

private func widgetSkillsPayload(total: Int = 300, worn: [WornItemPayload]? = []) -> SkillsPayload {
    .init(skills: Skill.allCases.reversed().map {
        .init(skill: $0.rawValue, displayName: $0.displayName, level: 20, earnedXP: 1000,
            grantedXP: 0, totalXP: 1000, xpToNextLevel: 100, progress: 0.5)
    }, totalLevel: total, worn: worn)
}
private func widgetEquipment(equipped: Bool = true) -> EquipmentStatePayload {
    .init(items: [.init(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "fixture-workout",
        acquiredAt: Date(timeIntervalSince1970: 1_800_000_000), isEquipped: equipped)])
}

@MainActor
private struct WidgetReadFixture {
    let settings = ConnectionSettings.preview()
    let root: URL
    var cache: URL { root.appendingPathComponent("skills-cache") }
    var store: SkillsWidgetStore { .init(directory: root.appendingPathComponent("shared")) }
    init() throws {
        // Native verification injects the external SSD path. Ordinary developer
        // runs use their OS-managed test sandbox; no production cache is touched.
        let output = ProcessInfo.processInfo.environment["IRONROAD_WIDGET_RENDER_OUTPUT"]
        let base = output.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory
        root = base.appendingPathComponent("widget-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        settings.serverURLString = "https://widget-a.invalid"
        settings.readKey = "account-a"
        settings.appWriteKey = "write-secret"
    }
    func skills(payload: SkillsPayload = widgetSkillsPayload()) -> SkillGridViewModel {
        .init(settings: settings, cache: .skills(rootURL: cache), request: { _, _ in payload })
    }
}

private actor WidgetReplyQueue<Value: Sendable> {
    var replies: [Result<Value, URLError>]
    init(_ replies: [Result<Value, URLError>]) { self.replies = replies }
    func next() throws -> Value { try replies.removeFirst().get() }
}

private actor WidgetReplyGate<Value: Sendable> {
    private var continuation: CheckedContinuation<Value, Never>?
    func read() async -> Value { await withCheckedContinuation { continuation = $0 } }
    func waitUntilStarted() async {
        while continuation == nil { await Task.yield() }
    }
    func release(_ value: Value) {
        let pending = continuation
        continuation = nil
        pending?.resume(returning: value)
    }
}
