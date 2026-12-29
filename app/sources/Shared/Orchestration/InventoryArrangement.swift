import Foundation
import IronroadCore

/// Stable item identities keep a changing coin balance in its chosen slot.
struct InventoryArrangement: Codable, Equatable, Sendable {
    static let capacity = 28
    static let currencyID = "kinetics"
    private var preferredCurrencySlot: Int?
    private(set) var slots: [String?] = Array(repeating: nil, count: capacity)

    var isValid: Bool {
        let occupied = slots.compactMap { $0 }
        return slots.count == Self.capacity && Set(occupied).count == occupied.count
            && (preferredCurrencySlot.map { (0..<Self.capacity).contains($0) } ?? true)
            && occupied.allSatisfy { !$0.isEmpty && $0.utf8.count <= 128 }
    }

    /// `landing` names the slot a piece taken off is to come back to, if it is still free.
    mutating func reconcile(availableIDs: [String], landing: [String: Int] = [:]) {
        if !isValid { self = .init() }
        if let index = slots.firstIndex(of: Self.currencyID) { preferredCurrencySlot = index }
        let available = Set(availableIDs)
        slots = slots.map { $0.flatMap { available.contains($0) ? $0 : nil } }
        for id in availableIDs where !slots.contains(id) {
            let preferred = (id == Self.currencyID ? preferredCurrencySlot : landing[id])
                .flatMap { slots.indices.contains($0) && slots[$0] == nil ? $0 : nil }
            guard let index = preferred ?? slots.firstIndex(of: nil) else { break }
            slots[index] = id
        }
    }

    /// Partial readers may discover items, but cannot establish absence for
    /// companion-only items or a newer read on the other device.
    mutating func includeMissing(availableIDs: [String]) {
        reconcile(availableIDs: slots.compactMap { $0 } + availableIDs)
    }

    /// The Watch's `includeMissing` path never establishes absence (see
    /// above), so a raw legacy key such as `"ironbound_barbell"` is never
    /// cleared there — it would sit at its old slot forever while
    /// `includeMissing` also discovers the real copy id and places it in a
    /// second slot, showing the same item twice and persisting that
    /// duplicate on the next move. Resolving legacy keys first, in the same
    /// call, is what keeps the Watch's read-only reordering path consistent
    /// with `PhoneInventoryScreen.reconcile()`, which does the same two
    /// steps in the same order.
    mutating func includeMissing(
        availableIDs: [String],
        resolvingLegacyKeysAgainst copies: [OwnedEquipmentItemPayload]
    ) {
        self = mappingLegacyEquipmentKeys(to: copies)
        includeMissing(availableIDs: availableIDs)
    }

    /// Hide facts known by a partial reader without changing canonical order
    /// or freeing those positions for newly discovered identities.
    func projected(hidingIDs: Set<String>) -> Self {
        var projection = self
        projection.slots = slots.map { $0.flatMap { hidingIDs.contains($0) ? nil : $0 } }
        return projection
    }

    /// A mix establishes absence only for its consumed bag inputs. Equipment,
    /// currency, clues and other stacks retain their canonical positions until
    /// their own fresh readers can reconcile them. Call on the latest layout.
    mutating func replaceAfterMix(inputs: [String], output: String, availableBagIDs: [String]) {
        let alreadyPlaced = slots.contains(output)
        let consumed = inputs.filter { $0.hasPrefix(BagInventoryProjection.idPrefix) && !availableBagIDs.contains($0) }
        let preferred = consumed.first { id in
            guard let item = BagInventoryProjection.stackItemID(fromBagID: id) else { return false }
            return ItemCatalog.item(item)?.kind == .potion
        } ?? consumed.first
        let target = preferred.flatMap { slots.firstIndex(of: $0) }
        slots = slots.map { $0.flatMap { consumed.contains($0) ? nil : $0 } }
        if !alreadyPlaced, let target { slots[target] = output }
        includeMissing(availableIDs: availableBagIDs)
    }

    /// The picture that stands in for a placed item until the reading that
    /// lists it arrives. Nil once it has: an item still missing then has gone.
    static func unreadArt(for id: String, clues: ClueScrollBag, equipmentWasRead: Bool) -> String? {
        if clues.mayHold(id) { return "NavQuests" }
        guard !equipmentWasRead else { return nil }
        // A held copy is named by its item and the workout it came from.
        return EquipmentCatalog.all.first { id == $0.id.rawValue || id.hasPrefix($0.id.rawValue + "@") }?.assetName
    }

    @discardableResult
    mutating func move(_ id: String, to destination: Int) -> Bool {
        guard isValid, slots.indices.contains(destination),
              let source = slots.firstIndex(of: id), source != destination else { return false }
        slots.swapAt(source, destination)
        if let index = slots.firstIndex(of: Self.currencyID) { preferredCurrencySlot = index }
        return true
    }

