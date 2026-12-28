import Testing

@testable import IronroadCore

/// What `ironroad-content check` refuses in a row of `rest_fact`.
@Suite("Rest fact check")
struct RestFactCheckTests {
    private static let citation = CitationRow(id: "c1", authors: "A", year: 2020, title: "T", url: "https://example.org")

    private static func row(_ id: String = "a-fact", muscle: String? = "chest", text: String = "A fact.",
                            citation: String = "c1", evidence: String = "Table 2.") -> RestFactRow {
        RestFactRow(id: id, position: 10, muscle: muscle, text: text, citationID: citation, evidence: evidence)
    }

    private static func problems(_ rows: RestFactRow...) -> [String] {
        ContentChecker.problems(in: ContentDocument(citations: [citation], restFacts: rows))
            .filter { $0.table == "rest_fact" }.map(\.description)
    }

    @Test("A sound row passes, for a lifting skill or for any, up to seventy characters")
    func soundRows() {
        #expect(Self.problems(Self.row(), Self.row("any-one", muscle: nil, text: String(repeating: "a", count: 69) + ".")) == [])
    }

    @Test("Each fault in a row is refused by name", arguments: [
        (row("A Fact"), "the id"),
        (row(text: ""), "text is empty"),
        (row(evidence: " "), "evidence is empty"),
        (row(text: String(repeating: "a", count: 70) + "."), "71 characters"),
        (row(text: "No full stop"), "full stop"),
        (row(muscle: "cardio"), "muscle"),
        (row(citation: "nobody"), "not in citation"),
        (row(text: "Follow your schedule."), "wording rules")
    ])
    func refused(_ row: RestFactRow, _ words: String) {
        let found = Self.problems(row)
        #expect(found.count == 1 && found.allSatisfy { $0.contains(words) }, "\(found)")
    }

    @Test("The same id or the same words twice are refused")
    func twice() {
        #expect(Self.problems(Self.row(), Self.row(text: "Another.")).count == 1)
        #expect(Self.problems(Self.row(), Self.row("other")).count == 1)
    }
}
