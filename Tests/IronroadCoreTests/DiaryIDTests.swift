import Foundation
import Testing
@testable import IronroadCore

@Suite("Diary ids")
struct DiaryIDTests {
    @Test("A diary id is a lowercase name that travels as a plain string")
    func roundTrip() throws {
        let id: DiaryID = "strongman"
        #expect(id.rawValue == "strongman")
        #expect(String(data: try APIJSONCoding.encode(id), encoding: .utf8) == "\"strongman\"")
        #expect(try APIJSONCoding.decode(DiaryID.self, from: Data("\"road\"".utf8)) == .road)
    }

    @Test("Ids that could not be typed into a URL or a file safely are refused")
    func refusesBadShapes() {
        for bad in ["", "Road", "road diary", "9road", "road_1", String(repeating: "a", count: 41), "rôad", "road\n"] {
            #expect(DiaryID(rawValue: bad) == nil, "\(bad)")
        }
        #expect(throws: DecodingError.self) { try APIJSONCoding.decode(DiaryID.self, from: Data("\"Road\"".utf8)) }
    }

    @Test("The seven legacy diaries keep their order until the list moves into the content file")
    func legacyOrder() {
        #expect(DiaryID.legacyAll.map(\.rawValue) == ["barbell", "dumbbell", "calisthenics", "road", "hills", "water", "mobility"])
    }
}
