import Testing
@testable import IronroadServer

@Suite("Server command-line grammar")
struct ServerCommandLineTests {
    @Test("Named rescore accepts either option order and no implicit operation")
    func validCommands() throws {
        #expect(try ServerCommandLine.parse([]) == .serve)
        #expect(try ServerCommandLine.parse(["--print-migrations"]) == .printMigrations)
        #expect(try ServerCommandLine.parse(["rescore", "--to", "2", "--operation", "s2-2026.09"]) ==
            .rescore(version: 2, operationID: "s2-2026.09"))
        #expect(try ServerCommandLine.parse(["rescore", "--operation", "s2-2026.09", "--to", "2"]) ==
            .rescore(version: 2, operationID: "s2-2026.09"))
    }

    @Test("The entire grammar is validated before any database can open", arguments: [
        ["rescore"], ["rescore", "--to", "2"], ["rescore", "--operation", "s2"],
        ["rescore", "--to", "999", "--operation", "s2"],
        ["rescore", "--to", "2", "--operation", ""],
        ["rescore", "--to", "2", "--operation", "bad/id"],
        ["rescore", "--to", "2", "--operation", "s2", "extra"],
        ["rescore", "--to", "2", "--unknown", "s2"],
        ["rescore", "--to", "2", "--to", "1"],
        ["--print-migrations", "rescore"], ["--help", "rescore"]
    ])
    func invalidCommands(arguments: [String]) {
        #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(arguments) }
    }
}
