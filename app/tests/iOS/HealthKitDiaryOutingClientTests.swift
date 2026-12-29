import Foundation
import HealthKit
import IronroadCore
import Testing
@testable import Ironroad

/// Review of PR #125, finding 2: the phone never uploaded the Health
/// activities Hills, Water and Mobility need. These test the static mapping
/// `HealthKitDiaryOutingClient.kind(for:)`/`.payload(...)` reads and builds
/// — no live HealthKit store or simulator needed, since both are pure
/// functions over an `HKWorkoutActivityType` value.
@Suite("HealthKit diary outing mapping")
struct HealthKitDiaryOutingClientTests {
    @Test("Every diary-relevant workout type maps to its outing kind; everything else maps to nil",
          arguments: [
            (HKWorkoutActivityType.running, DiaryOutingKind.running),
            (.trackAndField, .running),
            (.walking, .walking),
            (.hiking, .hiking),
            (.swimming, .swimming),
            (.waterFitness, .swimming),
            (.rowing, .rowing),
            (.paddleSports, .paddling),
            (.yoga, .yoga),
            (.pilates, .pilates),
            (.flexibility, .stretching),
            (.cooldown, .stretching),
            (.mindAndBody, .mindAndBody),
            (.taiChi, .mindAndBody),
            (.cycling, .cycling),
            (.handCycling, .cycling),
          ] as [(HKWorkoutActivityType, DiaryOutingKind)])
    func mapsEveryListedType(type: HKWorkoutActivityType, expected: DiaryOutingKind) {
        #expect(HealthKitDiaryOutingClient.kind(for: type) == expected)
    }

    @Test("A workout type diaries have no use for maps to nil, not a guess",
          arguments: [
            HKWorkoutActivityType.traditionalStrengthTraining, .functionalStrengthTraining,
            .highIntensityIntervalTraining, .cardioDance,
          ])
    func unmappedTypesAreNil(type: HKWorkoutActivityType) {
        #expect(HealthKitDiaryOutingClient.kind(for: type) == nil)
    }

