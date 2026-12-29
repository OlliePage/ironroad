import Foundation
import Testing

@testable import IronroadCore

/// The exercise attribution rules of `ContentChecker`, each against a small
/// hand-built document that is valid except for the one thing under test.
@Suite("Exercise attribution checker")
struct ExerciseAttributionCheckerTests {

    private static func document(
        attribution: [ExerciseAttributionRow]? = nil, skills: [ExerciseAttributionSkillRow]? = nil,
        citations: [CitationRow]? = nil, links: [ExerciseAttributionCitationRow]? = nil
    ) -> ContentDocument {
        ContentDocument(
            attribution: attribution ?? [row()],
            attributionSkills: skills ?? [skill("chest", "main"), skill("triceps", "supporting")],
            citations: citations ?? [citation()],
            attributionCitations: links ?? [ExerciseAttributionCitationRow(templateID: "AAAA0001", citationID: "smith-2020")])
    }

    private static func row(id: String = "AAAA0001", basis: String = "direct", confidence: String = "high") -> ExerciseAttributionRow {
        ExerciseAttributionRow(templateID: id, title: "Bench Press", movementKey: "bench-press", basis: basis, confidence: confidence)
    }

    private static func skill(_ skill: String, _ role: String, id: String = "AAAA0001") -> ExerciseAttributionSkillRow {
        ExerciseAttributionSkillRow(templateID: id, skill: skill, role: role)
    }

    private static func citation(id: String = "smith-2020", title: String = "A study", url: String = "https://doi.org/10.1/x") -> CitationRow {
        CitationRow(id: id, authors: "Smith A", year: 2020, title: title, url: url)
    }

    private static func problems(_ document: ContentDocument) -> [String] {
        ContentChecker.problems(in: document).map(\.description)
    }

    @Test("A valid attribution has no problems")
    func valid() {
        #expect(Self.problems(Self.document()).isEmpty)
    }

    @Test("A document with no attribution tables at all still checks clean")
    func emptyTables() {
        #expect(Self.problems(ContentDocument()).isEmpty)
    }

