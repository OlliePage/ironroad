import AppIntents
import Foundation
import IronroadCore

/// The panel's buttons. The extension draws them and the system runs them in the
/// app, starting it unseen if it was closed. So the app hands in what they do,
/// as it starts; in the extension there is nothing here.
@MainActor
enum TrainPanelBridge {
    static var handler: (@MainActor (TrainPanelAction, Date) async -> Void)?

    /// Returns once everything is done: the system may put the app to sleep as
    /// soon as the button's intent is over. `pressedAt` is taken as the intent
    /// begins, because the app may be busy before it comes to this.
    static func press(_ action: TrainPanelAction, at pressedAt: Date) async { await handler?(action, pressedAt) }
}

// Only the panel uses these three, so their titles are never shown. The system
// reads them from the source, which is why they are not in `WorkoutLogCopy`.

struct LogSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log set"
    static let isDiscoverable = false
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Row") var rowID: String
    @Parameter(title: "Reps") var repetitions: Int

    init() {}

    init(rowID: UUID, repetitions: Int) {
        self.rowID = rowID.uuidString
        self.repetitions = repetitions
    }

    func perform() async throws -> some IntentResult {
        if let row = UUID(uuidString: rowID) { await TrainPanelBridge.press(.logSet(rowID: row, repetitions: repetitions), at: Date()) }
        return .result()
    }
}

struct ChangeRepetitionsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change reps"
    static let isDiscoverable = false
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Row") var rowID: String
    @Parameter(title: "By") var by: Int

    init() {}

    init(rowID: UUID, by step: Int) {
        self.rowID = rowID.uuidString
        by = step
    }

    func perform() async throws -> some IntentResult {
        if let row = UUID(uuidString: rowID) { await TrainPanelBridge.press(.changeRepetitions(rowID: row, by: by), at: Date()) }
        return .result()
    }
}

struct AddRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Add rest"
    static let isDiscoverable = false
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Seconds") var seconds: Int

    init() {}

    init(seconds: Int) { self.seconds = seconds }

    func perform() async throws -> some IntentResult {
        await TrainPanelBridge.press(.addRest(seconds: seconds), at: Date())
        return .result()
    }
}
