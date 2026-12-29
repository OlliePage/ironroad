import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Who there is to race")
struct RunsToRaceTests {
    /// What the server says, which a test may change.
    private final class Server: @unchecked Sendable {
        var runs: [RunHistoryItem] = []
        var isOut = false
        var asked: [String] = []
        /// What it was told of who won, once it can keep that.
        var keepsRaces = false, races: [RaceWinnersSubmission] = []

        func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
            if isOut { throw URLError(.notConnectedToInternet) }
            let url = request.url!, body: Data
            asked.append(url.path)
            if url.path == "/activities/races" {
                if keepsRaces {
                    let sent = try APIJSONCoding.decode(RaceWinnersSubmission.self, from: request.httpBody ?? Data())
                    races.append(sent)
                    for race in sent.races { for index in runs.indices where runs[index].recordID == race.recordID { runs[index].wonBy = race.wonBy } }
                }
                return (Data(), HTTPURLResponse(url: url, statusCode: keepsRaces ? 200 : 404, httpVersion: nil, headerFields: nil)!)
            }
            if url.path.contains("/activities/track/") {
                body = try APIJSONCoding.encode(ActivityTrackPayload(activeSeconds: 2_000, raceSeconds: 2_000, distanceMetres: 6_000, stepSeconds: 10,
                                                                    metres: (1...200).map { Double($0) * 30 }))
            } else {
                let before = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "before" }?.value
                let rest = before.map { id in Array(runs.drop { $0.id != id }.dropFirst()) } ?? runs
                body = try APIJSONCoding.encode(RunHistoryPayload(items: Array(rest.prefix(2)), next: rest.count > 2 ? rest[1].id : nil))
            }
            return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    private static let now = Date(timeIntervalSince1970: 1_798_354_680)
    private let server = Server(), folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let defaults = UserDefaults(suiteName: "runs-to-race-\(UUID().uuidString)")!

    private static func run(_ days: Int, tracked: Bool = false, isIndoor: Bool? = nil) -> RunHistoryItem {
        RunHistoryItem(id: "run-\(days)", recordID: tracked ? "health-\(days)" : nil, title: "Run", startedAt: now.addingTimeInterval(-86_400 * Double(days)),
                       activeSeconds: 2_000, raceSeconds: 2_000 + Double(days), distanceMetres: 6_000, hasTrack: tracked, source: "health", isIndoor: isIndoor)
    }

