import IronroadCore
import SwiftUI

/// The bag's own words, the same on both pages.
enum InventoryCopy {
    static let kitNotChanged = "Kit not changed"
    static let retryMix = "Retry interrupted mix"
    static let finishLamp = "Finish an interrupted lamp rub"
    static let interruptedLamp = "Interrupted lamp"
    static let dropWarning = "You can find another, but this one is gone."
    static let drop = "Drop"
    static let keep = "Keep"

    static func slotsUsed(_ arrangement: InventoryArrangement) -> String {
        "\(arrangement.slots.compactMap { $0 }.count) OF \(InventoryArrangement.capacity) SLOTS USED"
    }
    static func mixing(_ itemID: ItemID) -> String { "Use \(ItemCatalog.name(of: itemID)) with…" }
    static func moreItems(_ count: Int) -> String { "More items (\(CountFormat.whole(count)))" }
    static func row(_ stack: ItemStack) -> String { "\(ItemCatalog.name(of: stack.itemID)) × \(CountFormat.whole(stack.quantity))" }
    static func dropQuestion(_ item: OwnedEquipmentItemPayload) -> String { "Drop the \(item.item.name)?" }
}

/// The merchant's stall, as the bag reaches it.
struct InventoryStall {
    let store: PhoneShopStore
    let isReachable: Bool
    /// Whether this app lets a player reach fights, which are all that food and
    /// draughts are for.
    let worldIsOpen: Bool
}

/// The bag's rules, shared by the iPhone's Inventory and the iPad's page for
/// the bag and the body: what is held, what each slot offers, and what every
/// verb does. The pages differ only in where they put the answers.
///
/// It is made afresh from the stores each time a page is drawn. What has to
/// last is in `place`.
@MainActor
struct InventoryBag {
    let viewModel: PhoneEquipmentViewModel
    let skills: SkillGridViewModel
    let settings: ConnectionSettings
    let lampSpends: PhoneLampSpendBook
    let clueScrolls: PhoneClueScrollStore
    let place: KitPlace
    var bagItems: [ItemStack] = []
    var bagReady = true
    var bagReadStartedAt: Date?
    var bagIsLoading = false
    /// What the bag says is worn, and what it multiplies lifting, Prayer and
    /// Endurance XP by.
    var bagWorn: [WornSlot: ItemID] = [:]
    var liftingXPMultiplier: Double?
    var skillGear: [SkillGearBoost]?
    /// The held gear below 100, and the Kinetics there are to repair it.
    var gear: GearPayload?
    /// Re-reads the bag (and the skills) after lamps are rubbed or a clue
    /// casket is opened.
    var onBagChanged: @MainActor () async -> Void = {}
    /// Re-reads everything the bag and the body show.
    var onRefresh: @MainActor () async -> Void = {}
    /// The workout whose clue casket has just been opened here: its row in the
    /// Log offers the same drop.
    var onCasketOpened: @MainActor (String) -> Void = { _ in }
    /// Puts a bag item on in its slot; returns the sentence to show when it
    /// did not happen (the server's own words for a refusal), nil otherwise.
    var onWear: @MainActor (ItemID, WornSlot) async -> String? = { _, _ in nil }
    /// Takes the bag's piece off a slot, with the same answer.
    var onTakeOff: @MainActor (WornSlot) async -> String? = { _ in nil }
    /// Repairs a piece for the price shown; returns the sentence to show when it did not happen.
    var onRepair: @MainActor (ItemID, Int64) async -> String? = { _, _ in nil }
    var wearIsUpdating = false
    var mixingAvailable = false
    var mixNeedsRecovery = false
    var mixErrorMessage: String?
    var onMix: @MainActor (ItemID, ItemID) async -> ItemMixResponse? = { _, _ in nil }
    var onRetryMix: @MainActor () async -> ItemMixResponse? = { nil }
    /// Drinks taken but not used by a workout yet, as the last bag read said.
    var waitingDrinks: [ItemID] = []
    /// The bag shown is the last saved one, because the latest read failed.
    var bagIsLastKnown = false
    /// Drinks one from the bag; returns the sentence to show for it.
    var onDrink: @MainActor (ItemID) async -> String? = { _ in nil }
    /// The merchant's stall, which the pouch opens while it can be reached.
    var stall: InventoryStall?
    var whetstones: WhetstoneBook?

    /// An empty purse can still open the stall, to sell.
    var stallIsReachable: Bool { stall?.isReachable == true }

