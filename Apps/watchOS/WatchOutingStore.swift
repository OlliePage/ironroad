import Combine
import Foundation
import IronroadCore
import OSLog

/// One kept outing, for the top of History.
struct WatchOutingRow: Equatable, Identifiable, Sendable {
    let id: String
    let activity: ActivityType
    let endedAt: Date
    /// Nil until its first answer.
    let reason: WatchOutingWait?
}

enum WatchOutingPanelState: Equatable, Sendable {
    case ask
    case looking(lastFound: Date?)
    case offOnPhone
    case changesOff
    /// The iPhone can get no key for this Watch, so nothing may promise to send.
    case notPossible
    /// The iPhone has not said, or the account is not known just now.
    case notKnown
}

/// Finds outings recorded on this Watch while Ironroad is open, and keeps each
/// one on disk until the server has it.
///
/// Losing a kept outing is the failure this must never have. So the place
/// reached in Health is saved after the outings before it; an outing is removed
/// only on the server's answer, the iPhone's switches or another account; and
/// whatever is not known, cannot be opened or will not save changes nothing.
@MainActor
final class WatchOutingStore: ObservableObject {
    private static let log = Logger(subsystem: "uk.co.ollie.ironroad.watch", category: "outings")
    private static let sendsInOneRound = 20
    /// One outing the server fails on must not hold back the rest, and a
    /// server that is down must not be asked twenty times.
    private static let failuresInOneRound = 3
    private static let busySeconds: TimeInterval = 60

    /// Newest first, as History is.
    @Published private(set) var rows: [WatchOutingRow] = []
    @Published private(set) var panel = WatchOutingPanelState.notKnown
    /// History shows the panel until it has been tapped; Settings always does.
    @Published private(set) var showsPanelInHistory = false
    @Published private(set) var isAsking = false

    /// Called in a round for the newest outing taken, and again once the visitor is settled.
    var onNews: ((WatchOutingNews) -> Void)?

    private let reader: any WatchOutingReading
    private let sender: any WatchOutingSending
    private let permission: () -> WatchOutingPermission?
    private let files: WatchOutingFiles
    private let calendar: () -> Calendar
    private let now: () -> Date

    private var account: WatchOutingAccount?
    private var reasons: [String: WatchOutingWait] = [:]
    private var isActive = false
    private var reading: Task<Void, Never>?
    private var readingRun = 0
    private var isSending = false
    private var sendsAgain = false
    private var visitorPause: WatchOutingProgress.Pause?
    /// After a round the server failed in, outings wait 1, 2, 4, 8, then 15
    /// minutes: each one sent counts towards the day, whatever the answer. The
    /// saved pause is not used, because it holds up the visitor too.
    private var hold: (scope: String, since: Date, minutes: Double)?

    init(reader: any WatchOutingReading, sender: any WatchOutingSending,
         permission: @escaping () -> WatchOutingPermission?, rootURL: URL? = nil,
         calendar: @escaping () -> Calendar = { .autoupdatingCurrent }, now: @escaping () -> Date = { Date() }) {
        self.reader = reader
        self.sender = sender
        self.permission = permission
        files = WatchOutingFiles(root: rootURL)
        self.calendar = calendar
        self.now = now
    }

    // MARK: - What the app calls

    /// Reads Health while the app is active, and sends what is waiting. It
    /// returns when the sending is over, so nothing on screen should wait for it.
    func setActive(_ active: Bool) async {
        isActive = active
        guard active else { return stopReading() }
        await refresh()
    }

    /// Follows the iPhone's switches, and sends what is waiting. For after each
    /// of the hub's rounds, and when the connection or a switch changes.
    func refresh() async {
        guard !isSending else { return sendsAgain = true }
        isSending = true
        // A task of its own: the app going to the background stops the caller,
        // and an answer lost to that would open no result.
        await Task {
            repeat {
                sendsAgain = false
                await round()
            } while sendsAgain
            // Here and not after the wait: anyone who asks in between would be
            // told that a round is on, and no round would follow.
            isSending = false
        }.value
    }

    /// The panel's button, and the only thing that ever asks for Health.
    func lookInHealth() async {
        guard !isAsking, panel == .ask, let scope = account?.scope else { return }
        isAsking = true
        defer { isAsking = false }
        if await reader.shouldAsk() {
            do { try await reader.ask() } catch { return }
        }
        guard isAllowed(scope), var progress = account?.progress else { return }
        progress.asked = true
        save(progress)
        await refresh()
    }

