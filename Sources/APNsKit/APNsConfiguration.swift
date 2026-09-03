import APNS
import APNSCore
import Foundation
import IronroadServer

/// Validated APNs token-auth configuration. Signing material is parsed once
/// in memory and is deliberately absent from textual representations.
public struct APNsConfiguration: Sendable, CustomStringConvertible,
    CustomDebugStringConvertible {
    private let authenticationMethod: APNSClientConfiguration.AuthenticationMethod

    public init(
        teamIdentifier: String,
        keyIdentifier: String,
        privateKeyPEM: String
    ) throws {
        guard Self.isBoundedIdentifier(teamIdentifier) else {
            throw APNsConfigurationError.invalid(variable: "APNS_TEAM_ID")
        }
        guard Self.isBoundedIdentifier(keyIdentifier) else {
            throw APNsConfigurationError.invalid(variable: "APNS_KEY_ID")
        }
        do {
            authenticationMethod = .jwt(
                privateKey: try .init(pemRepresentation: privateKeyPEM),
                keyIdentifier: keyIdentifier,
                teamIdentifier: teamIdentifier
            )
        } catch {
            throw APNsConfigurationError.invalid(
                variable: "APNS_PRIVATE_KEY_BASE64"
            )
        }
    }

    public init(serverConfiguration: ServerConfiguration) throws {
        guard serverConfiguration.pushEnabled else {
            throw APNsConfigurationError.pushDisabled
        }
        guard let teamIdentifier = serverConfiguration.apnsTeamID else {
            throw APNsConfigurationError.missing(variable: "APNS_TEAM_ID")
        }
        guard let keyIdentifier = serverConfiguration.apnsKeyID else {
            throw APNsConfigurationError.missing(variable: "APNS_KEY_ID")
        }
        guard let privateKeyPEM = serverConfiguration.apnsPrivateKeyPEM else {
            throw APNsConfigurationError.missing(
                variable: "APNS_PRIVATE_KEY_BASE64"
            )
        }
        try self.init(
            teamIdentifier: teamIdentifier,
            keyIdentifier: keyIdentifier,
            privateKeyPEM: privateKeyPEM
        )
    }

    public func makePool() throws -> APNsProviderPool {
        let factory: APNsProviderPool.Factory = { environment in
            APNSwiftTransport(
                configuration: APNSClientConfiguration(
                    authenticationMethod: authenticationMethod,
                    environment: environment.apnsEnvironment
                )
            )
        }
        return try APNsProviderPool(factory: factory)
    }

    public var description: String { "APNsConfiguration(<redacted>)" }
    public var debugDescription: String { description }

    private static func isBoundedIdentifier(_ value: String) -> Bool {
        (1...64).contains(value.utf8.count)
            && value.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) }
    }
}

public enum APNsConfigurationError: Error, Sendable, Equatable,
    CustomStringConvertible {
    case pushDisabled
    case missing(variable: String)
    case invalid(variable: String)

    public var description: String {
        switch self {
        case .pushDisabled:
            "APNs configuration was requested while push delivery is disabled."
        case .missing(let variable):
            "\(variable) is required when push delivery is enabled."
        case .invalid(let variable):
            "\(variable) is invalid."
        }
    }
}

private extension PushEnvironment {
    var apnsEnvironment: APNSEnvironment {
        switch self {
        case .sandbox: .development
        case .production: .production
        }
    }
}
