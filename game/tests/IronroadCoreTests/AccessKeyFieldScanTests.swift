import Foundation
import Testing

/// Audit F11: the three access keys were `SecureField`s with the password content
/// type, so iOS covered them with its "Use Strong Password?" sheet. Ironroad has no
/// passwords, only keys and a setup code that are pasted in, so no field in the apps
/// may be a password field or invite iOS to fill one. The UI test
/// `testDeveloperKeyFieldDoesNotOfferAStrongPassword` taps one of the keys; this scan
/// covers every field.
@Suite("Access key field scan")
struct AccessKeyFieldScanTests {
    /// A secure field, or any content type but none and a web address.
    private static let passwordField = try! NSRegularExpression(
        pattern: #"\bSecureField\b|\bisSecureTextEntry\b|\btextContentType\((?!\.none\)|\.URL\))"#)

    /// 1-based lines whose code, not a comment or a string, makes a password field.
    static func passwordFieldLines(in source: String) -> [Int] {
        SwiftLiteralMask.maskedLines(source).enumerated().compactMap { index, line in
            let whole = NSRange(line.startIndex..., in: line)
            return passwordField.firstMatch(in: line, range: whole) == nil ? nil : index + 1
        }
    }

    @Test("no field in the apps is a password field")
    func noPasswordFields() throws {
        var offenders: [String] = []
        for file in try SwiftLiteralMask.swiftFiles(under: "app/sources") {
            offenders += Self.passwordFieldLines(in: file.source).map { "\(file.path):\($0)" }
        }
        #expect(offenders.isEmpty, "iOS would offer a password here: \(offenders.joined(separator: ", "))")
    }

    @Test("the setup code and the three access keys are typed into plain text fields",
          arguments: ["$setupCode", "$readKey", "$appWriteKey", "$notificationWriteKey"])
    func keyFieldsArePlainText(binding: String) throws {
        let settings = try SwiftLiteralMask.source("app/sources/iOS/SettingsScreen.swift")
        #expect(SwiftCallChain.calls(named: "TextField", in: settings)
            .contains { $0.arguments.hasSuffix("text: \(binding)") })
    }

    @Test("the scan flags the fields the audit photographed and spares a comment")
    func auditedFieldsAreFlagged() {
        #expect(Self.passwordFieldLines(in: """
            SecureField("Access key", text: $readKey)
                .textContentType(.password)
            """) == [1, 2])
        #expect(Self.passwordFieldLines(in: """
            // Was a SecureField with .textContentType(.password).
            TextField("Access key", text: $readKey)
                .textContentType(.none)
            """).isEmpty)
    }
}
