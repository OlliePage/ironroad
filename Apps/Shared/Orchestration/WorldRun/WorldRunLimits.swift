import Foundation

/// What a phone must hold before the world may open on it. The numbers and the
/// reason for each are in `Resources/WorldRun/world-run-limits.json` and
/// nowhere else; `tools/qa/world_run.py` holds a run against the same file.
struct WorldRunLimits: Codable, Sendable, Equatable {
    struct Limit: Codable, Sendable, Equatable {
        let id: String
        let name: String
        let unit: String
        let most: Double?
        let least: Double?
        let why: String
        let source: String?

        func allows(_ value: Double) -> Bool { value <= most ?? .infinity && value >= least ?? -.infinity }

        /// "at most 17 ms"
        var words: String {
            most.map { "at most \(Self.words($0, unit))" } ?? least.map { "at least \(Self.words($0, unit))" } ?? "any"
        }

        static func words(_ value: Double, _ unit: String) -> String {
            let number = value == value.rounded() ? String(Int(value)) : String(value)
            return unit.isEmpty ? number : unit == "%" ? number + unit : "\(number) \(unit)"
        }
    }

    /// A machine that must pass, by how its model name begins.
    struct Needed: Codable, Sendable, Equatable {
        let name: String
        let models: [String]
    }

    enum Verdict: String, Sendable {
        case passes, fails
        /// Nothing passes for want of having been looked at.
        case notMeasured = "not measured"
    }

    struct Row: Sendable, Equatable {
        let limit: Limit
        let value: Double?
        let verdict: Verdict

        var words: String { value.map { Limit.words($0, limit.unit) } ?? "–" }
    }

    static let version = 1

    let version: Int
    let minutes: Double
    let needed: [Needed]
    let limits: [Limit]

    func rows(_ record: WorldRunRecord) -> [Row] {
        limits.map { limit in
            let value = record.measured[limit.id]
            return Row(limit: limit, value: value, verdict: value.map { limit.allows($0) ? .passes : .fails } ?? .notMeasured)
        }
    }

    /// Why a run counts for nothing, whatever its numbers are.
    func refusals(_ record: WorldRunRecord) -> [String] {
        var why: [String] = []
        if record.version != WorldRunRecord.version { why.append("It was written by another version of the run (\(record.version)).") }
        if record.device.isSimulator {
            why.append("It was made in the Simulator (\(record.device.model)), on a Mac's processor and a Mac's graphics. Only a real iPhone or iPad counts.")
        }
        if record.device.isDebugBuild { why.append("It was made by a build for finding faults, not by one that players get.") }
        if !record.isFinished { why.append("It never finished: the app was closed, or the system ended it.") }
        if record.minutes < minutes { why.append("It played \(Limit.words(record.minutes, "")) minutes, not \(Limit.words(minutes, "")).") }
        if record.wasLeft { why.append("Somebody left the app during the fifteen minutes, so it had a rest.") }
        return why
    }

    func passes(_ record: WorldRunRecord) -> Bool {
        refusals(record).isEmpty && rows(record).allSatisfy { $0.verdict == .passes }
    }

    /// One line for the whole run.
    func answer(_ record: WorldRunRecord) -> String {
        if !refusals(record).isEmpty { return "DOES NOT COUNT" }
        let rows = rows(record)
        let failed = rows.count(where: { $0.verdict == .fails })
        let missing = rows.count(where: { $0.verdict == .notMeasured })
        if failed + missing == 0 { return "IT HOLDS" }
        let parts = [failed > 0 ? "\(failed) FAILED" : nil, missing > 0 ? "\(missing) NOT MEASURED" : nil].compactMap(\.self)
        return "IT DOES NOT HOLD: " + parts.joined(separator: ", ")
    }
}

