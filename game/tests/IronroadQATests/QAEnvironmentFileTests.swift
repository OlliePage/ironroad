import Foundation
import Testing

@testable import IronroadQA

@Suite("QAEnvironmentFile")
struct QAEnvironmentFileTests {

    /// A fresh, empty temporary directory for one test's `qa.env`, mirroring
    /// `QAClockTests`' per-test isolation so tests cannot see one another's
    /// files. Nothing under the repository is ever touched.
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QAEnvironmentFileTests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test("Parses KEY=value lines, comments and blanks")
    func parsesKeyValueLinesCommentsAndBlanks() throws {
        let contents = """
            # qa.env — comments and blank lines are ignored.
            HEVY_WEBHOOK_SECRET=Bearer abc def

            READ_API_KEY=read-key-123
            # trailing comment
            """

        let values = try QAEnvironmentFile.parse(contents)

        #expect(values == [
            "HEVY_WEBHOOK_SECRET": "Bearer abc def",
            "READ_API_KEY": "read-key-123"
        ])
        // The space inside the webhook secret must survive untouched — this
        // is the entire reason the value is taken verbatim rather than
        // tokenised or trimmed.
        #expect(values["HEVY_WEBHOOK_SECRET"] == "Bearer abc def")
    }

    @Test("The real environment takes precedence")
    func realEnvironmentTakesPrecedence() {
        let fileValues = [
            "PORT": "9000",
            "APP_WRITE_API_KEY": "from-file",
            // A blank value in the real environment still counts as "set":
            // it must not be replaced by whatever the file has for the same
            // key, because presence — not truthiness — is what "already
            // set" means.
            "QA_DATA_DIR": "should-never-appear"
        ]
        let environment = [
            "PORT": "8443",
            "QA_DATA_DIR": ""
        ]

        let merged = QAEnvironmentFile.merge(fileValues: fileValues, into: environment)

        #expect(merged == [
            "PORT": "8443",
            "APP_WRITE_API_KEY": "from-file",
            "QA_DATA_DIR": ""
        ])
    }

    @Test("An absent file leaves the environment unchanged")
    func absentFileLeavesEnvironmentUnchanged() throws {
        let missingFile = temporaryDirectory().appendingPathComponent("qa.env")
        let environment = ["PORT": "8443", "READ_API_KEY": "read-key-123"]

        let result = try QAEnvironmentFile.load(from: missingFile, into: environment)

        #expect(result == environment)
    }

    @Test("A line without = is malformed")
    func lineWithoutEqualsIsMalformed() {
        let contents = """
            HEVY_WEBHOOK_SECRET=Bearer abc def
            READ_API_KEY=read-key-123
            this line has no equals sign
            APP_WRITE_API_KEY=write-key-456
            """

        let error = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse(contents)
        }

        #expect(error == .malformedLine(number: 3, text: "this line has no equals sign"))
    }

    @Test("A lower-case key is invalid")
    func lowerCaseKeyIsInvalid() {
        let contents = """
            HEVY_WEBHOOK_SECRET=Bearer abc def
            readApiKey=read-key-123
            """

        let error = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse(contents)
        }

        #expect(error == .invalidKey(number: 2, key: "readApiKey"))
    }

    @Test("render and parse round-trip with sorted keys")
    func renderAndParseRoundTripWithSortedKeys() throws {
        let values = [
            "READ_API_KEY": "read-key-123",
            "APP_WRITE_API_KEY": "write-key-456",
            "HEVY_WEBHOOK_SECRET": "Bearer abc def"
        ]

        let rendered = try QAEnvironmentFile.render(values)

        // Keys sorted lexicographically, one per line, trailing newline.
        #expect(rendered == """
            APP_WRITE_API_KEY=write-key-456
            HEVY_WEBHOOK_SECRET=Bearer abc def
            READ_API_KEY=read-key-123

            """)

        let roundTripped = try QAEnvironmentFile.parse(rendered)
        #expect(roundTripped == values)
    }

    @Test("An empty environment renders to an empty string")
    func emptyEnvironmentRendersToEmptyString() throws {
        #expect(try QAEnvironmentFile.render([:]) == "")
        #expect(try QAEnvironmentFile.parse("") == [:])
    }

    @Test("A present file is parsed and merged beneath the environment")
    func presentFileIsParsedAndMergedBeneathEnvironment() throws {
        let directory = temporaryDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("qa.env")
        try "PORT=9000\nREAD_API_KEY=read-key-123\n".write(to: file, atomically: true, encoding: .utf8)

        let result = try QAEnvironmentFile.load(from: file, into: ["PORT": "8443"])

        #expect(result == [
            "PORT": "8443",
            "READ_API_KEY": "read-key-123"
        ])
    }

    // MARK: - Fix round 2: an allowlist, not a shape rule, decides what's named

    /// A battery of realistic credential shapes, chosen to defeat round 1's
    /// shape-based approach — a character-class-plus-length gate — which
    /// round 2 replaced with an allowlist (the opposite of a shape rule: a
    /// candidate is named only when it matches one of a handful of fixed
    /// strings, never merely because of what it looks like). The battery: a
    /// 32-character *padded standard* base64 secret (containing `/`, so it
    /// also would have failed round 1's charset-only gate), a 32-character
    /// *padded base64url* secret (containing `_`, which is *inside* round
    /// 1's allowed character class — this is the shape that leaked at an
    /// 82.7% rate against round 1's fix), a short secret with `==` padding
    /// (round 1's gate only rejected *long* candidates, so anything under
    /// its ceiling leaked unconditionally), and a `Bearer …=…`-style value
    /// (the space keeps it out of any character class, but is included here
    /// so the battery also re-covers what round 1 already handled). None of
    /// these strings can normalise (case-folded, separators erased) to any
    /// of `knownVariableNames`.
    private static let credentialBattery: [String] = [
        "Sr7dI7iba8ai7C6x/76o2ZZ5JUeGUA==",
        "Sr7dI7iba8ai7C6x_76o2ZZ5JUeGUA==",
        "shortsecret1234567==",
        "Bearer abc123=SIGNATURE-xyz"
    ]

    /// The text `parse` would actually extract as `key` from a line whose
    /// entire content is `secret`: everything before the first `=`, or the
    /// whole string if it has none. This — not necessarily `secret`
    /// verbatim — is the fragment a shape-based gate could leak, since
    /// `parse` always splits off the `=` and everything after it before
    /// `key` is ever formed.
    ///
    /// (This is precisely where round 1's own direct-construction test went
    /// wrong, though not for the reason an earlier version of this comment
    /// claimed: that test's sentinel,
    /// `dGhpcyBpcyB0aGUgcmVhbCBRQSB3ZWJob29rIHNlY3JldA`, contains no `=` at
    /// all, so it was never rejected on padding characters — it was
    /// rejected on *length* alone, 46 characters against round 1's
    /// 31-character ceiling. The actual gap the sentinel missed is the one
    /// this fragment-based helper closes: a *shorter* secret, or the
    /// padding-stripped prefix of a padded one, both stay under that
    /// ceiling and still leak. Verify a claim about why something failed
    /// the same way you verify code — this comment was wrong twice before
    /// being corrected here.)
    private static func keyFragment(splitFrom secret: String) -> String {
        if let firstEquals = secret.firstIndex(of: "=") {
            return String(secret[..<firstEquals])
        }
        return secret
    }

    @Test("No representation of a parse error contains any credential's leaked fragment")
    func noRepresentationOfAParseErrorContainsAnyCredentialsLeakedFragment() {
        for secret in Self.credentialBattery {
            let fragment = Self.keyFragment(splitFrom: secret)

            let malformed = QAEnvironmentFile.FileError.malformedLine(number: 1, text: secret)
            // `invalidKey.key` is built from `fragment`, not `secret` —
            // matching what real `parse` would actually hand this case.
            let invalidKey = QAEnvironmentFile.FileError.invalidKey(number: 1, key: fragment)

            for error in [malformed, invalidKey] {
                // Four independent ways a caller could turn the error into
                // text.
                #expect(!String(describing: error).contains(fragment))
                #expect(!String(reflecting: error).contains(fragment))
                #expect(!"\(error)".contains(fragment))
                #expect(!error.localizedDescription.contains(fragment))
            }
        }
    }

    @Test("A pasted credential that reaches invalidKey via parse is not named")
    func pastedCredentialReachingInvalidKeyViaParseIsNotNamed() throws {
        for secret in Self.credentialBattery {
            // Every battery member either has no early "=" (so it would
            // reach `malformedLine`, already covered above) or does contain
            // one; skip building a parse fixture for members that would not
            // exercise `invalidKey` specifically.
            guard secret.contains("=") else { continue }
            let contents = "\(secret)\nREAD_API_KEY=read-key-123"
            let fragment = Self.keyFragment(splitFrom: secret)

            let error = #expect(throws: QAEnvironmentFile.FileError.self) {
                try QAEnvironmentFile.parse(contents)
            }
            // Pins the actual associated value real `parse` produces, not
            // just "some error was thrown" — and checks the description
            // against that same fragment, not the original padded secret.
            #expect(error == .invalidKey(number: 1, key: fragment))
            #expect(error?.description.contains(fragment) == false)
        }
    }

    @Test("Realistic key typos normalise to their canonical name and are named by it")
    func realisticKeyTyposNormaliseToCanonicalName() {
        let camelCase = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse("readApiKey=read-key-123")
        }
        #expect(camelCase == .invalidKey(number: 1, key: "readApiKey"))
        #expect(camelCase?.description.contains("READ_API_KEY") == true)

        let hyphenated = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse("READ-API-KEY=read-key-123")
        }
        #expect(hyphenated?.description.contains("READ_API_KEY") == true)

        let lowerWithUnderscores = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse("read_api_key=read-key-123")
        }
        #expect(lowerWithUnderscores?.description.contains("READ_API_KEY") == true)

        // A space before "=" makes the raw key "READ_API_KEY " (trailing
        // space) — still invalid (keyPattern has no room for whitespace),
        // but the description should still name the canonical spelling
        // rather than falling back to the generic message.
        let trailingSpace = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse("READ_API_KEY =read-key-123")
        }
        #expect(trailingSpace == .invalidKey(number: 1, key: "READ_API_KEY "))
        #expect(trailingSpace?.description.contains("READ_API_KEY") == true)
    }

    @Test("An unrecognised key names no value and lists the recognised names instead")
    func unrecognisedKeyListsKnownVariableNames() {
        // Lower-case with hyphens, so it fails `keyPattern` and reaches
        // `invalidKey` (an upper-snake-case unknown name like
        // `TOTALLY_UNKNOWN_THING` would pass `keyPattern` and simply be
        // stored as an ordinary, if unrecognised, entry — not what this
        // test means to exercise).
        let error = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse("totally-unknown-thing=value")
        }

        let description = error?.description ?? ""
        #expect(!description.contains("totally-unknown-thing"))
        #expect(!description.contains("TOTALLY_UNKNOWN_THING"))
        for name in QAEnvironmentFile.knownVariableNames {
            #expect(description.contains(name))
        }
    }

    private static let guide = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadQATests
        .deletingLastPathComponent()   // tests
        .deletingLastPathComponent()   // game
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("docs/operations/qa-rig.md")

    private static var guideExists: Bool {
        FileManager.default.fileExists(atPath: guide.path)
    }

    /// Whoever adds a line to `qa.env` by hand looks its name up in the guide.
    /// Two keys once joined `knownVariableNames` without joining the guide.
    @Test(
        "The guide explains every name the key file knows",
        .enabled(if: guideExists, "The Dockerfile's test stage has no docs")
    )
    func guideExplainsEveryKnownName() throws {
        let guide = try String(contentsOf: Self.guide, encoding: .utf8)
        let list = try #require(guide.components(separatedBy: "\n\n").first {
            $0.hasPrefix("`QAEnvironmentFile.knownVariableNames`")
        })

        let missingFromTable = QAEnvironmentFile.knownVariableNames.filter { !guide.contains("\n| `\($0)` |") }
        let missingFromList = QAEnvironmentFile.knownVariableNames.filter { !list.contains("`\($0)`") }
        #expect(missingFromTable.isEmpty)
        #expect(missingFromList.isEmpty)
    }

    // MARK: - Fix round 1: CRLF must not corrupt values or misreport lines

    @Test("A CRLF line ending does not leak into the value")
    func crlfLineEndingDoesNotLeakIntoValue() throws {
        let values = try QAEnvironmentFile.parse("READ_API_KEY=read-key-123\r\n")

        #expect(values == ["READ_API_KEY": "read-key-123"])
        #expect(values["READ_API_KEY"]?.hasSuffix("\r") == false)
    }

    @Test("A CRLF-only blank line is blank, not malformed")
    func crlfOnlyBlankLineIsBlank() throws {
        let values = try QAEnvironmentFile.parse("PORT=8443\r\n\r\nREAD_API_KEY=read-key-123\r\n")

        #expect(values == ["PORT": "8443", "READ_API_KEY": "read-key-123"])
    }

    // MARK: - Fix round 1: render must refuse input it cannot round-trip

    @Test("render refuses a key that parse would reject")
    func renderRefusesInvalidKey() {
        let error = #expect(throws: QAEnvironmentFile.RenderError.self) {
            try QAEnvironmentFile.render(["not-a-valid-key": "value"])
        }
        #expect(error == .invalidKey(key: "not-a-valid-key"))
    }

    @Test("render refuses a value containing a newline")
    func renderRefusesNewlineInValue() {
        // Without this guard, this exact input would round-trip through
        // `parse` as *two* entries — synthesising an `APP_WRITE_API_KEY`
        // that was never in the input.
        let error = #expect(throws: QAEnvironmentFile.RenderError.self) {
            try QAEnvironmentFile.render(["READ_API_KEY": "a\nAPP_WRITE_API_KEY=attacker-controlled"])
        }
        #expect(error == .valueContainsLineBreak(key: "READ_API_KEY"))
    }

    @Test("render refuses a value ending in a carriage return")
    func renderRefusesCarriageReturnInValue() throws {
        // Without this guard, `render(["A_KEY": "secret\r"])` would render
        // to "A_KEY=secret\r\n", which `parse` reads back as `"secret"` —
        // the trailing "\r" silently dropped as if it were a CRLF line
        // ending, so `parse(try render(x)) == x` would not hold.
        let error = #expect(throws: QAEnvironmentFile.RenderError.self) {
            try QAEnvironmentFile.render(["A_KEY": "secret\r"])
        }
        #expect(error == .valueContainsLineBreak(key: "A_KEY"))
    }

    // MARK: - Fix round 3: CRLF as one grapheme cluster must not bypass the guard

    @Test("render refuses a value containing CRLF, which Character-based contains cannot see")
    func renderRefusesCRLFEvenThoughItIsOneGraphemeCluster() {
        // The trap fix round 3 found: in Swift, "\r\n" is a single
        // `Character` (grapheme cluster), so a `Character`-based `contains`
        // is blind to it.
        //
        // This test used to assert that blindness directly, with
        // `#expect("a\r\nb".contains("\n") == false)` and friends. Those
        // assertions were true on Darwin and false on Linux, where
        // `components(separatedBy:)` does not split inside the cluster —
        // which is precisely why neither `render`'s guard nor `parse`'s
        // splitting may be expressed in terms of `Character` at all. Both
        // work on unicode scalars, so what is asserted here is the
        // behaviour they guarantee rather than the platform quirk beneath
        // it.

        // Without the scalar-level check in `render`, this exact value
        // would render, then round-trip through `parse` as two entries —
        // synthesising a `B_KEY` that was never in the input, the same
        // injection `renderRefusesNewlineInValue` exists to prevent.
        let error = #expect(throws: QAEnvironmentFile.RenderError.self) {
            try QAEnvironmentFile.render(["A_KEY": "a\r\nB_KEY=hijacked"])
        }
        #expect(error == .valueContainsLineBreak(key: "A_KEY"))
    }

    @Test("write refuses a CRLF injection rather than writing a file that parses to extra entries")
    func writeRefusesCRLFInjection() throws {
        let file = temporaryDirectory().appendingPathComponent("qa.env")

        // The coordinator's own end-to-end repro: a webhook secret with an
        // embedded CRLF that would otherwise smuggle in an
        // APP_WRITE_API_KEY never supplied by the caller.
        #expect(throws: QAEnvironmentFile.RenderError.self) {
            try QAEnvironmentFile.write(
                ["HEVY_WEBHOOK_SECRET": "Bearer topsecret\r\nAPP_WRITE_API_KEY=attacker"],
                to: file
            )
        }
        // render throws before write ever touches the file, so nothing —
        // correct or corrupted — is left on disk.
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    // MARK: - Fix round 1: write locks the file down to owner-only

    @Test("write renders values to the file and locks its permissions to owner-only")
    func writeLocksPermissionsToOwnerOnly() throws {
        let file = temporaryDirectory().appendingPathComponent("qa.env")

        try QAEnvironmentFile.write(["READ_API_KEY": "read-key-123"], to: file)

        let contents = try String(contentsOf: file, encoding: .utf8)
        #expect(contents == "READ_API_KEY=read-key-123\n")

        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let permissions = try #require(attributes[.posixPermissions] as? NSNumber)
        #expect(permissions.uint16Value & 0o777 == 0o600)
    }

    @Test("write re-applies owner-only permissions on every call, not only at creation")
    func writeReappliesPermissionsOnEveryCall() throws {
        let file = temporaryDirectory().appendingPathComponent("qa.env")

        try QAEnvironmentFile.write(["READ_API_KEY": "read-key-123"], to: file)
        // Loosen the permissions a naive "chmod once at creation"
        // implementation would never notice or correct, since `.atomic`
        // writes replace the file's inode on every call.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o644],
            ofItemAtPath: file.path
        )

        try QAEnvironmentFile.write(["READ_API_KEY": "read-key-456"], to: file)

        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let permissions = try #require(attributes[.posixPermissions] as? NSNumber)
        #expect(permissions.uint16Value & 0o777 == 0o600)
        let contents = try String(contentsOf: file, encoding: .utf8)
        #expect(contents == "READ_API_KEY=read-key-456\n")
    }
}
