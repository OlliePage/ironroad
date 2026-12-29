import Foundation
import Hummingbird
import IronroadCore
import Logging

/// What comes of a player asking for their account to be deleted.
public enum AccountClosing: Sendable, Equatable {
    /// Every key and notification of theirs has ended, their Apple Account opens
    /// nothing, and everything the server holds about them is to be erased.
    case closed
    /// The note was good, and somebody else's.
    case notTheirs
    /// The server's own player, whom only the operator's command erases.
    case ownerStays
    /// It was closed after their key was looked up, by another of their devices
    /// or by a command.
    case closedAlready
}

/// Deleting an account from the app
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 8).
public protocol AccountDeletionStore: Sendable {
    /// Closes the account of a player whom Apple says `subject` is, in one step.
    func close(_ user: UserID, askedBy subject: AppleSubject, at date: Date) async throws -> AccountClosing
    /// Erases everything about everybody who has asked. The account itself goes
    /// an hour or more after they asked, when nothing they sent before then can
    /// still be on its way to being written.
    ///
    /// One failure does not stop the next. It is thrown at the end, and the same
    /// call finishes the work later.
    ///
    /// - Returns: How many accounts are now gone.
    func eraseRequested(at date: Date) async throws -> Int
}

/// `GET /account` and `POST /account/delete`.
///
/// The second needs a fresh note from Apple as well as the player's key, so that
/// nobody with a copied key can delete anything.
extension SignInRoutes {
    private struct Account: Encodable {
        let schemaVersion = 1
        let canBeDeleted: Bool
    }

    /// Whether this player can delete their account from the app, so that the app
    /// need not send somebody to Apple's sheet for a no.
    func account(_ caller: Caller) -> Response {
        Self.json(.ok, Account(canBeDeleted: openDoor != nil && deletions != nil && caller.signInID != nil && caller.user != .owner))
    }

    private struct Asked: Decodable {
        let schemaVersion: Int
        let ticket: String
        let identityToken: String
        /// Apple's own, good once and for five minutes. With it the server can
        /// have Apple forget that this person ever signed in.
        let authorizationCode: String?
    }

    private struct Started: Encodable {
        let schemaVersion = 1
        let status = "deleting"
        /// False if the player still has to take Ironroad off the list in their
        /// Apple Account themselves.
        let appleHasForgotten: Bool
    }

    func deleteAccount(_ request: Request, _ caller: Caller) async -> Response {
        guard let apple = openDoor, let deletions else { return Self.shut }
        guard caller.user != .owner else { return Self.ownerStays }
        let body: Asked
        switch await Self.body(Asked.self, of: request, keys: ["schemaVersion", "ticket", "identityToken"],
                               optionalKeys: ["authorizationCode"], version: \.schemaVersion) {
        case .success(let read): body = read
        case .failure(let refusal): return refusal.response
        }
        guard body.authorizationCode.map(AppleRemoval.isCode) ?? true else { return Self.badRequest }

        let accepted: AcceptedAppleNote
        do {
            accepted = try await apple.noteCheck.check(note: body.identityToken, ticket: body.ticket)
        } catch {
            // Their key is good, and the app takes 401 to mean that it is not.
            return error.answer == .refused ? Self.notAccepted : Self.answer(error.answer)
        }

        do {
            switch try await deletions.close(caller.user, askedBy: accepted.subject, at: now()) {
            case .closed: break
            case .notTheirs:
                log("Did not delete an account: the note was from another Apple Account", caller.user)
                return Self.notAccepted
            case .ownerStays: return Self.ownerStays
            // Now their key is no good, and that is what the app has to hear.
            case .closedAlready:
                return apiError(.unauthorized, code: "unauthorized", message: "This account is closed.")
            }
        } catch {
            logger.error("Could not close an account", metadata: ["error": .string(String(describing: error))])
            // Nothing has changed, so the same ticket has to work again.
            await apple.tickets.takeBack(accepted.mark)
            return Self.broken
        }

        log("Closed an account to delete it", caller.user)
        // Whatever becomes of this, the server does it again when it starts and
        // once a day (`AccountUpkeepService`).
        await runner.run { [now, logger] in
            do {
                _ = try await deletions.eraseRequested(at: now())
            } catch {
                logger.error("Could not erase an account yet; the daily pass tries again", metadata: [
                    "error": .string(String(describing: error))
                ])
            }
        }
        var hasForgotten = false
        if let code = body.authorizationCode, let removal { hasForgotten = await removal.remove(code: code) }
        return Self.json(.accepted, Started(appleHasForgotten: hasForgotten))
    }

    private static var ownerStays: Response {
        apiError(.forbidden, code: "owner_stays", message: "This is the server's own account, which the app cannot delete.")
    }

    private static var notAccepted: Response {
        apiError(.forbidden, code: "sign_in_refused", message: "That sign-in was not accepted.")
    }
}
