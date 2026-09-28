import Foundation
import Testing

@testable import IronroadCore

@Suite("Diary tier push payload")
struct DiaryTierPushPayloadTests {

    @Test("Decodes a diaryTier push's custom data")
    func decodesTierPush() {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Barbell Diary", "body": "Medium tier complete"]],
            "ironroad": ["kind": "diaryTier", "diary": "barbell", "tier": "medium", "diaryComplete": false]
        ]
        let payload = DiaryTierPushPayload.from(userInfo: userInfo)
        #expect(payload?.diary == "barbell")
        #expect(payload?.tier == .medium)
        #expect(payload?.diaryComplete == false)
    }

    @Test("Decodes diaryComplete true for a whole-diary push")
    func decodesDiaryComplete() {
        let userInfo: [AnyHashable: Any] = [
            "ironroad": ["kind": "diaryTier", "diary": "hills", "tier": "elite", "diaryComplete": true]
        ]
        #expect(DiaryTierPushPayload.from(userInfo: userInfo)?.diaryComplete == true)
    }

    @Test("Returns nil for a push with no ironroad custom data")
    func nilWithoutCustomData() {
        let userInfo: [AnyHashable: Any] = ["aps": ["alert": "Some other push"]]
        #expect(DiaryTierPushPayload.from(userInfo: userInfo) == nil)
    }

    @Test("Returns nil for an unrelated ironroad kind, rather than throwing")
    func nilForOtherKind() {
        let userInfo: [AnyHashable: Any] = ["ironroad": ["kind": "somethingElse"]]
        #expect(DiaryTierPushPayload.from(userInfo: userInfo) == nil)
    }

    @Test("Round-trips through Codable")
    func roundTrips() throws {
        let payload = DiaryTierPushPayload(diary: "barbell", tier: .hard, diaryComplete: false)
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(DiaryTierPushPayload.self, from: data)
        #expect(decoded == payload)
    }
}
