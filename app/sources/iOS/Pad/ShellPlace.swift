import Foundation
import IronroadCore
import Observation
import SwiftUI

/// What is open on each page, held above the pages by the root screen.
///
/// On iPhone a page remembers its own place, because it is one column and the
/// next thing covers it. On iPad several things are open side by side, and the
/// window can be turned, resized or narrowed to the iPhone's layout at any
/// moment. Nothing kept inside a view that is rearranged would survive that,
/// so the choice is kept here and the page only draws it.
///
/// Everything here names rows of one player's account, so all of it goes when
/// the connection changes: a page must never look up an old account's row.
@MainActor @Observable
final class ShellPlace {
    let home = HomePlace()
    let plan = PlanPlace()
    let friends = FriendsPlace()
    let skills = SkillsPlace()
    let log = LogPlace()
    let challenges = ChallengesPlace()
    let kit = KitPlace()
    let settings = SettingsPlace()
    let wiki = WikiPlace()
    let train = TrainPlace()
    /// Counts the presses of Command-R. The shell reads its own stores again;
    /// a page with reads of its own watches this (`padRefreshes`).
    var refreshRequests = 0

    init() {
        #if DEBUG
        for argument in ProcessInfo.processInfo.arguments where argument.hasPrefix("--ironroad-open=") {
            open(argument.dropFirst("--ironroad-open=".count).split(separator: "/").map(String.init))
        }
        TrainFixture.arrange(train)
        ChooserBoards.arrange(plan)
        if let words = TrainFixture.board?.logWords { open(words) }
        if let lift = TrainFixture.board?.lift { log.openLift(lift) }
        #endif
    }

    func clear() {
        home.clear()
        plan.clear()
        friends.clear()
        skills.clear()
        log.clear()
        challenges.clear()
        kit.clear()
        settings.clear()
        wiki.clear()
        train.clear()
    }

    #if DEBUG
    /// The page named by `--ironroad-open=`, such as `log/lifts`.
    static var openingPage: ShellDestination? {
        let prefix = "--ironroad-open="
        if FriendsSamples.asked != nil { return .friends }
        return ProcessInfo.processInfo.arguments.first { $0.hasPrefix(prefix) }
            .flatMap { $0.dropFirst(prefix.count).split(separator: "/").first }
            .flatMap { ["home": .home, "plan": .home, "skills": .skills, "log": .adventureLog, "challenges": .quests,
                        "kit": .inventory, "settings": .settings, "wiki": .settings, "friends": .friends, "train": .train][String($0)] }
            ?? TrainFixture.openingPage
    }

    private func open(_ words: [String]) {
        guard let page = words.first else { return }
        let rest = Array(words.dropFirst())
        switch page {
        case "home": home.open(rest)
        case "plan": plan.open(rest)
        case "skills", "friends":
            if let sample = FriendsSamples.asked { sample.open(friends) }
            else { skills.open(rest) }
        case "log": log.open(rest)
        case "challenges": challenges.open(rest)
        case "kit": kit.open(rest)
        case "settings": settings.open(rest)
        case "wiki":
            settings.open(["wiki"])
            wiki.open(rest)
        case "train": train.open(rest)
        default: break
        }
    }
    #endif
}
