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

        let rendered = QAEnvironmentFile.render(values)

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
        #expect(QAEnvironmentFile.render([:]) == "")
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
}
