#if DEBUG
import Foundation
import IronroadCore

/// A gym machine that is not there, for tests and for the practice phone, which has
/// no Bluetooth. A test says each figure itself; with `--ironroad-machine=<script>`
/// the machine goes by itself, a rower at 4 m/s, by the clock on the wall, so that
/// it has gone on when the app is closed and opened again.
@MainActor
final class ScriptedMachineLink: MachineLink {
    enum Script: String {
        /// Somebody rows from the moment it is joined.
        case good
        /// A piece of 2,000 m that the last person did not finish, and then the player's.
        case leftover
        /// As `good`, with the link gone from 60 seconds to 90. Apple's questions at the first START take the time before.
        case drop30
        /// It moves, and never says how far.
        case noDistance
        case off, refused, nothing
        /// The wrong sort of machine.
        case ski
        /// A belt at 10 km/h, which says what it is, and one that says only its name.
        case treadmill, lfTreadmill
        /// The first of them, with another beside it.
        case twoTreadmills
        /// The first of them held at 1,240 m, for a photograph.
        case heldTreadmill
        /// Joined by its name, and it shares nothing.
        case lfSilent
        /// A bike at 30 km/h, 90 turns a minute and 200 watts.
        case bike
        /// Its watts and its turns, and never how far, as a Wattbike.
        case wattsBike
        /// A Concept2's, which sends only the average of its watts.
        case concept2Bike

        var kind: MachineKind {
            switch self {
            case .treadmill, .lfTreadmill, .twoTreadmills, .heldTreadmill, .lfSilent: .running
            case .bike, .wattsBike, .concept2Bike: .cycling
            default: .rowing
            }
        }

        var speed: Double {
            switch kind {
            case .running: 10 / 3.6
            case .cycling: 30 / 3.6
            case .rowing, .skiing: ScriptedMachineLink.speed
            }
        }

        /// What it calls itself, and whether it calls out as a Concept2.
        var name: (words: String, isConcept2: Bool) {
            switch self {
            case .treadmill, .twoTreadmills, .heldTreadmill: ("Treadmill 7", false)
            case .lfTreadmill, .lfSilent: ("LF 4021", false)
            case .bike: ("Bike 12", false)
            case .wattsBike: ("Wattbike 3", false)
            case .concept2Bike: ("PM5 430501610 Bike", true)
            default: ("PM5 430501610 Row", true)
            }
        }
    }

    var onInput: ((MachineLinkInput) -> Void)?
    var onHeard: ((HeardMachine) -> Void)?
    var onPacket: ((MachinePacket) -> Void)?
    var kind = MachineKind.rowing
    /// All that was asked of it, in order.
    private(set) var asked: [MachineLinkCommand] = []
    /// Whether it answers a tap.
    var answers = true

    static let machine = UUID(uuidString: "00000000-0000-0000-0000-000000001610")!, other = UUID(uuidString: "00000000-0000-0000-0000-000000000042")!
    nonisolated static let speed = 4.0

    private let script: Script?
    private var playing: Task<Void, Never>?
    private var isLooking = false, isJoined = false
    /// It was joined before, in this app or in the one that was closed.
    private var isKnown = false
    /// When the piece on it began. Kept, because a real machine goes on without the app.
    private static let beganKey = "ironroad.machine-script.began"

    /// With no script it says only what a test has it say.
    init(_ script: Script? = nil) { self.script = script }

    static func asked(in arguments: [String] = ProcessInfo.processInfo.arguments) -> ScriptedMachineLink? {
        let name = "--ironroad-machine="
        return arguments.first { $0.hasPrefix(name) }.flatMap { Script(rawValue: String($0.dropFirst(name.count))) }.map { ScriptedMachineLink($0) }
    }

    func perform(_ command: MachineLinkCommand) {
        asked.append(command)
        guard let script else { return }
        switch command {
        case .startRadio:
            switch script {
            case .off: onInput?(.blocked(.bluetoothOff))
            case .refused: onInput?(.blocked(.notAllowed))
            default: onInput?(.ready)
            }
        case .look, .lookAgain: isLooking = script != .nothing
        case .stopLooking: isLooking = false
        case .join(let id), .rejoin(let id):
            if command == .rejoin(id) { isKnown = true }
            guard answers, !isJoined, !isAway else { break }
            guard script != .lfSilent else { return miss(id, .noFigures) }
            // A Concept2 is asked what it is only once it is joined.
            guard script.name.isConcept2 || script.kind == kind else { return miss(id, .otherKind) }
            isJoined = true
            // One left from an earlier trial is nobody's.
            if !isKnown { began = Date() }
            isKnown = true
            onInput?(.linked(id))
        case .leave:
            (isJoined, isKnown) = (false, false)
            began = nil
        }
        play()
    }

