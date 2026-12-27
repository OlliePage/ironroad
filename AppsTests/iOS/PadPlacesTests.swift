import Foundation
@testable import Ironroad
import IronroadCore
import Testing

/// What the iPad's pages and the iPhone's keep between them.
@Suite("iPad places")
@MainActor
struct PadPlacesTests {
    private static func entry(_ id: String, xp: Double = 100) -> SkillLedgerEntryPayload {
        SkillLedgerEntryPayload(id: id, workoutID: "w-\(id)", workoutTitle: "Push A", occurredAt: Date(timeIntervalSince1970: 1_791_525_600),
                                exerciseIndex: 0, exerciseTitle: "Bench Press", setCount: 3, xp: xp, kind: "earned", detailsAvailable: true)
    }

    private static func ledger(_ ids: [String], hasMore: Bool = true, next: String? = "older") -> SkillLedgerPayload {
        SkillLedgerPayload(skill: "chest", displayName: "Chest", activeEffects: [], entries: ids.map { entry($0) },
                           hasMore: hasMore, nextCursor: next)
    }

    private static func settings() -> ConnectionSettings {
        ConnectionSettings(defaults: UserDefaults(suiteName: "pad-places-\(UUID().uuidString)")!, activatesConnectivity: false,
                           loadsStoredValues: false, bundledCredentials: { _ in nil })
    }

    @Test("A skill opened from the iPhone's grid starts with its adjustments folded")
    func adjustmentsFold() {
        let place = SkillsPlace()
        place.phonePath(in: UUID()).wrappedValue = [.skill(.endurance)]
        place.showsAdjustments = true
        // The tab was left and opened again, so this is a new opening.
        place.phonePath(in: UUID()).wrappedValue = [.skill(.prayer)]
        #expect(!place.showsAdjustments)
    }

    @Test("A set page is made again when its row has changed, and kept when it has not")
    func setPages() {
        let place = SkillsPlace(), settings = Self.settings()
        let first = place.setLedger(Self.entry("a"), skill: .chest, version: 1, settings: settings)
        #expect(place.setLedger(Self.entry("a"), skill: .chest, version: 1, settings: settings) === first)
        let changed = place.setLedger(Self.entry("a", xp: 140), skill: .chest, version: 1, settings: settings)
        #expect(changed !== first)
        #expect(changed.entry.xp == 140)
    }

    @Test("Reading the newest rows again keeps the older ones under them")
    func olderRowsStay() {
        let loaded = Self.ledger(["e", "d", "c", "b", "a"], hasMore: false, next: nil)
        let merged = Self.ledger(["f", "e", "d"]).reaching(loaded)
        #expect(merged.entries.map(\.id) == ["f", "e", "d", "c", "b", "a"])
        #expect(!merged.hasMore && merged.nextCursor == nil)
    }

    @Test("Older rows go when there may be others between them and the newest")
    func olderRowsGo() {
        let newest = Self.ledger(["z", "y"])
        #expect(newest.reaching(Self.ledger(["b", "a"])) == newest)
        #expect(newest.reaching(nil) == newest)
        #expect(newest.reaching(Self.ledger(["z", "y"])) == newest)
    }

    @Test("The pages inside a workout share its read, which ends when it is closed")
    func workoutPages() throws {
        let place = SkillsPlace(), settings = Self.settings(), path = place.phonePath(in: UUID())
        let run = SkillLedgerEntryPayload(id: "run", workoutID: "activity-1", workoutTitle: "Run", occurredAt: Date(timeIntervalSince1970: 1_791_525_600),
                                          exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: 90, kind: "earned",
                                          detailsAvailable: false, parentWorkoutID: "w-1")
        let destination = try #require(SkillLedgerWorkoutDestination(entry: run))
        let workout = SkillsRoute.workout(.endurance, run)
        path.wrappedValue = [.skill(.endurance), workout]
        let read = place.workout(destination, run, skill: .endurance, settings: settings)
        path.wrappedValue = [.skill(.endurance), workout, .inWorkout(.endurance, run, .exercise(workout: "w-1", 0, under: nil))]
        #expect(place.workout(destination, run, skill: .endurance, settings: settings) === read)
        #expect(place.open(in: UUID()).pushed.isEmpty, "Another opening of the tab starts at the grid")
        path.wrappedValue = [.skill(.endurance), workout]
        #expect(place.workout(destination, run, skill: .endurance, settings: settings) === read)
        path.wrappedValue = [.skill(.endurance)]
        path.wrappedValue = [.skill(.endurance), workout]
        #expect(place.workout(destination, run, skill: .endurance, settings: settings) !== read)
    }

    @Test("Something of the bag's is under way only while it is open or half done")
    func kitUnderWay() {
        let place = KitPlace()
        place.choose(.held("bag:lamp_lesser"))
        #expect(!place.isUnderWay)
        place.mixingFrom = ItemID(rawValue: "creatine_shake")
        #expect(place.isUnderWay)
        place.mixingFrom = nil
        place.showsOverflow = true
        #expect(place.isUnderWay)
        place.clear()
        #expect(!place.isUnderWay)
    }
}
