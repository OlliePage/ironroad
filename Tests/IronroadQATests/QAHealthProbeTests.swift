import Foundation
import Testing

@testable import IronroadQA

/// The exact transport-failure strings below were captured live (Task 24
/// review fix report) by instrumenting `QAServerClient.perform` and
/// triggering each condition for real: a dead port, a server behind a
/// missing/garbage TLS trust file, and an unresolvable hostname. They are
/// not invented shapes — they are what this rig's own dependencies actually
/// produce on this platform.
private let realConnectionRefusedText = "POSIXErrorCode(rawValue: 61): Connection refused"
private let realMissingCertificateText = "failedToLoadCertificate"
private let realDNSFailureText = "-65554: NoSuchRecord"

@Suite("QA health probe")
struct QAHealthProbeTests {

    @Test("Status 200 is reachable")
    func status200IsReachable() {
        #expect(
            QAHealthProbe.interpret(status: 200, transportFailureDescription: nil) == .reachable
        )
    }

    @Test("Any non-200 status is inconclusive, not definitelyNotRunning")
    func nonStatusIsInconclusive() {
        for status: UInt in [401, 404, 500, 502, 503] {
            let outcome = QAHealthProbe.interpret(status: status, transportFailureDescription: nil)
            guard case .inconclusive(let reason) = outcome else {
                Issue.record("status \(status) should be inconclusive, got \(outcome)")
                continue
            }
            #expect(reason.contains("\(status)"))
        }
    }

    @Test("A real connection-refused transport failure is definitelyNotRunning")
    func realConnectionRefusedIsDefinitelyNotRunning() {
        #expect(
            QAHealthProbe.interpret(status: nil, transportFailureDescription: realConnectionRefusedText)
                == .definitelyNotRunning
        )
    }

    @Test("A missing or invalid TLS certificate is inconclusive, never definitelyNotRunning")
    func missingCertificateIsInconclusive() {
        // This is Task 24 review Critical 1's first reproduction: a real
        // server was running, but the probe could not complete the TLS
        // handshake at all. Misreading this as "not running" is exactly
        // what let `reset` delete a live database.
        let outcome = QAHealthProbe.interpret(status: nil, transportFailureDescription: realMissingCertificateText)
        #expect(outcome == .inconclusive(reason: realMissingCertificateText))
        #expect(outcome != .definitelyNotRunning)
    }

    @Test("A DNS failure is inconclusive, never definitelyNotRunning")
    func dnsFailureIsInconclusive() {
        let outcome = QAHealthProbe.interpret(status: nil, transportFailureDescription: realDNSFailureText)
        #expect(outcome == .inconclusive(reason: realDNSFailureText))
        #expect(outcome != .definitelyNotRunning)
    }

    @Test("Neither a status nor a transport failure is reported as inconclusive, not a crash")
    func neitherStatusNorFailureIsInconclusive() {
        let outcome = QAHealthProbe.interpret(status: nil, transportFailureDescription: nil)
        guard case .inconclusive = outcome else {
            Issue.record("expected inconclusive, got \(outcome)")
            return
        }
    }

    @Test("isConnectionRefused matches the real connection-refused text")
    func isConnectionRefusedMatchesRealText() {
        #expect(QAHealthProbe.isConnectionRefused(realConnectionRefusedText))
    }

    @Test("isConnectionRefused is case-insensitive")
    func isConnectionRefusedIsCaseInsensitive() {
        #expect(QAHealthProbe.isConnectionRefused("CONNECTION REFUSED"))
        #expect(QAHealthProbe.isConnectionRefused("Connection Refused"))
    }

    @Test("isConnectionRefused rejects unrelated transport failure text")
    func isConnectionRefusedRejectsUnrelatedText() {
        #expect(!QAHealthProbe.isConnectionRefused(realMissingCertificateText))
        #expect(!QAHealthProbe.isConnectionRefused(realDNSFailureText))
        #expect(!QAHealthProbe.isConnectionRefused("connectTimeout"))
        #expect(!QAHealthProbe.isConnectionRefused(""))
    }

    @Test("description surfaces the inconclusive reason verbatim")
    func descriptionSurfacesReason() {
        let outcome = QAHealthProbe.inconclusive(reason: "something odd happened")
        #expect(outcome.description == "something odd happened")
    }
}
