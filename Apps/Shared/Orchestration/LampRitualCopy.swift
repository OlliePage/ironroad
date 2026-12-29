import IronroadCore

/// Every word the lamp ritual shows, on iPhone and Watch, so the copy
/// policy and the arithmetic in each line are tested once.
public enum LampRitualCopy {
    public static let prompt = "Where should the light go?"
    public static let holdToRub = "Hold to rub"
    public static let rubbing = "Rubbing…"
    public static let levelUpBadge = "LEVEL UP"
    public static let more = "More"
    public static let backToInventory = "Back to inventory"
    public static let checkResult = "Check result"
    public static let tryAgain = "Try again"
    public static let reloadRecovery = "Load recovery again"
    public static let pending = "Waiting for the road to answer…"
    public static let notSent = "The light didn't reach the road. Your lamp is safe; try again."
    public static let unconfirmed = "The earlier rub is not confirmed. Check its result before rubbing more lamps."
    public static let recoveryBlocked = "Lamp recovery could not be saved or read. No new lamps will be rubbed. Try loading recovery again."
    public static let checkNeedsWriteKey = "The earlier rub is not confirmed. " + ConnectionCopy.needsFullAccess(to: "check its result")
    public static let earlierRubConfirmed = "Your earlier rub had landed."
    /// Under the reason a first send from the Watch changed nothing. Never on a
    /// Check result: the first send may have landed.
    public static let watchUnspent = "Your lamp is safe and hasn't been rubbed."
    /// Over the reason a Check result from the Watch got no further: still unknown, never "safe".
    public static let watchUnconfirmed = "The earlier rub is not confirmed."
    /// Shown on the waiting rub's card while Check result asks.
    public static let checking = "Checking…"
    /// The Watch's reward button: the count stays in the title, as the approved W3 frame draws it.
    public static let watchRubAnother = "Use another lamp"
    public static let staticCopy = [prompt, holdToRub, rubbing, levelUpBadge, more, backToInventory, checkResult,
                                    tryAgain, reloadRecovery, pending, backTo(7), notSent, unconfirmed, recoveryBlocked, checkNeedsWriteKey, earlierRubConfirmed,
                                    watchUnspent, watchUnconfirmed, checking, watchRubAnother, levelCaption(7)]

    /// The same button on the page of another lamp than the one just rubbed: it leads to that page's own.
    public static func watchUse(_ grade: LampGrade) -> String { "Use a \(LampSpendPresentation.lampName(grade))" }

    /// Over a level the skill had lost: "level up" is only for a new one.
    public static func backTo(_ level: Int) -> String { "Back to level \(level)" }

    public static func levelCaption(_ level: Int) -> String { "Level \(level)" }

    /// The caption at a bar's far end, or nil where there is nothing further.
    public static func nextLevelCaption(after level: Int) -> String? {
        level < LevelCurve.maximumLevel ? levelCaption(level + 1) : nil
    }

    public static func promptDetail(quantity: Int) -> String {
        quantity == 1 ? "Gold shows how far one lamp carries each skill"
            : "Gold shows how far \(quantity) lamps carry each skill"
    }

    public static func drawerLine(grade: LampGrade, quantity: Int, outcome: LampSpend.Outcome) -> String {
        let name = LampSpendPresentation.lampName(grade)
        let lamps = quantity == 1 ? "One \(name)" : "\(quantity) \(name)s"
        let line = "\(lamps): \(gain(outcome.xp))"
        return outcome.levelAfter > outcome.levelBefore ? "\(line), enough to reach level \(outcome.levelAfter)" : line
    }

    public static func gain(_ xp: Int) -> String { "+\(XPFormat.whole(xp)) XP" }

    public static func resultHeadline(skill: Skill, levelBefore: Int, levelAfter: Int, duplicate: Bool, isRegained: Bool = false) -> String {
        guard levelAfter > levelBefore else { return skill.displayName }
        if isRegained, !duplicate { return "\(skill.displayName) back to level \(levelAfter)" }
        return duplicate ? "\(skill.displayName) is now level \(levelAfter)" : "\(skill.displayName) level \(levelAfter)!"
    }

    public static func rubAnother(left: Int) -> String { "Use another lamp (\(left) left)" }

    public static func watchCardDetail(_ outcome: LampSpend.Outcome, best: Int? = nil) -> String {
        guard outcome.levelAfter > outcome.levelBefore else { return gain(outcome.xp) }
        return "\(gain(outcome.xp)) · " + (outcome.levelAfter <= (best ?? outcome.levelBefore) ? "back to \(outcome.levelAfter)" : "level up!")
    }

    public static func watchReached(skill: Skill, xp: Int, levelBefore: Int, levelAfter: Int, best: Int? = nil) -> String {
        levelAfter > levelBefore ? "\(skill.displayName) \(levelAfter <= (best ?? levelBefore) ? "back to" : "reached") level \(levelAfter)" : "\(skill.displayName) \(gain(xp))"
    }
}

public enum LampRitualQuantity {
    public static func chips(held: Int) -> [Int] {
        guard let range = LampSpendPresentation.quantityRange(held: held) else { return [] }
        return Array(1...min(3, range.upperBound))
    }

    public static func offersMore(held: Int) -> Bool { held > 3 }
}

public enum LampRitualOrdering {
    /// The Watch shows one skill at a time, so the ones this lamp would level
    /// up come first; within each group the fixed grid order holds.
    public static func watch(_ options: [LampSpendPresentation.SkillOption]) -> [LampSpendPresentation.SkillOption] {
        func levels(_ option: LampSpendPresentation.SkillOption) -> Bool {
            guard let preview = option.preview else { return false }
            return preview.levelAfter > preview.levelBefore
        }
        return options.filter(levels) + options.filter { !levels($0) }
    }

    /// Where `skill` is now. New XP moves skills between the two groups, and the
    /// card has to go on showing the one the player turned to.
    public static func place(of skill: Skill?, in ordered: [LampSpendPresentation.SkillOption]) -> Int {
        ordered.firstIndex { $0.skill == skill } ?? 0
    }
}
