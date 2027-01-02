import Foundation
import IronroadCore

extension FriendsStore {
    /// The app's own, over the server that is connected.
    static func live(settings: ConnectionSettings) -> FriendsStore {
        #if DEBUG
        if let samples = FriendsSamples.asked { return samples.store }
        #endif
        return FriendsStore(.init(
            client: {
                settings.configuration.map {
                    SkillsAPIClient(baseURL: $0.url, readKey: $0.key, appWriteKey: settings.appWriteKey)
                }
            },
            scope: { settings.accountScope }))
    }
}

#if DEBUG
/// Made-up players for `--ironroad-open=friends`, so a picture or a
/// screen test needs no server. More words: `player` opens one of them, `name`
/// asks the player's own name, `passed` has somebody who went past them, `alone`
/// has nobody else, `failed` has no signal, `rival` adds Rook in his first week.
struct FriendsSamples {
    let words: Set<String>

    static let asked: FriendsSamples? = {
        let prefix = "--ironroad-open="
        let words = ProcessInfo.processInfo.arguments.first { $0.hasPrefix(prefix) }?.dropFirst(prefix.count).split(separator: "/").map(String.init) ?? []
        return words.contains("friends") ? FriendsSamples(words: Set(words)) : nil
    }()

    @MainActor func open(_ place: FriendsPlace) {
        if words.contains("player") { place.choose(0) }
    }

    @MainActor var store: FriendsStore {
        let scope = "samples", defaults = UserDefaults(suiteName: "ironroad-friends-samples")!
        let last = try? JSONEncoder().encode(FriendsOrder(ahead: [], behind: ["Morgan", "Robin"]))
        defaults.set(words.contains("passed") ? last : nil, forKey: FriendsStore.orderKey(scope))
        let server = client
        return FriendsStore(.init(client: { server }, scope: { scope }, defaults: defaults))
    }

    var traveller: OwnBody? {
        FriendsPresentation(Self.payload(words)).rows.first(where: \.isYou)?.figure
    }

    private var client: SkillsAPIClient {
        SkillsAPIClient(baseURL: URL(string: "https://ironroad.invalid")!, readKey: "sample", appWriteKey: "sample", transport: { [words] request in
            if words.contains("failed") { throw URLError(.notConnectedToInternet) }
            let body: Data
            if request.url?.lastPathComponent == "rival" {
                let active = words.contains("rival")
                var season = active ? RivalCareer(seed: 3, daysPerWeek: 1, weeklyXP: 0,
                    levels: Self.payload(words).you.skills, difficulty: .normal).season : nil
                // A first find leaves Rook's own shirt and belt visible.
                if words.contains("first-find") { season?.equipped = ["lotus_band"] }
                if words.contains("wrist") { season?.equipped = ["leather_palm_guards"] }
                if words.contains("barbell") { season?.equipped = ["ironbound_barbell"] }
                let profile = RivalProfile(settings: RivalSettings(state: active ? .active : .unintroduced),
                    weekStart: .now, trainingDays: [1, 1, 1, 1], meetingsThisWeek: 0, season: season,
                    wager: active ? RivalWager(available: [], locked: nil, last: nil) : nil)
                body = try APIJSONCoding.encode(profile)
            } else if request.httpMethod == "PUT" {
                body = request.httpBody ?? Data()
            } else {
                body = try APIJSONCoding.encode(Self.payload(words))
            }
            return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
    }

    private static func payload(_ words: Set<String>) -> FriendsPayload {
        func levels(_ levels: [Int]) -> FriendLevels { FriendLevels(levelsBySkill: Dictionary(uniqueKeysWithValues: zip(Skill.allCases, levels))) }
        let others = [
            FriendPayload(name: "Morgan", levels: levels([62, 71, 58, 55, 52, 49, 74, 66, 70, 41, 63, 55, 47, 28, 21]),
                          outfit: .init(worn: ["head": "abbey_cowl", "body": "leather_jerkin", "hands": "abbey_handwraps"])),
            FriendPayload(name: "Robin", levels: levels([48, 55, 44, 41, 40, 39, 60, 52, 57, 38, 49, 71, 58, 31, 12]),
                          outfit: .init(worn: ["weapon": "wood_axe", "shield": "wayfarer_shield",
                            "head": "leather_hood", "body": "strongmans_harness", "legs": "leather_leggings",
                            "hands": "knurled_gauntlets", "feet": "wayfarer_boots"])),
            FriendPayload(name: "Alex from work", levels: levels([51, 49, 47, 44, 43, 40, 52, 48, 50, 33, 45, 40, 36, 19, 1]),
                          outfit: .init(worn: ["body": "plate_cuirass"])),
            FriendPayload(name: FriendName.none, levels: levels([]), outfit: .init(worn: [:]))
        ]
        return FriendsPayload(name: words.contains("name") ? nil : "Sam", suggestedName: words.contains("name") ? "Sam" : nil,
                              you: levels([69, 81, 74, 64, 54, 64, 73, 72, 76, 1, 72, 1, 1, 1, 1]), friends: words.contains("alone") ? [] : others,
                              yourOutfit: .init(worn: ["weapon": "ironbound_barbell",
                                "head": "plate_helm", "body": "blackiron_cuirass", "legs": "plate_greaves",
                                "hands": "blackiron_gauntlets", "feet": "plate_sabatons"]))
    }
}
#endif
