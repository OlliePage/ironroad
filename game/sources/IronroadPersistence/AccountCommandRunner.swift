import Foundation
import IronroadCore
import IronroadServer

/// Runs an account command and says what to tell whoever typed it. The live
/// server's program and the test server's both offer these commands, so what
/// each one does and how it ends is written once, here.
///
/// They need only the database, not the server's settings: an operator runs
/// them over `fly ssh console`, whose session may not have its secrets.
public enum AccountCommandRunner {
    /// What a command says and the code its program ends with.
    public struct Answer: Sendable, Equatable {
        public let text: String
        public let exitCode: Int32
        /// Said on standard error, and not on standard output.
        public let isError: Bool

        static func said(_ text: String, exitCode: Int32 = 0) -> Answer { Answer(text: text, exitCode: exitCode, isError: false) }
        static func refused(_ text: String) -> Answer { Answer(text: text, exitCode: 65, isError: true) } // EX_DATAERR
        static func failed(_ text: String) -> Answer { Answer(text: text, exitCode: 74, isError: true) } // EX_IOERR

        /// Says it and ends the program.
        public func finish() -> Never {
            (isError ? FileHandle.standardError : FileHandle.standardOutput).write(Data((text + "\n").utf8))
            exit(exitCode)
        }
    }

    /// - Parameters:
    ///   - program: The name to give in a command it suggests.
    ///   - now: The server's own time, which on the test server is moved ahead.
    /// - Returns: Nil for a command that is not about an account.
    public static func run(_ command: ServerCommand, program: String, databasePath: String, at now: Date) -> Answer? {
        switch command {
        case .accountList:
            return read("account-list") { try AccountList.read(databasePath: databasePath).text }
        case .accountUsage(let month, let bill):
            return read("account-usage") {
                try AccountUsageReport.read(databasePath: databasePath, month: month ?? AccountUsageReport.month(of: now))
                    .text(bill: bill)
            }
        case .accountXP(let userID, let skill, let since):
            return read("account-xp") { try AccountXPReport.text(databasePath: databasePath, user: UserID(userID), skill: skill, since: since) }
        case .accountAdmit(let words, let label):
            return change(databasePath) { try $0.admit(words: words, label: label, at: now) }
        case .accountLink(let words, let userID, let replacing):
            return change(databasePath) { try $0.link(words: words, to: UserID(userID), replacing: replacing, at: now) }
        case .accountRefuse(let words):
            return change(databasePath) { try $0.refuse(words: words) }
        case .accountSignOut(let userID):
            return change(databasePath) { try $0.signOut(UserID(userID), at: now) }
        case .accountSignOutEveryone(let unlinking):
            return change(databasePath) { try $0.signOutEveryone(unlinking: unlinking, at: now) }
        case .accountClose(let userID):
            return change(databasePath) { try $0.close(UserID(userID), at: now) }
        case .accountExport(let userID, let path):
            return export(userID, to: path, databasePath: databasePath, at: now)
        case .accountErase(let userID, let apply, let includingOwner):
            return erase(userID, apply: apply, includingOwner: includingOwner, program: program, databasePath: databasePath)
        case .serve, .printMigrations, .rescore, .reattribute, .energyReprice, .activityCorrectionPreview,
             .activityCorrectionApply, .grantItem, .listUsers, .listItems, .listExercisesWithoutArt, .help:
            return nil
        }
    }

    private static func read(_ name: String, _ text: () throws -> String) -> Answer {
        do { return .said(try text()) } catch { return .failed("\(name) failed: \(error)") }
    }

    private static func change(_ databasePath: String, _ change: (SQLiteAccountCommands) throws -> String) -> Answer {
        do {
            return .said(try change(SQLiteAccountCommands(
                database: try IronroadDatabase.existing(path: databasePath, readOnly: false))))
        } catch let refusal as SQLiteAccountCommands.Refusal {
            return .refused("\(refusal)")
        } catch {
            return .failed("The command did not complete; nothing was changed: \(error)")
        }
    }

    private static func export(_ userID: String, to path: String, databasePath: String, at now: Date) -> Answer {
        do {
            let user = try UserID(userID)
            let database = try IronroadDatabase.existing(path: databasePath, readOnly: true)
            let summary = try SQLiteAccountExport(database: database).write(for: user, to: path, at: now)
            return .said(SQLiteAccountExport.text(summary, user: user, path: path))
        } catch let refusal as SQLiteAccountExport.ExportError {
            return .refused("\(refusal)")
        } catch {
            return .failed("account-export did not complete; no file was kept: \(error)")
        }
    }

    private static func erase(
        _ userID: String, apply: Bool, includingOwner: Bool, program: String, databasePath: String
    ) -> Answer {
        do {
            let user = try UserID(userID)
            let erasure = SQLiteAccountErasure(
                database: try IronroadDatabase.existing(path: databasePath, readOnly: !apply))
            guard apply else {
                return .said(SQLiteAccountErasure.previewText(try erasure.preview(for: user), program: program))
            }
            let (erased, cleanUp) = try erasure.erase(user, includingOwner: includingOwner)
            return .said(SQLiteAccountErasure.erasedText(erased, cleanUp: cleanUp),
                         exitCode: SQLiteAccountErasure.exitCode(erased, cleanUp: cleanUp))
        } catch let refusal as SQLiteAccountErasure.ErasureError {
            if case .rolledBack = refusal { return .failed("\(refusal)") }
            return .refused("\(refusal)")
        } catch {
            return .failed("account-erase did not start; nothing was erased: \(error)")
        }
    }
}