    /// A moment later, as a radio's answer is.
    private func miss(_ id: UUID, _ why: MachineMiss) {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            self?.onInput?(.failed(id, why))
        }
    }

    private func play() {
        guard playing == nil else { return }
        playing = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                self?.turn()
            }
        }
    }

    private var began: Date? {
        get { UserDefaults.standard.object(forKey: Self.beganKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: Self.beganKey) }
    }
    private var seconds: Double { began.map { Date().timeIntervalSince($0) } ?? 0 }
    private var isAway: Bool { script == .drop30 && (60..<90).contains(seconds) }

    private func turn() {
        if isLooking, !isAway {
            let name = (script ?? .good).name
            hear(Self.machine, name.words, isConcept2: name.isConcept2, signal: -52)
            let hasTwo = script == .twoTreadmills
            hear(Self.other, hasTwo ? "Treadmill 8" : "PM5 430500042 Row", isConcept2: !hasTwo, signal: -70)
        }
        guard isJoined else { return }
        if isAway {
            isJoined = false
            onInput?(.dropped(Self.machine))
            return
        }
        let metres = seconds * (script?.speed ?? Self.speed)
        switch script {
        case .leftover: say(metres: 2_000 + max(0, seconds - 6) * Self.speed, seconds: 480 + seconds, isMoving: true)
        case .noDistance: onPacket?(Self.common(speed: Self.speed))
        case .ski: say(metres: metres, seconds: seconds, type: 128)
        case .treadmill, .lfTreadmill, .twoTreadmills: onPacket?(Self.treadmill(speed: Script.treadmill.speed, metres: metres, seconds: seconds))
        case .heldTreadmill: onPacket?(Self.treadmill(speed: Script.treadmill.speed, metres: 1_240, seconds: 480))
        case .bike: onPacket?(Self.bike(speed: Script.bike.speed, metres: metres, seconds: seconds, cadence: 90, watts: 200))
        case .wattsBike: onPacket?(Self.wattsOnly(cadence: 90, watts: 200))
        case .concept2Bike: sayBike(metres: metres, seconds: seconds, averageWatts: 200)
        default: say(metres: metres, seconds: seconds)
        }
    }

    func hear(_ id: UUID, _ name: String?, isConcept2: Bool = true, signal: Int, kinds: Set<MachineKind>? = nil) {
        onHeard?(HeardMachine(id: id, name: name, isConcept2: isConcept2, signal: signal, kinds: kinds))
        onInput?(.heard(id))
    }

    /// One reading as a Concept2 sends it: the speed, the strokes and the heart first, and then how far.
    func say(metres: Double, seconds: Double, isMoving: Bool = true, speed: Double = ScriptedMachineLink.speed, cadence: Int = 24,
             beats: Int? = nil, type: UInt8 = 0) {
        onPacket?(Self.status(speed: isMoving ? speed : 0, cadence: isMoving ? cadence : 0, beats: beats, type: type))
        onPacket?(Self.general(metres: metres, seconds: seconds, state: isMoving ? 1 : 0))
    }

    /// The same of a Concept2's bike.
    func sayBike(metres: Double, seconds: Double, averageWatts: Double) {
        onPacket?(Self.average(watts: averageWatts))
        say(metres: metres, seconds: seconds, speed: Script.bike.speed, cadence: 90, type: 192)
    }

    // MARK: - The bytes (`PM5Parser`)

    private static func low(_ value: Double, _ count: Int) -> [UInt8] {
        let whole = Int(max(0, value).rounded())
        return (0..<count).map { UInt8(truncatingIfNeeded: whole >> (8 * $0)) }
    }

    static func general(metres: Double, seconds: Double, state: UInt8) -> MachinePacket {
        MachinePacket(from: .pm5General, bytes: low(seconds * 100, 3) + low(metres * 10, 3) + [0, 0, state] + [UInt8](repeating: 0, count: 10))
    }

    static func status(speed: Double, cadence: Int, beats: Int?, type: UInt8) -> MachinePacket {
        let first: [UInt8] = [0, 0, 0] + low(speed * 1_000, 2) + [UInt8(cadence), beats.map { UInt8($0) } ?? 255]
        return MachinePacket(from: .pm5Status1, bytes: first + [UInt8](repeating: 0, count: 9) + [type])
    }

    /// Concept2's `0033`, with the average of the piece so far.
    static func average(watts: Double) -> MachinePacket {
        MachinePacket(from: .pm5Status2, bytes: [0, 0, 0, 0] + low(watts, 2) + [UInt8](repeating: 0, count: 14))
    }

    /// The common standard's treadmill: its speed in hundredths of a km/h, its distance and its seconds.
    static func treadmill(speed: Double, metres: Double?, seconds: Double) -> MachinePacket {
        let far = metres.map { low($0, 3) }
        return MachinePacket(from: .treadmillData, bytes: [far == nil ? 0x00 : 0x04, 0x04] + low(speed * 360, 2) + (far ?? []) + low(seconds, 2))
    }

    /// The same of its bike, with the turns in halves and the watts.
    static func bike(speed: Double, metres: Double, seconds: Double, cadence: Int, watts: Int) -> MachinePacket {
        let figures = low(speed * 360, 2) + low(Double(cadence) * 2, 2) + low(metres, 3) + low(Double(watts), 2)
        return MachinePacket(from: .bikeData, bytes: [0x54, 0x08] + figures + low(seconds, 2))
    }

    /// A bike that says how hard, and leaves its speed at 0.
    static func wattsOnly(cadence: Int, watts: Int) -> MachinePacket {
        MachinePacket(from: .bikeData, bytes: [0x44, 0x00, 0, 0] + low(Double(cadence) * 2, 2) + low(Double(watts), 2))
    }

    /// The common standard, with a pace and strokes and no total.
    static func common(speed: Double) -> MachinePacket {
        MachinePacket(from: .rowerData, bytes: [0x08, 0x00, 48, 10, 0] + low(500 / speed, 2))
    }
}
#endif
