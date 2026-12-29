import Foundation

/// Why `PushPayloadValidation.validate(data:path:)` refused an
/// `ironroad-qa push <payload>` invocation. `PushCommand` (in the untested
/// `ironroad-qa` executable) maps every case here to `QAExitCode.dataError`
/// (65) — see that file's own documentation. A missing file and `xcrun`
/// itself being unavailable are NOT decided here: both are filesystem or
/// subprocess facts this pure-logic type never touches, so `PushCommand`
/// checks them itself before or after calling into this type.
public enum PushPayloadError: Error, Equatable, CustomStringConvertible {
    /// `data` did not decode as JSON at all, decoded to something other
    /// than a top-level object, or decoded to an object with no `"aps"`
    /// key. All three collapse into this one case because this rig's own
    /// printed message does not distinguish them: `push
    /// tools/qa/fixtures/README.md` (a Markdown file — not even JSON) and `push`
    /// on a syntactically valid but keyless JSON object are both refused
    /// with the exact same sentence.
    case notAnObjectWithApsKey(path: String)
    /// `data` decoded as a valid `{"aps": …}` object but is larger than
    /// `constants.maximumPayloadBytes`.
    case tooLarge(path: String, bytes: Int, maximum: Int)

    public var description: String {
        switch self {
        case .notAnObjectWithApsKey(let path):
            return "\(path) is not a JSON object with an \"aps\" key."
        case let .tooLarge(path, bytes, maximum):
            return "\(path) is \(bytes) bytes, which is more than the \(maximum)-byte limit "
                + "the plan sets for a push payload."
        }
    }
}

/// The three user-facing strings `ironroad-qa push` prints outside payload
/// validation itself — pure data-in/text-out, unit-tested here rather than
/// only provable by running the untested-by-design `ironroad-qa` executable,
/// matching the precedent `SendOutcomeMessage`, `QAClockCommandOutcome` and
/// `QAResetPlan` already set for this module's other command bodies (Task 20
/// controller ruling, and the same review finding that put
/// `PushPayloadError.description` here rather than in `PushCommand`).
public enum PushOutcomeMessage {
    /// Printed to standard error, and the run refused with exit 65
    /// (`.dataError`), when no file exists at `payloadPath`.
    public static func noPayload(at payloadPath: String) -> String {
        "No payload at \(payloadPath)."
    }

    /// Printed to standard error, and the run refused with exit 65
    /// (`.dataError`), when `payloadPath` exists but its contents could not
    /// be read — most concretely, a directory rather than a file.
    public static func couldNotRead(_ payloadPath: String, error: Error) -> String {
        "Could not read \(payloadPath): \(error)"
    }

    /// Printed on success, once `SimulatorTool.push` has returned without
    /// throwing.
    public static func pushed(_ payloadPath: String, to device: String) -> String {
        "Pushed \(payloadPath) to \(device)."
    }
}

/// The payload checks `ironroad-qa push` runs before `xcrun` is ever
/// invoked (Task 25 brief: "Validation before `xcrun` is invoked"). Pure —
/// takes the bytes `PushCommand` already read from disk and decides; owns
/// no file I/O of its own, so it is unit-testable without a filesystem
/// (the Task 20 controller ruling: payload validation is pure logic and
/// belongs in `IronroadQA`, not in the untested `ironroad-qa` executable,
/// which is where two message defects have already shipped from).
///
/// Deliberately does **not** check that the file at `path` exists —
/// `PushCommand` does that first, since "no such file" is a filesystem
/// fact, not a property of any bytes this type could ever be handed.
public enum PushPayloadValidation {

    /// So a caller can retune the size ceiling without editing this type,
    /// and so a test can exercise `.tooLarge` against a small fixture
    /// rather than constructing a multi-kilobyte one.
    public struct Constants: Sendable, Equatable {
        /// `simctl push`'s payload-size ceiling, per the plan (Task 25:
        /// "`PushConstants.maximumPayloadBytes` (`4_096`, `simctl`'s
        /// limit)").
        public var maximumPayloadBytes: Int

        public init(maximumPayloadBytes: Int = 4_096) {
            self.maximumPayloadBytes = maximumPayloadBytes
        }

        public static let `default` = Constants()
    }

    /// Checks, in the plan's own order: `data` is JSON decoding to a
    /// top-level object; that object has an `"aps"` key; `data` is at most
    /// `constants.maximumPayloadBytes`. Throws `PushPayloadError` naming
    /// `path` on the first check that fails.
    public static func validate(
        data: Data,
        path: String,
        constants: Constants = .default
    ) throws {
        guard
            let decoded = try? JSONSerialization.jsonObject(with: data),
            let object = decoded as? [String: Any],
            object["aps"] != nil
        else {
            throw PushPayloadError.notAnObjectWithApsKey(path: path)
        }
        guard data.count <= constants.maximumPayloadBytes else {
            throw PushPayloadError.tooLarge(path: path, bytes: data.count, maximum: constants.maximumPayloadBytes)
        }
    }
}

/// The three-branch rule Task 25's brief spells out for the `--bundle`
/// `ironroad-qa push` passes to `xcrun simctl push`: "`--bundle` if given,
/// else omitted when the payload carries `Simulator Target Bundle`, else
/// the settings' default." Pure — decided entirely from values `PushCommand`
/// already has in hand (the parsed `--bundle` flag, whether the payload
/// carries Apple's own key, and `QAToolSettings.bundleID`), so it is
/// unit-tested here rather than only provable by running the CLI.
public enum PushBundleSelection {

    /// `nil` means "pass no `--bundle` to `simctl push`" — `SimulatorTool.push`
    /// already omits the argument entirely when given `nil`, exactly the
    /// behaviour the second branch below needs: `simctl` itself reads the
    /// payload's own `"Simulator Target Bundle"` key when no bundle is named
    /// on its command line.
    public static func resolve(
        explicitBundleID: String?,
        payloadCarriesSimulatorTargetBundle: Bool,
        defaultBundleID: String
    ) -> String? {
        if let explicitBundleID {
            return explicitBundleID
        }
        if payloadCarriesSimulatorTargetBundle {
            return nil
        }
        return defaultBundleID
    }

    /// Whether `data`'s top-level JSON object carries Apple's own
    /// `"Simulator Target Bundle"` key. Returns `false` for anything that is
    /// not a JSON object at all — `PushCommand` only ever calls this on data
    /// `PushPayloadValidation.validate(data:path:)` has already accepted, so
    /// that case is unreached in practice, but this function does not
    /// assume it and simply reports "no" rather than trapping.
    public static func payloadCarriesSimulatorTargetBundle(in data: Data) -> Bool {
        guard let decoded = try? JSONSerialization.jsonObject(with: data),
              let object = decoded as? [String: Any]
        else {
            return false
        }
        return object["Simulator Target Bundle"] != nil
    }
}
