import Foundation
import Testing
@testable import IronroadCore

@Suite("Exercise artwork inventory")
struct ExerciseArtworkCoverageInventoryTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test("Server coverage and the actual app lookup never disagree")
    func appMappingParity() throws {
        let source = try String(contentsOf: Self.root.appendingPathComponent("Apps/Shared/ExercisePicture.swift"), encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: "\"([^\"]+)\":\\s*\"Exercise[^\"]+\"")
        let matches = pattern.matches(in: source, range: NSRange(source.startIndex..., in: source))
        let ids = Set(matches.compactMap { Range($0.range(at: 1), in: source).map { String(source[$0]) } })
        #expect(ids.contains("79D0BB3A"), "mapping parser found no known bench asset")
        #expect(ExerciseArtworkCoverage.knownTemplateIDs == ids)
        #expect(ExerciseArtworkCoverage.knownTemplateIDs.isDisjoint(with: ExerciseArtworkCoverage.exclusionReasons.keys))
    }

    @Test("Every fixture built-in has art, a deliberate exclusion, or an explicitly shrinking gap")
    func fixtureCoverageGuard() throws {
        struct Template: Decodable {
            let id: String
            let is_custom: Bool
        }
        let templates = try JSONDecoder().decode([Template].self, from: Data(contentsOf: Self.root.appendingPathComponent("qa/fixtures/exercise-templates.json")))
        let lines = try String(contentsOf: Self.root.appendingPathComponent("Tests/Allowlists/exercise-art-gaps.txt"), encoding: .utf8)
            .split(separator: "\n").filter { !$0.hasPrefix("#") }.map(String.init)
        let gaps = Set(lines)
        #expect(gaps.count == lines.count)
        let missing = Set(templates.filter { !$0.is_custom && ExerciseArtworkCoverage.needsArtwork(templateID: $0.id) }.map(\.id))
        #expect(missing == gaps, "add approved pictures for new gaps; remove stale allowlist entries when pictures arrive")
    }

    @Test("Deliberately rejected lifts stay excluded while genuinely missing or null IDs remain visible")
    func exclusionAndUnknownBehavior() {
        #expect(!ExerciseArtworkCoverage.needsArtwork(templateID: "B31EB524"))
        #expect(!ExerciseArtworkCoverage.needsArtwork(templateID: "a677401e-df94-45f2-a0e1-04ea6e5b9a3b"))
        #expect(!ExerciseArtworkCoverage.needsArtwork(templateID: "79D0BB3A"))
        #expect(ExerciseArtworkCoverage.needsArtwork(templateID: "3601968B"))
        #expect(ExerciseArtworkCoverage.needsArtwork(templateID: nil))
    }

    @Test("A shared drawing is one step away, between standard exercises, and never of other equipment")
    func sharedPictures() throws {
        struct Template: Decodable {
            let id: String
            let title: String
            let is_custom: Bool
        }
        let templates = try JSONDecoder().decode([Template].self, from: Data(contentsOf: Self.root.appendingPathComponent("qa/fixtures/exercise-templates.json")))
        let titles = Dictionary(uniqueKeysWithValues: templates.filter { !$0.is_custom }.map { ($0.id, $0.title) })
        // Longest first: "Smith Machine" is not "Machine".
        let equipment = ["Smith Machine", "Machine", "Barbell", "Dumbbell", "Kettlebell", "Cable", "Band", "Suspension"]
        #expect(!ExerciseArtworkCoverage.sharedPictures.isEmpty)
        for (id, drawn) in ExerciseArtworkCoverage.sharedPictures {
            let title = try #require(titles[id], "\(id) is not a standard exercise")
            let drawnTitle = try #require(titles[drawn], "\(title) shows \(drawn), which is not a standard exercise")
            #expect(!ExerciseArtworkCoverage.knownTemplateIDs.contains(id), "\(title) has a drawing of its own")
            #expect(ExerciseArtworkCoverage.exclusionReasons[id] == nil, "\(title) is to have no picture")
            #expect(ExerciseArtworkCoverage.knownTemplateIDs.contains(drawn), "\(drawnTitle) has no drawing to share")
            #expect(ExerciseArtworkCoverage.pictureTemplateID(for: id) == drawn)
            if let own = equipment.first(where: { title.contains($0) }), let shown = equipment.first(where: { drawnTitle.contains($0) }) {
                #expect(own == shown, "\(title) would show the \(shown) of \(drawnTitle)")
            }
        }
        #expect(ExerciseArtworkCoverage.pictureTemplateID(for: "79D0BB3A") == "79D0BB3A")
        #expect(ExerciseArtworkCoverage.pictureTemplateID(for: "3601968B") == nil)
        #expect(ExerciseArtworkCoverage.pictureTemplateID(for: nil) == nil)
    }
}
