import Foundation
import IronroadCore

enum WatchResourceValidation {
    static func character(_ value: WatchCharacterPayload) throws {
        guard value.maximumHitPoints > 0, (1...99).contains(value.combatLevel),
              value.currentHitPoints.map({ (0...value.maximumHitPoints).contains($0) }) ?? true,
              value.sampledAt.timeIntervalSinceReferenceDate.isFinite else {
            throw SkillsAPIError.malformedResponse
        }
    }

    static func quests(_ value: QuestsPayload) throws {
        let all = value.active + value.completed
        guard Set(all.map(\.id)).count == all.count,
              value.active.allSatisfy({ $0.completedAt == nil }),
              value.completed.allSatisfy({ $0.completedAt != nil }),
              all.allSatisfy({ !$0.id.isEmpty && !$0.conditionText.isEmpty && $0.target > 0
                  && $0.progress >= 0 && $0.issuedAt.timeIntervalSinceReferenceDate.isFinite
                  && ($0.completedAt?.timeIntervalSinceReferenceDate.isFinite ?? true)
                  && $0.reward.allSatisfy({ !$0.itemID.isEmpty && $0.quantity > 0 }) }) else {
            throw SkillsAPIError.malformedResponse
        }
    }

    static func journey(_ value: JourneyStatePayload) throws {
        // Move Points are a signed ledger balance; negative values are valid.
        guard value.position >= 0, !value.regionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              value.respawnLeg.map({ $0 >= 0 }) ?? true else { throw SkillsAPIError.malformedResponse }
    }
}
