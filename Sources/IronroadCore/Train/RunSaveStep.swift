import Foundation

/// How far a finished run has come on its way to Health and the server. Each
/// step is on the disk before the next begins, so a run that was interrupted
/// goes on from there and nothing is done twice.
public enum RunSaveStep: Codable, Sendable, Equatable {
    case running
    /// Finish was pressed, and Save was not.
    case finished
    case saving
    case healthAnswered(WorkoutRecorderSave)
    /// The exact bytes that are sent, every time.
    case submissionWritten(Data)
    /// The server has it under this record.
    case accepted(recordID: String)
    case trackSent
    case done
}