    /// `waiting`: when the runs began that this device has still to send.
    private func open(_ activity: ActivityType = .running, as player: String = "me", on device: String = "iPhone", waiting: [Date] = []) -> RunsToRace {
        let server = server, folder = folder.appendingPathComponent(device)
        return RunsToRace(activity: activity, target: .metres(6_000), services: .init(
            client: { SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "key", appWriteKey: "key", transport: { try server.answer($0) }) },
            scope: { player }, directory: folder, defaults: defaults, now: { Self.now }, stillToSend: { waiting }))
    }

    /// Six kilometres in so many seconds, against whoever is chosen.
    private func ran(_ runs: RunsToRace, from start: Date, _ seconds: Double) -> RunBody {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: 6_000, startedAt: start, distanceSource: .gps, figures: nil)
        body.race = RaceState(activity: .running, plannedMetres: 6_000, ghost: runs.ghost)
        body.reach(6_000, at: start + seconds)
        body.reachRace(at: start + seconds)
        body.clock.pause(at: start + seconds)
        body.finishPressedAt = start + seconds
        return body
    }

    @Test("Every page is read, kept for a start with no signal, and never shown to another player")
    func keptOnTheDevice() async throws {
        server.runs = [Self.run(1, tracked: true), Self.run(4), Self.run(9), Self.run(20), Self.run(31)]
        let first = open()
        #expect(first.chosen == .setPace && first.pace == 360)
        await first.refresh()
        #expect(first.runs.map(\.id) == server.runs.map(\.id) && first.chosen == .lastTime)
        #expect(first.ghost?.metres(atRaceSeconds: 100, you: 0) == 300)

        server.isOut = true
        let later = open()
        #expect(later.runs.count == 5 && later.chosen == .lastTime)
        #expect(later.ghost?.metres(atRaceSeconds: 100, you: 0) == 300)
        await later.refresh()
        #expect(later.runs.count == 5)
        #expect(open(as: "somebody else").runs.isEmpty)
        // No backup has them. A new iPhone asks the server.
        let other = folder.appendingPathExtension("other")
        try FileManager.default.restoreBackup(of: folder, to: other)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: other.path) == [])
    }

    @Test("The one you chose stays while runs arrive, and gives way once it is deleted")
    func theChoice() async {
        server.runs = [Self.run(4), Self.run(9)]
        let runs = open()
        runs.choose(.nobody)
        await runs.refresh()
        #expect(runs.chosen == .nobody && runs.ghost == nil)
        runs.pick(server.runs[1])
        #expect(runs.chosen == .history && runs.ghost?.kind == .past(id: "run-9"))
        server.runs.removeLast()
        await runs.refresh()
        #expect(runs.chosen == .lastTime && runs.ghost?.kind == .lastTime)
    }

    @Test("A run on a treadmill is nobody to race outdoors, and counts for the medals still. A ride's medals are apart as well", arguments: [ActivityType.running, .cycling])
    func whereItWasDone(_ activity: ActivityType) async {
        server.runs = [Self.run(1, isIndoor: true), Self.run(4, isIndoor: false), Self.run(9)]
        let runs = open(activity)
        await runs.refresh()
        #expect(runs.alike.map(\.id) == ["run-4", "run-9"] && runs.offers.first?.item?.id == "run-4")
        #expect(runs.medals?.holders.count == (activity == .cycling ? 1 : 2), "The slowest never holds one")
        runs.isIndoor = true
        #expect(runs.alike.map(\.id) == ["run-1"] && runs.offers.first?.item?.id == "run-1")
    }

    @Test("The pace that was set is there next time, for whoever set it")
    func thePace() {
        // Looking at the page sets none, so the pace it opens at still follows your runs.
        _ = open()
        #expect(defaults.dictionaryRepresentation().keys.allSatisfy { !$0.contains("ghost-pace") })
        let runs = open()
        runs.pace = 325
        #expect(open().pace == 325 && open().ghost?.name == "5:25 /km")
        #expect(open(as: "somebody else").pace != 325)
    }

    @Test("Medals run along once they are switched on, for this player and this kind alone")
    func medals() async {
        // The quickest is the newest, and the only one with a track.
        server.runs = [Self.run(1, tracked: true), Self.run(4), Self.run(9), Self.run(20)]
        let runs = open()
        await runs.refresh()
        #expect(runs.medals?.holders.map(\.effort.id) == ["run-1", "run-4", "run-9"] && runs.medalGhosts.isEmpty)
        // Whoever you run with wears theirs before any is switched on.
        #expect(runs.ghost?.kind == .lastTime && runs.ghost?.medal == .gold)
        runs.set(medals: [.silver, .gold])
        #expect(runs.medalGhosts.map(\.medal) == [.gold, .silver])
        #expect(runs.medalGhosts.first?.ghost.track.count == 200 && runs.medalGhosts.last?.ghost.track.isEmpty == true)
        #expect(open().medalsOn == [.gold, .silver] && open(as: "somebody else").medalsOn.isEmpty)
        #expect(RunsToRace(activity: .walking, target: .metres(6_000), services: .init(client: { nil }, scope: { "me" }, directory: folder,
                                                                                    defaults: defaults)).medalsOn.isEmpty)
        // With nothing at this distance they come from the nearest, and START has them just the same.
        runs.target = .metres(9_000)
        #expect(runs.medals?.isElsewhere == true && runs.medalGhosts.count == 2)
        runs.set(medals: [])
        #expect(open().medalsOn.isEmpty)
    }

    @Test("Who won is kept with the runs, and the same race again waits for its START")
    func theScoreAndTheNext() async throws {
        server.runs = [Self.run(4), Self.run(9)]
        let runs = open()
        await runs.refresh()
        let body = ran(runs, from: Self.now, 2_045)
        let end = try #require(runs.end(of: body, at: Self.now + 2_045))
        #expect(end.moment == .ghostWins && end.score == GhostScore(ghost: 1, you: 0) && abs(end.result.gapSeconds + 41) < 0.01)
        #expect(runs.standing(of: body, at: Self.now + 2_045)?.place == 3)
        runs.keep(raceOf: body, at: Self.now + 2_045)
        runs.keep(raceOf: body, at: Self.now + 2_045)

        // The next one, once the app has been closed, has that loss in its score and once only.
        runs.raceAgain(Rematch(body, against: end.result))
        let later = open()
        #expect(later.chosen == .lastTime && later.ghost?.runID == "run-4" && later.rematch?.target == .metres(6_000))
        let tomorrow = Self.now + 86_400
        let won = try #require(later.end(of: ran(runs, from: tomorrow, 1_992), at: tomorrow + 1_992))
        #expect(won.moment == .youWin && won.score == GhostScore(ghost: 1, you: 1))
        // Somebody else was chosen, so it is off.
        later.choose(.nobody)
        #expect(later.rematch == nil && open().rematch == nil && open(as: "somebody else").rematch == nil)
    }

    @Test("What a device kept is sent up once, when the server can keep it. Then the score is one on every device, and a deleted run takes its race with it")
    func oneScore() async throws {
        server.runs = [Self.run(1, tracked: true), Self.run(4, tracked: true), Self.run(9)]
        let later = Self.now - 3_600, runs = open(waiting: [later])
        // Against 6:00 a kilometre, which is 36 minutes: lost, won, lost with no signal since, and lost and deleted.
        for (start, seconds) in [(Self.now - 86_400, 2_200.0), (Self.now - 4 * 86_400, 2_045), (later, 2_200), (Self.now - 6 * 86_400, 2_200)] {
            runs.keep(raceOf: ran(runs, from: start, seconds), at: start + seconds)
        }
        /// With one more that is lost now.
        func score(_ runs: RunsToRace) -> GhostScore? { runs.end(of: ran(runs, from: Self.now, 2_900), at: Self.now + 2_900)?.score }
        await runs.refresh()
        #expect(server.races.isEmpty && score(runs) == GhostScore(ghost: 3, you: 1), "The server is from before it, and this device goes by its own word")

        server.keepsRaces = true
        for _ in 0..<2 { await runs.refresh() }
        #expect(server.races == [.init(races: [.init(recordID: "health-1", wonBy: .ghost), .init(recordID: "health-4", wonBy: .you)])])
        #expect(score(runs) == GhostScore(ghost: 3, you: 1) && score(open(waiting: [later])) == GhostScore(ghost: 3, you: 1))
        let watch = open(on: "Watch")
        await watch.refresh()
        #expect(score(watch) == GhostScore(ghost: 2, you: 1))

        server.runs.removeFirst()
        await watch.refresh()
        await runs.refresh()
        #expect(score(watch) == GhostScore(ghost: 1, you: 1) && score(runs) == GhostScore(ghost: 2, you: 1))
    }

    @Test("The Watch is told of every switch, with those of each kind of outing, and only this player's")
    func toldToTheWatch() {
        var told = 0
        func open(_ activity: ActivityType, as player: String) -> RunsToRace {
            RunsToRace(activity: activity, target: .none, services: .init(client: { nil }, scope: { player }, directory: folder, defaults: defaults,
                                                                         switched: { told += 1 }))
        }
        #expect(RunsToRace.switches(in: defaults, scope: "me") == nil)
        open(.running, as: "me").set(medals: [.silver, .gold])
        open(.rowing, as: "me").set(medals: [.bronze])
        open(.running, as: "somebody else").set(medals: [])
        let mine = RunsToRace.switches(in: defaults, scope: "me")
        #expect(told == 3 && mine?.medals(.running) == [.gold, .silver] && mine?.medals(.rowing) == [.bronze])
        #expect(RunsToRace.switches(in: defaults, scope: "somebody else")?.medals(.running).isEmpty == true)
        // Of any kind of outing, and at the same moment: the Watch has to know which was last.
        open(.rowing, as: "me").set(medals: [])
        #expect(RunsToRace.switches(in: defaults, scope: "me")?.isNewer(than: mine) == true && mine?.revision != nil)

        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false, bundledCredentials: { _ in nil },
                                          phoneProfileWriter: { _ in 0 })
        let isSaved = settings.save(serverURLString: "https://medals.test", readKey: "read")
        open(.running, as: settings.accountScope).set(medals: [.gold])
        let sent = settings.savedWatchApplicationContext.flatMap { WatchConnectionTransfer.parse($0) }
        #expect(isSaved && sent?.medals?.medals(.running) == [.gold])
    }

    @Test("An older run is found in Apple Health by the ID it has there")
    func olderRuns() {
        let id = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f301"
        func found(_ item: String, _ record: String?) -> String? {
            HealthRunTrack.workoutID(of: RunHistoryItem(id: item, recordID: record, title: "", startedAt: Self.now, activeSeconds: 1, raceSeconds: 1,
                                                        distanceMetres: 1, hasTrack: false, source: ""))?.uuidString.lowercased()
        }
        #expect(found("outing-\(id)", nil) == id && found("activity-x", "health-\(id)") == id)
        #expect(found("set-w-0-1", nil) == nil && found("activity-x", "hevy-w-0") == nil)
    }
}
