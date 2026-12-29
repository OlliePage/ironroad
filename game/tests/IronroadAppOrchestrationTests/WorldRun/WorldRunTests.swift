import Foundation
import Testing

@testable import IronroadAppOrchestration
@testable import IronroadCore

/// The fifteen minutes that a real phone must hold before the world may open.
@Suite("The world run")
struct WorldRunTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..")
    private let limits: WorldRunLimits
    private let held: Data

    init() throws {
        limits = try JSONDecoder().decode(
            WorldRunLimits.self, from: Data(contentsOf: Self.root.appending(path: "app/sources/iOS/Resources/WorldRun/world-run-limits.json")))
        held = try Data(contentsOf: Self.root.appending(path: "game/tests/Fixtures/world-run/held.json"))
    }

    // MARK: The plan

    @Test("Fifteen minutes, the same three parts in every round, and each part known from the last")
    func plan() {
        let plan = WorldRunPlan.full
        #expect(plan.minutes == limits.minutes)
        #expect(plan.parts.compactMap(\.seconds).reduce(0, +) == limits.minutes * 60)
        for round in 1...plan.rounds {
            let parts = plan.parts.filter { $0.round == round }
            #expect(parts.map(\.place) == [.road, .fight, .road])
            #expect(parts.map(\.light) == [.noon, .noon, .night])
        }
        let all = plan.parts + [plan.waiting(.waiting), plan.waiting(.comingBack)] + plan.lowPower
        #expect(Set(all.map(\.number)).count == all.count)
    }

    @Test("Each round walks from the gate by day and to the boss by night")
    func road() {
        let (last, legs) = (11, WorldRunPlan.full.legs)
        let night = WorldRunPlan.firstStop(.night, of: last, legs: legs)
        #expect(WorldRunPlan.firstStop(.noon, of: last, legs: legs) == 0)
        #expect(night + legs == last)
        #expect(night <= legs, "no stop is left out between the two")
        #expect(WorldRunPlan.stop(after: last, first: night, last: last) == night)
    }

    // MARK: Pace

    /// Pictures at these gaps, in milliseconds.
    private func pace(_ gaps: [Double]) throws -> WorldRunPace { try #require(WorldRunPace(gaps: gaps.map { $0 / 1_000 })) }

    @Test("Steady is steady, at sixty and at thirty")
    func steady() throws {
        for gap in [1_000 / 60.0, 1_000 / 30.0] {
            let pace = try pace(Array(repeating: gap, count: 600))
            #expect(pace.dropped == 0)
            #expect(pace.lateMSPerSecond == 0)
            #expect(pace.medianMS == WorldRunPace.tidy(gap))
        }
        #expect(WorldRunPace(gaps: []) == nil)
    }

    @Test("What is late is counted, and by how much")
    func late() throws {
        // 594 on time, five that missed one turn and one that missed five.
        let turn = 1_000 / 60.0
        let pace = try pace(Array(repeating: turn, count: 594) + Array(repeating: turn * 2, count: 5) + [turn * 6])
        #expect(pace.dropped == 10)
        #expect(pace.longestMS == 100)
        #expect(pace.worstPercentMS == WorldRunPace.tidy(turn), "six in six hundred are the hundredth part itself")
        #expect(abs(pace.droppedPercent - 10.0 / 610 * 100) < 0.01)
        #expect(abs(pace.lateMSPerSecond - 10 * turn / (610 * turn / 1_000)) < 0.01)
    }

    @Test("The dark between two halves of a walk is a wait, not a late picture")
    func dark() {
        var frames = WorldRunFrames()
        for (now, isSeen) in [(1.0, true), (1.1, true), (1.2, false), (1.3, false), (1.5, true), (1.6, true)] {
            frames.drawn(at: now, isSeen: isSeen)
        }
        #expect(frames.gaps.map(WorldRunPace.tidy) == [0.1, 0.1])
        #expect(frames.darks.map(WorldRunPace.tidy) == [0.4])
        frames.pause()
        frames.drawn(at: 60, isSeen: true)
        #expect(frames.gaps.count == 2)
    }

    // MARK: Notes

    private func moment(
        _ at: Double, memory: Double, heat: WorldRunRecord.Heat = .nominal, isLowPower: Bool = false, ease: VistaEase? = nil
    ) -> WorldRunRecord.Moment {
        .init(
            at: at, heat: heat, memoryMB: memory, memoryLeftMB: 1_000, batteryPercent: 80, isLowPower: isLowPower, brightnessPercent: 50,
            ease: ease)
    }

    /// A whole run without a phone: sixty pictures a second, 10 MB more each round.
    private func whole(leaves: Bool = false, lowPower: Bool = true) throws -> WorldRunRecord {
        var empty = try WorldRunRecord.read(held)
        (empty.parts, empty.moments, empty.loads, empty.battery, empty.absence) = ([], [], [], nil, nil)
        (empty.minutes, empty.measured) = (0, [:])
        var notes = WorldRunNotes(empty, at: 100, highestMemoryMB: 400)
        var now = 100.0
        func play(_ part: WorldRunPlan.Part, seconds: Double, isLowPower: Bool = false) {
            notes.begin(part, at: now, isLowPower: isLowPower)
            now += 0.5
            for _ in 0..<Int(seconds * 60) {
                notes.drawn(at: now, isSeen: true)
                now += 1.0 / 60
            }
            // The dark in the middle of a long walk.
            notes.drawn(at: now, isSeen: false)
            now += 0.3
            notes.drawn(at: now, isSeen: true)
            notes.note(moment(
                now - 100, memory: 500 + Double(part.round) * 10, heat: part.round > 3 ? .fair : .nominal, isLowPower: isLowPower,
                ease: part.place == .fight ? nil : isLowPower ? .simpler : .whole))
            if leaves, part.number == 4 { notes.left() }
            notes.end(at: now, played: seconds + 0.04)
        }
        let plan = WorldRunPlan.full
        for part in plan.parts { play(part, seconds: part.seconds ?? 0) }
        notes.battery(.init(atStart: 90, atEnd: 85, minutes: 15))

        notes.begin(plan.waiting(.comingBack), at: now, isLowPower: false)
        notes.drawn(at: now, isSeen: true)
        notes.left()
        now += 12
        notes.returned(at: now, away: 12)
        now += 0.25
        for _ in 0..<600 {
            notes.drawn(at: now, isSeen: true)
            now += 1.0 / 60
        }
        notes.end(at: now, played: 20)
        for part in plan.lowPower { play(part, seconds: part.seconds ?? 0, isLowPower: lowPower) }
        notes.ready("the sky", seconds: 0.2)
        notes.ready("the sky", seconds: 0.4)
        return notes.summed(highestMemoryMB: 620, isFinished: true)
    }

    @Test("A whole run measures every limit there is, and nothing else")
    func measuresAll() throws {
        let run = try whole()
        #expect(Set(run.measured.keys) == Set(limits.limits.map(\.id)))
        #expect(limits.refusals(run).isEmpty)
        #expect(limits.passes(run))
        #expect(run.minutes >= 15)
        #expect(run.measured["highest_memory_mb"] == 620, "the system saw it higher between two readings")
        #expect(run.measured["memory_growth_mb"] == 30)
        #expect(run.measured["battery_percent_per_hour"] == 20)
        #expect(run.measured["return_first_picture_ms"] == 250)
        #expect(run.measured["place_ready_ms"] == 500)
        #expect(run.measured["hottest"] == 1)
        #expect(run.measured["low_power_simpler_percent"] == 100)
        #expect(run.parts.filter { $0.place == .fight }.allSatisfy { $0.simplerPercent == nil })
        #expect(run.parts.filter { $0.place == .road && $0.purpose == .fifteenMinutes }.allSatisfy { $0.simplerPercent == 0 })
        #expect(run.loads == [.init(name: "the sky", times: 2, slowestMS: 400, totalMS: 600)])
    }

    @Test("A phone that had a rest does not count, and Low Power Mode turned off is not measured")
    func half() throws {
        #expect(try limits.refusals(whole(leaves: true)).count == 1)
        let run = try whole(lowPower: false)
        #expect(run.measured["low_power_median_frame_ms"] == nil)
        #expect(limits.answer(run) == "IT DOES NOT HOLD: 3 NOT MEASURED")
    }

    @Test("A place that never showed is a fault")
    func neverShowed() throws {
        var notes = WorldRunNotes(try WorldRunRecord.read(held), at: 0, highestMemoryMB: 0)
        notes.begin(WorldRunPlan.full.parts[1], at: 1, isLowPower: false)
        notes.drawn(at: 2, isSeen: false)
        notes.end(at: 51, played: 50)
        #expect(notes.record.faults == ["the fight of round 1 never showed"])
    }

    // MARK: The verdict

    private struct Case: Decodable {
        let name: String
        let answer: String
        let refusals: Int
        let says: String?
        let fails: [String]?
    }

    /// The held run with some of it changed, as `tools/qa/test_world_run.py` changes it.
    private func changed(_ changes: [String: Any]) throws -> WorldRunRecord {
        func set(_ way: ArraySlice<Substring>, _ value: Any, in whole: [String: Any]) -> [String: Any] {
            guard let first = way.first.map(String.init) else { return whole }
            var whole = whole
            if way.count == 1 {
                whole[first] = value is NSNull ? nil : value
            } else {
                whole[first] = set(way.dropFirst(), value, in: whole[first] as? [String: Any] ?? [:])
            }
            return whole
        }
        var run = try #require(JSONSerialization.jsonObject(with: held) as? [String: Any])
        for (path, value) in changes { run = set(path.split(separator: ".")[...], value, in: run) }
        return try WorldRunRecord.read(JSONSerialization.data(withJSONObject: run))
    }

    @Test("Each run is judged as the check on the Mac judges it")
    func cases() throws {
        let file = try Data(contentsOf: Self.root.appending(path: "game/tests/Fixtures/world-run/cases.json"))
        let cases = try JSONDecoder().decode([Case].self, from: file)
        let changes = try #require(JSONSerialization.jsonObject(with: file) as? [[String: Any]]).map { $0["changes"] as? [String: Any] ?? [:] }
        #expect(cases.count > 5)
        for (one, change) in zip(cases, changes) {
            let run = try changed(change)
            #expect(limits.answer(run) == one.answer, "\(one.name)")
            #expect(limits.refusals(run).count == one.refusals, "\(one.name)")
            #expect(limits.refusals(run).joined().contains(one.says ?? "") || one.says == nil, "\(one.name)")
            #expect(limits.rows(run).filter { $0.verdict == .fails }.map(\.limit.id).sorted() == (one.fails ?? []).sorted(), "\(one.name)")
            #expect(limits.passes(run) == (one.answer == "IT HOLDS"), "\(one.name)")
        }
    }

    // MARK: The file and the page

    @Test("What is written is read again, under a name that says which phone and when")
    func file() throws {
        let run = try WorldRunRecord.read(held)
        #expect(try WorldRunRecord.read(run.written()) == run)
        #expect(run.fileName == "world-run-iPhone18,1-20261229-0915")
    }

    @Test("The page says the answer, every limit and every refusal, and nothing in it is taken for code")
    func page() throws {
        let page = WorldRunPage.html(try changed(["device.isSimulator": true, "faults": ["<tree> & \"moor\""]]), limits)
        #expect(page.contains("<h1>DOES NOT COUNT</h1>"))
        #expect(page.contains("It was made in the Simulator (iPhone18,1)"))
        #expect(limits.limits.allSatisfy { page.contains($0.name) })
        #expect(page.contains("&lt;tree&gt; &amp; &quot;moor&quot;"))
        #expect(page.contains("0:00 cool, 6:11 warm"))
        #expect(page.contains("0 of the 41 models"))
    }

    // MARK: As heavy as the art will be

    @Test("The stand-ins fill the fullest scene to its budget and never past it")
    func weight() async throws {
        let weight = try await VistaWorld(region: .lowlands).weighed(.empty)
        #expect(weight.cost.triangles <= VistaCost.limit.triangles)
        #expect(weight.load.share == 1 || weight.cost.triangles > VistaCost.limit.triangles * 95 / 100)
        #expect(weight.modelsReady == 0)
        #expect(weight.modelsAsked > 5)
        #expect(weight.lastStop == WorldRunPlan.full.legs + WorldRunPlan.firstStop(.night, of: weight.lastStop, legs: WorldRunPlan.full.legs))
    }

    @Test("A shape cut finer keeps its size and stays whole")
    func cut() {
        let plain = VistaMeshData.block(halfWidth: 1, height: 2, colour: WorldTint(0, 0, 0))
        let fine = plain.cut(into: 1_001)
        #expect(fine.triangles == 1_001)
        #expect(plain.cut(into: 3) == plain)
        func area(_ mesh: VistaMeshData) -> Float {
            stride(from: 0, to: mesh.indices.count, by: 3).reduce(0) { sum, at in
                let (a, b, c) = (mesh.vertices[Int(mesh.indices[at])].position, mesh.vertices[Int(mesh.indices[at + 1])].position,
                                 mesh.vertices[Int(mesh.indices[at + 2])].position)
                let (u, v) = (b - a, c - a)
                let across = SIMD3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
                return sum + (across * across).sum().squareRoot() / 2
            }
        }
        #expect(abs(area(fine) - area(plain)) < 0.01)
    }

    @Test("The two lights are a clear noon and a wet night, whatever day it is")
    func lights() throws {
        let composer = try WorldSceneComposer(region: .lowlands)
        let (noon, night) = (WorldRunPlan.Light.noon.hour(in: composer.region), WorldRunPlan.Light.night.hour(in: composer.region))
        #expect(composer.region.weather(onDay: noon.day) == "clear")
        #expect(composer.region.weather(onDay: night.day) == "rain")
        #expect(noon.hour == 12)
        #expect(night.hour == 22)
    }
}
