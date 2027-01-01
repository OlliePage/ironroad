import Foundation
import IronroadCore
import Testing
import UIKit

@testable import Ironroad

/// Everybody who plays, between this phone and the server. All of them are made up.
@Suite("Everybody's levels on the phone")
@MainActor
struct FriendsStoreTests {
    nonisolated private static func payload(_ names: String..., own: String? = nil) -> FriendsPayload {
        let levels = FriendLevels(levelsBySkill: [.chest: 20])
        return FriendsPayload(name: own, suggestedName: own == nil ? "Sam" : nil, you: levels, friends: names.map { FriendPayload(name: $0, levels: levels) })
    }

    /// The player has a total of 100.
    nonisolated private static func totals(_ others: KeyValuePairs<String, Int>) -> FriendsPayload {
        FriendsPayload(name: "Alex", you: FriendLevels(totalLevel: 100, skills: []),
                       friends: others.map { FriendPayload(name: $0.key, levels: FriendLevels(totalLevel: $0.value, skills: [])) })
    }

    @Test("Rook starts empty and only his worn pieces fill the board")
    func rivalKit() throws {
        func kit(equipped: [String], reserve: [String], id: Int = FriendsPresentation.rival) -> FriendKit {
            let row = FriendsPresentation.Row(id: id, name: "Player", levels: FriendLevels(levelsBySkill: [:]),
                                              place: 1, equipped: equipped)
            return FriendKit(player: row, reserve: reserve)
        }
        let empty = kit(equipped: [], reserve: ["abbey_handwraps"])
        #expect(empty.worn.bySlot.isEmpty)
        #expect(empty.reserve == ["abbey_handwraps"])
        let partial = kit(equipped: ["abbey_handwraps"], reserve: ["abbey_cowl"])
        #expect(partial.worn.bySlot == [.hands: .bagItem("abbey_handwraps")])
        for id in [FriendsPresentation.you, 0] {
            let human = kit(equipped: ["abbey_handwraps"], reserve: ["abbey_cowl"], id: id)
            #expect(human.worn == partial.worn)
            #expect(human.reserve.isEmpty)
        }

        // Include every socket for which the catalogue has a one-handed outfit.
        let outfit = WornSlot.allCases.compactMap { slot in
            ItemCatalog.all.first { $0.slot == slot && !$0.twoHanded }
        }
        let full = kit(equipped: outfit.map { $0.id.rawValue }, reserve: [])
        for piece in outfit {
            let slot = try #require(piece.slot)
            #expect(full.worn.bySlot[slot]?.itemID == piece.id)
        }
        let bar = EquipmentItemID.ironboundBarbell.rawValue
        let blocked = kit(equipped: [bar, "basalt_tower_shield"], reserve: [])
        #expect(blocked.worn.bySlot[.shield] == nil)
        #expect(PhoneShieldSlotBlock.blockingWeaponName(loadout: blocked.worn) == "Ironbound Barbell")
        #expect(FriendKit.availableStakes([bar, "abbey_handwraps"], sources: [bar: "private"]) == ["abbey_handwraps"])
        #expect(FriendKit.availableStakes([bar], sources: nil) == [bar])
    }

    @Test("All eleven sockets fit on a narrow profile, a short phone and an iPad")
    func rivalSockets() {
        #expect(PhoneWornSlot.allCases.compactMap(\.core).count == 11)
        for room in [CGSize(width: 217, height: 300), CGSize(width: 272, height: 210),
                     CGSize(width: 360, height: 380), CGSize(width: 480, height: 680)] {
            let board = FriendKit.board(in: room)
            #expect(board.size.width <= room.width)
            let bounds = CGRect(origin: .zero, size: board.size)
            var occupied = [CGRect]()
            for slot in PhoneWornSlot.allCases {
                let tile = CGRect(x: slot.position.x * bounds.width - board.socket / 2,
                                  y: slot.position.y * bounds.height - board.socket / 2,
                                  width: board.socket, height: board.socket)
                #expect(bounds.contains(tile))
                #expect(board.socket >= 44)
                #expect(!occupied.contains { $0.intersects(tile) })
                occupied.append(tile)
            }
        }
    }

