import IronroadCore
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

    /// Workouts from before outfits have none saved, so rules that pay for
    /// outfits would leave each with a quarter of its lifting XP.
    @Test("A rescore never moves older workouts to rules that pay for outfits")
    func rescoreRefusesOutfitRules() throws {
        for version in ScoringVersion.registry.values {
            let command = ["rescore", "--to", "\(version.id)", "--operation", "s\(version.id)"]
            if version.gearLed == nil {
                #expect(try ServerCommandLine.parse(command) == .rescore(version: version.id, operationID: "s\(version.id)"))
            } else {
                #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(command) }
            }
        }
        #expect(ScoringVersion.registry.values.contains { $0.gearLed != nil })
        #expect(ServerCommandLine.usage.contains("8 at most"))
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

    @Test("The four repair commands work on the owner's record unless told whose")
    func repairCommandsNameAPlayer() throws {
        let commands: [([String], (String?) -> ServerCommand)] = [
            (["rescore", "--to", "2", "--operation", "op"], { .rescore(version: 2, operationID: "op", userID: $0 ?? "owner") }),
            (["reattribute", "--operation", "op", "--dry-run"],
             { .reattribute(operationID: "op", dryRun: true, userID: $0 ?? "owner") }),
            // This one is for everybody until somebody is named.
            (["energy-reprice", "--operation", "op"], { .energyReprice(operationID: "op", dryRun: false, userID: $0) }),
            (["activity-correction", "preview", "--workout", "w", "--exercise", "0"],
             { .activityCorrectionPreview(workoutID: "w", exerciseIndex: 0, userID: $0 ?? "owner") }),
            (["activity-correction", "apply", "--workout", "w", "--exercise", "0", "--digest", Self.sixtyFourHex, "--operation", "op"],
             { .activityCorrectionApply(workoutID: "w", exerciseIndex: 0, digest: Self.sixtyFourHex, operationID: "op", userID: $0 ?? "owner") })
        ]
        for (words, command) in commands {
            #expect(try ServerCommandLine.parse(words) == command(nil))
            #expect(try ServerCommandLine.parse(words + ["--user", "friend-1"]) == command("friend-1"))
            for wrong in [["--user"], ["--user", ""], ["--user", "--dry-run"], ["--user", "a", "--user", "b"]] {
                #expect(throws: ServerCommandLine.ParseError.self, "\(words + wrong)") { try ServerCommandLine.parse(words + wrong) }
            }
        }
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
    @Test("grant-item, list-users, account-list and list-items parse, flags in any order")
    func parsesOperatorItemCommands() throws {
        #expect(try ServerCommandLine.parse([
            "grant-item", "--user", "owner", "--item", "lamp_lesser", "--quantity", "3", "--operation", "lamps-2026-10-04"
        ]) == .grantItem(userID: "owner", itemID: "lamp_lesser", quantity: 3, operationID: "lamps-2026-10-04"))
        #expect(try ServerCommandLine.parse([
            "grant-item", "--operation", "op", "--quantity", "1000", "--item", "coins", "--user", "owner"
        ]) == .grantItem(userID: "owner", itemID: "coins", quantity: 1000, operationID: "op"))
        #expect(try ServerCommandLine.parse(["list-users"]) == .listUsers)
        #expect(try ServerCommandLine.parse(["account-list"]) == .accountList)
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
        ["list-users", "owner"], ["account-list", "owner"], ["account-list", "--all"],
        ["list-items", "a", "b"], ["list-items", "--all"]
    ])
    func rejectsMalformedOperatorItemCommands(arguments: [String]) {
        #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(arguments) }
    }

    @Test("The commands that let players in and out take their flags in any order")
    func accountChanges() throws {
        let commands: [([String], ServerCommand)] = [
            (["account-admit", "--label", "Sam H", "--words", "amber-otter"], .accountAdmit(words: "amber-otter", label: "Sam H")),
            (["account-link", "--words", "amber-otter", "--user", "owner"],
             .accountLink(words: "amber-otter", userID: "owner", replacing: false)),
            (["account-link", "--replace", "--user", "owner", "--words", "amber-otter"],
             .accountLink(words: "amber-otter", userID: "owner", replacing: true)),
            (["account-refuse", "--words", "amber-otter"], .accountRefuse(words: "amber-otter")),
            (["account-sign-out", "--user", "owner"], .accountSignOut(userID: "owner")),
            (["account-sign-out", "--all"], .accountSignOutEveryone(unlinking: false)),
            (["account-sign-out", "--unlink", "--all"], .accountSignOutEveryone(unlinking: true)),
            (["account-close", "--user", "a-friend"], .accountClose(userID: "a-friend"))
        ]
        for (arguments, command) in commands { #expect(try ServerCommandLine.parse(arguments) == command) }
    }

    @Test("The commands that let players in and out refuse anything but their exact grammar", arguments: [
        ["account-admit"], ["account-admit", "--words", "amber-otter"], ["account-admit", "--label", "Sam"],
        ["account-admit", "--words", "amber otter", "--label", "Sam"], ["account-admit", "--words", "Amber-Otter", "--label", "Sam"],
        ["account-admit", "--words", "amber-otter", "--label", "--words"], ["account-admit", "--words", "amber-otter", "--label", ""],
        ["account-link", "--words", "amber-otter"], ["account-link", "--user", "owner"],
        ["account-link", "--words", "amber-otter", "--user", "--replace"], ["account-link", "--words", "amber-otter", "--user", "own er"],
        ["account-refuse"], ["account-refuse", "amber-otter"],
        ["account-sign-out"], ["account-sign-out", "--unlink"], ["account-sign-out", "--user", "owner", "--all"],
        ["account-sign-out", "--user", "owner", "--unlink"], ["account-close"], ["account-close", "--all"]
    ])
    func accountChangesRefused(arguments: [String]) {
        #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(arguments) }
    }

    @Test("account-xp needs an account, and takes a skill and a day")
    func accountXP() throws {
        #expect(try ServerCommandLine.parse(["account-xp", "--user", "friend"]) == .accountXP(userID: "friend", skill: nil, since: nil))
        #expect(try ServerCommandLine.parse(["account-xp", "--user", "friend", "--since", "2026-12-29", "--skill", "chest"]) ==
            .accountXP(userID: "friend", skill: .chest, since: "2026-12-29"))
        for arguments in [[], ["--user", "friend", "--skill", "neck"], ["--user", "friend", "--since", "yesterday"], ["--user", "--skill"]] {
            #expect(throws: ServerCommandLine.ParseError.self, "\(arguments)") {
                try ServerCommandLine.parse(["account-xp"] + arguments)
            }
        }
    }

    @Test("account-usage takes a month and a bill, or neither")
    func accountUsage() throws {
        #expect(try ServerCommandLine.parse(["account-usage"]) == .accountUsage(month: nil, bill: nil))
        #expect(try ServerCommandLine.parse(["account-usage", "--bill", "3.42", "--month", "2027-01"]) ==
            .accountUsage(month: "2027-01", bill: 3.42))
        for arguments in [["--month"], ["--month", "2027-13"], ["--month", "january"], ["--bill", "-1"], ["--bill", "1e9"],
                          ["--bill", "nan"], ["2027-01"], ["--month", "2027-01", "--month", "2027-02"]] {
            #expect(throws: ServerCommandLine.ParseError.self, "\(arguments)") {
                try ServerCommandLine.parse(["account-usage"] + arguments)
            }
        }
    }

    @Test("account-export takes one account and one file, in either order")
    func parsesAccountExport() throws {
        #expect(try ServerCommandLine.parse(["account-export", "--user", "owner", "--to", "/tmp/owner.json"]) ==
            .accountExport(userID: "owner", path: "/tmp/owner.json"))
        #expect(try ServerCommandLine.parse(["account-export", "--to", "owner.json", "--user", "a-friend"]) ==
            .accountExport(userID: "a-friend", path: "owner.json"))
        #expect(ServerCommandLine.usage.contains("ironroad-server account-export --user <user-id> --to <new-file>"))
    }

    @Test("account-export refuses anything but its exact grammar", arguments: [
        ["account-export"], ["account-export", "owner", "/tmp/a.json"],
        ["account-export", "--user", "owner"], ["account-export", "--to", "/tmp/a.json"],
        ["account-export", "--user", "owner", "--to"], ["account-export", "--user", "owner", "--to", ""],
        ["account-export", "--user", "", "--to", "/tmp/a.json"], ["account-export", "--user", "own er", "--to", "/tmp/a.json"],
        // A forgotten value: `--to` is a legal user id and a legal file name.
        ["account-export", "--user", "--to", "--to", "/tmp/a.json"], ["account-export", "--user", "owner", "--to", "--user"],
        ["account-export", "--user", "owner", "--user", "friend"],
        ["account-export", "--user", "owner", "--to", "/tmp/a.json", "--to", "/tmp/b.json"],
        ["account-export", "--user", "owner", "--to", "/tmp/a.json", "extra"],
        ["account-export", "--user", "owner", "--to", "/tmp/a.json", "--force", "yes"],
        ["account-export", "--user", "owner", "--file", "/tmp/a.json"]
    ])
    func rejectsMalformedAccountExport(arguments: [String]) {
        #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(arguments) }
    }

    @Test("account-erase only looks until it is told to apply and the id is repeated, flags in any order")
    func parsesAccountErase() throws {
        #expect(try ServerCommandLine.parse(["account-erase", "--user", "friend"]) ==
            .accountErase(userID: "friend", apply: false, includingOwner: false))
        #expect(try ServerCommandLine.parse(["account-erase", "--user", "owner"]) ==
            .accountErase(userID: "owner", apply: false, includingOwner: false))
        #expect(try ServerCommandLine.parse(["account-erase", "--user", "friend", "--apply", "--confirm", "friend"]) ==
            .accountErase(userID: "friend", apply: true, includingOwner: false))
        #expect(try ServerCommandLine.parse(["account-erase", "--confirm", "friend", "--user", "friend", "--apply"]) ==
            .accountErase(userID: "friend", apply: true, includingOwner: false))
        // Parsed, so that the refusal can name the missing flag.
        #expect(try ServerCommandLine.parse(["account-erase", "--user", "owner", "--apply", "--confirm", "owner"]) ==
            .accountErase(userID: "owner", apply: true, includingOwner: false))
        #expect(try ServerCommandLine.parse([
            "account-erase", "--user", "owner", "--apply", "--confirm", "owner", "--erase-owner-account"
        ]) == .accountErase(userID: "owner", apply: true, includingOwner: true))
        #expect(ServerCommandLine.usage.contains(
            "ironroad-server account-erase --user <user-id> [--apply --confirm <same-user-id> [--erase-owner-account]]"))
    }

    @Test("account-erase refuses every partial, repeated or mismatched form", arguments: [
        ["account-erase"], ["account-erase", "friend"], ["account-erase", "--user"], ["account-erase", "--user", ""],
        ["account-erase", "--user", "fri end"], ["account-erase", "--apply"], ["account-erase", "--confirm", "friend"],
        // --apply and --confirm only mean something together.
        ["account-erase", "--user", "friend", "--apply"], ["account-erase", "--user", "friend", "--confirm", "friend"],
        ["account-erase", "--user", "friend", "--apply", "--confirm"],
        ["account-erase", "--apply", "--confirm", "friend"],
        // The confirmation is the exact id.
        ["account-erase", "--user", "friend", "--apply", "--confirm", "owner"],
        ["account-erase", "--user", "friend", "--apply", "--confirm", "Friend"],
        ["account-erase", "--user", "friend", "--apply", "--confirm", "friend "],
        ["account-erase", "--user", "friend", "--apply", "--confirm", ""],
        // A forgotten value: a flag is a legal user id.
        ["account-erase", "--user", "--apply"], ["account-erase", "--user", "--apply", "--apply", "--confirm", "--apply"],
        ["account-erase", "--user", "friend", "--user", "friend"],
        ["account-erase", "--user", "friend", "--apply", "--apply", "--confirm", "friend"],
        ["account-erase", "--user", "friend", "--apply", "--confirm", "friend", "--confirm", "friend"],
        // The owner's flag is for applying to the owner, once.
        ["account-erase", "--user", "owner", "--erase-owner-account"],
        ["account-erase", "--user", "friend", "--apply", "--confirm", "friend", "--erase-owner-account"],
        ["account-erase", "--user", "owner", "--apply", "--confirm", "owner", "--erase-owner-account", "--erase-owner-account"],
        ["account-erase", "--user", "friend", "--dry-run"], ["account-erase", "--user", "friend", "extra"]
    ])
    func rejectsMalformedAccountErase(arguments: [String]) {
        #expect(throws: ServerCommandLine.ParseError.self) { try ServerCommandLine.parse(arguments) }
    }
}
