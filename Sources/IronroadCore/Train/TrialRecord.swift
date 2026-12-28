import Foundation

/// The first line of each workout in the trial record.
public struct TrialRecordHeader: Codable, Sendable, Equatable {
    public let build: String
    /// The model, "iPhone18,1", and never the name its owner gave it.
    public let device: String
    public let system: String
    public let kind: String
    public let startedAt: Date

    public init(build: String, device: String, system: String, kind: String, startedAt: Date) {
        self.build = build
        self.device = device
        self.system = system
        self.kind = kind
        self.startedAt = startedAt
    }
}

/// What can be written down about a workout being recorded, so that a fault in
/// the street can be found at a desk. There is no case for a place, a distance,
/// a heart rate, a weight, a count or an exercise, and no free words that could hold one.
public enum TrialEvent: Sendable, Equatable {
    public enum Session: String, Sendable { case started, paused, resumed, finished, keptGoing, discarded, takenUpAgain, lostRefused, lostToAnotherApp, lostFailed }
    public enum App: String, Sendable { case asleep, awake, opened }
    public enum Source: String, Sendable { case distance, heart }
    public enum Signal: String, Sendable { case looking, good, lost, refused, notShared }
    public enum Step: String, Sendable { case health, submission, track, diary }
    /// Between an iPhone and the Watch that helps it.
    public enum Link: String, Sendable { case asked, noAnswer, cannotAsk, helping, silent, ended }
    public enum Answer: String, Sendable { case ok, duplicate, asked, refused, noAnswer, noSignal, serverError, dropped }
    /// Where a set was logged.
    public enum From: String, Sendable { case app, lockScreen, watch }
    /// `leftToNotice`: the app will be asleep by then, so the system is to say it, and does not tell when it has.
    /// `leftToWatch`: the one that helps is to tap, and writes that down itself.
    public enum Rest: String, Sendable { case started, ended, cutShort, leftToNotice, leftToWatch }
    public enum Voice: String, Sendable { case panel, tap }
    public enum Hold: String, Sendable { case started, ended }

    case session(Session)
    case app(App)
    case signal(Signal)
    /// Seconds since the last reading, once another came.
    case gap(Source, seconds: Int)
    /// Seconds since the last reading, at Finish.
    case age(Source, seconds: Int)
    case linkDropped
    case link(Link)
    case save(Step, Answer)
    case setLogged(From)
    case setTakenBack
    /// A press on the Lock Screen that did nothing, and why.
    case press(TrainPanelRule.Decision)
    case rest(Rest)
    /// Seconds after its end.
    case restOver(Voice, late: Int)
    case hold(Hold)

    var words: String {
        switch self {
        case .session(let state): "session \(state.rawValue)"
        case .app(let state): "app \(state.rawValue)"
        case .signal(let signal): "signal \(signal.rawValue)"
        case .gap(let source, let seconds): "gap \(source.rawValue) \(seconds)"
        case .age(let source, let seconds): "age \(source.rawValue) \(seconds)"
        case .linkDropped: "link dropped"
        case .link(let state): "link \(state.rawValue)"
        case .save(let step, let answer): "save \(step.rawValue) \(answer.rawValue)"
        case .setLogged(let place): "set logged \(place.rawValue)"
        case .setTakenBack: "set takenBack"
        case .press(let decision): "press \(decision.rawValue)"
        case .rest(let state): "rest \(state.rawValue)"
        case .restOver(let voice, let seconds): "rest over \(voice.rawValue) \(seconds)"
        case .hold(let state): "hold \(state.rawValue)"
        }
    }
}

/// The trial record: the newest events, each under the header of its workout.
public struct TrialRecord: Sendable, Equatable {
    public static let mostLines = 2_000
    public static let mostBytes = 262_144

    public private(set) var lines: [String]

    /// Reads a file. One that does not open with a header is begun again.
    public init(_ text: String = "") {
        lines = text.split(separator: "\n").map(String.init)
        if let first = lines.first, Self.header(first) == nil { lines = [] }
    }

    public var text: String { lines.map { $0 + "\n" }.joined() }

    public static func header(_ line: String) -> TrialRecordHeader? {
        try? JSONDecoder.trial.decode(TrialRecordHeader.self, from: Data(line.utf8))
    }

    public mutating func begin(_ header: TrialRecordHeader) {
        guard let line = try? String(decoding: JSONEncoder.trial.encode(header), as: UTF8.self) else { return }
        // A workout nothing was written about leaves no header behind.
        if let last = lines.last, Self.header(last) != nil { lines.removeLast() }
        lines.append(line)
        trim()
    }

    /// Under the workout that began at `start`, which need not be the last: a run
    /// can be sent long after the next has begun. With its header gone, nothing is written.
    public mutating func add(_ event: TrialEvent, at now: Date, of start: Date) {
        guard let header = place(of: start) else { return }
        let next = lines[(header + 1)...].firstIndex { $0.hasPrefix("{") } ?? lines.endIndex
        lines.insert(String(format: "%.1f, ", now.timeIntervalSince(start)) + event.words, at: next)
        trim()
    }

    public func has(workoutFrom start: Date) -> Bool { place(of: start) != nil }

    /// A header has START to the second, and no two workouts begin within one.
    private func place(of start: Date) -> Int? {
        lines.lastIndex { line in
            line.hasPrefix("{") && Self.header(line).map { abs($0.startedAt.timeIntervalSince(start)) < 1 } == true
        }
    }

    /// The oldest event goes, and a header only with its last one.
    private mutating func trim() {
        var bytes = lines.reduce(0) { $0 + $1.utf8.count + 1 }
        while lines.count > Self.mostLines || bytes > Self.mostBytes, lines.count > 2 {
            bytes -= lines.remove(at: 1).utf8.count + 1
            if Self.header(lines[1]) != nil { bytes -= lines.remove(at: 0).utf8.count + 1 }
        }
    }
}

private extension JSONEncoder {
    static var trial: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

private extension JSONDecoder {
    static var trial: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
