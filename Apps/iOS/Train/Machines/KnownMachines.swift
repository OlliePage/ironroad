import Foundation
import IronroadCore

/// The machines this device has joined, the newest first, and what stood on each
/// when a workout on it was last kept. It never leaves the device.
@MainActor
struct KnownMachines {
    private struct Kept: Codable {
        let id: UUID
        /// Missing in one kept by a build that joined only rowing machines.
        var kind: MachineKind?
        var counted: MachineFigures?
        var countedAt: Date?
    }

    static let most = 10
    /// By then the monitor has gone to sleep, and begins from nothing.
    private static let remembersFor = 2.0 * 3_600
    private static let place = "ironroad.train.machines"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var kept: [Kept] {
        get { defaults.data(forKey: Self.place).flatMap { try? JSONDecoder().decode([Kept].self, from: $0) } ?? [] }
        nonmutating set { if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: Self.place) } }
    }

    func ids(for kind: MachineKind) -> [UUID] { kept.filter { ($0.kind ?? .rowing) == kind }.map(\.id) }

    func joined(_ id: UUID, as kind: MachineKind) {
        let all = kept
        var machine = all.first { $0.id == id } ?? Kept(id: id)
        machine.kind = kind
        kept = [machine] + all.filter { $0.id != id }.prefix(Self.most - 1)
    }

    /// These are part of a workout now, so nobody is asked about them again.
    func count(_ figures: MachineFigures, on id: UUID, at now: Date) {
        kept = kept.map { $0.id == id ? Kept(id: id, kind: $0.kind, counted: figures, countedAt: now) : $0 }
    }

    func counted(on id: UUID, at now: Date) -> MachineFigures? {
        guard let machine = kept.first(where: { $0.id == id }), let at = machine.countedAt,
              (0..<Self.remembersFor).contains(now.timeIntervalSince(at)) else { return nil }
        return machine.counted
    }
}
