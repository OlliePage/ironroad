import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Connectors in Settings", .serialized)
@MainActor
struct ConnectorsTests {
    private actor Server: WorkoutSourcesAPI {
        private(set) var hevy: WorkoutSourcesPayload.Hevy?
        private(set) var asked = 0
        private var refusal: SkillsAPIError?
        init(hevy: WorkoutSourcesPayload.Hevy? = .init(isOn: true, changedAt: nil)) { self.hevy = hevy }
        func refuse(_ error: SkillsAPIError?) { refusal = error }
        func workoutSources() async throws -> WorkoutSourcesPayload {
            if let refusal { throw refusal }
            return .init(hevy: hevy)
        }
        func setHevy(isOn: Bool) async throws -> WorkoutSourcesPayload {
            asked += 1
            if let refusal { throw refusal }
            hevy = .init(isOn: isOn, changedAt: ConnectorsTests.friday)
            return .init(hevy: hevy)
        }
    }

    /// 1 January 2027 at noon, a Friday.
    nonisolated static let friday = Date(timeIntervalSince1970: 1_798_804_800)
    private static let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private let settings: ConnectionSettings = {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://sources-test.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        return settings
    }()
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Sources-" + UUID().uuidString)

    private func store(_ server: Server) -> PhoneHevySwitchStore {
        PhoneHevySwitchStore(settings: settings, cache: .workoutSources(rootURL: folder), clientProvider: { server })
    }

    private func workout(_ id: String, daysAgo: Double, badge: String?) -> WorkoutSummaryPayload {
        WorkoutSummaryPayload(id: id, title: id, startedAt: nil, endedAt: Self.friday.addingTimeInterval(-daysAgo * 86_400), exerciseCount: 1,
                              attributions: [.init(skill: .chest, xp: 100)], detailsAvailable: true, badge: badge)
    }

    @Test("Off and on again is what the server says, and the row says since when")
    func offAndOn() async throws {
        let server = Server(), hevy = store(server)
        #expect(hevy.isOn == nil, "nothing is claimed before the server has said")
        await hevy.refresh()
        #expect(hevy.isOn == true && hevy.offSince == nil)
        #expect(await hevy.set(false))
        #expect(hevy.isOn == false && hevy.offSince == Self.friday)
        #expect(store(server).isOn == false, "the next opening knows at once")
        #expect(await hevy.set(true))
        #expect(hevy.isOn == true && hevy.offSince == nil && hevy.errorMessage == nil)
        #expect(await !hevy.set(true), "nothing to change")
        #expect(await server.asked == 2)
    }

    @Test("A change the server does not take goes back and says so")
    func refusedGoesBack() async throws {
        let server = Server(), hevy = store(server)
        await hevy.refresh()
        await server.refuse(.transport)
        #expect(await !hevy.set(false))
        #expect(hevy.isOn == true && hevy.choosing == nil)
        #expect(hevy.errorMessage == "Not changed. Try again when you have signal.")
        await hevy.refresh()
        #expect(hevy.isOn == true, "a page opened with no signal keeps what it knew")
        await server.refuse(nil)
        #expect(await hevy.set(false))
        #expect(hevy.errorMessage == nil && hevy.isOn == false)
    }

    @Test("There is no Hevy switch for a player whose Hevy is not read here")
    func secondPlayer() async throws {
        let server = Server(hevy: nil), hevy = store(server)
        await hevy.refresh()
        #expect(hevy.isOn == nil)
        #expect(await !hevy.set(false))
        #expect(await server.asked == 0)
    }

    @Test("Switching an app off dims its workouts and removes none", arguments: [
        (true, true as Bool?, []), (true, false, ["hevy"]), (false, true, ["health"]), (false, false, ["health", "hevy"]), (true, nil, []),
    ])
    func offDimsNeverRemoves(health: Bool, hevy: Bool?, dimmed: [String]) {
        let log = [workout("hevy", daysAgo: 3, badge: "hevy"), workout("ours", daysAgo: 0, badge: "ironroad"),
                   workout("health", daysAgo: 1, badge: "health"), workout("old", daysAgo: 9, badge: "hevy"),
                   workout("unknown", daysAgo: 2, badge: "somewhere-new")]
        let rows = WorkoutSourceRow.latest(log, healthIsOn: health, hevyIsOn: hevy)
        #expect(rows.map(\.id) == ["health", "hevy", "old"], "from other apps alone, the newest first")
        #expect(rows.filter(\.isOff).map(\.id) == dimmed.flatMap { $0 == "hevy" ? ["hevy", "old"] : [$0] })
        #expect(rows.allSatisfy { $0.workout.totalXP == 100 })
    }

    @Test("The words of a switch that is off, and the days of the list")
    func words() {
        func day(_ days: Double) -> String {
            WorkoutLogCopy.dayDone(Self.friday.addingTimeInterval(-days * 86_400), now: Self.friday, calendar: Self.london)
        }
        #expect([day(-0.1), day(0), day(1), day(6)] == ["Today", "Today", "Thursday", "Saturday"])
        #expect(day(7).contains("25") && day(7).contains("2026"), "a week ago is a date, or it would read as today")
        func off(_ since: Date?) -> String { WorkoutLogCopy.hevyIsOff(since: since, now: Self.friday, calendar: Self.london) }
        #expect(off(nil) == "Off. What you have stays, and so do your routines.")
        #expect(off(Self.friday) == "Off since today. What you have stays, and so do your routines.")
        let later = Self.friday.addingTimeInterval(9 * 86_400)
        #expect(WorkoutLogCopy.hevyIsOff(since: Self.friday.addingTimeInterval(2 * 86_400), now: later, calendar: Self.london).contains("3"))
        for words in [off(nil), WorkoutLogCopy.hevyCameBackOn, HevyConnectionCopy.offKeeps, WorkoutLogCopy.healthBrings,
                      WorkoutLogCopy.healthIsOff, WorkoutLogCopy.notChanged, WorkoutLogCopy.notChangedWithoutSignal] {
            #expect(!words.contains("\u{2014}"))
        }
    }
}