    @Test("A skill name outside the eleven lifting skills is refused")
    func unknownSkill() {
        #expect(Self.problems(Self.document(skills: [Self.skill("chest", "main"), Self.skill("endurance", "supporting")])) == [
            "exercise_attribution_skill AAAA0001.endurance: skill \"endurance\" must be one of chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core"
        ])
    }

    @Test("A role other than main or supporting is refused")
    func unknownRole() {
        #expect(Self.problems(Self.document(skills: [Self.skill("chest", "primary")])) == [
            "exercise_attribution_skill AAAA0001.chest: role \"primary\" must be main or supporting"
        ])
    }

    @Test("The same skill listed twice for one exercise is refused")
    func duplicateSkill() {
        #expect(Self.problems(Self.document(skills: [Self.skill("chest", "main"), Self.skill("chest", "supporting")])) == [
            "exercise_attribution_skill AAAA0001.chest: the skill is listed more than once for this exercise"
        ])
    }

    @Test("More than three main muscles is refused")
    func tooManyMains() {
        let skills = ["chest", "back", "shoulders", "biceps"].map { Self.skill($0, "main") }
        #expect(Self.problems(Self.document(skills: skills)) == [
            "exercise_attribution AAAA0001: has 4 main muscles in exercise_attribution_skill; at most 3 are allowed"
        ])
    }

    @Test("Three main muscles is allowed")
    func threeMainsAllowed() {
        let skills = ["back", "glutes", "hamstrings"].map { Self.skill($0, "main") }
        #expect(Self.problems(Self.document(skills: skills)).isEmpty)
    }

    @Test("Supporting muscles without any main muscle are refused")
    func supportingWithoutMain() {
        #expect(Self.problems(Self.document(skills: [Self.skill("triceps", "supporting")])) == [
            "exercise_attribution AAAA0001: has supporting muscles but no main muscle in exercise_attribution_skill"
        ])
    }

    @Test("A direct or analogy basis with no citation is refused, an anatomy one is not")
    func uncitedBasis() {
        for basis in ["direct", "analogy"] {
            #expect(Self.problems(Self.document(attribution: [Self.row(basis: basis)], links: [])) == [
                "exercise_attribution AAAA0001: basis is \(basis) but no citation is listed for it in exercise_attribution_citation"
            ])
        }
        #expect(Self.problems(Self.document(attribution: [Self.row(basis: "anatomy")], links: [])).isEmpty)
    }

    @Test("A citation link to an id that does not exist is refused")
    func missingCitation() {
        let links = [ExerciseAttributionCitationRow(templateID: "AAAA0001", citationID: "nobody-1999")]
        let problems = Self.problems(Self.document(links: links))
        #expect(problems.contains("exercise_attribution_citation AAAA0001.nobody-1999: citation_id \"nobody-1999\" is not in citation"))
        // The dangling link cannot count as the exercise's evidence either.
        #expect(problems.contains {
            $0.hasPrefix("exercise_attribution AAAA0001: basis is direct but no citation")
        })
    }

    @Test("A citation without an https url or without a title is refused")
    func citationShape() {
        #expect(Self.problems(Self.document(citations: [Self.citation(url: "http://doi.org/10.1/x")])) == [
            "citation smith-2020: url must start with https://"
        ])
        #expect(Self.problems(Self.document(citations: [Self.citation(url: "")])) == [
            "citation smith-2020: url must start with https://"
        ])
        #expect(Self.problems(Self.document(citations: [Self.citation(title: "  ")])) == [
            "citation smith-2020: title is empty"
        ])
    }

    @Test("A basis or confidence outside the allowed words is refused")
    func unknownBasisAndConfidence() {
        #expect(Self.problems(Self.document(attribution: [Self.row(basis: "guess")])) == [
            "exercise_attribution AAAA0001: basis \"guess\" must be direct, analogy or anatomy"
        ])
        #expect(Self.problems(Self.document(attribution: [Self.row(confidence: "certain")])) == [
            "exercise_attribution AAAA0001: confidence \"certain\" must be high, medium or low"
        ])
    }

    @Test("A template id used twice is refused")
    func duplicateTemplate() {
        #expect(Self.problems(Self.document(attribution: [Self.row(), Self.row()])) == [
            "exercise_attribution AAAA0001: the template_id is used more than once"
        ])
    }

    @Test("A skill row for a template with no exercise_attribution row is refused")
    func orphanSkill() {
        #expect(Self.problems(Self.document(skills: [Self.skill("chest", "main", id: "ZZZZ9999")])) == [
            "exercise_attribution_skill ZZZZ9999.chest: template_id \"ZZZZ9999\" is not in exercise_attribution"
        ])
    }

    @Test("A lifting library template with no row is reported, a cardio or distance one is not")
    func libraryCoverage() {
        let library = [
            HevyLibraryTemplate(title: "Bench Press", type: "weight_reps", primaryMuscleGroup: "chest", isCustom: false, id: "AAAA0001"),
            HevyLibraryTemplate(title: "Curl", type: "weight_reps", primaryMuscleGroup: "biceps", isCustom: false, id: "BBBB0002"),
            HevyLibraryTemplate(title: "Running", type: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false, id: "CCCC0003"),
            HevyLibraryTemplate(title: "Stair Climber", type: "floors_duration", primaryMuscleGroup: "quadriceps", isCustom: false, id: "DDDD0004"),
            HevyLibraryTemplate(title: "Rower Intervals", type: "weight_reps", primaryMuscleGroup: "cardio", isCustom: false, id: "EEEE0005"),
        ]
        let problems = ContentChecker.attributionCoverageProblems(in: Self.document(), library: library).map(\.description)
        #expect(problems == [
            "exercise_attribution BBBB0002: \"Curl\" is a lifting exercise in the Hevy library but has no row, so it would fall back to Hevy's muscle tags"
        ])
    }
}
