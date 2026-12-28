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

        func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
            if isOut { throw URLError(.notConnectedToInternet) }
            let url = request.url!, body: Data
            asked.append(url.path)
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

    private static func run(_ days: Int, tracked: Bool = false) -> RunHistoryItem {
        RunHistoryItem(id: "run-\(days)", recordID: tracked ? "health-\(days)" : nil, title: "Run", startedAt: now.addingTimeInterval(-86_400 * Double(days)),
                       activeSeconds: 2_000, raceSeconds: 2_000 + Double(days), distanceMetres: 6_000, hasTrack: tracked, source: "health")
    }

    private func open(as player: String = "me") -> RunsToRace {
        let server = server
        return RunsToRace(activity: .running, plannedMetres: 6_000, services: .init(
            client: { SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "key", appWriteKey: "key", transport: { try server.answer($0) }) },
            scope: { player }, directory: folder, defaults: defaults, now: { Self.now }))
    }

    @Test("Every page is read, kept for a start with no signal, and never shown to another player")
    func keptOnTheDevice() async {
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

    @Test("The pace that was set is there next time")
    func thePace() {
        // Looking at the page sets none, so the pace it opens at still follows your runs.
        _ = open()
        #expect(defaults.dictionaryRepresentation().keys.allSatisfy { !$0.contains("ghost-pace") })
        let runs = open()
        runs.pace = 325
        #expect(open().pace == 325 && open().ghost?.name == "5:25 /km")
    }

    @Test("Medals run along once they are switched on, for this player and this kind alone")
    func medals() async {
        // The quickest is the newest, and the only one with a track.
        server.runs = [Self.run(1, tracked: true), Self.run(4), Self.run(9), Self.run(20)]
        let runs = open()
        await runs.refresh()
        #expect(runs.medals?.holders.map(\.effort.id) == ["run-1", "run-4", "run-9"] && runs.medalGhosts.isEmpty)
        runs.set(medals: [.silver, .gold])
        #expect(runs.medalGhosts.map(\.medal) == [.gold, .silver])
        #expect(runs.medalGhosts.first?.ghost.track.count == 200 && runs.medalGhosts.last?.ghost.track.isEmpty == true)
        #expect(open().medalsOn == [.gold, .silver] && open(as: "somebody else").medalsOn.isEmpty)
        #expect(RunsToRace(activity: .walking, plannedMetres: 6_000, services: .init(client: { nil }, scope: { "me" }, directory: folder,
                                                                                    defaults: defaults)).medalsOn.isEmpty)
        // With nothing at this distance they come from the nearest, and START has them just the same.
        runs.plannedMetres = 9_000
        #expect(runs.medals?.isElsewhere == true && runs.medalGhosts.count == 2)
        runs.set(medals: [])
        #expect(open().medalsOn.isEmpty)
    }

    @Test("A ride on the road is not raced on a gym's bike, nor the other way round")
    func ridesApart() async {
        func ride(_ days: Int, isIndoor: Bool) -> RunHistoryItem {
            RunHistoryItem(id: "ride-\(days)", recordID: nil, title: "Ride", startedAt: Self.now.addingTimeInterval(-86_400 * Double(days)), activeSeconds: 2_400,
                           raceSeconds: 2_400, distanceMetres: 20_000, hasTrack: false, source: "ironroad", isIndoor: isIndoor)
        }
        server.runs = [ride(1, isIndoor: true), ride(3, isIndoor: false), ride(8, isIndoor: true)]
        let server = server
        func open(isIndoor: Bool) -> RunsToRace {
            RunsToRace(activity: .cycling, isIndoor: isIndoor, plannedMetres: 20_000, services: .init(
                client: { SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "key", appWriteKey: "key", transport: { try server.answer($0) }) },
                scope: { "me" }, directory: folder, defaults: defaults, now: { Self.now }))
        }
        let indoors = open(isIndoor: true), outdoors = open(isIndoor: false)
        await indoors.refresh()
        await outdoors.refresh()
        #expect(indoors.runs.map(\.id) == ["ride-1", "ride-8"] && outdoors.runs.map(\.id) == ["ride-3"])
        #expect(indoors.medalKind == .indoorCycling && outdoors.medalKind == .outdoorCycling)
        // Each is kept for a start with no signal, and neither takes the other's place or its pace.
        indoors.pace = 100
        server.isOut = true
        #expect(open(isIndoor: true).runs.count == 2 && open(isIndoor: false).runs.count == 1)
        #expect(open(isIndoor: true).pace == 100 && open(isIndoor: false).pace != 100)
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