    /// Call this when "Same activity?" is answered on this Watch: an outing
    /// that waited for it may now settle the visitor, without waiting for the
    /// server to be asked again.
    func questionAnswered(recordID: String) async {
        guard var visitor = account?.visitor, visitor.release(recordID: recordID) else { return }
        save(visitor)
        await refresh()
    }

    // MARK: - The account and the switches

    /// Opens the right account and follows its switches. False when nothing may
    /// be read or sent now.
    private func settle() -> Bool {
        defer { show() }
        guard let permission = permission(), permission.scope != RecoveryEnergyScopeIdentity.unconfigured else {
            stopReading()
            return false
        }
        do {
            if account?.scope != permission.scope {
                stopReading()
                account = nil
                reasons = [:]
                account = try files.open(permission.scope)
            }
            guard permission.isOff || permission.readsOutings != nil else { return true }
            // What will not go now goes next time; it holds up nothing here.
            try? files.removeAccounts(except: permission.scope)
            if permission.isOff {
                stopReading()
                try forget()
                return false
            }
            drawStartLine()
            return true
        } catch {
            // The disk would not open, or would not let go. Ask it again next time.
            account = nil
            Self.log.error("Outings could not be opened: \(error.localizedDescription, privacy: .private)")
            return false
        }
    }

    /// Off means forget: the iPhone sends the same outings itself. The next time
    /// it is on starts from a new line. Only the player's tap is remembered.
    private func forget() throws {
        guard let account else { return }
        let left = WatchOutingProgress(asked: account.progress.asked)
        guard account != .init(scope: account.scope, progress: left, kept: [], visitor: .init()) else { return }
        try files.clear(account.scope, leaving: left)
        self.account = .init(scope: account.scope, progress: left, kept: [], visitor: .init())
        reasons = [:]
    }

    /// Without a line a new Watch would be paid for old outings.
    private func drawStartLine() {
        guard var progress = account?.progress, progress.asked, progress.startLine == nil else { return }
        progress.startLine = calendar().startOfDay(for: now())
        save(progress)
    }

    /// Whether this account may still be read and sent for. Asked again after
    /// every wait, because the iPhone can change its mind during one.
    private func isAllowed(_ scope: String) -> Bool {
        guard let permission = permission() else { return false }
        return permission.scope == scope && !permission.isOff && account?.scope == scope
    }

    // MARK: - Finding

    private func startReading() {
        guard isActive, reading == nil, let account, account.progress.asked,
              let line = account.progress.startLine, line <= now() else { return }
        readingRun += 1
        let run = readingRun
        let batches = reader.batches(after: account.progress.anchor)
        reading = Task { [weak self] in
            do {
                for try await batch in batches {
                    guard let self, self.keep(batch, run: run) else { break }
                }
            } catch {
                self?.readingFailed(error, run: run)
            }
            self?.readingEnded(run: run)
        }
    }

    private func stopReading() {
        readingRun += 1
        reading?.cancel()
        reading = nil
    }

    private func readingEnded(run: Int) {
        // A locked Watch ends here too: the next round starts it again.
        if run == readingRun { reading = nil }
    }

    private func readingFailed(_ error: any Error, run: Int) {
        guard run == readingRun, error as? WatchOutingReadError == .anchorUnreadable,
              var progress = account?.progress else { return }
        progress.anchor = nil
        save(progress)
    }

    /// Puts every outing that counts on disk, and only then moves the anchor.
    /// False stops the reading, so that a batch which could not be kept is read
    /// again before any later one moves the anchor past it.
    private func keep(_ batch: WatchOutingBatch, run: Int) -> Bool {
        guard run == readingRun, let account, isAllowed(account.scope), let line = account.progress.startLine
        else { return false }
        var progress = account.progress
        var isNew = false
        for workout in batch.workouts where workout.end >= line {
            guard let outing = outing(from: workout) else { continue }
            progress.lastFound = max(progress.lastFound ?? outing.end, outing.end)
            // The bytes first kept are the ones sent, whatever Health says later.
            guard !account.kept.contains(where: { $0.id == outing.id }) else { continue }
            do {
                try files.save(outing, scope: account.scope)
            } catch {
                Self.log.error("An outing could not be kept: \(error.localizedDescription, privacy: .private)")
                show()
                return false
            }
            self.account?.kept.append(outing)
            isNew = true
        }
        progress.anchor = batch.anchor ?? progress.anchor
        let isSaved = save(progress)
        show()
        if isNew { Task { await refresh() } }
        return isSaved
    }

