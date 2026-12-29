import Testing

@testable import IronroadAppOrchestration

/// An iPhone stopped receiving workout notifications in October 2026: the
/// server had switched its registration off, and the app went on trusting its
/// own record that it was registered.
@Suite("Push registration recovery")
struct PushRegistrationRecoveryTests {
    private enum Environment: Sendable, Equatable { case sandbox, production }

    private static func device(
        revision: Int? = 7,
        environment: Environment? = .production,
        wantsNotifications: Bool = true,
        hasToken: Bool = true
    ) -> PushDeviceRegistration<Environment> {
        .init(revision: revision, environment: environment,
              wantsNotifications: wantsNotifications, hasToken: hasToken)
    }

    /// Every answer that disagrees with a device registered at revision 7 for
    /// production, with the revision each one must be registered against.
    private static let disagreements: [(server: PushServerRegistration<Environment>, expectedRevision: Int?)] = [
        (.missing, nil),
        (.disabled(revision: 8, reason: nil), 8),
        (.disabled(revision: 8, reason: .apnsInvalidToken), 8),
        (.disabled(revision: 8, reason: .tokenReassigned), 8),
        (.disabled(revision: 8, reason: .appRequest), 8),
        // Off is off, even at the revision and for the build we believe in.
        (.disabled(revision: 7, reason: nil), 7),
        (.enabled(revision: 9, environment: .production), 9),
        // A server restored from an older copy is behind the device.
        (.enabled(revision: 2, environment: .production), 2),
        (.enabled(revision: 7, environment: .sandbox), 7),
        (.enabled(revision: 9, environment: .sandbox), 9)
    ]

    @Test("an answer that agrees with the device changes nothing")
    func agreementDoesNothing() {
        #expect(PushRegistrationRecovery.decide(
            device: Self.device(), server: .enabled(revision: 7, environment: .production)
        ) == .none)
        #expect(PushRegistrationRecovery.decide(
            device: Self.device(environment: .sandbox), server: .enabled(revision: 7, environment: .sandbox)
        ) == .none)
    }

    @Test("a missing, switched-off or different registration is registered again at the server's revision")
    func disagreementRegistersAgain() {
        for (server, expectedRevision) in Self.disagreements {
            #expect(PushRegistrationRecovery.decide(device: Self.device(), server: server)
                == .register(expectedRevision: expectedRevision), "\(server)")
        }
    }

    @Test("every reason for being switched off heals alike, the app's own old request included",
          arguments: PushDisabledReason.allCases)
    func everyReasonHeals(reason: PushDisabledReason) {
        #expect(PushRegistrationRecovery.decide(
            device: Self.device(), server: .disabled(revision: 12, reason: reason)
        ) == .register(expectedRevision: 12))
    }

    @Test("a device that does not want notifications is never registered again")
    func unwantedIsLeftAlone() {
        for (server, _) in Self.disagreements {
            #expect(PushRegistrationRecovery.decide(
                device: Self.device(wantsNotifications: false), server: server) == .none, "\(server)")
        }
    }

    @Test("a device with no token, or a build that cannot register, is never registered again")
    func nothingToRegisterWith() {
        for (server, _) in Self.disagreements {
            #expect(PushRegistrationRecovery.decide(
                device: Self.device(hasToken: false), server: server) == .none, "\(server)")
            #expect(PushRegistrationRecovery.decide(
                device: Self.device(environment: nil), server: server) == .none, "\(server)")
        }
    }

    @Test("the reasons are spelt as the server sends them")
    func reasonSpelling() {
        #expect(PushDisabledReason.allCases.map(\.rawValue)
            == ["apns_invalid_token", "token_reassigned", "app_request", "signed_out"])
    }

    /// The coordinators' loop: ask if a question is due, and go round again
    /// after a recovery. Returns how many recoveries one foreground made.
    private static func passes(
        _ check: inout PushRegistrationCheck,
        server: PushServerRegistration<Environment>
    ) -> Int {
        var recoveries = 0
        for _ in 0..<10 {
            guard check.claim(),
                  PushRegistrationRecovery.decide(device: device(), server: server) != .none else { break }
            recoveries += 1
        }
        return recoveries
    }

    @Test("a server that keeps saying off gets one recovery per foreground, never a loop")
    func oneRecoveryPerForeground() {
        var check = PushRegistrationCheck()
        let off = PushServerRegistration<Environment>.disabled(revision: 8, reason: .apnsInvalidToken)
        #expect(Self.passes(&check, server: off) == 1)
        // Settings opening, or Control Centre closing, is the same foreground.
        #expect(Self.passes(&check, server: off) == 0)
        check.renew()
        #expect(Self.passes(&check, server: off) == 1)
        #expect(Self.passes(&check, server: off) == 0)
    }

    @Test("a registration the server has just accepted answers the question until the next foreground")
    func acceptedRegistrationSettles() {
        var check = PushRegistrationCheck()
        check.settle()
        let askedAfterSettling = check.claim()
        #expect(!askedAfterSettling)
        check.renew()
        let askedAfterRenewing = check.claim()
        #expect(askedAfterRenewing)
    }
}