    /// Whether this server pays lifting XP for worn outfit pieces.
    var outfitsCount: Bool { liftingXPMultiplier != nil }

    // MARK: What is held

    /// Below nothing while the purse is short.
    var balance: Int64 { skills.kinetics?.standing ?? 0 }
    var items: [OwnedEquipmentItemPayload] { viewModel.inventoryReady ? viewModel.state.items.filter { !$0.isEquipped } : [] }
    var availableIDs: [String] {
        (balance != 0 || stallIsReachable ? [InventoryArrangement.currencyID] : []) + items.map { $0.id } + bagItems.map { "bag:\($0.itemID.rawValue)" }
            + clueScrolls.bag.entries.map(\.id)
    }
    /// How many things there is no slot for.
    var overflowCount: Int { max(0, availableIDs.count - InventoryArrangement.capacity) }
    var scope: String { "\(ReadRequestIdentity.current(settings).scope):\(settings.configurationVersion)" }
    /// The strip by the grid, when nothing is picked to mix.
    var footerNotice: String? {
        BagDrinkPresentation.footer(lastResult: place.bagNotice ?? mixErrorMessage.map { BagDrinkPresentation.Notice.other($0) },
                                    waitingDrinks: waitingDrinks, bagIsLastKnown: bagIsLastKnown)
    }

    func equipment(_ id: String?) -> OwnedEquipmentItemPayload? { items.first { $0.id == id } }
    func stack(_ id: String?) -> ItemStack? { bagItems.first { "bag:\($0.itemID.rawValue)" == id } }
    func clue(_ id: String?) -> ClueScrollBag.Entry? { id.flatMap { clueScrolls.bag.entry(for: $0) } }

    /// The number on whatever a slot holds. Nil for a thing that never wears out.
    func gearLeft(_ id: String?) -> Int? { itemID(id).flatMap { GearWear.left($0, in: gear) } }

    private func itemID(_ id: String?) -> ItemID? {
        equipment(id).map { ItemID(rawValue: $0.item.id.rawValue) } ?? stack(id)?.itemID
    }

    private func lamp(_ id: String?) -> (stack: ItemStack, grade: LampGrade)? {
        guard let stack = stack(id), let grade = LampGrade(itemID: stack.itemID) else { return nil }
        return (stack, grade)
    }

    /// Names what a slot holds for UI tests; the artwork has no text of its own.
    func contentTag(for id: String?) -> String {
        guard let id else { return "empty" }
        if id == InventoryArrangement.currencyID { return "kinetics.\(InventoryQuantity.text(balance))" }
        return id
    }

    // MARK: What it offers

    /// The menu a tapped slot opens: equipment gets Equip/Drop/Examine, a
    /// lamp gets Rub/Examine, a bag stack with a worn slot gets Wear or
    /// Wield/Examine, a Whetstone gets Use/Examine. Other bag stacks open their
    /// detail directly.
    func menuContent(for id: String?) -> (title: String, rows: [PhoneBagItemMenu.Row])? {
        if let item = equipment(id) {
            let verb = BagWearAction.verb(for: ItemID(rawValue: item.item.id.rawValue)) ?? "Equip"
            return (item.item.name,
                    PhoneBagItemMenu.rows(itemName: item.item.name, equipVerb: verb, isUpdating: isChangingKit,
                                          isBroken: gearLeft(id) == 0, canRepair: gear?.repairsStopped != true))
        }
        guard let stack = stack(id) else { return nil }
        if BagWearAction.action(for: stack.itemID) != nil,
           let rows = PhoneBagItemMenu.wearRows(for: stack.itemID, isUpdating: wearIsUpdating, isBroken: gearLeft(id) == 0,
                                                canRepair: gear?.repairsStopped != true) {
            return (ItemCatalog.name(of: stack.itemID), rows)
        }
        if mixingAvailable,
           let rows = PhoneBagItemMenu.mixRows(for: stack.itemID, isUpdating: wearIsUpdating || place.mixIsUpdating) {
            return (ItemCatalog.name(of: stack.itemID), rows)
        }
        if let lamp = lamp(id) {
            let name = LampSpendPresentation.lampName(lamp.grade)
            return (name, PhoneBagItemMenu.lampRows(lampName: name))
        }
        if stack.itemID == Whetstone.itemID, whetstones?.canUse == true {
            let name = ItemCatalog.name(of: stack.itemID)
            return (name, PhoneBagItemMenu.whetstoneRows(name: name))
        }
        return nil
    }

