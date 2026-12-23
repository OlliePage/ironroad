import Foundation

/// The tables and figures the gear study and the economy rehearsal are written with.
protocol PacingReport {}

extension PacingReport {
    static func table(_ header: [String], _ rows: [[String]]) -> String {
        ([header, ["---"] + header.dropFirst().map { _ in "---:" }] + rows)
            .map { "| " + $0.joined(separator: " | ") + " |" }.joined(separator: "\n")
    }

    /// Nearest-rank percentile; a lifter who never got there sorts last.
    static func percentile(_ values: [Int?], _ share: Double) -> Int? {
        let sorted = values.map { $0 ?? .max }.sorted()
        let value = sorted[max(0, Int((Double(sorted.count) * share).rounded(.up)) - 1)]
        return value == .max ? nil : value
    }

    static func middle<Career>(_ careers: [Career], within horizon: Int = GearPacing.horizon, _ value: (Career) -> Int?) -> String {
        number(percentile(careers.map(value), 0.5), within: horizon)
    }

    /// The middle lifter, with the luckiest and unluckiest tenth in brackets when luck made a difference.
    static func spread<Career>(_ careers: [Career], within horizon: Int = GearPacing.horizon, _ value: (Career) -> Int?) -> String {
        let values = careers.map(value)
        let (low, high) = (percentile(values, 0.1), percentile(values, 0.9))
        let middle = number(percentile(values, 0.5), within: horizon)
        return low == high ? middle : "\(middle) (\(number(low, within: horizon))–\(number(high, within: horizon)))"
    }

    static func median(_ values: [Double]) -> Double { values.sorted()[(values.count - 1) / 2] }

    static func number(_ value: Int?, within horizon: Int = GearPacing.horizon) -> String {
        guard let value else { return "over \(number(horizon))" }
        return value < 1_000 ? "\(value)" : "\(value / 1_000)," + String(format: "%03d", value % 1_000)
    }

    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    static func times(_ value: Double) -> String {
        "×" + (value == value.rounded() ? "\(Int(value))" : String(format: "%.2f", value))
    }
}