    @Test("Health's indoor mark makes a ride an indoor ride, and changes no other kind")
    func indoorMarkIsOnlyReadByARide() throws {
        #expect(HealthKitDiaryOutingClient.kind(for: .cycling, isIndoor: true) == .indoorCycling)
        #expect(HealthKitDiaryOutingClient.kind(for: .handCycling, isIndoor: true) == .indoorCycling)
        #expect(HealthKitDiaryOutingClient.kind(for: .running, isIndoor: true) == .running)
        let ride = try #require(HealthKitDiaryOutingClient.payload(
            uuid: UUID(), type: .cycling, isIndoor: true, start: Date(), end: Date().addingTimeInterval(1_800),
            duration: 1_800, distanceMetres: 9_000, ascentMetres: nil
        ))
        #expect(ride.kind == .indoorCycling)
    }

    @Test("A payload carries distance and ascent through unchanged, and its id is the lowercased UUID")
    func payloadCarriesAscentAndDistance() throws {
        let uuid = UUID()
        let start = Date(timeIntervalSince1970: 1_788_000_000)
        let end = start.addingTimeInterval(3_600)
        let payload = try #require(HealthKitDiaryOutingClient.payload(
            uuid: uuid, type: .hiking, start: start, end: end,
            duration: 3_600, distanceMetres: 8_200, ascentMetres: 452
        ))
        #expect(payload.id == uuid.uuidString.lowercased())
        #expect(payload.kind == .hiking)
        #expect(payload.startedAt == start)
        #expect(payload.endedAt == end)
        #expect(payload.durationSeconds == 3_600)
        #expect(payload.distanceMetres == 8_200)
        #expect(payload.ascentMetres == 452)
    }

    @Test("A hike with no recorded ascent carries nil through, rather than 0")
    func payloadWithNoAscentStaysNil() throws {
        let payload = try #require(HealthKitDiaryOutingClient.payload(
            uuid: UUID(), type: .hiking, start: Date(), end: Date().addingTimeInterval(1_800),
            duration: 1_800, distanceMetres: nil, ascentMetres: nil
        ))
        #expect(payload.ascentMetres == nil)
        #expect(payload.distanceMetres == nil)
    }

    @Test("An unmapped type and a non-positive duration both build nothing")
    func payloadIsNilForUnmappedTypeOrBadDuration() {
        #expect(HealthKitDiaryOutingClient.payload(
            uuid: UUID(), type: .traditionalStrengthTraining, start: Date(), end: Date(),
            duration: 1_800, distanceMetres: nil, ascentMetres: nil
        ) == nil)
        #expect(HealthKitDiaryOutingClient.payload(
            uuid: UUID(), type: .running, start: Date(), end: Date(),
            duration: 0, distanceMetres: nil, ascentMetres: nil
        ) == nil)
    }

    private static func syntheticOuting(_ index: Int, endedAt: Date) -> DiaryOutingPayload {
        DiaryOutingPayload(
            id: String(format: "00000000-0000-0000-0000-%012d", index), kind: .walking,
            startedAt: endedAt.addingTimeInterval(-1_800), endedAt: endedAt, durationSeconds: 1_800,
            distanceMetres: nil, ascentMetres: nil)
    }

    /// Review N1: a single `HKSampleQuery` page, oldest end date first,
    /// capped at 1,000, used to be treated as the whole answer — a phone
    /// with more than 1,000 workouts in the upload window would never read
    /// the newest one, ever. `HealthKitDiaryOutingClient.page` is the
    /// HealthKit-free paging loop `outings(since:until:)` now drives; this
    /// hands it 1,200 synthetic outings across two raw pages and checks the
    /// newest (closest to `until`) comes back.
    @Test("Paging reads past the first full page, so a workout beyond the 1,000th is still read")
    func pagingReadsBeyondTheFirstFullPage() async throws {
        let base = Date(timeIntervalSince1970: 0)
        // Ends run from `base + 1h` (strictly after `since`, matching the
        // real predicate's exclusive start) to `base + 1,200h`.
        let all = (0..<1_200).map { index in
            Self.syntheticOuting(index, endedAt: base.addingTimeInterval(Double(index + 1) * 3_600))
        }
        let until = base.addingTimeInterval(Double(1_201) * 3_600)

        let fetched = try await HealthKitDiaryOutingClient.page(since: base, until: until, pageSize: 1_000) {
            windowStart, windowEnd in
            let page = all.filter { $0.endedAt > windowStart && $0.endedAt <= windowEnd }.prefix(1_000)
            return (mapped: Array(page), rawCount: page.count, latestRawEnd: page.map(\.endedAt).max())
        }

        #expect(fetched.count == 1_200)
        #expect(fetched.map(\.id).contains(Self.syntheticOuting(1_199, endedAt: base).id))
    }

    /// The scenario the re-review actually described: 1,000 workouts of a
    /// type diaries do not map (so the *raw* page is full even though the
    /// *mapped* page handed back is empty) followed by one that does map.
    /// Paging on the mapped count alone would see an empty page and stop
    /// immediately, never reaching the newer, mappable workout — this
    /// proves the loop advances on the raw count instead.
    @Test("A raw page full of workout types diaries don't map still advances the window")
    func pagingAdvancesPastAnAllUnmappedPage() async throws {
        let base = Date(timeIntervalSince1970: 0)
        // 1,000 unmapped raw workouts, oldest first, then one mappable one
        // right after them — a single real query over the whole span would
        // return all 1,001 sorted ascending, capped to the first 1,000 (all
        // unmapped); only a second page reaches the newest, mappable one.
        let unmappedEnds = (0..<1_000).map { base.addingTimeInterval(Double($0 + 1) * 60) }
        let newestEnd = base.addingTimeInterval(Double(1_001) * 60)
        let newest = Self.syntheticOuting(9_999, endedAt: newestEnd)
        let entries: [(end: Date, mapped: DiaryOutingPayload?)] =
            unmappedEnds.map { ($0, nil) } + [(newestEnd, newest)]
        let until = newestEnd.addingTimeInterval(60)

        let fetched = try await HealthKitDiaryOutingClient.page(since: base, until: until, pageSize: 1_000) {
            windowStart, windowEnd in
            let page = entries.filter { $0.end > windowStart && $0.end <= windowEnd }.prefix(1_000)
            return (mapped: page.compactMap(\.mapped), rawCount: page.count, latestRawEnd: page.map(\.end).max())
        }

        #expect(fetched.map(\.id) == [newest.id])
    }
}
