import Foundation
import Testing

/// The ledger rows were about 130pt tall because title, subtitle and date had
/// no line limit (audit finding F25). A Text view that can wrap makes the row
/// as tall as its longest string, so every one in the row must be limited.
/// Chosen over a layout-height test: the Core test target cannot render
/// SwiftUI, and the scan fails at the exact line that lost its limit.
@Suite("Ledger row line limits",
       .notBeforeARelease("how many lines a row takes is a matter of looks"))
struct LedgerRowLineLimitScanTests {
    @Test("every Text in the ledger row has a line limit")
    func ledgerRowTextsAreLimited() throws {
        let lines = try SwiftLiteralMask.source("app/sources/iOS/PhoneSkillDetailScreen.swift").components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.contains("struct PhoneSkillLedgerEntryRow") }) else {
            Issue.record("PhoneSkillLedgerEntryRow not found")
            return
        }
        let end = lines[(start + 1)...].firstIndex(where: { $0.hasPrefix("}") }) ?? lines.count
        let row = lines[start..<end].joined(separator: "\n")
        let calls = SwiftCallChain.calls(named: "Text", in: row)
        let texts = calls.count
        let offenders = calls.filter { !$0.hasModifier("lineLimit") }.map { start + $0.line }
        #expect(texts >= 3, "scan found too few Text views; the row moved?")
        #expect(offenders.isEmpty, "Text without lineLimit in the ledger row at lines \(offenders)")
    }

}
