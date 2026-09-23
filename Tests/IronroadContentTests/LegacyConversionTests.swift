import Foundation
import Testing
import IronroadCore

@testable import IronroadContent

/// The one-off parity test the design spec's *Testing* section asks for:
/// the SQLite file `convert-legacy` writes, read back through the checker,
/// must give the same 125 tasks and requirements as today's hard-coded
/// Swift catalogue. Kept until `LegacyDiaryCatalogue` is deleted in Task 4.
@Suite("Legacy catalogue conversion")
struct LegacyConversionTests {
    private static func catalogue() throws -> DiaryCatalogue {
        try DiaryCatalogue(document: LegacyConversion.document())
    }

    @Test("Converts to 7 diaries, 125 tasks, 24 movements and 35 rewards, every exact title found in the fixture")
    func shape() throws {
        var notes: [String] = []
        let document = try LegacyConversion.document { notes.append($0) }
        #expect(document.diaries.count == 7)
        #expect(document.tasks.count == 125)
        #expect(document.movements.count == 24)
        #expect(Set(document.movements.map(\.id)).count == 24)
        #expect(document.rewards.count == 35)
        #expect(notes.isEmpty, "\(notes)")
    }

    @Test("Every legacy task survives with the same id, diary, tier, text, detail and requirement")
    func tasksMatchLegacy() throws {
        let catalogue = try Self.catalogue()
        for legacy in LegacyDiaryCatalogue.tasks {
            let converted = try #require(catalogue.task(legacy.id), "missing task \(legacy.id)")
            #expect(converted.diary == legacy.diary, "\(legacy.id)")
            #expect(converted.tier == legacy.tier, "\(legacy.id)")
            #expect(converted.text == legacy.text, "\(legacy.id)")
            #expect(converted.detail == legacy.detail, "\(legacy.id)")
            #expect(converted.requirement == legacy.requirement, "\(legacy.id)")
        }
        #expect(catalogue.tasks.count == LegacyDiaryCatalogue.tasks.count)
    }

    @Test("Every legacy diary's name and motto survive")
    func namesAndMottoesMatchLegacy() throws {
        let catalogue = try Self.catalogue()
        for diary in DiaryID.legacyAll {
            let definition = try #require(catalogue.definition(diary), "missing diary \(diary)")
            #expect(definition.name == DiaryCopy.name(diary), "\(diary)")
            #expect(definition.motto == DiaryCopy.motto(diary), "\(diary)")
        }
    }

    @Test("Every diary and tier's rewards survive, in order")
    func rewardsMatchLegacy() throws {
        let catalogue = try Self.catalogue()
        for diary in DiaryID.legacyAll {
            for tier in DiaryTier.allCases {
                let converted = catalogue.rewards(diary: diary, tier: tier).map(\.itemID)
                #expect(converted == DiaryRewards.items(diary: diary, tier: tier), "\(diary).\(tier)")
            }
        }
    }
}