/// The run as one plain page that opens anywhere.
enum WorldRunPage {
    static func html(_ record: WorldRunRecord, _ limits: WorldRunLimits) -> String {
        let device = record.device
        let refusals = limits.refusals(record).map { "<p class=\"no\">\(safe($0))</p>" }.joined(separator: "\n")
        let verdicts = table(["", "Measured", "Limit", "", "Why this limit"], limits.rows(record).map { row -> [String] in
            let source = row.limit.source.map { " <a href=\"\(safe($0))\">Apple</a>" } ?? ""
            return [safe(row.limit.name), safe(row.words), safe(row.limit.words), mark(row.verdict), safe(row.limit.why) + source]
        })
        let parts = table(
            ["Part", "Usual picture", "Slowest in 100", "Late each second", "Ready after", "Memory", "Heat", "Drawn simpler"],
            record.parts.filter { $0.purpose != .waiting }.map { part -> [String] in
                [safe(name(part)), ms(part.pace?.medianMS), ms(part.pace?.worstPercentMS), ms(part.pace?.lateMSPerSecond),
                 ms(part.readySeconds.map { $0 * 1_000 }), part.highestMemoryMB.map { "\(Int($0)) MB" } ?? "–",
                 part.heatAtEnd.map(words) ?? "–", part.simplerPercent.map { WorldRunLimits.Limit.words($0, "%") } ?? "–"]
            })
        let loads = table(["Loaded", "Times", "Slowest", "In all"], record.loads.map { load -> [String] in
            [safe(load.name), "\(load.times)", ms(load.slowestMS), ms(load.totalMS)]
        })
        let faults = record.faults.isEmpty ? "" : "<h2>What went wrong</h2><p>\(record.faults.map(safe).joined(separator: "<br>"))</p>"
        let scene = record.scene
        return """
            <!DOCTYPE html>
            <html lang="en-GB"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
            <title>\(safe(record.fileName))</title>
            <style>
            body { font: 16px/1.45 -apple-system, sans-serif; max-width: 60rem; margin: 2rem auto; padding: 0 1rem; }
            table { border-collapse: collapse; width: 100%; } td, th { text-align: left; vertical-align: top; padding: .3rem .6rem .3rem 0; border-bottom: 1px solid #ccc; }
            .no { color: #b00020; font-weight: 600; } .yes { color: #1b6e2e; }
            </style></head><body>
            <h1>\(safe(limits.answer(record)))</h1>
            \(refusals)
            <p>\(safe(device.kind)) \(safe(device.model)), \(safe(device.system)), Ironroad \(safe(device.appVersion)) (\(safe(device.revision))).
            \(Int(record.minutes.rounded(.down))) minutes of \(safe(scene.region)) at level \(scene.level).</p>
            \(verdicts)
            <h2>Part by part</h2>
            \(parts)
            <h2>How hot, and when</h2>
            <p>\(heat(record.moments))</p>
            <h2>What it carried</h2>
            <p>The fullest scene: \(scene.triangles) triangles in \(scene.draws) pieces. \(scene.modelsReady) of the \(scene.modelsAsked) models
            this road asks for are finished; the others were plain blocks filled to \(Int((scene.standInShare * 100).rounded())) in a hundred of what
            a model may have. Their pictures are not in this: run it again when the models are.</p>
            <p>Worn with nothing to draw yet: \(safe(scene.kitNotDrawn.isEmpty ? "nothing" : scene.kitNotDrawn.joined(separator: ", "))).
            On a hot device, and in Low Power Mode, the road goes to thirty pictures a second and leaves out shadows, sparks and half the
            growth. On one that is too hot it stands still. A fight does neither yet.</p>
            <h2>What it loaded</h2>
            \(loads)
            \(faults)
            </body></html>
            """
    }

    static func words(_ heat: WorldRunRecord.Heat) -> String {
        switch heat {
        case .nominal: "cool"
        case .fair: "warm"
        case .serious: "hot"
        case .critical: "too hot"
        }
    }

    static func name(_ part: WorldRunRecord.Part) -> String {
        let place = part.place == .fight ? "A fight" : part.light == .noon ? "The road at noon" : "The road on a wet night"
        return switch part.purpose {
        case .fifteenMinutes: "\(part.round). \(place)"
        case .comingBack: "Back from the Home Screen"
        case .lowPower: "Low Power Mode. \(place)"
        case .waiting: "Waiting"
        }
    }

    /// Each time it changed: "0:00 cool, 6:10 warm".
    static func heat(_ moments: [WorldRunRecord.Moment]) -> String {
        var last: WorldRunRecord.Heat?
        let changes = moments.compactMap { moment -> String? in
            guard moment.heat != last else { return nil }
            last = moment.heat
            return "\(clock(moment.at)) \(words(moment.heat))"
        }
        return changes.isEmpty ? "Not measured." : changes.joined(separator: ", ")
    }

    static func clock(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds))
        return "\(whole / 60):\(whole % 60 < 10 ? "0" : "")\(whole % 60)"
    }

    private static func ms(_ value: Double?) -> String { value.map { WorldRunLimits.Limit.words($0, "ms") } ?? "–" }

    private static func mark(_ verdict: WorldRunLimits.Verdict) -> String {
        "<span class=\"\(verdict == .passes ? "yes" : "no")\">\(verdict.rawValue)</span>"
    }

    /// Every cell is already safe.
    private static func table(_ head: [String], _ rows: [[String]]) -> String {
        let lines = rows.map { "<tr>" + $0.map { "<td>\($0)</td>" }.joined() + "</tr>" }
        return "<table><tr>" + head.map { "<th>\($0)</th>" }.joined() + "</tr>\n" + lines.joined(separator: "\n") + "</table>"
    }

    private static func safe(_ words: String) -> String {
        words.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
