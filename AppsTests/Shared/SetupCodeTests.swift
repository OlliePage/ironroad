import Foundation
import Testing

@testable import Ironroad

@Suite("Setup code")
struct SetupCodeTests {

    private let full = ServerWorldCredentials(
        urlString: "https://ironroad-dev.fly.dev",
        readKey: "5b7e2f04ca91e08c34a715bd71d69fb2",
        appWriteKey: "e08c34a715bd5b7e2f04ca9171d69fb2",
        notificationWriteKey: "71d69fb2408e5b7e2f04ca91e08c34a7"
    )

    @Test("A code carries the address and all three keys, and comes back unchanged")
    func roundTrip() throws {
        let code = try SetupCode.encode(full)
        #expect(code.hasPrefix("IRONROAD1."))
        #expect(try SetupCode.decode(code) == full)
    }

    @Test("The whole point: one paste, not four")
    func oneThingToPaste() throws {
        // If this ever needs splitting on a separator, the feature has been
        // undone.
        let code = try SetupCode.encode(full)
        #expect(!code.contains(" "))
        #expect(!code.contains("\n"))
        // And it must not be so long that a copy plausibly truncates it.
        #expect(code.count < 400)
    }

    @Test("A code survives the mess a real paste arrives in")
    func tolerantOfPastes() throws {
        let code = try SetupCode.encode(full)
        let mangled = [
            "  \(code)  ",
            "\n\(code)\n",
            // A code that wrapped in a message arrives broken in half.
            String(code.prefix(40)) + "\n" + String(code.dropFirst(40)),
            // iOS capitalises what it takes for the start of a sentence.
            code.replacingOccurrences(of: "IRONROAD1.", with: "Ironroad1.")
        ]
        for candidate in mangled {
            #expect(try SetupCode.decode(candidate) == full)
        }
    }

    @Test("A key that was never set stays empty rather than becoming a space")
    func optionalKeys() throws {
        let readOnly = ServerWorldCredentials(
            urlString: "https://ironroad.fly.dev",
            readKey: "5b7e2f04ca91e08c34a715bd71d69fb2",
            appWriteKey: "",
            notificationWriteKey: ""
        )
        let decoded = try SetupCode.decode(try SetupCode.encode(readOnly))
        #expect(decoded == readOnly)
        #expect(decoded.appWriteKey.isEmpty)
    }

    @Test("Each refusal says what to do about it")
    func refusals() {
        // "Invalid code" tells someone holding a phone nothing, so every
        // case here is a distinct sentence.
        func error(_ input: String) -> SetupCode.DecodingError? {
            do {
                _ = try SetupCode.decode(input)
                return nil
            } catch let error as SetupCode.DecodingError {
                return error
            } catch {
                return nil
            }
        }

        #expect(error("") == .empty)
        #expect(error("   ") == .empty)
        #expect(error("just some text") == .wrongFormat)
        #expect(error("https://ironroad.fly.dev") == .wrongFormat)
        // A code that lost its tail.
        let truncated = String((try! SetupCode.encode(full)).dropLast(30))
        #expect(error(truncated) == .truncated)

        let messages = [
            SetupCode.DecodingError.empty,
            .wrongFormat,
            .truncated,
            .unsupportedVersion(2),
            .missingServerAddress,
            .serverAddressNotHTTPS,
            .missingAccessKey
        ].map(\.description)
        #expect(Set(messages).count == messages.count, "each refusal needs its own words")
        #expect(messages.allSatisfy { !$0.isEmpty })
    }

    @Test("A code pointing at plain HTTP is refused, keys and all")
    func refusesPlainHTTP() throws {
        // The keys are inside the code, so an http address would send every
        // one of them in clear text on first use.
        let code = try SetupCode.encode(
            ServerWorldCredentials(
                urlString: "http://ironroad.fly.dev",
                readKey: "5b7e2f04ca91e08c34a715bd71d69fb2",
                appWriteKey: "",
                notificationWriteKey: ""
            )
        )
        #expect(throws: SetupCode.DecodingError.serverAddressNotHTTPS) {
            _ = try SetupCode.decode(code)
        }
    }

    @Test("A code with no access key is refused rather than half-applied")
    func refusesKeylessCode() throws {
        let code = try SetupCode.encode(
            ServerWorldCredentials(
                urlString: "https://ironroad.fly.dev",
                readKey: "",
                appWriteKey: "",
                notificationWriteKey: ""
            )
        )
        #expect(throws: SetupCode.DecodingError.missingAccessKey) {
            _ = try SetupCode.decode(code)
        }
    }

    @Test("A future format is named, not silently misread")
    func unsupportedVersion() throws {
        // Hand-built at version 9, the way a newer Ironroad would write one.
        let json = #"{"r":"5b7e2f04ca91e08c34a715bd71d69fb2","u":"https://ironroad.fly.dev","v":9}"#
        let body = Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        #expect(throws: SetupCode.DecodingError.unsupportedVersion(9)) {
            _ = try SetupCode.decode("IRONROAD1." + body)
        }
    }

    @Test("The generator script and the app agree, byte for byte")
    func goldenVectorFromTheScript() throws {
        // Produced by tools/connection/setup_code.py. If this fails, one side
        // of the format changed and the other did not, and a code made on the
        // Mac would not open on the phone.
        let fromScript = "IRONROAD1.eyJhIjoiYXBwa2V5MDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMCIsIm4iOiJub3RpZmtleTAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwIiwiciI6InJlYWRrZXkwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAiLCJ1IjoiaHR0cHM6Ly9pcm9ucm9hZC1kZXYuZmx5LmRldiIsInYiOjF9"
        let expected = ServerWorldCredentials(
            urlString: "https://ironroad-dev.fly.dev",
            readKey: "readkey000000000000000000000000000000000000000000",
            appWriteKey: "appkey0000000000000000000000000000000000000000000",
            notificationWriteKey: "notifkey00000000000000000000000000000000000000"
        )
        #expect(try SetupCode.decode(fromScript) == expected)
        // And the app writes the same bytes the script does.
        #expect(try SetupCode.encode(expected) == fromScript)
    }

    @Test("A code identifies its world, so the picker agrees with the fields")
    func codeSelectsItsWorld() throws {
        let decoded = try SetupCode.decode(try SetupCode.encode(full))
        #expect(ServerWorld.world(matching: decoded.urlString) == .dev)
    }

    @Test("Anything that starts right is offered to the decoder")
    func looksLikeACode() throws {
        #expect(SetupCode.looksLikeACode(try SetupCode.encode(full)))
        #expect(SetupCode.looksLikeACode("  ironroad1.abcdef  "))
        #expect(!SetupCode.looksLikeACode("IRONROAD1."))
        #expect(!SetupCode.looksLikeACode("https://ironroad.fly.dev"))
        #expect(!SetupCode.looksLikeACode(""))
    }
}
