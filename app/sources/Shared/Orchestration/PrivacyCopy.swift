import Foundation

/// The privacy page: in Settings, and one tap from Apple's button in the
/// welcome. Everything on it has to be true of the code. `PrivacyPageTests`
/// names every table that holds something of a player's, with the line here that
/// says so. The whole policy is `docs/product/2026-12-22-privacy-policy.md`:
/// what changes here changes there.
public enum PrivacyCopy {
    public static let back = "BACK"
    /// The address in the policy.
    public static let contact = "products15816@gmail.com"
    /// The last thing on the page, once `policy(at:)` has somewhere to go.
    public static let wholePolicy = "Read the whole policy"

    /// Where the whole policy is on the web. `address` is the app's own
    /// `IronroadPrivacyPolicy` (`app/project.yml`). Nil while that is blank or no web
    /// address, and then nothing is drawn: a dead link is worse than none. No build
    /// goes to friends without an address of the same shape (`prepare_testflight.py`).
    public static func policy(at address: Any?) -> URL? {
        let address = (address as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.wholeMatch(of: #/https://[^\s/]+\.[^\s]+/#) != nil else { return nil }
        return URL(string: address)
    }

    public enum Line: CaseIterable, Hashable, Sendable {
        case purpose, noAdverts
        case others, ollie
        case training, distances, weight, game, account, joining, devices
        case healthSwitches, healthWorkouts, mindfulness, energy, neverSent
        case hevy, hevyKey, hevyOff
        case server, companies
        case deleteOne, asksFirst, whatStays
        case deleteAll, contact

        public var words: String {
            switch self {
            case .purpose: "Ollie runs Ironroad as a hobby. What it keeps is used to run the game and to put it right, and for nothing else."
            case .noAdverts: "There are no adverts and no tracking, and nothing is sold."

            case .others: "In Friends, everyone with an account sees your chosen name, total level, skill levels and what your traveller is wearing. Other players cannot see inside your bag or see your rival."
            case .ollie: "Ollie runs the server and can see what it keeps."

            case .training: "Your training: workouts, sets, weights, distances and times, and the routines, exercises and plans you make."
            case .distances: "Of a run, a ride or a row recorded here: how far you had gone at every ten seconds, so that you can race it."
            case .weight: "Your weight, typed in or from Apple Health, and when you were weighed."
            case .game: "Your game includes XP, levels, loot, pets and your private rival’s settings, training, meetings and wagers."
            case .account: "When joining is open, your first sign-in with Apple creates your account. Ironroad keeps your chosen name, an identifier from Apple and when you signed in, last played and signed out. \(FirstRunCopy.signInLine)"
            case .joining: "If Ironroad gives you two words to send to Ollie, it keeps your request for up to 14 days. This includes the words, your Apple identifier and the date you asked. If Ollie gave your account a name, Ironroad keeps that too."
            case .devices: "Your devices: where Apple sends your notifications, which went out and which you opened, your time zone, the app's version, and how much work you gave the server each day."

            case .healthSwitches: "Only what you switch on. There are four switches, and all of them start off."
            case .healthWorkouts: "Workouts: what you did and when, how far, how high, your power on a bike, and a score worked out from your heart rate."
            case .mindfulness: "Mindful minutes: when, how many, and the XP they earned."
            case .energy: "Sleep: only your Energy level, which rises with it. With the switch off the level is still sent, as if you had slept an ordinary night."
            case .neverSent: "Never sent to the server: heart-rate readings, when and how long you slept, your date of birth, and where you have been."

            case .hevy: "Your workouts, older ones too, and your routines with their notes. Ironroad only reads them. It changes nothing in Hevy."
            case .hevyKey: "If you give Ironroad a key to your Hevy, the server keeps it sealed and deletes it when you take it back."
            case .hevyOff: "While Hevy is switched off: the day you switched it, and the number and end time of each workout, so that it stays out."

            case .server: "On one server in London, run by Fly.io. Its logs and daily copies are kept in the United States, and so are samples of the traffic, with your internet address, for up to 60 days."
            case .companies: "Apple delivers your notifications, which can name a workout or a level. AI assistants from Anthropic and OpenAI test new versions on a copy of players’ records. Nobody else gets anything, unless the law demands it."

            case .deleteOne: "One workout: in the Log. One kind, in Settings: weigh-ins under \(SettingsPage.bodyWeight.title). In \(SettingsPage.connectors.title): workouts from Apple Health, mindful minutes and Energy readings under \(SettingsPage.health.title), and workouts from Hevy under \(SettingsPage.hevy.title)."
            case .asksFirst: "You are shown what would go, and nothing goes until you say yes. It cannot be undone."
            case .whatStays: "The number, the sort and the end time of each stay, so that it is not counted again. Apple Health and Hevy keep their own copies."

            case .deleteAll: "In Settings, in \(SettingsPage.connectors.title), under \(SettingsPage.connection.title): \(ConnectionCopy.deleteAccount). It goes within a day, and the server's safety copies within 30 days."
            case .contact: "For a copy of it all, to put something right or to ask anything, write to \(PrivacyCopy.contact)."
            }
        }
    }

    public struct Section: Identifiable, Sendable {
        public let title: String
        public let lines: [Line]
        public var id: String { title }
        /// As it stands over its lines.
        public var heading: String { title.uppercased() }
    }

    public static let sections: [Section] = [
        Section(title: "In short", lines: [.purpose, .noAdverts]),
        Section(title: "What others see", lines: [.others, .ollie]),
        Section(title: "What Ironroad keeps", lines: [.training, .distances, .weight, .game, .account, .joining, .devices]),
        Section(title: "From Apple Health", lines: [.healthSwitches, .healthWorkouts, .mindfulness, .energy, .neverSent]),
        Section(title: "From Hevy", lines: [.hevy, .hevyKey, .hevyOff]),
        Section(title: "Where it is", lines: [.server, .companies]),
        Section(title: "To delete a part of it", lines: [.deleteOne, .asksFirst, .whatStays]),
        Section(title: "To delete everything", lines: [.deleteAll, .contact])
    ]
}
