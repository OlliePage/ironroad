import Foundation
import HevyKit
@testable import IronroadPersistence
import Testing

/// The QA server must build its stores with `exerciseTemplateTimeToLive: 0`.
///
/// This is the executable form of that requirement. Task 15's review found
/// that re-PUTting a retuned exercise-template library was silently ignored:
/// the cache is upsert-only with a 24-hour TTL measured against the QA clock,
/// so the scorer kept using the previous library while the route answered 200.
///
/// The first fix took an `invalidateTemplateCache` closure on
/// `QADevRoutes.mount`. That was wrong — no public API on
/// `SQLiteExerciseTemplateCache` can satisfy it, so every caller would have had
/// to reach around the store with raw SQL. A zero TTL makes the cache
/// read-through instead, which removes the failure rather than delegating it.
@Suite("QA exercise-template cache must be read-through")
struct QATemplateCacheTTLTests {

    private func template(_ group: HevyMuscleGroup) -> HevyExerciseTemplate {
        HevyExerciseTemplate(
            id: "05293bca",
            title: "Bench Press",
            type: "weight_reps",
            primaryMuscleGroup: group,
            secondaryMuscleGroups: [],
            isCustom: false
        )
    }

    /// The library the "stash" currently holds. Re-assigning it is the
    /// in-memory analogue of a second PUT /dev/hevy/exercise-templates.
    private final class Library: @unchecked Sendable {
        var group: HevyMuscleGroup = .chest
    }

    private func cache(
        ttl: TimeInterval,
        library: Library,
        database: IronroadDatabase
    ) -> SQLiteExerciseTemplateCache {
        SQLiteExerciseTemplateCache(
            database: database,
            timeToLive: ttl,
            now: { Date(timeIntervalSince1970: 1_700_000_000) },
            refresh: { [self] in [template(library.group)] }
        )
    }

    @Test("With a zero TTL, a retuned library is picked up immediately")
    func zeroTTLIsReadThrough() async throws {
        let database = try IronroadDatabase.inMemory()
        let library = Library()
        let subject = cache(ttl: 0, library: library, database: database)

        #expect(try await subject.templates(forIDs: ["05293bca"])["05293bca"]?
            .primaryMuscleGroup == .chest)

        library.group = .quadriceps   // the operator re-PUTs a retuned library

        #expect(try await subject.templates(forIDs: ["05293bca"])["05293bca"]?
            .primaryMuscleGroup == .quadriceps,
            "a zero TTL must re-read; this is what the QA server depends on")
    }

    @Test("With the default TTL, the retuned library is silently ignored")
    func defaultTTLServesStaleTemplates() async throws {
        let database = try IronroadDatabase.inMemory()
        let library = Library()
        let subject = cache(
            ttl: SQLiteExerciseTemplateCache.defaultTimeToLive,
            library: library,
            database: database
        )

        #expect(try await subject.templates(forIDs: ["05293bca"])["05293bca"]?
            .primaryMuscleGroup == .chest)

        library.group = .quadriceps

        // Not an aspiration — this is the bug, pinned. If this ever returns
        // .quadriceps the cache has changed and the zero-TTL requirement on the
        // QA server can be revisited.
        #expect(try await subject.templates(forIDs: ["05293bca"])["05293bca"]?
            .primaryMuscleGroup == .chest,
            "a stale cache is expected here; that is why the QA server passes 0")
    }

    @Test("A zero TTL is a permitted configuration, not a workaround")
    func zeroIsPermitted() async throws {
        // SQLiteExerciseTemplateCache's precondition allows it explicitly, and
        // SQLiteStoreSet.init already exposes it, so the QA server needs no new
        // API to comply — proven by actually fetching through a zero-TTL
        // cache and getting real data back, not merely by construction not
        // crashing (the previous version of this test asserted nothing at
        // all and so could never fail).
        let database = try IronroadDatabase.inMemory()
        let subject = SQLiteExerciseTemplateCache(
            database: database,
            timeToLive: 0,
            refresh: { [self.template(.chest)] }
        )
        let templates = try await subject.templates(forIDs: ["05293bca"])
        #expect(templates["05293bca"]?.primaryMuscleGroup == .chest)
    }
}
