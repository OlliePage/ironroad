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

    // MARK: - Fix round 1: a pasted credential must never be echoed

    /// The exact shape of the leak fix round 1 found: a base64-encoded
    /// secret's only `=` is its trailing padding, so splitting a bare,
    /// prefix-less credential on the first `=` hands almost the whole
    /// secret to `invalidKey` as `key`. 46 characters — comfortably past
    /// the 31-character echoable ceiling, and past the 32-character floor
    /// every credential this codebase validates must clear.
    private static let leakedSecretFragment = "dGhpcyBpcyB0aGUgcmVhbCBRQSB3ZWJob29rIHNlY3JldA"

    @Test("A credential-shaped invalid key is not named in the description")
    func credentialShapedInvalidKeyIsNotNamedInDescription() {
        let contents = "\(Self.leakedSecretFragment)==\nREAD_API_KEY=read-key-123"

        let error = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse(contents)
        }

        // The fragment is still on the error for a caller that explicitly
        // wants it — this asserts the case's associated value, not its
        // printed form.
        #expect(error == .invalidKey(number: 1, key: Self.leakedSecretFragment))
        #expect(error?.description.contains(Self.leakedSecretFragment) == false)
    }

    @Test("No representation of a parse error contains the offending value")
    func noRepresentationOfAParseErrorContainsTheOffendingValue() {
        let malformed = QAEnvironmentFile.FileError.malformedLine(
            number: 1,
            text: Self.leakedSecretFragment
        )
        let invalidKey = QAEnvironmentFile.FileError.invalidKey(
            number: 1,
            key: Self.leakedSecretFragment
        )

        for error in [malformed, invalidKey] {
            // Four independent ways a caller could turn the error into
            // text — matching exactly what the fix round 1 review verified
            // by hand for `malformedLine` and found broken for `invalidKey`.
            #expect(!String(describing: error).contains(Self.leakedSecretFragment))
            #expect(!String(reflecting: error).contains(Self.leakedSecretFragment))
            #expect(!"\(error)".contains(Self.leakedSecretFragment))
            #expect(!error.localizedDescription.contains(Self.leakedSecretFragment))
        }
    }

    @Test("Realistic key typos are still named, not suppressed")
    func realisticKeyTyposAreStillNamed() {
        let camelCase = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse("readApiKey=read-key-123")
        }
        #expect(camelCase?.description.contains("readApiKey") == true)

        let hyphenated = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse("READ-API-KEY=read-key-123")
        }
        #expect(hyphenated?.description.contains("READ-API-KEY") == true)

        // A space before "=" makes the raw key "READ_API_KEY " (trailing
        // space) — still invalid, but the description should still surface
        // the trimmed name rather than falling back to the generic message.
        let trailingSpace = #expect(throws: QAEnvironmentFile.FileError.self) {
            try QAEnvironmentFile.parse("READ_API_KEY =read-key-123")
        }
        #expect(trailingSpace == .invalidKey(number: 1, key: "READ_API_KEY "))
        #expect(trailingSpace?.description.contains("READ_API_KEY") == true)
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
        #expect(error == .valueContainsNewline(key: "READ_API_KEY"))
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
