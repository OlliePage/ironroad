import Foundation
@testable import IronroadCore
import Testing

@Suite("Level-up notice list")
struct LevelUpNoticeListTests {
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"
    private static let london = TimeZone(identifier: "Europe/London")!
    /// 18 October 2026, 18:58 in London.
    private static let evening = Date(timeIntervalSince1970: 1_792_346_280)

    private static func notices(_ subjects: [LevelUpSubject] = LevelUpSubject.allCases) throws
        -> [LevelUpNotificationPreview] {
        try subjects.map { try LevelUpNotificationContent.make(eventID: eventID, subject: $0, finalLevel: 51) }
    }

    private static func userInfo(_ notice: LevelUpNotificationPreview, list: Any?) -> [AnyHashable: Any] {
        var info = LevelUpNoticeList.userInfo(for: notice)
        info[LevelUpNoticeList.userInfoKey] = list
        return info
    }

    private static func json(_ notices: [LevelUpNotificationPreview]) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(notices.map(LevelUpNoticeListEntry.init)))
    }

    @Test("Any one push yields every other notice of its event", arguments: LevelUpSubject.allCases)
    func anySurvivor(_ survivor: LevelUpSubject) throws {
        let all = try Self.notices()
        let received = try #require(all.first { $0.subject == survivor })
        let siblings = LevelUpNoticeList.siblings(of: received, userInfo: Self.userInfo(received, list: try Self.json(all)))
        #expect(siblings == all.filter { $0.subject != survivor })
        for sibling in siblings {
            let info = LevelUpNoticeList.userInfo(for: sibling)
            #expect(LevelUpNotificationPreview.parse(userInfo: info, title: sibling.title, body: sibling.body,
                categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue) == sibling)
        }
    }

    @Test("An older push without the list still parses and has no siblings")
    func olderPush() throws {
        let received = try #require(try Self.notices([.fitness]).first)
        for list in [nil, "chest", ["icon_token": "skill.chest"], NSNull()] as [Any?] {
            let info = Self.userInfo(received, list: list)
            #expect(LevelUpNotificationPreview.parse(userInfo: info, title: received.title, body: received.body,
                categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue) == received)
            #expect(LevelUpNoticeList.siblings(of: received, userInfo: info).isEmpty)
        }
    }

    @Test("A malformed or repeated entry is dropped and the rest are kept")
    func malformedEntries() throws {
        let received = try #require(try Self.notices([.fitness]).first)
        let chest: [String: Any] = ["icon_token": "skill.chest", "final_level": 51, "title": "Congratulations!",
                                    "body": "Your Chest level is now 51."]
        func changed(_ key: String, _ value: Any?) -> [String: Any] {
            var entry = chest
            entry["icon_token"] = "skill.back"
            entry[key] = value
            return entry
        }
        let list: [Any] = [1, changed("icon_token", "skill.unknown"), changed("icon_token", "adventureLog"),
                           changed("final_level", true), changed("final_level", 100), changed("title", ""),
                           changed("body", "two\nlines"), changed("body", nil), chest, chest]
        let siblings = LevelUpNoticeList.siblings(of: received, userInfo: Self.userInfo(received, list: list))
        #expect(siblings.map(\.subject) == [.skill(.chest)])
    }

    @Test("Whatever arrives, in any order, each notice is scheduled at most once and none is lost")
    func anyOrder() throws {
        let all = try Self.notices([.skill(.chest), .skill(.back), .skill(.biceps), .fitness])
        for order in permutations(Array(all.indices)) {
            for arriving in 1...order.count {
                var ledger = LevelUpNoticeLedger()
                var pending: [String: Date] = [:], shown: [String: Int] = [:]
                var now = Self.evening
                // Pushes 7 seconds apart straddle the grace period.
                for index in order.prefix(arriving) {
                    let received = all[index], id = received.notificationID
                    for (due, date) in pending where date <= now {
                        shown[due, default: 0] += 1
                        pending[due] = nil
                    }
                    let plan = ledger.receive(received, siblings: all.filter { $0 != received }, at: now,
                                              timeZone: Self.london)
                    #expect(plan.alreadyPresented == (shown[id] != nil))
                    pending[id] = nil
                    if !plan.alreadyPresented { shown[id, default: 0] += 1 }
                    for sibling in plan.siblings {
                        #expect(pending[sibling.notice.notificationID] == nil)
                        let isClaimed = ledger.claim(sibling)
                        #expect(isClaimed)
                        pending[sibling.notice.notificationID] = sibling.presentAt
                    }
                    now.addTimeInterval(7)
                }
                for due in pending.keys { shown[due, default: 0] += 1 }
                #expect(shown == Dictionary(uniqueKeysWithValues: all.map { ($0.notificationID, 1) }))
            }
        }
    }

    @Test("Missing notices follow after the grace period in the order sent")
    func grace() throws {
        let all = try Self.notices([.skill(.chest), .skill(.back), .fitness])
        var ledger = LevelUpNoticeLedger()
        let plan = ledger.receive(all[2], siblings: Array(all.prefix(2)), at: Self.evening, timeZone: Self.london)
        #expect(plan.siblings.map(\.notice) == Array(all.prefix(2)))
        #expect(plan.siblings.map { $0.presentAt.timeIntervalSince(Self.evening) } == [10, 11])
    }

    @Test("A posted sibling waits for the end of quiet hours")
    func quietHours() throws {
        let all = try Self.notices([.skill(.chest), .fitness])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.london
        func date(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour,
                                                            minute: minute, second: second)))
        }
        // 24 to 25 October also crosses the end of British Summer Time.
        for (now, expected) in [(try date(18, 21, 59, 49), try date(18, 21, 59, 59)),
                                (try date(18, 21, 59, 55), try date(19, 6, 0)),
                                (try date(24, 23, 30), try date(25, 6, 0)),
                                (try date(19, 5, 0), try date(19, 6, 0)),
                                (try date(19, 6, 0), try date(19, 6, 0, 10))] {
            var ledger = LevelUpNoticeLedger()
            let plan = ledger.receive(all[1], siblings: [all[0]], at: now, timeZone: Self.london)
            #expect(plan.siblings.map(\.presentAt) == [expected])
        }
    }

    @Test("A refused request can be scheduled by a later push, and old entries are dropped")
    func ledgerMaintenance() throws {
        let all = try Self.notices([.skill(.chest), .skill(.back), .fitness])
        var ledger = LevelUpNoticeLedger(presentations: ["old": Self.evening.addingTimeInterval(-172_801)])
        let planned = try #require(ledger.receive(all[2], siblings: [all[0]], at: Self.evening, timeZone: Self.london)
            .siblings.first)
        #expect(ledger.presentations["old"] == nil)
        let isClaimed = ledger.claim(planned)
        #expect(isClaimed)
        #expect(ledger.receive(all[1], siblings: [all[0]], at: Self.evening, timeZone: Self.london).siblings.isEmpty)
        ledger.forget(planned)
        #expect(ledger.receive(all[1], siblings: [all[0]], at: Self.evening, timeZone: Self.london)
            .siblings.map(\.notice) == [all[0]])
    }

    /// The system runs a workout's pushes side by side, and can end one early.
    @Test("A planned notice belongs to nobody until it is claimed, and then to one push")
    func claims() throws {
        let all = try Self.notices([.skill(.chest), .skill(.back), .skill(.biceps), .fitness])
        var ledger = LevelUpNoticeLedger()
        let power = ledger.receive(all[3], siblings: Array(all.prefix(3)), at: Self.evening, timeZone: Self.london).siblings
        // Chest's own push arrives before Power's has handed anything over.
        let chest = ledger.receive(all[0], siblings: [all[1], all[2], all[3]], at: Self.evening, timeZone: Self.london).siblings
        try #require(power.count == 3 && chest.map(\.notice) == [all[1], all[2]])
        // Chest has arrived, so Power's copy of it is not wanted. Each of them then
        // has a copy of Back drawn, and the first to hand one over is the only one.
        let claims = [power[0], power[1], chest[0], chest[1]].map { ledger.claim($0) }
        #expect(claims == [false, true, false, true])
    }

    @Test("A notice whose own push has arrived is no longer expected, and a late refusal does not undo that")
    func arrivalEndsAClaim() throws {
        let all = try Self.notices([.skill(.chest), .fitness])
        var ledger = LevelUpNoticeLedger()
        let planned = try #require(ledger.receive(all[1], siblings: [all[0]], at: Self.evening, timeZone: Self.london)
            .siblings.first)
        let isClaimed = ledger.claim(planned)
        #expect(isClaimed && ledger.isExpecting(planned))
        #expect(!ledger.receive(all[0], siblings: [all[1]], at: Self.evening, timeZone: Self.london).alreadyPresented)
        #expect(!ledger.isExpecting(planned))
        ledger.forget(planned)
        #expect(ledger.receive(all[1], siblings: [all[0]], at: Self.evening, timeZone: Self.london).siblings.isEmpty)
    }

    /// Were the system to run two processes of the extension, neither would see
    /// the other's claim in time, and the later one is what the ledger keeps.
    @Test("Only an arrival ends a claim, not the same claim made elsewhere")
    func aRivalClaimIsNoArrival() throws {
        let all = try Self.notices([.skill(.chest), .fitness])
        var first = LevelUpNoticeLedger(), second = LevelUpNoticeLedger()
        let planned = try #require(first.receive(all[1], siblings: [all[0]], at: Self.evening, timeZone: Self.london)
            .siblings.first)
        let rival = try #require(second.receive(all[1], siblings: [all[0]], at: Self.evening.addingTimeInterval(0.2),
                                                timeZone: Self.london).siblings.first)
        #expect(planned.presentAt != rival.presentAt)
        let isClaimed = second.claim(rival)
        #expect(isClaimed)
        #expect(!second.hasArrived(planned, by: Self.evening.addingTimeInterval(0.3)))

        let arrival = Self.evening.addingTimeInterval(1)
        _ = second.receive(all[0], siblings: [], at: arrival, timeZone: Self.london)
        #expect(second.hasArrived(planned, by: arrival))
    }

    private func permutations(_ values: [Int]) -> [[Int]] {
        guard values.count > 1 else { return [values] }
        return values.flatMap { value in permutations(values.filter { $0 != value }).map { [value] + $0 } }
    }
}