    var isChangingKit: Bool { viewModel.isUpdating || wearIsUpdating }

    /// The one place on the body a held thing goes, if it can be worn at all.
    func slotToWear(_ id: String?) -> WornSlot? {
        guard gearLeft(id) != 0 else { return nil }
        if equipment(id) != nil { return .weapon }
        guard let stack = stack(id), case .wear(let slot)? = BagWearAction.action(for: stack.itemID) else { return nil }
        return slot
    }

    // MARK: What each verb does

    /// Examine is the page's own, because each shows an item in its own place.
    func perform(_ action: PhoneBagItemMenu.Action, on id: String?, examine: (String) -> Void) {
        switch action {
        case .use:
            guard let stack = stack(id) else { return }
            place.mixingFrom = stack.itemID; place.bagNotice = nil; place.menuIndex = nil
        case .drink: drink(id)
        case .equip, .wear: wear(id)
        case .drop:
            guard let item = equipment(id), !viewModel.isUpdating else { return }
            place.menuIndex = nil
            place.pendingDrop = item
        // A repair is paid for on the piece's own page, where its price stands.
        case .examine, .repair:
            place.menuIndex = nil
            if let id { examine(id) }
        case .rub:
            guard let lamp = lamp(id) else { return }
            place.menuIndex = nil
            place.rub(lamp.stack)
        case .whetstone:
            place.menuIndex = nil
            place.showsWhetstone = true
        case .cancel: place.menuIndex = nil
        }
    }

    /// What the skill sheet does once the stone is at work.
    func whetstoneWasUsed(_ words: String) async {
        place.bagNotice = .other(words)
        await onBagChanged()
    }

    /// With `swapping`, whatever comes off the body is put where this came from.
    func wear(_ id: String?, swapping: Bool = false) {
        guard let id, let slot = slotToWear(id) else { return }
        let replaced = swapping ? wornID(in: slot) : nil
        if let item = equipment(id) {
            guard !viewModel.isUpdating else { return }
            place.menuIndex = nil
            place.pending = .init(id: id, slot: slot)
            keepPlace(of: id, for: replaced)
            let account = place.account
            Task {
                await viewModel.equip(copyID: item.copyID)
                guard place.account == account else { return }
                place.pending = nil
                if let replaced, viewModel.errorMessage != nil { place.landing[replaced] = nil }
            }
        } else if let stack = stack(id) {
            guard !wearIsUpdating else { return }
            place.menuIndex = nil
            place.pending = .init(id: id, slot: slot)
            keepPlace(of: id, for: replaced)
            let account = place.account
            Task {
                let notice = await onWear(stack.itemID, slot)
                guard place.account == account else { return }
                place.pending = nil
                place.wearNotice = notice
                if let replaced, notice != nil { place.landing[replaced] = nil }
            }
        }
    }

    /// What is worn in one place, by the name it would have in the bag.
    func wornID(in slot: WornSlot) -> String? { loadout.bySlot[slot].map(Self.id) }

    static func id(of occupant: WornLoadout.Occupant) -> String {
        switch occupant {
        case .barbell(let item): item.id
        case .bagItem(let itemID): "bag:\(itemID.rawValue)"
        }
    }

    var loadout: WornLoadout {
        WornLoadout(equipment: viewModel.state, bagWorn: bagWorn, liftingXPMultiplier: liftingXPMultiplier, skillGear: skillGear)
    }

    private func keepPlace(of id: String, for replaced: String?) {
        guard let replaced, let index = settings.inventoryArrangement.slots.firstIndex(of: id) else { return }
        place.landing[replaced] = index
    }

    /// Takes a piece off, into slot `index` of the bag if it is free by then.
    func takeOff(_ slot: WornSlot, landingAt index: Int? = nil) {
        guard !isChangingKit, let occupant = loadout.bySlot[slot] else { return }
        let id = Self.id(of: occupant)
        place.pending = .init(id: id, slot: slot)
        if let index { place.landing[id] = index }
        let account = place.account
        Task {
            var notice: String?
            switch occupant {
            case .barbell: await viewModel.unequip(slot: .weapon)
            case .bagItem: notice = await onTakeOff(slot)
            }
            guard place.account == account else { return }
            place.pending = nil
            place.takeOffNotice = notice
            if notice != nil || viewModel.errorMessage != nil { place.landing[id] = nil }
        }
    }

