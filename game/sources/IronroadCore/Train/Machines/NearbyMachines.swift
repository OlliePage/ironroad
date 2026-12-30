import Foundation

/// Among nearby machines for this exercise, show those used before first.
/// Others stay in the list for manual selection because a signal can be wrong.
public struct NearbyMachines: Sendable {
    /// Why a machine is not offered by itself.
    public enum Doubt: Equatable, Sendable { case isFar, isOtherSort }

    public struct Row: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let title: String
        /// The end of a Concept2's serial number, which its own screen shows.
        public let digits: String?
        public let isKnown: Bool
        public let doubt: Doubt?

        public init(id: UUID, title: String, digits: String?, isKnown: Bool, doubt: Doubt? = nil) {
            self.id = id
            self.title = title
            self.digits = digits
            self.isKnown = isKnown
            self.doubt = doubt
        }
    }

    /// The services that a gym machine calls out: Concept2's own three, and the common standard's.
    public static let services = ["CE060030-43E5-11E4-916C-0800200C9A66", "CE060000-43E5-11E4-916C-0800200C9A66", "CE060010-43E5-11E4-916C-0800200C9A66", "1826"]

    /// Whether something that calls out nearby is a gym machine. Some of Life Fitness's say
    /// only their name, and the player's own choice then says what they are.
    public static func belongs(name: String?, services: [String]) -> Bool {
        name?.hasPrefix("LF") == true || services.contains { Self.services.contains($0.uppercased()) }
    }

    /// What a machine of the common standard says it is as it calls out: a byte of flags, then two with a bit for each sort
    /// (Fitness Machine Service 1.0, section 3.1). Nil where it does not say. Empty for a sort that is not here, as a stair climber.
    public static func kinds(called bytes: [UInt8]) -> Set<MachineKind>? {
        guard bytes.count >= 3 else { return nil }
        let bits = bytes.number(1..<3), sorts: [(bit: Int, kind: MachineKind)] = [(0, .running), (4, .rowing), (5, .cycling)]
        // Six sorts have a bit. With none of them set it has said nothing.
        guard bits & 0b11_1111 != 0 else { return nil }
        return Set(sorts.filter { bits >> $0.bit & 1 == 1 }.map(\.kind))
    }

    private struct Heard {
        var name: String?
        var isConcept2 = false
        /// Smoothed, in dBm. Nil until the phone has said how strong it was.
        var signal: Double?
        /// Until a signal says otherwise.
        var isNear = true
        var isOtherSort = false
        var at: Date
    }

    private static let goneSeconds = 6.0
    /// A row must not move from under a finger.
    private static let sortSeconds = 2.0
    private static let newest = 0.3
    /// In dBm. Within about two metres, and well beyond that: between them it stays what it was, so that nothing flickers.
    /// Worked out and not measured. No gym has been measured yet.
    private static let nearSignal = -75.0, farSignal = -82.0
    private static let longestName = 24

    private var machines: [UUID: Heard] = [:]
    private var order: [UUID] = []
    private var sortedAt: Date?

    public init() {}

    /// - Parameter signal: in dBm, below 0. Apple's 127 means that it is not known.
    /// - Parameter isOtherSort: what it says of itself is not for this exercise. Nil where it does not say.
    public mutating func heard(id: UUID, name: String?, isConcept2: Bool, signal: Int, isOtherSort: Bool? = nil, at now: Date) {
        var machine = machines[id] ?? Heard(at: now)
        // Not every call carries the name.
        machine.name = name ?? machine.name
        machine.isConcept2 = machine.isConcept2 || isConcept2 || name?.hasPrefix("PM5") == true
        machine.isOtherSort = isOtherSort ?? machine.isOtherSort
        machine.at = now
        if signal < 0 {
            let first = machine.signal == nil, smooth = machine.signal.map { Self.newest * Double(signal) + (1 - Self.newest) * $0 } ?? Double(signal)
            machine.signal = smooth
            machine.isNear = smooth >= (first || !machine.isNear ? Self.nearSignal : Self.farSignal)
        }
        machines[id] = machine
    }

    public mutating func rows(known: [UUID], now: Date) -> [Row] {
        machines = machines.filter { now.timeIntervalSince($0.value.at) < Self.goneSeconds }
        func isBefore(_ one: UUID, _ other: UUID) -> Bool {
            let ranks = [one, other].map { id in
                let priority = switch machines[id].flatMap(Self.doubt) {
                case nil: known.contains(id) ? 0 : 1
                case .isFar: 2
                case .isOtherSort: 3
                }
                return (priority, -(machines[id]?.signal ?? -.greatestFiniteMagnitude), id.uuidString)
            }
            return ranks[0] < ranks[1]
        }
        order = order.filter { machines[$0] != nil }
        if order.isEmpty { sortedAt = nil }
        if let sortedAt, abs(now.timeIntervalSince(sortedAt)) < Self.sortSeconds {
            order = order + Set(machines.keys).subtracting(order).sorted(by: isBefore)
        } else {
            order = machines.keys.sorted(by: isBefore)
            sortedAt = now
        }
        return order.compactMap { id in
            machines[id].map {
                Row(id: id, title: Self.title($0), digits: Self.digits($0), isKnown: known.contains(id), doubt: Self.doubt($0))
            }
        }
    }

    private static func doubt(_ machine: Heard) -> Doubt? { machine.isOtherSort ? .isOtherSort : machine.isNear ? nil : .isFar }

    private static func title(_ machine: Heard) -> String {
        guard !machine.isConcept2 else { return "Concept2" }
        let name = (machine.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Machine" : String(name.prefix(longestName))
    }

    /// "PM5 430501610 Row" gives "1610".
    private static func digits(_ machine: Heard) -> String? {
        guard machine.isConcept2, let name = machine.name else { return nil }
        let serial = name.split(separator: " ").first { $0.count >= 4 && $0.allSatisfy { $0.isASCII && $0.isNumber } }
        return serial.map { String($0.suffix(4)) }
    }
}
