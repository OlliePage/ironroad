import Foundation
import Testing
@testable import IronroadCore

/// The dated owner selections are release boundaries, independent of catalogue
/// parity. Keep the original twelve separate from the 19 October pair.
@Suite("Owner-selected held lift artwork")
struct ApprovedHeldLiftArtworkTests {
    private static let approved: Set<String> = [
        "BB792A36", "115CC72C", "86B00DDE", "D3095577", // Burpees; Clean and Press
        "0E4523F4", "F51D9080", "B3B1D947", "062AB91A", // Wrist Roller; ball; bear; seated calf
        "7DA843A3", "50C613D0", "BE3615CF", "F3717B0E"  // Dog; carry; handstand; corrected Snatch
    ]

    private static let approved19October: Set<String> = [
        "91237BDD", "FA5D0DE1" // Calf Press and Deadlift High Pull (L01/L02)
    ]

    /// Also approved on 19 October (H01-H08). An art check found small faults in
    /// how each lift is drawn and kept them out until 22 December, when they went
    /// in to be improved later, as Ollie allowed for the first 198 (AD-036, AD-047).
    private static let approvedToImproveLater: Set<String> = [
        "95F2E076", "9202CC23", "47B9DF13", "652FEA39", // Wrists; Calf Extension; Clean Pull
        "0E608350", "30F03BF0", "9E09CEC3", "F4E77594"  // Levers; Clean and Jerk; Hang Snatch
    ]

    private static func gaps() throws -> Set<String> {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Set(try String(contentsOf: root.appendingPathComponent("game/tests/Allowlists/exercise-art-gaps.txt"),
                              encoding: .utf8).split(separator: "\n")
            .filter { !$0.hasPrefix("#") }.map(String.init))
    }

    @Test("All twelve selected lifts gain shared pictures rather than being excluded")
    func selectedSubsetHasArtwork() {
        #expect(Self.approved.count == 12)
        for templateID in Self.approved.sorted() {
            #expect(ExerciseArtworkCoverage.knownTemplateIDs.contains(templateID), "Approved lift \(templateID) lacks shared artwork")
            #expect(!ExerciseArtworkCoverage.needsArtwork(templateID: templateID))
            #expect(ExerciseArtworkCoverage.exclusionReasons[templateID] == nil)
        }
    }

    @Test("The shrinking gap list no longer carries any selected lift")
    func selectedSubsetLeavesTheGapList() throws {
        let gaps = try Self.gaps()
        #expect(gaps.isDisjoint(with: Self.approved), "Selected lift IDs must leave the gap list alongside their pictures")
    }

    @Test("The 19 October pair gains shared pictures rather than being excluded")
    func selected19OctoberPairHasArtwork() {
        #expect(Self.approved19October.count == 2)
        #expect(Self.approved19October.isDisjoint(with: Self.approved))
        for templateID in Self.approved19October.sorted() {
            #expect(ExerciseArtworkCoverage.knownTemplateIDs.contains(templateID), "19 October selected lift \(templateID) lacks shared artwork")
            #expect(!ExerciseArtworkCoverage.needsArtwork(templateID: templateID))
            #expect(ExerciseArtworkCoverage.exclusionReasons[templateID] == nil, "Approval must add a picture, not an exclusion")
        }
    }

    @Test("The 19 October pair leaves the actual gap list")
    func selected19OctoberPairLeavesTheGapList() throws {
        let gaps = try Self.gaps()
        #expect(gaps.isDisjoint(with: Self.approved19October), "Both newly selected IDs must leave the gap list alongside their pictures")
    }

    @Test("The eight approved pictures once held back are in the app and off the gap list")
    func formerlyHeldEightHaveArtwork() throws {
        let gaps = try Self.gaps()
        #expect(Self.approvedToImproveLater.count == 8)
        #expect(Self.approved.isDisjoint(with: Self.approvedToImproveLater))
        #expect(Self.approved19October.isDisjoint(with: Self.approvedToImproveLater))
        for templateID in Self.approvedToImproveLater.sorted() {
            #expect(ExerciseArtworkCoverage.knownTemplateIDs.contains(templateID), "Approved lift \(templateID) lacks shared artwork")
            #expect(!ExerciseArtworkCoverage.needsArtwork(templateID: templateID))
            #expect(ExerciseArtworkCoverage.exclusionReasons[templateID] == nil, "Approval must add a picture, not an exclusion")
            #expect(!gaps.contains(templateID), "Approved lift \(templateID) must leave the gap list alongside its picture")
        }
    }
}
