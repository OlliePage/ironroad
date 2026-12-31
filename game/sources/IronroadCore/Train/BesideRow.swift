import Foundation

/// Sent only by recorders which can take a Watch command. Live distance and
/// pace are already in Race. Keep the extra message small for the iPad link.
public struct BesideRow: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case setup, live, finish }
    /// The device recording the row, even when its invitation travels through a phone.
    public enum Recorder: String, Codable, Sendable { case pad = "p", phone = "f" }
    public let recorder: Recorder?
    public let phase: Phase
    public let plannedMetres: Double?
    public let previousSeconds: Double?
    public let rowerConnected: Bool
    public let xpWaiting: Int?
    public let rivalName: String?
    /// A confirmed meeting to check after Save. The receipt decides what was earned.
    public let canReceiveDrop: Bool?

    enum CodingKeys: String, CodingKey {
        case phase = "p", plannedMetres = "m", previousSeconds = "s", rowerConnected = "c", xpWaiting = "x", recorder = "r", rivalName = "n", canReceiveDrop = "d"
    }

    public init(phase: Phase, plannedMetres: Double? = nil, previousSeconds: Double? = nil, rowerConnected: Bool = false, xpWaiting: Int? = nil,
                recorder: Recorder? = nil, rivalName: String? = nil, canReceiveDrop: Bool? = nil) {
        self.rivalName = rivalName
        self.canReceiveDrop = phase == .finish && canReceiveDrop == true ? true : nil
        self.recorder = recorder
        self.phase = phase
        self.plannedMetres = plannedMetres
        self.previousSeconds = previousSeconds
        self.rowerConnected = rowerConnected
        self.xpWaiting = xpWaiting
    }
}

public enum BesideRowAction: String, Codable, Sendable {
    case start, pause, resume, finish, save, keepGoing, discard
}

/// A button press names the clock it came from. A command from before a
/// pause/resume, a different player or an earlier finish must never be replayed.
public struct BesideRowCommand: Codable, Sendable {
    public let action: BesideRowAction
    public let at: Date
    private let workoutID: String
    private let player: String?
    private let countsFrom: Date
    private let pausedAt: Date?
    private let phase: BesideRow.Phase?
    private let v: Int

    public init(_ state: BesideState, action: BesideRowAction, at: Date) {
        self.action = action
        self.at = at
        workoutID = state.workoutID
        player = state.player
        countsFrom = state.countsFrom
        pausedAt = state.pausedAt
        phase = state.row?.phase
        v = state.v
    }

    public var data: Data? { try? JSONEncoder().encode(self) }

    public init?(_ data: Data) {
        guard data.count <= BesideState.mostBytes, let decoded = try? JSONDecoder().decode(Self.self, from: data),
              decoded.v == BesideState.version, decoded.phase != nil else { return nil }
        self = decoded
    }

    public func applies(to state: BesideState, now: Date) -> Bool {
        guard let phase, phase == state.row?.phase, state.kind == .row, !state.ended,
              !workoutID.isEmpty, workoutID == state.workoutID, player == state.player,
              abs(now.timeIntervalSince(at)) <= 8, countsFrom == state.countsFrom, pausedAt == state.pausedAt else { return false }
        switch action {
        case .start: return phase == .setup && pausedAt != nil
        case .pause: return phase == .live && pausedAt == nil
        case .resume: return phase == .live && pausedAt != nil
        case .finish: return phase == .live
        case .save, .keepGoing, .discard: return phase == .finish && pausedAt != nil
        }
    }

    /// The iPhone may carry an iPad workout. It checks its player's mark
    /// before returning a command to the paired iPad on the private link.
    public func relayed(for state: BesideState) -> Self {
        .init(state, action: action, at: at)
    }
}