    /// Exactly what the iPhone would score by distance. Anything it would score
    /// another way is left to it, without a word.
    private func outing(from workout: RecordedCardioWorkout) -> WatchKeptOuting? {
        guard case .submit(let submission, _) = try? HealthActivityAdapter.outcome(
                for: workout, maximumHeartRate: nil, restingHeartRate: nil, version: .current, now: now()),
              submission.method == .performanceDistance, let body = try? APIJSONCoding.encode(submission)
        else { return nil }
        return .init(id: workout.id, activity: submission.activity, start: workout.start, end: workout.end,
                     distanceMetres: workout.distanceMetres, body: body)
    }

    // MARK: - Sending

    private func round() async {
        guard settle(), let scope = account?.scope else { return }
        startReading()
        if let pause = account?.progress.pause, pause.holds(at: now()) {
            wait(for: pause.reason, in: account?.kept ?? [])
            return show()
        }
        var newest: (end: Date, receipt: HealthActivityReceiptPayload)?
        let canGoOn = await sendOutings(scope) { outing, receipt in
            if outing.end >= newest?.end ?? .distantPast { newest = (outing.end, receipt) }
        }
        // Another account's page must not open for this one's outing. And the
        // result does not wait for the visitor, who may take a minute to answer.
        if let newest, isAllowed(scope) { onNews?(.init(newest: newest.receipt, settledVisitor: false)) }
        if canGoOn, await answerVisitor(scope), isAllowed(scope) { onNews?(.init(newest: nil, settledVisitor: true)) }
    }

    /// Oldest first, unchanged. Then, the same way, one that waits under "Same
    /// activity?": the server has it and pays nothing for a repeat, but its
    /// answer says whether it still waits. False when the visitor's answer
    /// should not be sent now either.
    private func sendOutings(
        _ scope: String, onNew: (WatchKeptOuting, HealthActivityReceiptPayload) -> Void
    ) async -> Bool {
        guard !isHeld(scope) else {
            wait(for: .serverBusy, in: account?.kept ?? [])
            return true
        }
        // The server refuses for good an outing that ends in its future, so one
        // that a put-back clock has left there waits for the clock.
        let waiting = (account?.kept ?? []).filter { $0.end <= now() }.sorted { $0.end < $1.end }
        let question = account?.visitor.question(at: now()).map { [$0] } ?? []
        var failures = 0
        defer {
            if failures > 0 {
                let last = hold.flatMap { $0.scope == scope ? $0.minutes : nil }
                hold = (scope, now(), last.map { min($0 * 2, 15) } ?? 1)
            }
        }
        for (index, outing) in (waiting.prefix(Self.sendsInOneRound) + question).enumerated() {
            let result = await sender.sendOuting(outing.body)
            guard isAllowed(scope) else {
                // Another account or a switch: what came back is not ours to act on.
                _ = settle()
                return false
            }
            // Only a kept outing has a row to give a reason. A question has none.
            let rest = Array(waiting.dropFirst(min(index, Self.sendsInOneRound)))
            switch result {
            case .taken(let receipt) where receipt.submissionID == outing.submissionID:
                changeVisitor { $0.note(outing, receipt, now: now()) }
                finish(outing)
                if receipt.linkState != .pending, !receipt.duplicate { onNew(outing, receipt) }
            case .alreadyHeld:
                changeVisitor { $0.drop(outing.id) }
                finish(outing)
            case .rejected:
                Self.log.error("The server refused an outing for good.")
                changeVisitor { $0.drop(outing.id) }
                finish(outing)
            case .taken, .wait(.serverBusy):
                // It counted towards the day all the same, so a question waits its hour.
                changeVisitor { $0.asked(outing.id, at: now()) }
                failures += 1
                guard failures < Self.failuresInOneRound else {
                    wait(for: .serverBusy, in: rest)
                    return true
                }
                wait(for: .serverBusy, in: [outing])
            case .busy:
                pause(.serverBusy, until: now().addingTimeInterval(Self.busySeconds), holding: rest)
                return false
            case .wait(.notAllowed):
                let tomorrow = calendar().date(byAdding: .day, value: 1, to: calendar().startOfDay(for: now()))
                pause(.notAllowed, until: tomorrow ?? now().addingTimeInterval(86_400), holding: rest)
                return false
            case .wait(let reason):
                wait(for: reason, in: rest)
                return false
            }
            show()
        }
        return true
    }