    /// The button that repairs a piece, wherever it lies. Nil while it reads
    /// 100, and for every piece while the server has repairs stopped.
    func repairVerb(_ itemID: ItemID) -> PadKitVerb? {
        guard let gear, gear.repairsStopped != true, let piece = gear.condition(of: itemID) else { return nil }
        return PadKitVerb(title: place.repairing == itemID ? GearWearCopy.repairing : GearWearCopy.repair(for: piece.repairThousandths),
                          isEnabled: !isChangingKit && !place.mixIsUpdating && gear.kineticsThousandths >= piece.repairThousandths,
                          identifier: "gear.repair") { repair(piece) }
    }

    private func repair(_ piece: GearConditionPayload) {
        guard !isChangingKit, !place.mixIsUpdating, place.repairing == nil else { return }
        place.repairNotice = nil
        place.repairing = piece.itemID
        let account = place.account
        Task {
            let notice = await onRepair(piece.itemID, piece.repairThousandths)
            guard place.account == account else { return }
            place.repairing = nil
            place.repairNotice = notice.map { GearRepairNotice(itemID: piece.itemID, text: $0) }
        }
    }

    func drop(_ item: OwnedEquipmentItemPayload) {
        Task { await viewModel.discard(copyID: item.copyID) }
    }

    /// While a change of kit, a mix or a drink is being answered, the read
    /// that follows an opened casket would be dropped, and its items with it.
    var canOpenCasket: Bool { !place.mixIsUpdating && !isChangingKit }

    /// A scroll is laid open to read by the page; a casket is shown sealed,
    /// and opens on the next tap.
    func showCasket(_ clue: ClueScrollBag.Entry) {
        place.casket = clueScrolls.sealedReward(for: clue.id, opened: { workoutID in
            onCasketOpened(workoutID)
            await onBagChanged()
        })
    }

    private func drink(_ id: String?) {
        guard let stack = stack(id), !place.mixIsUpdating, !wearIsUpdating else { return }
        place.mixingFrom = nil
        place.mixIsUpdating = true; place.bagNotice = nil; place.menuIndex = nil
        let requestScope = scope
        let owner = UUID()
        place.mixGeneration = owner
        Task {
            let notice = await onDrink(stack.itemID)
            guard place.mixGeneration == owner else { return }
            place.mixIsUpdating = false
            if scope == requestScope { place.bagNotice = notice.map { .drink($0) } }
        }
    }

    /// The tap that names the second ingredient. False when none is being asked for.
    func finishesMix(with id: String?) -> Bool {
        guard let first = place.mixingFrom else { return false }
        place.mixingFrom = nil
        if let second = stack(id) { finishMix(first: first, second: second.itemID) }
        else { place.bagNotice = .other("Nothing interesting happens.") }
        return true
    }

    /// Mixes two items, or with neither named asks again about the interrupted mix.
    func finishMix(first: ItemID?, second: ItemID?) {
        guard !place.mixIsUpdating, !wearIsUpdating else { return }
        place.mixIsUpdating = true; place.bagNotice = nil; place.menuIndex = nil
        let requestScope = scope
        let owner = UUID()
        place.mixGeneration = owner
        Task {
            let reply: ItemMixResponse?
            if let first, let second { reply = await onMix(first, second) }
            else { reply = await onRetryMix() }
            guard place.mixGeneration == owner else { return }
            place.mixIsUpdating = false
            guard scope == requestScope, let reply else { return }
            place.bagNotice = .other(reply.message)
            // Saving the new layout is what tells the page to draw it.
            settings.applyInventoryMixResult(reply)
        }
    }

    // MARK: Changing layout

    /// The iPhone's page has taken over from the iPad's. What the player chose
    /// beside the bag is open over it; what the page chose for itself is not.
    func opensOnPhone(isActive: Bool) {
        guard place.takesOver(.phone), isActive, place.choiceIsThePlayers, case .held(let id)? = place.choice,
              place.casket == nil, place.rubbingLamp == nil, place.pendingDrop == nil, place.menuIndex == nil,
              place.mixingFrom == nil, !place.showsOverflow, !place.showsLampRecovery, !place.showsStall, !place.showsWhetstone else { return }
        if equipment(id) != nil { place.examinedCopyID = id }
        else if let stack = stack(id) { place.selectedBagItem = .init(stack: stack) }
        else if clue(id)?.kind == .scroll { place.readingClueID = id }
    }

