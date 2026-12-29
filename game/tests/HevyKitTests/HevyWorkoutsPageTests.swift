import Foundation
import Testing

@testable import HevyKit

@Suite("Strict workouts discovery envelope")
struct HevyWorkoutsPageTests {
    @Test("A valid workouts page preserves its pagination and entries")
    func validPage() throws {
        let page = try decode(#"{"page":2,"page_count":3,"workouts":[{"id":"w1","end_time":"2026-09-09T10:00:00Z"}]}"#)
        #expect(page.page == 2)
        #expect(page.pageCount == 3)
        #expect(page.items.map(\.id) == ["w1"])
        #expect(page.items.first?.endTime == "2026-09-09T10:00:00Z")
    }

    @Test("An explicit empty page is valid, including after the source shrinks", arguments: [
        #"{"page":1,"page_count":0,"workouts":[]}"#,
        #"{"page":1,"page_count":1,"workouts":[]}"#,
        #"{"page":3,"page_count":2,"workouts":[]}"#
    ])
    func validEmptyPage(json: String) throws {
        #expect(try decode(json).items.isEmpty)
    }

    @Test("Missing envelope fields cannot complete bootstrap as an empty page", arguments: [
        #"{"page_count":1,"workouts":[]}"#,
        #"{"page":1,"workouts":[]}"#,
        #"{"page":1,"page_count":1}"#,
        #"{"page":1,"page_count":1,"events":[{"id":"wrong-resource"}]}"#
    ])
    func missingFieldsAreRejected(json: String) {
        #expect(throws: DecodingError.self) { try decode(json) }
    }

    @Test("Malformed workouts arrays cannot be swallowed or replaced by another array", arguments: [
        #"{"page":1,"page_count":1,"workouts":null}"#,
        #"{"page":1,"page_count":1,"workouts":{}}"#,
        #"{"page":1,"page_count":1,"workouts":[42]}"#,
        #"{"page":1,"page_count":1,"workouts":[null]}"#,
        #"{"page":1,"page_count":1,"workouts":[{"id":42}],"events":[]}"#
    ])
    func malformedWorkoutsAreRejected(json: String) {
        #expect(throws: DecodingError.self) { try decode(json) }
    }

    @Test("Page metadata must be present integers", arguments: [
        #"{"page":null,"page_count":1,"workouts":[]}"#,
        #"{"page":1,"page_count":null,"workouts":[]}"#,
        #"{"page":"1","page_count":1,"workouts":[]}"#,
        #"{"page":1,"page_count":"1","workouts":[]}"#,
        #"{"page":1.5,"page_count":2,"workouts":[]}"#
    ])
    func malformedPageMetadataIsRejected(json: String) {
        #expect(throws: DecodingError.self) { try decode(json) }
    }

    @Test("Invalid page ranges are rejected before cursor advancement", arguments: [
        #"{"page":0,"page_count":1,"workouts":[]}"#,
        #"{"page":-1,"page_count":1,"workouts":[]}"#,
        #"{"page":1,"page_count":-1,"workouts":[]}"#,
        #"{"page":1,"page_count":0,"workouts":[{"id":"w1"}]}"#,
        #"{"page":2,"page_count":1,"workouts":[{"id":"w1"}]}"#
    ])
    func invalidPageRangesAreRejected(json: String) {
        #expect(throws: DecodingError.self) { try decode(json) }
    }

    @Test("The workouts endpoint cannot return an unbounded page")
    func oversizedPageIsRejected() {
        let entries = (0..<11).map { #"{"id":"w\#($0)"}"# }.joined(separator: ",")
        let json = #"{"page":1,"page_count":1,"workouts":[\#(entries)]}"#
        #expect(throws: DecodingError.self) { try decode(json) }
    }

    @Test("Other list endpoints keep the existing generic decoder compatibility")
    func genericPageCompatibilityIsPreserved() throws {
        let json = #"{"exercise_templates":[{"id":"template1"}]}"#
        let page = try JSONDecoder().decode(HevyPage<HevyExerciseTemplate>.self, from: Data(json.utf8))
        #expect(page.page == 1)
        #expect(page.pageCount == 1)
        #expect(page.items.first?.id == "template1")
    }

    private func decode(_ json: String) throws -> HevyPage<HevyWorkout> {
        try JSONDecoder().decode(HevyWorkoutsPage.self, from: Data(json.utf8)).value
    }
}

@Suite("Strict workout events envelope")
struct HevyWorkoutEventsPageTests {
    @Test("A page of events keeps its numbers and every kind of event, one we do not know included")
    func validPage() throws {
        let page = try decode(#"""
            {"page":2,"page_count":3,"events":[{"type":"updated","workout":{"id":"w1"}},
            {"type":"deleted","id":"w2"},{"type":"archived","id":"w3"}]}
            """#)
        #expect(page.page == 2)
        #expect(page.pageCount == 3)
        #expect(page.items == [
            .updated(HevyWorkout(id: "w1")), .deleted(id: "w2", deletedAt: nil), .unknown(type: "archived")
        ])
    }

    @Test("An explicit empty page is valid, including after the feed shrinks", arguments: [
        #"{"page":1,"page_count":0,"events":[]}"#,
        #"{"page":1,"page_count":1,"events":[]}"#,
        #"{"page":3,"page_count":2,"events":[]}"#
    ])
    func validEmptyPage(json: String) throws {
        #expect(try decode(json).items.isEmpty)
    }

    @Test("A page that cannot be read in full never passes for an empty or a last one", arguments: [
        #"{"page":1,"page_count":1}"#,
        #"{"page":1,"page_count":1,"events":null}"#,
        #"{"page":1,"page_count":1,"events":{}}"#,
        #"{"page":1,"page_count":1,"events":[{"id":"no-type"}]}"#,
        #"{"page":1,"page_count":1,"events":[{"type":"updated","workout":{"id":42}}],"workouts":[]}"#,
        #"{"page":1,"page_count":1,"workouts":[{"id":"wrong-resource"}]}"#,
        #"{"page":1,"events":[]}"#,
        #"{"page":1,"page_count":"3","events":[]}"#,
        #"{"page_count":1,"events":[]}"#,
        #"{"page":2,"page_count":1,"events":[{"type":"deleted","id":"w1"}]}"#
    ])
    func unreadablePagesAreRejected(json: String) {
        #expect(throws: (any Error).self) { try decode(json) }
    }

    private func decode(_ json: String) throws -> HevyPage<HevyWorkoutEvent> {
        try JSONDecoder().decode(HevyWorkoutEventsPage.self, from: Data(json.utf8)).value
    }
}
