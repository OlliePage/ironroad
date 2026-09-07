import Foundation
import Testing

@testable import Ironroad

/// The keys that ship inside a build, and the rules about which of them the
/// app is willing to use.
@Suite("Bundled worlds")
struct BundledWorldsTests {

    /// Writes a `BundledWorlds.json` into a throwaway bundle directory, the
    /// same shape `tools/connection/embed_world_credentials.sh` copies in.
    private func bundle(containing json: String) throws -> Bundle {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("BundledWorldsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true
        )
        try Data(json.utf8).write(
            to: directory.appendingPathComponent("BundledWorlds.json")
        )
        return try #require(Bundle(url: directory))
    }

    private let good = """
    {"version":1,"worlds":{
      "prod":{"urlString":"https://ironroad.fly.dev","readKey":"3b81d6f04e29a7c5",
              "appWriteKey":"c40a91e7b28d5f36","notificationWriteKey":"7e153c9a4d80b62f"},
      "dev":{"urlString":"https://ironroad-dev.fly.dev","readKey":"9d06eacd6749572a",
             "appWriteKey":"f59d8af00bfb2798","notificationWriteKey":"5c05a2dd7859ddec"}
    }}
    """

    @Test("Both servers arrive with all three keys")
    func readsBothWorlds() throws {
        let loaded = BundledWorlds.load(from: try bundle(containing: good))
        #expect(loaded.count == 2)
        let prod = try #require(loaded["prod"])
        #expect(prod.urlString == "https://ironroad.fly.dev")
        #expect(prod.readKey == "3b81d6f04e29a7c5")
        #expect(prod.appWriteKey == "c40a91e7b28d5f36")
        #expect(prod.notificationWriteKey == "7e153c9a4d80b62f")
        #expect(loaded["dev"]?.urlString == "https://ironroad-dev.fly.dev")
    }

    @Test("A build with no keys file simply has no keys")
    func absentFileIsNotAnError() throws {
        // The ordinary case on any machine that is not Ollie's. It must not
        // crash, and it must not half-configure anything.
        let empty = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("BundledWorldsTests-empty-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: empty, withIntermediateDirectories: true
        )
        #expect(BundledWorlds.load(from: try #require(Bundle(url: empty))).isEmpty)
    }

    @Test("Unreadable or future files are ignored rather than half-read")
    func refusesWhatItCannotTrust() throws {
        let cases = [
            "not json at all",
            #"{"version":2,"worlds":{"prod":{"urlString":"https://a.example.com","readKey":"k"}}}"#,
            #"{"version":1}"#
        ]
        for json in cases {
            #expect(BundledWorlds.load(from: try bundle(containing: json)).isEmpty)
        }
    }

    @Test("An entry that would send keys in clear text is dropped, not used")
    func refusesPlainHTTP() throws {
        // The whole file is not thrown away for one bad entry: the good one
        // still works, and the dangerous one is simply not there.
        let mixed = """
        {"version":1,"worlds":{
          "prod":{"urlString":"https://ironroad.fly.dev","readKey":"3b81d6f04e29a7c5"},
          "dev":{"urlString":"http://ironroad-dev.fly.dev","readKey":"9d06eacd6749572a"}
        }}
        """
        let loaded = BundledWorlds.load(from: try bundle(containing: mixed))
        #expect(loaded["prod"] != nil)
        #expect(loaded["dev"] == nil, "an http server would carry these keys in clear text")
    }

    @Test("An entry with no access key is dropped: it could not read anything")
    func refusesKeylessEntry() throws {
        let keyless = """
        {"version":1,"worlds":{
          "prod":{"urlString":"https://ironroad.fly.dev","readKey":"  "}
        }}
        """
        #expect(BundledWorlds.load(from: try bundle(containing: keyless)).isEmpty)
    }

    @Test("The two optional keys are optional")
    func readOnlyEntry() throws {
        let readOnly = """
        {"version":1,"worlds":{
          "prod":{"urlString":"https://ironroad.fly.dev","readKey":"3b81d6f04e29a7c5"}
        }}
        """
        let prod = try #require(
            BundledWorlds.load(from: try bundle(containing: readOnly))["prod"]
        )
        #expect(prod.readKey == "3b81d6f04e29a7c5")
        #expect(prod.appWriteKey.isEmpty)
        #expect(prod.notificationWriteKey.isEmpty)
    }
}