    /// The iPad's page has taken over from the iPhone's. What was open over the
    /// bag is chosen beside it. A choice from before that the player has since
    /// closed stays on show, but would not open again on the way back.
    func opensOnPad() {
        guard place.takesOver(.pad) else { return }
        if let id = place.pendingDrop?.id ?? place.examinedCopyID ?? place.readingClueID
            ?? place.selectedBagItem.map({ "bag:\($0.stack.itemID.rawValue)" }) {
            place.choose(.held(id))
        } else if place.choice != nil {
            place.choose(place.choice, byPlayer: false)
        }
        place.examinedCopyID = nil
        place.readingClueID = nil
        place.selectedBagItem = nil
    }

    // MARK: Where things lie

    /// The saved layout, brought up to date with what is held once both reads
    /// can say what has gone.
    func reconciledArrangement() -> InventoryArrangement {
        var canonical = settings.inventoryArrangement
        // A refresh has not established item absence until both reads succeed.
        if skills.kinetics != nil, !skills.isLoading, skills.errorMessage == nil,
           viewModel.inventoryReady, !viewModel.isLoading, !viewModel.isUpdating, viewModel.errorMessage == nil,
           bagReady, !bagIsLoading,
           InventoryReadFreshness.canReconcile(companionAcceptedAt: settings.inventoryCompanionAcceptedAt,
               equipmentReadStartedAt: viewModel.lastSuccessfulReadStartedAt,
               skillsReadStartedAt: skills.lastSuccessfulReadStartedAt) {
            canonical = canonical.mappingLegacyEquipmentKeys(to: items)
            canonical.reconcile(availableIDs: clueScrolls.bag.reconcilableIDs(availableIDs, placed: canonical.slots),
                                landing: place.landing)
            place.landing = place.landing.filter { !canonical.slots.contains($0.key) }
            settings.saveInventoryArrangement(canonical)
        }
        if let index = place.menuIndex, menuContent(for: canonical.slots[index]) == nil { place.menuIndex = nil }
        return canonical
    }

    /// The layout with `id` moved, or nil when nothing moves.
    func moved(_ id: String, to index: Int, in arrangement: InventoryArrangement) -> InventoryArrangement? {
        guard availableIDs.contains(id) else { return nil }
        var next = arrangement
        guard next.move(id, to: index) else { return nil }
        settings.saveInventoryArrangement(next)
        return next
    }

    /// The player has gone to another page.
    func left() {
        place.menuIndex = nil; place.pendingDrop = nil; place.readingClueID = nil; place.selectedBagItem = nil
        place.mixingFrom = nil; place.bagNotice = nil; place.repairNotice = nil; place.showsStall = false
        // Part of the iPad's page, and sheets of their own over the iPhone's.
        if place.shown == .pad { place.showsOverflow = false; place.showsLampRecovery = false }
        // One being used stays until its answer has come.
        if whetstones?.isSending != true { place.showsWhetstone = false }
        // An opening one stays, so its items are there to come back to.
        if place.casket?.chest.reveal.isShut == true { place.casket = nil }
    }
}

/// Draws whatever a slot holds, on either page.
struct InventoryBagArt: View {
    let bag: InventoryBag
    @ObservedObject var clueScrolls: PhoneClueScrollStore
    let id: String?
    /// The size of a stack's count in the house face, where the page sets its
    /// own. Zero for a row that says it in words.
    var countSize: CGFloat?

    init(bag: InventoryBag, id: String?, countSize: CGFloat? = nil) {
        self.bag = bag
        clueScrolls = bag.clueScrolls
        self.id = id
        self.countSize = countSize
    }

    @ViewBuilder
    var body: some View {
        if id == InventoryArrangement.currencyID {
            KineticsInventoryIcon(balance: bag.balance, artScale: 1.3)
        } else if let stack = bag.stack(id) {
            Group {
                if let countSize { counted(stack, size: countSize) }
                else { PhoneBagItemArt(stack: stack, fit: .slot) }
            }
            .gearLeft(bag.gearLeft(id), size: leftSize)
        } else if let id, let entry = clueScrolls.bag.entry(for: id) {
            PhoneClueScrollArt(entry: entry, fit: .slot)
                .opacity(clueScrolls.openingIDs.contains(id) ? 0.45 : 1)
        } else if let item = bag.equipment(id) {
            ItemSlotArtwork(assetName: item.item.assetName, interpolation: .none)
                .gearLeft(bag.gearLeft(id), size: leftSize)
        } else if let id, let art = InventoryArrangement.unreadArt(for: id, clues: clueScrolls.bag,
                                                                   equipmentWasRead: bag.viewModel.inventoryReady) {
            ItemSlotArtwork(assetName: art, interpolation: .none).opacity(0.45)
        }
    }

