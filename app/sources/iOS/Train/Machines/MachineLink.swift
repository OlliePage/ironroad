import Foundation
import IronroadCore

/// The radio, as the rest of the app knows it. It carries out the commands of
/// `MachineLinkRules`, passes on what it hears, and works nothing out.
@MainActor
protocol MachineLink: AnyObject {
    var onInput: ((MachineLinkInput) -> Void)? { get set }
    /// A machine nearby called out.
    var onHeard: ((HeardMachine) -> Void)? { get set }
    var onPacket: ((MachinePacket) -> Void)? { get set }
    /// What the player is about to do, which says whose figures to listen to.
    var kind: MachineKind { get set }
    func perform(_ command: MachineLinkCommand)
}

/// One call of a machine nearby.
struct HeardMachine {
    let id: UUID
    let name: String?
    let isConcept2: Bool
    /// In dBm.
    let signal: Int
    /// What it says it is, where it does (`NearbyMachines.kinds`).
    var kinds: Set<MachineKind>?
}
