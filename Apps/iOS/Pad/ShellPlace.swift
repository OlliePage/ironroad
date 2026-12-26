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
    let skills = SkillsPlace()
    let log = LogPlace()
    let challenges = ChallengesPlace()
    let kit = KitPlace()
    let settings = SettingsPlace()
    let wiki = WikiPlace()

    func clear() {
        home.clear()
        skills.clear()
        log.clear()
        challenges.clear()
        kit.clear()
        settings.clear()
        wiki.clear()
    }
}

@MainActor @Observable
final class HomePlace {
    func clear() {}
}

@MainActor @Observable
final class SkillsPlace {
    func clear() {}
}

@MainActor @Observable
final class LogPlace {
    func clear() {}
}

@MainActor @Observable
final class ChallengesPlace {
    func clear() {}
}

@MainActor @Observable
final class KitPlace {
    func clear() {}
}

@MainActor @Observable
final class SettingsPlace {
    func clear() {}
}

@MainActor @Observable
final class WikiPlace {
    func clear() {}
}
