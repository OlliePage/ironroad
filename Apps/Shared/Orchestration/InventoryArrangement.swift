import Foundation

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

    mutating func reconcile(availableIDs: [String]) {
        if !isValid { self = .init() }
        if let index = slots.firstIndex(of: Self.currencyID) { preferredCurrencySlot = index }
        let available = Set(availableIDs)
        slots = slots.map { $0.flatMap { available.contains($0) ? $0 : nil } }
        for id in availableIDs where !slots.contains(id) {
            let preferred = id == Self.currencyID ? preferredCurrencySlot.flatMap { slots[$0] == nil ? $0 : nil } : nil
            guard let index = preferred ?? slots.firstIndex(of: nil) else { break }
            slots[index] = id
        }
    }

    @discardableResult
    mutating func move(_ id: String, to destination: Int) -> Bool {
        guard isValid, slots.indices.contains(destination),
              let source = slots.firstIndex(of: id), source != destination else { return false }
        slots.swapAt(source, destination)
        if let index = slots.firstIndex(of: Self.currencyID) { preferredCurrencySlot = index }
        return true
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
    static func text(_ value: Int64) -> String {
        let value = max(0, value)
        if value >= 1_000_000 { return "\(value / 1_000_000)m" }
        if value >= 10_000 { return "\(value / 1_000)k" }
        return String(value)
    }
}

/// Phone owns the monotonic layout revision; Watch never sends a competing arrangement.
struct InventoryArrangementTransfer: Codable, Equatable, Sendable {
    var revision: Int64 = 0
    var arrangement = InventoryArrangement()
    var isValid: Bool { revision >= 0 && revision < Int64.max && arrangement.isValid }
}
