import Foundation
import Testing

/// The ledger rows were about 130pt tall because title, subtitle and date had
/// no line limit (audit finding F25). A Text view that can wrap makes the row
/// as tall as its longest string, so every one in the row must be limited.
/// Chosen over a layout-height test: the Core test target cannot render
/// SwiftUI, and the scan fails at the exact line that lost its limit.
@Suite("Ledger row line limits")
struct LedgerRowLineLimitScanTests {
    @Test("every Text in the ledger row has a line limit")
    func ledgerRowTextsAreLimited() throws {
        let lines = try String(
            contentsOf: RoutineTitleCaseScanTests.appsURL.appendingPathComponent("iOS/PhoneSkillDetailScreen.swift"),
            encoding: .utf8).components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.contains("struct PhoneSkillLedgerEntryRow") }) else {
            Issue.record("PhoneSkillLedgerEntryRow not found")
            return
        }
        let end = lines[(start + 1)...].firstIndex(where: { $0.hasPrefix("}") }) ?? lines.count
        var texts = 0
        var offenders: [Int] = []
        for index in start..<end where lines[index].contains("Text(") {
            texts += 1
            if !RoutineTitleCaseScanTests.chain(startingAt: index, in: lines).joined().contains("lineLimit") { offenders.append(index + 1) }
        }
        #expect(texts >= 3, "scan found too few Text views; the row moved?")
        #expect(offenders.isEmpty, "Text without lineLimit in the ledger row at lines \(offenders)")
    }

}
