import Foundation
@testable import IronroadCore

/// One workout of a trial record, to be played again as a test.
///
/// The record says when things happened, and never where or how far. So the
/// distance comes from the run's own track, as `GET /activities/track/:recordID`
/// gives it. Nothing is made up for the time in which nothing was heard.
struct TrialReplay {
    enum Failure: Error, Equatable {
        case noHeader
        /// A line that no build writes. A place or a heart rate would be one.
        case unknown(String)
        case notARun(String)
        /// Its app was closed and opened again, and that build then counted from there and not from START.
        case timesBeginAgain(build: String)
    }

    struct Event: Equatable {
        /// Since START.
        let seconds: Double
        let event: TrialEvent
    }

    let header: TrialRecordHeader
    var events: [Event] = []

    /// Every workout in a file, the oldest first.
    static func read(_ text: String) throws -> [TrialReplay] {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        // The app ends every line, so what follows the last ending was cut short, however whole it looks.
        lines.removeLast()
        var workouts: [TrialReplay] = []
        for line in lines where !line.isEmpty {
            if let header = TrialRecord.header(line) {
                workouts.append(TrialReplay(header: header))
                continue
            }
            guard !workouts.isEmpty else { throw Failure.noHeader }
            guard let event = Event(line) else { throw Failure.unknown(line) }
            workouts[workouts.count - 1].events.append(event)
        }
        return workouts
    }

    /// When nothing came, the quiet before Finish included: of readings that stop
    /// for good there is no other sign. The app writes down none of 15 seconds or less.
    func gaps(_ source: TrialEvent.Source = .distance, longerThan least: Int = 15) -> [ClosedRange<Double>] {
        events.compactMap { event -> ClosedRange<Double>? in
            switch event.event {
            case .gap(let from, let quiet), .age(let from, let quiet):
                guard from == source, quiet > least else { return nil }
                return (event.seconds - Double(quiet))...event.seconds
            default: return nil
            }
        }
    }

    /// The run as the app had it: its presses when they were made, and its distance
    /// where there was a reading. A point of the track inside a gap is only the
    /// straight line the app drew over it, so it is left out and drawn again.
    func run(_ track: ActivityTrackPayload) throws -> RunBody {
        let kind = header.kind.split(separator: " ").map(String.init)
        guard let activity = kind.first.flatMap(ActivityType.init(rawValue:)) else { throw Failure.notARun(header.kind) }
        for (before, event) in zip(events, events.dropFirst()) where event.event == .session(.takenUpAgain) && event.seconds < before.seconds {
            throw Failure.timesBeginAgain(build: header.build)
        }
        var body = RunBody(runID: UUID(), activity: activity, isIndoor: kind.last == "indoor", plannedMetres: nil, startedAt: header.startedAt,
                           distanceSource: track.metres.isEmpty ? .typed : .gps)
        let presses = events.compactMap { event -> (seconds: Double, press: TrialEvent.Session)? in
            guard case .session(let press) = event.event else { return nil }
            return (event.seconds, press)
        }
        let finish = presses.last { $0.press == .finished }?.seconds
        var points = readings(track)[...]
        for (seconds, press) in presses {
            while let point = points.first, point.seconds <= seconds {
                body.reach(point.metres, at: header.startedAt + point.seconds)
                points.removeFirst()
            }
            let at = header.startedAt + seconds
            switch press {
            case .paused: body.clock.pause(at: at)
            case .resumed: body.clock.resume(at: at)
            case .keptGoing:
                body.finishPressedAt = nil
                body.clock.resume(at: at)
            case .finished:
                body.clock.pause(at: at)
                body.finishPressedAt = at
                guard seconds == finish else { break }
                if track.metres.isEmpty { body.typedMetres = track.distanceMetres } else { body.reach(track.distanceMetres, at: at) }
            default: break
            }
        }
        // One that was never finished goes as far as its track does.
        for point in points where finish == nil { body.reach(point.metres, at: header.startedAt + point.seconds) }
        return body
    }

    private func readings(_ track: ActivityTrackPayload) -> [(seconds: Double, metres: Double)] {
        let quiet = gaps()
        return track.metres.enumerated().compactMap { index, metres in
            let seconds = Double((index + 1) * track.stepSeconds)
            return quiet.contains { $0.lowerBound < seconds && seconds < $0.upperBound } ? nil : (seconds, metres)
        }
    }
}

private extension TrialReplay.Event {
    /// "84.0, gap distance 17".
    init?(_ line: String) {
        let halves = line.components(separatedBy: ", ")
        guard halves.count == 2, let seconds = Double(halves[0]), let event = TrialEvent(words: halves[1]) else { return nil }
        self.init(seconds: seconds, event: event)
    }
}

private extension TrialEvent {
    /// `words`, read back. Nil for anything the app would not have written itself.
    init?(words: String) {
        let parts = words.split(separator: " ").map(String.init)
        guard parts.count > 1 else { return nil }
        let name = parts[1], last = parts[parts.count - 1]
        let read: TrialEvent? = switch parts[0] {
        case "session": Session(rawValue: name).map { TrialEvent.session($0) }
        case "app": App(rawValue: name).map { TrialEvent.app($0) }
        case "signal": Signal(rawValue: name).map { TrialEvent.signal($0) }
        case "gap": Self.quiet(name, last).map { TrialEvent.gap($0.source, seconds: $0.seconds) }
        case "age": Self.quiet(name, last).map { TrialEvent.age($0.source, seconds: $0.seconds) }
        case "link": Link(rawValue: name).map { TrialEvent.link($0) } ?? TrialEvent.linkDropped
        case "save": Self.answer(name, last).map { TrialEvent.save($0.step, $0.answer) }
        case "set": From(rawValue: last).map { TrialEvent.setLogged($0) } ?? TrialEvent.setTakenBack
        case "press": TrainPanelRule.Decision(rawValue: name).map { TrialEvent.press($0) }
        case "rest": Rest(rawValue: name).map { TrialEvent.rest($0) } ?? Self.over(parts)
        case "hold": Hold(rawValue: name).map { TrialEvent.hold($0) }
        default: nil
        }
        guard let read, read.words == words else { return nil }
        self = read
    }

    private static func quiet(_ source: String, _ seconds: String) -> (source: Source, seconds: Int)? {
        guard let source = Source(rawValue: source), let seconds = Int(seconds) else { return nil }
        return (source, seconds)
    }

    /// "rest over panel 1".
    private static func over(_ parts: [String]) -> TrialEvent? {
        guard parts.count == 4, let voice = Voice(rawValue: parts[2]), let late = Int(parts[3]) else { return nil }
        return .restOver(voice, late: late)
    }

    private static func answer(_ step: String, _ answer: String) -> (step: Step, answer: Answer)? {
        guard let step = Step(rawValue: step), let answer = Answer(rawValue: answer) else { return nil }
        return (step, answer)
    }
}
