import Foundation
import IronroadCore
import WatchConnectivity

/// Passes what this Watch wrote down about its workouts on to its own iPhone, where
/// "Send trial record" is. It goes nowhere else, and there it waits for the player.
@MainActor
final class WatchTrialRecordSending {
    /// The copy that was sent last stays here, which is how it is known that nothing is new.
    nonisolated static let folder = TrialRecordFile.folder.appendingPathComponent("Trial record for the iPhone", isDirectory: true)

    private let record: TrialRecordFile
    private let copies: URL
    private let post: (_ copy: URL) -> Bool

    /// `post` takes the place of whatever still waits to go, and is false while nothing can be sent.
    init(_ record: TrialRecordFile, folder: URL = WatchTrialRecordSending.folder, post: @escaping (_ copy: URL) -> Bool) {
        self.record = record
        copies = folder
        self.post = post
    }

    /// A copy goes, because the record itself grows with the next workout.
    func send() {
        guard record.toShare != nil else { return }
        let data = Data(record.text.utf8)
        let before = (try? FileManager.default.contentsOfDirectory(at: copies, includingPropertiesForKeys: nil)) ?? []
        guard !before.contains(where: { (try? Data(contentsOf: $0)) == data }) else { return }
        // A name of its own, so that one that fails is never taken for one that came after it.
        let copy = copies.appendingPathComponent(UUID().uuidString + ".txt")
        guard (try? TrialRecordFile.write(data, to: copy)) != nil else { return }
        guard post(copy) else { return Self.forget(copy, in: copies) }
        before.forEach { Self.forget($0, in: copies) }
    }

    /// Without its copy, the record goes again the next time.
    nonisolated static func forget(_ copy: URL, in folder: URL = WatchTrialRecordSending.folder) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(copy.lastPathComponent))
    }
}

extension ConnectionSettings {
    /// The iPhone need not be near: the system brings it there later. One waits at a time.
    /// None goes to an iPhone that somebody else plays on, who could send it from there.
    func sendTrialRecord(_ copy: URL) -> Bool {
        guard phoneIsThisPlayers(), let session = connectivitySession, session.activationState == .activated else { return false }
        stopSendingTrialRecord()
        // With whose it is, because their account may be deleted while it is on its way.
        session.transferFile(copy, metadata: [Self.trialRecordKey: BesideState.mark(of: accountScope)])
        return true
    }

    func stopSendingTrialRecord() {
        for waiting in connectivitySession?.outstandingFileTransfers ?? [] where waiting.file.metadata?[Self.trialRecordKey] != nil { waiting.cancel() }
    }
}