    /// A clock put back to before the hold began ends it, or a wrong clock could
    /// hold outings for as long as it was wrong. Another account may be on
    /// another server, which has not failed.
    private func isHeld(_ scope: String) -> Bool {
        guard let hold, hold.scope == scope else { return false }
        let waited = now().timeIntervalSince(hold.since)
        if waited < 0 { self.hold = nil }
        return (0..<hold.minutes * 60).contains(waited)
    }

    private func wait(for reason: WatchOutingWait, in outings: [WatchKeptOuting]) {
        for outing in outings { reasons[outing.id] = reason }
        show()
    }

    private func pause(_ reason: WatchOutingWait, until: Date, holding outings: [WatchKeptOuting]) {
        if var progress = account?.progress {
            progress.pause = .init(reason: reason, since: now(), until: until)
            save(progress)
        }
        wait(for: reason, in: outings)
    }

    /// The server has answered for good: the outing goes, and so does any hold.
    private func finish(_ outing: WatchKeptOuting) {
        hold = nil
        guard let account else { return }
        do {
            try files.remove(outing, scope: account.scope)
            self.account?.kept.removeAll { $0.id == outing.id }
            reasons[outing.id] = nil
        } catch {
            // It goes again next time, and the server answers that it has it.
            Self.log.error("A sent outing could not be removed: \(error.localizedDescription, privacy: .private)")
        }
    }

    // MARK: - The visitor

    /// Written before the outing is removed, so that stopping between the two
    /// loses neither. A failure here is never the outing's.
    private func changeVisitor(_ change: (inout WatchVisitorNotes) -> Bool) {
        guard var visitor = account?.visitor, change(&visitor) else { return }
        save(visitor)
    }

    /// True when he was settled now.
    private func answerVisitor(_ scope: String) async -> Bool {
        guard visitorPause?.holds(at: now()) != true, let visitor = account?.visitor else { return false }
        if visitor.hasReadyFacts(at: now()), let visits = await sender.visits() {
            guard isAllowed(scope), var visitor = account?.visitor else { return false }
            visitor.judge(visits, now: now())
            save(visitor)
        }
        var settled = false
        for proof in account?.visitor.proofs ?? [] where account?.visitor.proofs.contains(proof) == true {
            let result = await sender.completeVisit(proof.eventID, body: proof.body)
            guard isAllowed(scope), var visitor = account?.visitor else { return false }
            switch result {
            case .settled:
                settled = true
                visitor.proofs.removeAll { $0.eventID == proof.eventID }
                save(visitor)
            case .refused:
                visitor.proofs.removeAll { $0 == proof }
                save(visitor)
            case .busy:
                visitorPause = .init(reason: .serverBusy, since: now(), until: now().addingTimeInterval(Self.busySeconds))
                return settled
            case .wait(.serverBusy):
                continue
            case .wait:
                return settled
            }
        }
        return settled
    }

    // MARK: - Saving and showing

    /// Memory follows the disk, so a reading that did not save is not believed.
    @discardableResult
    private func save(_ progress: WatchOutingProgress) -> Bool {
        guard let scope = account?.scope else { return false }
        do {
            try files.save(progress, scope: scope)
            account?.progress = progress
            return true
        } catch {
            Self.log.error("The outings' place could not be saved: \(error.localizedDescription, privacy: .private)")
            return false
        }
    }

    /// The visitor's notes are believed even unsaved: the next change saves them.
    private func save(_ visitor: WatchVisitorNotes) {
        guard let scope = account?.scope else { return }
        account?.visitor = visitor
        do {
            try files.save(visitor, scope: scope)
        } catch {
            Self.log.error("The visitor's notes could not be saved: \(error.localizedDescription, privacy: .private)")
        }
    }

    private func show() {
        let newRows = (account?.kept ?? []).sorted { $0.end > $1.end }
            .map { WatchOutingRow(id: $0.id, activity: $0.activity, endedAt: $0.end, reason: reasons[$0.id]) }
        let isUntapped = account.map { !$0.progress.asked } ?? false
        // This runs every round, and an unchanged page must not be drawn again.
        if rows != newRows { rows = newRows }
        if showsPanelInHistory != isUntapped { showsPanelInHistory = isUntapped }
        if panel != panelState { panel = panelState }
    }

    private var panelState: WatchOutingPanelState {
        guard let permission = permission(), let account, account.scope == permission.scope else { return .notKnown }
        if permission.changesOff { return .changesOff }
        if permission.readsOutings == false { return .offOnPhone }
        if account.progress.startLine != nil { return .looking(lastFound: account.progress.lastFound) }
        if !permission.isPossible { return .notPossible }
        return permission.readsOutings == nil ? .notKnown : .ask
    }
}