    @Test("A friend's skill fits above the icon and level on a phone and in a narrow pane")
    func levelRows() throws {
        let face = try #require(IronroadStyle.runeScapeFontName)
        let widths: [(CGFloat, Bool)] = [(320, false), (375, false), (402, false), (430, false), (265, true), (480, true)]
        for (screen, pad) in widths {
            let width = screen - 48
            let name = try #require(UIFont(name: face, size: pad ? PadPanes.Size.body : 14))
            let level = try #require(UIFont(name: face, size: pad ? PadPanes.Size.pageTitle : 22))
            let count = FriendLevelsGrid.columnsThatFit(width: width, name: name.pointSize, level: level.pointSize, maximum: 3)
            if screen >= 402 { #expect(count == 3) }
            let inner = floor((width - 2 - CGFloat(count - 1) * 6) / CGFloat(count)) - 10
            let height = FriendLevelsGrid.minimumHeight(name: name.pointSize, level: level.pointSize)
            #expect(name.lineHeight + 2 + max(30, level.lineHeight) <= height - 8)
            for value in ["1", "99"] {
                let number = (value as NSString).size(withAttributes: [.font: level]).width
                #expect(30 + 6 + number <= inner)
            }
            for skill in Skill.allCases {
                let label = (skill.displayName as NSString).size(withAttributes: [.font: name]).width
                #expect(label <= inner)
            }
            #expect(Skill.grid(across: count) == Skill.gridOrder)
        }
    }

    @MainActor private final class Device {
        var scope = "one"
        let defaults = UserDefaults(suiteName: "friends-\(UUID().uuidString)")!
        var asked: [String] = []
        var bodies: [String] = []
        /// What the server says to each request in turn. Nil is no signal.
        var answers: [(status: Int, body: Data)?] = []
        /// Runs before an answer comes back.
        var meanwhile: (@MainActor () async -> Void)?

        func says(_ payload: some Encodable) throws { answers.append((200, try APIJSONCoding.encode(payload))) }
        func says(_ status: Int, _ code: String) { answers.append((status, Data(#"{"error":{"code":"\#(code)","message":"No."}}"#.utf8))) }

        func store() -> FriendsStore {
            let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write", transport: { request in
                try await self.respond(to: request)
            })
            return FriendsStore(.init(client: { client }, scope: { self.scope }, defaults: defaults))
        }

        private func respond(to request: URLRequest) async throws -> (Data, URLResponse) {
            asked.append("\(request.httpMethod ?? "GET") \(request.url!.path) \(request.value(forHTTPHeaderField: "Authorization") ?? "")")
            bodies.append(String(decoding: request.httpBody ?? Data(), as: UTF8.self))
            let answer = answers.removeFirst()
            let waiting = meanwhile
            meanwhile = nil
            await waiting?()
            guard let answer else { throw URLError(.notConnectedToInternet) }
            return (answer.body, HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!)
        }
    }

    @Test("The list is read, and a name that is kept shows at once without the list being asked for again")
    func requests() async throws {
        let device = Device(), store = device.store()
        #expect(store.friends == nil && store.problem == nil)
        try device.says(Self.payload("Ro"))
        await store.refresh()
        #expect(store.friends?.rows.map(\.name) == ["You", "Ro"])
        #expect(store.friends?.name == nil && store.friends?.suggestedName == "Sam")
        try device.says(FriendNamePayload(name: "Alex"))
        #expect(await store.setName(" Alex ") == nil)
        #expect(store.friends?.name == "Alex" && store.friends?.suggestedName == nil)
        #expect(store.friends?.rows.map(\.name) == ["Alex", "Ro"])
        #expect(device.asked == ["GET /friends read", "PUT /friends/name write"])
        #expect(device.bodies == ["", #"{"name":"Alex"}"#])
    }

    @Test("A name given before the list was ever read is there once it is, as in the welcome")
    func nameFirst() async throws {
        let device = Device(), store = device.store()
        try device.says(FriendNamePayload(name: "Alex"))
        try device.says(Self.payload("Ro", own: "Alex"))
        #expect(await store.setName("Alex") == nil)
        #expect(store.friends?.name == "Alex")
    }

    @Test("A rival is private, namesakes stay separate, and a late read cannot replace a saved setting")
    func rival() async throws {
        let device = Device(), store = device.store()
        let levels = FriendLevels(levelsBySkill: [.chest: 42])
        let career = RivalCareer(seed: 3, daysPerWeek: 1, weeklyXP: 1200, levels: levels.skills, difficulty: .normal)
        let start = RivalProfile(settings: RivalSettings(), weekStart: .now, trainingDays: [1, 1, 1, 1], meetingsThisWeek: 0)
        let request = RivalSettings(state: .active, name: "Kit", difficulty: .normal, weeklyLimit: 1)
        let saved = RivalProfile(settings: RivalSettings(revision: 1, state: .active, name: "Kit", difficulty: .normal, weeklyLimit: 1),
                                 weekStart: start.weekStart, trainingDays: start.trainingDays, meetingsThisWeek: 0, season: career.season)
        try device.says(Self.payload("Kit"))
        await store.refresh()
        try device.says(start)
        await store.refreshRival()
        #expect(store.friends?.rows.count == 2)
        try device.says(start)
        try device.says(saved)
        device.meanwhile = { #expect(await store.saveRival(request, account: "one")) }
        await store.refreshRival()
        #expect(store.friends?.rows.map(\.name) == ["Kit", "You", "Kit"])
        #expect(store.friends?.rows.first?.isRival == true)
        #expect(store.friends?.order.ahead == [])
        #expect(device.asked == ["GET /friends read", "GET /rival read", "GET /rival read", "PUT /rival write"])
        device.scope = "two"
        #expect(store.rival == nil)
        #expect(await store.saveRival(request, account: "one") == false)
        #expect(device.asked.count == 4)
    }

    @Test("Profiles follow the right wearer, preserve ties and close on an ambiguous refresh")
    func profileSelection() throws {
        let levels = FriendLevels(levelsBySkill: [.chest: 80])
        let hood = FriendPayload(name: "Kit", levels: levels, outfit: .init(worn: ["head": "abbey_cowl"]))
        let wraps = FriendPayload(name: "Kit", levels: levels, outfit: .init(worn: ["hands": "abbey_handwraps"]))
        let empty = FriendPayload(name: "Sam", levels: levels, outfit: .init(worn: [:]))
        let legacy = FriendPayload(name: "Alex", levels: levels)
        let page = FriendsPresentation(.init(name: "Me", you: levels, friends: [hood, wraps, empty, legacy]))
        let place = FriendsPlace()
        #expect(page.rows.allSatisfy { $0.place == 1 })
        #expect(!place.asksName(page))
        #expect(page.other(2)?.equipped == [])
        #expect(page.other(3)?.equipped == nil)
        place.choose(0, in: page)
        #expect(place.player(in: page)?.figure.worn[.head] == "abbey_cowl")
        place.choose(1, in: page)
        #expect(place.player(in: page)?.figure.worn == [.hands: "abbey_handwraps"])
        let swapped = FriendsPresentation(.init(name: "Me", you: levels, friends: [wraps, hood, empty, legacy]))
        #expect(place.player(in: swapped) == nil)
        place.reconcile(swapped)
        #expect(place.player(in: page) == nil)
        place.choose(2, in: page)
        let changed = FriendsPresentation(.init(name: "Me", you: levels, friends: [hood, wraps, legacy, empty]))
        #expect(place.player(in: changed) == nil)
        place.clear()
        #expect(place.player(in: page) == nil)
    }

    @Test("The last confirmed kit stays during a failed refresh and a late answer cannot undo a removal")
    func latestGear() async throws {
        let device = Device(), store = device.store(), levels = Self.payload().you
        func list(_ worn: [String: String]) -> FriendsPayload {
            FriendsPayload(name: nil, you: levels,
                           friends: [FriendPayload(name: "Kit", levels: levels, outfit: .init(worn: worn))],
                           yourOutfit: .init(worn: ["head": "abbey_cowl"]))
        }
        let old = list(["hands": "abbey_handwraps"])
        try device.says(old)
        await store.refresh()
        try device.says(list(["body": "plate_cuirass"]))
        await store.refresh()
        try device.says(old)
        device.answers.append(nil)
        device.meanwhile = { await store.refresh() }
        await store.refresh()
        #expect(store.problem == .noSignal)
        #expect(store.friends?.other(0)?.figure.worn == [.body: "plate_cuirass"])
        #expect(store.friends?.rows.first(where: \.isYou)?.figure.worn == [.head: "abbey_cowl"])
        try device.says(old)
        try device.says(list([:]))
        device.meanwhile = { await store.refresh() }
        await store.refresh()
        #expect(store.problem == nil)
        #expect(store.friends?.other(0)?.equipped == [])
        #expect(store.friends?.other(0)?.figure.worn.isEmpty == true)
    }

    @Test("A single list read dresses every wearer, including a new player, and a rename keeps the outfits")
    func allOutfits() async throws {
        let device = Device(), store = device.store(), levels = Self.payload().you
        let people = [
            FriendPayload(name: "Kit", levels: levels, outfit: .init(worn: ["hands": "abbey_handwraps"])),
            FriendPayload(name: FriendName.none, levels: levels,
                          outfit: .init(worn: ["weapon": "wood_axe", "shield": "wayfarer_shield"]))
        ]
        let own = FriendOutfit(worn: ["body": "leather_jerkin"])
        try device.says(FriendsPayload(name: nil, you: levels, friends: people, yourOutfit: own))
        await store.refresh()
        let page = try #require(store.friends)
        #expect(page.other(0)?.figure.worn == [.hands: "abbey_handwraps"])
        #expect(page.other(1)?.figure.worn == [.weapon: "wood_axe", .shield: "wayfarer_shield"])
        #expect(page.rows.first(where: \.isYou)?.figure.worn == [.body: "leather_jerkin"])
        try device.says(FriendNamePayload(name: "Sam"))
        #expect(await store.setName("Sam") == nil)
        #expect(store.friends?.rows.map(\.equipped) == page.rows.map(\.equipped))
        #expect(device.asked == ["GET /friends read", "PUT /friends/name write"])
    }

    @Test("Each account sees only its own rival alongside the same human wearers")
    func rivalAndKitAfterSwitch() async throws {
        let device = Device(), store = device.store(), levels = Self.payload().you
        let person = FriendPayload(name: "Rook", levels: levels, outfit: .init(worn: ["body": "plate_cuirass"]))
        let people = FriendsPayload(name: "Sam", you: levels, friends: [person], yourOutfit: .init(worn: [:]))
        var season = RivalCareer(seed: 3, daysPerWeek: 1, weeklyXP: 1200, levels: levels.skills, difficulty: .normal).season
        season.equipped = ["abbey_cowl"]
        let profile = RivalProfile(settings: RivalSettings(state: .active, name: "Rook", difficulty: .normal, weeklyLimit: 1),
                                   weekStart: .now, trainingDays: [1, 1, 1, 1], meetingsThisWeek: 0, season: season)
        try device.says(people)
        await store.refresh()
        try device.says(profile)
        await store.refreshRival()
        let page = try #require(store.friends)
        #expect(page.other(0)?.figure.worn == [.body: "plate_cuirass"])
        #expect(page.other(FriendsPresentation.rival)?.figure.worn == [.head: "abbey_cowl"])
        #expect(page.order == FriendsPresentation(people).order)
        store.shows(page.order)
        #expect(device.store().friends == nil)
        try device.says(profile)
        try device.says(people)
        device.meanwhile = {
            device.scope = "two"
            store.clear()
            await store.refresh()
        }
        await store.refreshRival()
        #expect(store.rival == nil)
        #expect(store.friends?.rows.contains(where: \.isRival) == false)
        #expect(store.friends?.other(0)?.figure.worn == [.body: "plate_cuirass"])
        device.scope = "one"
        #expect(store.friends == nil && store.rival == nil)
    }

    @Test("What cannot be a name is not sent, and what the server refuses says why and changes nothing", arguments: [
        (400, "name_invalid", .badName), (503, "service_unavailable", .serverBusy), (401, "unauthorised", .serverBusy), (404, "", .serverBusy)
    ] as [(Int, String, FriendsProblem)])
    func refused(status: Int, code: String, problem: FriendsProblem) async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        let before = store.friends
        for typed in ["  ", "alex@example.com", String(repeating: "x", count: 41)] { #expect(await store.setName(typed) == .badName) }
        #expect(device.asked.count == 1)
        device.says(status, code)
        #expect(await store.setName("Alex") == problem)
        #expect(store.friends == before && before != nil)
    }

    @Test("A read that fails says why and keeps the last list on the page, and the next good one takes the words away")
    func failedRead() async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        device.answers.append(nil)
        await store.refresh()
        #expect(store.problem == .noSignal && store.friends?.rows.count == 2)
        device.says(503, "service_unavailable")
        await store.refresh()
        #expect(store.problem == .serverBusy && store.friends?.rows.count == 2)
        try device.says(Self.payload("Ro", "Kit"))
        await store.refresh()
        #expect(store.problem == nil && store.friends?.rows.count == 3)
    }

    @Test("Whoever passed the player is said the next time the list is opened, once, and to that player alone")
    func passed() async throws {
        let device = Device(), first = device.store()
        try device.says(Self.totals(["Morgan": 90, "Kit": 120]))
        await first.refresh()
        first.shows(first.friends?.order)
        #expect(first.passed == [], "There was no earlier list")

        // The app is started again, and has the newer list before it is opened.
        let store = device.store()
        try device.says(Self.totals(["Morgan": 110, "Kit": 120]))
        await store.refresh()
        #expect(store.passed == [])
        store.shows(store.friends?.order)
        #expect(store.passed == ["Morgan"])
        #expect(store.fall?.place == 3 && store.fall?.was == 2)
        // It stays while the list is open, and a newer read adds to it.
        try device.says(Self.totals(["Morgan": 111, "Kit": 120]))
        await store.refresh()
        store.shows(store.friends?.order)
        #expect(store.passed == ["Morgan"])

        store.shows(nil)
        #expect(store.passed == [])
        store.shows(store.friends?.order)
        #expect(store.passed == [] && store.fall == nil, "It was said the time before")

        store.shows(nil)
        device.scope = "two"
        try device.says(Self.totals(["Morgan": 110, "Kit": 90]))
        await store.refresh()
        store.shows(store.friends?.order)
        #expect(store.passed == [], "Another player's order was read")
    }

    @Test("Whoever signs in next never sees them, not even from an answer that was on its way")
    func anotherPlayer() async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        device.answers.append(nil)
        await store.refresh()
        device.scope = "two"
        #expect(store.friends == nil && store.problem == nil)
        device.scope = "one"
        try device.says(Self.payload("Ro", "Kit"))
        device.meanwhile = { device.scope = "two" }
        await store.refresh()
        #expect(store.friends == nil)
        device.scope = "one"
        #expect(store.friends?.rows.count == 2)
    }

    @Test("A list asked for before a name was changed, and answered after it, does not bring the old one back")
    func lateAnswer() async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro", own: "Al"))
        await store.refresh()
        try device.says(Self.payload("Ro", own: "Al"))
        try device.says(FriendNamePayload(name: "Alex"))
        device.meanwhile = { #expect(await store.setName("Alex") == nil) }
        await store.refresh()
        #expect(store.friends?.name == "Alex")
    }
}
