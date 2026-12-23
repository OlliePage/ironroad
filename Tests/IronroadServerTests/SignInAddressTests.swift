import Foundation
import Testing

/// The address is part of the nonce Apple signs, so a phone and a server that
/// spell it differently could never agree. The app carries its own copy; the
/// server will be told its own in `IRONROAD_PUBLIC_URL`, in the same Fly file.
@Suite("Sign-in addresses")
struct SignInAddressTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadServerTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root
    private static let app = root.appendingPathComponent("Apps/Shared/ServerWorld.swift")

    private static func fly(_ name: String) -> URL { root.appendingPathComponent(name) }

    private static var filesExist: Bool {
        [app, fly("fly.toml"), fly("fly.dev.toml")].allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func first(_ pattern: String, in file: URL) throws -> String? {
        let text = try String(contentsOf: file, encoding: .utf8)
        let regex = try NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    @Test(
        "The app and each Fly file name the same server",
        .enabled(if: filesExist, "The Dockerfile's test stage has neither the app nor the Fly files"),
        arguments: [("production", "fly.toml"), ("dev", "fly.dev.toml")]
    )
    func sameAddress(world: String, flyFile: String) throws {
        let inApp = try #require(try first(
            #"static let \#(world) = ServerWorld\([^)]*?defaultURLString: "([^"]*)""#, in: Self.app
        ))
        let fly = Self.fly(flyFile)
        let name = try #require(try first(#"^app = "([^"]*)""#, in: fly))
        #expect(inApp == "https://\(name).fly.dev")

        // Not set yet: it arrives with the sign-in routes.
        if let setting = try first(#"^\s*IRONROAD_PUBLIC_URL = "([^"]*)""#, in: fly) {
            #expect(setting == inApp)
        }
    }
}
