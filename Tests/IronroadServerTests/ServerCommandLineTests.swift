import Testing
@testable import IronroadServer

@Suite("Server command-line grammar")
struct ServerCommandLineTests {
    @Test("The read-only exercise artwork report is an exact operator command")
    func exerciseArtworkReportParses() {
        #expect(throws: Never.self) {
            _ = try ServerCommandLine.parse(["list-exercises-without-art"])
        }
        #expect(throws: ServerCommandLine.ParseError.self) {
            _ = try ServerCommandLine.parse(["list-exercises-without-art", "unexpected"])
        }
    }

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

    @Test("Reattribute takes one named operation and an optional dry run, in either order")
    func parsesReattribute() throws {
        #expect(try ServerCommandLine.parse(["reattribute", "--operation", "muscle-table-2026-10"]) ==
            .reattribute(operationID: "muscle-table-2026-10", dryRun: false))
        #expect(try ServerCommandLine.parse(["reattribute", "--operation", "muscle-table-2026-10", "--dry-run"]) ==
            .reattribute(operationID: "muscle-table-2026-10", dryRun: true))
        #expect(try ServerCommandLine.parse(["reattribute", "--dry-run", "--operation", "muscle-table-2026-10"]) ==
            .reattribute(operationID: "muscle-table-2026-10", dryRun: true))
    }

    @Test("energy-reprice shares reattribute's grammar: one named operation and an optional dry run")
    func parsesEnergyReprice() throws {
        #expect(try ServerCommandLine.parse(["energy-reprice", "--operation", "rules-v2-withdrawn"]) ==
            .energyReprice(operationID: "rules-v2-withdrawn", dryRun: false))
        #expect(try ServerCommandLine.parse(["energy-reprice", "--dry-run", "--operation", "rules-v2-withdrawn"]) ==
            .energyReprice(operationID: "rules-v2-withdrawn", dryRun: true))
        for invalid in [["energy-reprice"], ["energy-reprice", "--dry-run"], ["energy-reprice", "--operation", "--dry-run"],
                        ["energy-reprice", "--operation", "bad/id"], ["energy-reprice", "--operation", "a", "--dry-run", "--dry-run"]] {
            #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(invalid) }
        }
    }

    @Test("Reattribute refuses anything but its exact grammar", arguments: [
        ["reattribute"], ["reattribute", "--dry-run"], ["reattribute", "--operation"],
        ["reattribute", "--operation", ""], ["reattribute", "--operation", "bad/id"],
        ["reattribute", "--operation", "a", "--operation", "b"],
        ["reattribute", "--operation", "a", "--dry-run", "--dry-run"],
        ["reattribute", "--operation", "a", "extra"], ["reattribute", "--to", "2", "--operation", "a"],
        ["reattribute", "--operation", "--dry-run"]
    ])
    func invalidReattribute(arguments: [String]) {
        #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(arguments) }
    }

    private static let sixtyFourHex = String(repeating: "a", count: 64)

    @Test("activity-correction preview and apply parse, either flag order")
    func parsesActivityCorrectionPreviewAndApply() throws {
        #expect(try ServerCommandLine.parse(["activity-correction", "preview", "--workout", "incident", "--exercise", "4"]) ==
            .activityCorrectionPreview(workoutID: "incident", exerciseIndex: 4))
        #expect(try ServerCommandLine.parse(["activity-correction", "preview", "--exercise", "4", "--workout", "incident"]) ==
            .activityCorrectionPreview(workoutID: "incident", exerciseIndex: 4))
        #expect(try ServerCommandLine.parse([
            "activity-correction", "apply", "--workout", "incident", "--exercise", "4",
            "--digest", Self.sixtyFourHex, "--operation", "activity-correction-2026-09-19-row"
        ]) == .activityCorrectionApply(workoutID: "incident", exerciseIndex: 4, digest: Self.sixtyFourHex,
                                       operationID: "activity-correction-2026-09-19-row"))
        #expect(try ServerCommandLine.parse([
            "activity-correction", "apply", "--operation", "op", "--digest", Self.sixtyFourHex,
            "--exercise", "4", "--workout", "incident"
        ]) == .activityCorrectionApply(workoutID: "incident", exerciseIndex: 4, digest: Self.sixtyFourHex, operationID: "op"))
    }

    @Test("No batch form, and apply always needs a digest", arguments: [
        // A batch form: a repeated flag.
        ["activity-correction", "preview", "--workout", "a", "--workout", "b", "--exercise", "4"],
        ["activity-correction", "apply", "--workout", "a", "--exercise", "4", "--exercise", "5",
         "--digest", sixtyFourHex, "--operation", "op"],
        // apply with no digest at all.
        ["activity-correction", "apply", "--workout", "a", "--exercise", "4", "--operation", "op"],
        // A malformed digest (not 64 lowercase hex).
        ["activity-correction", "apply", "--workout", "a", "--exercise", "4", "--digest", "abc", "--operation", "op"],
        ["activity-correction", "apply", "--workout", "a", "--exercise", "4",
         "--digest", String(repeating: "A", count: 64), "--operation", "op"],
        // preview with no --exercise, or a negative one.
        ["activity-correction", "preview", "--workout", "a"],
        ["activity-correction", "preview", "--workout", "a", "--exercise", "-1"],
        // An unknown mode, or extra flags on preview.
        ["activity-correction", "delete", "--workout", "a", "--exercise", "4"],
        ["activity-correction", "preview", "--workout", "a", "--exercise", "4", "--operation", "op"]
    ])
    func rejectsABatchOrAMissingDigest(arguments: [String]) {
        #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(arguments) }
    }
    @Test("grant-item, list-users and list-items parse, flags in any order")
    func parsesOperatorItemCommands() throws {
        #expect(try ServerCommandLine.parse([
            "grant-item", "--user", "owner", "--item", "lamp_lesser", "--quantity", "3", "--operation", "lamps-2026-10-04"
        ]) == .grantItem(userID: "owner", itemID: "lamp_lesser", quantity: 3, operationID: "lamps-2026-10-04"))
        #expect(try ServerCommandLine.parse([
            "grant-item", "--operation", "op", "--quantity", "1000", "--item", "coins", "--user", "owner"
        ]) == .grantItem(userID: "owner", itemID: "coins", quantity: 1000, operationID: "op"))
        #expect(try ServerCommandLine.parse(["list-users"]) == .listUsers)
        #expect(try ServerCommandLine.parse(["list-items"]) == .listItems(filter: nil))
        #expect(try ServerCommandLine.parse(["list-items", "lamp"]) == .listItems(filter: "lamp"))
    }

    @Test("grant-item refuses a malformed value or flag set before any database opens", arguments: [
        ["grant-item", "--user", "owner", "--item", "lamp_lesser", "--quantity", "0", "--operation", "op"],
        ["grant-item", "--user", "owner", "--item", "lamp_lesser", "--quantity", "1001", "--operation", "op"],
        ["grant-item", "--user", "owner", "--item", "lamp_lesser", "--quantity", "-3", "--operation", "op"],
        ["grant-item", "--user", "owner", "--item", "lamp_lesser", "--quantity", "3"],
        ["grant-item", "--user", "owner", "--item", "lamp_lesser", "--quantity", "3", "--operation", "bad/name"],
        ["grant-item", "--user", "own er", "--item", "lamp_lesser", "--quantity", "3", "--operation", "op"],
        ["grant-item", "--user", "owner", "--item", "", "--quantity", "3", "--operation", "op"],
        ["grant-item", "--user", "owner", "--user", "friend", "--quantity", "3", "--operation", "op"],
        ["grant-item", "--user", "owner", "--item", "lamp_lesser", "--quantity", "3", "--operation", "op", "--extra", "x"],
        ["list-users", "owner"], ["list-items", "a", "b"], ["list-items", "--all"]
    ])
    func rejectsMalformedOperatorItemCommands(arguments: [String]) {
        #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(arguments) }
    }
}