    /// A row says a stack's count in words, and still shows what the piece has left.
    private var leftSize: CGFloat { countSize.flatMap { $0 > 0 ? $0 : nil } ?? 13 }

    private func counted(_ stack: ItemStack, size: CGFloat) -> some View {
        ItemArtwork(itemID: stack.itemID, fit: .slot)
            .overlay(alignment: .bottomTrailing) {
                if stack.quantity > 1, size > 0 {
                    IronroadStyle.numberText(CountFormat.whole(stack.quantity), size: size)
                        .foregroundStyle(IronroadStyle.cream)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(IronroadStyle.background, in: RoundedRectangle(cornerRadius: 3))
                        .padding(5)
                }
            }
    }
}

extension View {
    /// Runs `reconcile` whenever something that decides where things lie in
    /// the bag has changed, and lets go of what a change of account, of page or
    /// of the server's switches has made meaningless.
    func keepsInventory(_ bag: InventoryBag, isActive: Bool, cancelDrag: @escaping () -> Void,
                        adopt: @escaping (InventoryArrangement) -> Void,
                        reconcile: @escaping () -> Void) -> some View {
        modifier(KeepsInventory(bag: bag, isActive: isActive, cancelDrag: cancelDrag, adopt: adopt, reconcile: reconcile))
    }
}

private struct KeepsInventory: ViewModifier {
    let bag: InventoryBag
    let isActive: Bool
    let cancelDrag: () -> Void
    let adopt: (InventoryArrangement) -> Void
    let reconcile: () -> Void
    @ObservedObject private var viewModel: PhoneEquipmentViewModel
    @ObservedObject private var skills: SkillGridViewModel
    @ObservedObject private var settings: ConnectionSettings
    @ObservedObject private var clueScrolls: PhoneClueScrollStore

    init(bag: InventoryBag, isActive: Bool, cancelDrag: @escaping () -> Void,
         adopt: @escaping (InventoryArrangement) -> Void, reconcile: @escaping () -> Void) {
        self.bag = bag
        self.isActive = isActive
        self.cancelDrag = cancelDrag
        self.adopt = adopt
        self.reconcile = reconcile
        viewModel = bag.viewModel
        skills = bag.skills
        settings = bag.settings
        clueScrolls = bag.clueScrolls
    }

    func body(content: Content) -> some View {
        let place = bag.place
        content
            .onChange(of: settings.inventoryArrangementRevision) { _, _ in
                cancelDrag()
                // Companion order can be newer than this screen's last item read.
                // Applying it must not infer deletions from older local facts.
                adopt(settings.inventoryArrangement)
            }
            .onChange(of: bag.bagReady) { _, _ in reconcile() }
            .onChange(of: clueScrolls.bag) { _, clues in
                if let reading = place.readingClueID, clues.entry(for: reading)?.kind != .scroll { place.readingClueID = nil }
                // Opened from the workout's result or its row in the Log instead.
                if let chest = place.casket?.chest.reveal, chest.isShut,
                   !clues.entries.contains(where: { $0.kind == .casket(workoutID: chest.dropID) }) { place.casket = nil }
                reconcile()
            }
            .onChange(of: bag.bagIsLoading) { _, loading in if !loading { reconcile() } }
            .onChange(of: bag.availableIDs, initial: true) { _, _ in reconcile() }
            .onChange(of: skills.isLoading) { _, loading in if !loading { reconcile() } }
            .onChange(of: viewModel.hasLoadedOnce) { _, _ in reconcile() }
            .onChange(of: viewModel.isLoading) { _, loading in if !loading { reconcile() } }
            .onChange(of: viewModel.isUpdating) { _, updating in if !updating { reconcile() } }
            .onChange(of: isActive) { _, active in if !active { cancelDrag(); bag.left() } }
            .onChange(of: bag.mixingAvailable) { _, available in if !available { place.mixingFrom = nil } }
            // A workout can use the boost with the bag left open: the last result must not go on promising it.
            .onChange(of: bag.waitingDrinks) { _, waiting in
                place.bagNotice = BagDrinkPresentation.lastResult(place.bagNotice, nowWaiting: waiting)
            }
            .onChange(of: settings.configurationVersion) { _, _ in
                place.clear()
                cancelDrag()
                reconcile()
            }
    }
}
