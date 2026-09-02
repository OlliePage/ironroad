import Foundation
import Testing

@testable import FitnessXPCore

@Suite("Skills payload")
struct SkillsPayloadTests {

    private let json = """
        {
          "skills": [
            {
              "skill": "chest", "displayName": "Chest", "level": 40,
              "earnedXP": 37224.0, "grantedXP": 0.0, "totalXP": 37224.0,
              "xpToNextLevel": 4374, "progress": 0.0
            },
            {
              "skill": "prayer", "displayName": "Prayer", "level": 99,
              "earnedXP": 13034431.0, "grantedXP": 0.0, "totalXP": 13034431.0,
              "xpToNextLevel": null, "progress": 1.0
            }
          ],
          "totalLevel": 139
        }
        """

    @Test("The server response decodes")
    func decodes() throws {
        let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(json.utf8))
        #expect(payload.totalLevel == 139)
        #expect(payload.skills.count == 2)
        #expect(payload.skills[0].skill == "chest")
        #expect(payload.skills[0].level == 40)
    }

    @Test("A null xpToNextLevel means level 99")
    func nullXPToNextLevel() throws {
        let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(json.utf8))
        #expect(payload.skills[1].xpToNextLevel == nil)
        #expect(payload.skills[1].level == 99)
    }

    @Test("A payload round-trips through encoding")
    func roundTrips() throws {
        let original = try JSONDecoder().decode(SkillsPayload.self, from: Data(json.utf8))
        let encoded = try JSONEncoder().encode(original)
        #expect(try JSONDecoder().decode(SkillsPayload.self, from: encoded) == original)
    }

    @Test("An unknown skill name does not fail the whole payload")
    func unknownSkillName() throws {
        let extended = """
            {"skills":[{"skill":"newthing","displayName":"New Thing","level":5,
            "earnedXP":1.0,"grantedXP":0.0,"totalXP":1.0,"xpToNextLevel":10,
            "progress":0.1}],"totalLevel":5}
            """
        let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(extended.utf8))
        #expect(payload.skills[0].skill == "newthing")
        #expect(payload.skills[0].resolvedSkill == nil)
    }
}