    /// The bag key format changed from an item id to a copy id once the same
    /// item could be owned more than once (spec: "Copy identifier"). A slot
    /// still holding the old, pre-repeat-drops key is remapped to the oldest
    /// held copy of that item that is not already sitting in another slot —
    /// an old Watch build can write a legacy key back into a layout that
    /// already has that item's oldest copy placed elsewhere, and mapping both
    /// to the same copy id would duplicate it, fail `isValid`, and reset the
    /// player's whole bag (fixer pass). When every held copy of the item is
    /// already placed, the slot is cleared instead; several legacy slots of
    /// the same item are resolved oldest-first, one copy id per slot. A
    /// legacy key with no held copy at all is left exactly as it is — still
    /// the raw item id — for `reconcile(availableIDs:)` to clear.
    func mappingLegacyEquipmentKeys(to copies: [OwnedEquipmentItemPayload]) -> InventoryArrangement {
        var result = self
        for legacyID in EquipmentItemID.allCases {
            let legacySlotIndices = result.slots.indices.filter { result.slots[$0] == legacyID.rawValue }
            guard !legacySlotIndices.isEmpty else { continue }
            let orderedCopies = copies
                .filter { $0.item.id == legacyID }
                .sorted { ($0.acquiredAt, $0.sourceWorkoutID) < ($1.acquiredAt, $1.sourceWorkoutID) }
            guard !orderedCopies.isEmpty else { continue }
            for slotIndex in legacySlotIndices {
                let placed = Set(result.slots.compactMap { $0 })
                result.slots[slotIndex] = orderedCopies.first { !placed.contains($0.copyID) }?.copyID
            }
        }
        return result
    }
}

enum KineticsInventoryStage: String, CaseIterable, Sendable {
    case single, three, pile, light, full, overflowing

    init(balance: Int64) {
        switch balance {
        case ...1: self = .single
        case 2...3: self = .three
        case 4...15: self = .pile
        case 16...59: self = .light
        case 60...249: self = .full
        default: self = .overflowing
        }
    }

    var assetName: String {
        switch self {
        case .single: "KineticCoin"
        case .three: "KineticsThreeCoins"
        case .pile: "KineticsCoinPile"
        case .light: "KineticsLightPouch"
        case .full: "KineticsFullPouch"
        case .overflowing: "KineticsOverflowingPouch"
        }
    }

    /// Approved artwork has different transparent margins; these are the review's relative sizes.
    var relativeWidth: Double {
        switch self {
        case .single: 28.0 / 61
        case .three: 44.0 / 61
        case .pile: 47.0 / 61
        case .light: 58.0 / 61
        case .full: 51.0 / 61
        case .overflowing: 1
        }
    }
}

enum InventoryQuantity {
    /// Below nothing only for a purse that is short.
    static func text(_ value: Int64) -> String {
        if value < 0 { return "-" + text(Int64(min(value.magnitude, UInt64(Int64.max)))) }
        if value >= 1_000_000 { return "\(value / 1_000_000)m" }
        if value >= 10_000 { return "\(value / 1_000)k" }
        return String(value)
    }
}

/// Both devices advance a logical revision. Concurrent edits use a fixed
/// writer ordering, so delivery order never changes the eventual result.
struct InventoryArrangementTransfer: Codable, Equatable, Sendable {
    enum Writer: String, Codable, Sendable { case phone, watch }
    var revision: Int64 = 0
    var arrangement = InventoryArrangement()
    var writer: Writer = .phone
    var isValid: Bool { revision >= 0 && revision < Int64.max && arrangement.isValid }

    init(revision: Int64 = 0, arrangement: InventoryArrangement = .init(), writer: Writer = .phone) {
        self.revision = revision
        self.arrangement = arrangement
        self.writer = writer
    }

    private enum CodingKeys: String, CodingKey { case revision, arrangement, writer }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        revision = try values.decode(Int64.self, forKey: .revision)
        arrangement = try values.decode(InventoryArrangement.self, forKey: .arrangement)
        writer = try values.decodeIfPresent(Writer.self, forKey: .writer) ?? .phone
    }

    func isNewer(than other: Self) -> Bool {
        guard isValid else { return false }
        return revision > other.revision
            || (revision == other.revision && writer == .phone && other.writer == .watch)
    }
}

/// A Watch may change presentation order only in its currently paired account
/// and connection epoch. No credentials or equipment mutations are representable.
struct InventoryArrangementWatchTransfer: Codable, Equatable, Sendable {
    let scope: String
    let companionGeneration: Int64
    let inventory: InventoryArrangementTransfer

    var isValid: Bool {
        !scope.isEmpty && scope.utf8.count <= 256 && companionGeneration >= 0
            && inventory.isValid && inventory.writer == .watch
    }

    func matches(scope: String, companionGeneration: Int64) -> Bool {
        isValid && self.scope == scope && self.companionGeneration == companionGeneration
    }
}

/// A read already in flight when a companion layout arrived cannot establish
/// that one of its identities has disappeared. Dates are local read barriers,
/// never cross-device revision ordering.
enum InventoryReadFreshness {
    static func canReconcile(companionAcceptedAt: Date?, equipmentReadStartedAt: Date?,
                             skillsReadStartedAt: Date?) -> Bool {
        guard let barrier = companionAcceptedAt else { return true }
        guard let equipment = equipmentReadStartedAt, let skills = skillsReadStartedAt else { return false }
        return equipment > barrier && skills > barrier
    }
}
