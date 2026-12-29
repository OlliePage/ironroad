// Mac-only operator transport. Secret inputs arrive on stdin, stay in memory,
// and never appear in command arguments or output. Not linked into either app.
import CryptoKit
import Foundation

struct UpdatePushInput: Decodable {
    let keyPath: String
    let keyID: String
    let teamID: String
    let token: String
    let environment: String
    let kind: String
    let topic: String
    let version: String
    let build: String
    let revision: String
    let notificationID: String
}

private func base64URL(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}

@main
struct SendUpdatePush {
    static func main() async {
        do {
            let input = try JSONDecoder().decode(UpdatePushInput.self, from: FileHandle.standardInput.readDataToEndOfFile())
            guard ["uk.co.ollie.ironroad", "uk.co.ollie.ironroad.watch"].contains(input.topic),
                  input.token.range(of: "^(?:[0-9a-f]{2}){1,256}$", options: .regularExpression) != nil,
                  ["sandbox", "production"].contains(input.environment),
                  ["installed", "available"].contains(input.kind),
                  input.keyID.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil,
                  input.teamID.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil,
                  input.version.range(of: "^[0-9]+(?:\\.[0-9]+){0,2}$", options: .regularExpression) != nil,
                  input.build.range(of: "^[0-9]+(?:\\.[0-9]+){0,2}$", options: .regularExpression) != nil,
                  input.revision.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil,
                  UUID(uuidString: input.notificationID) != nil else { throw Failure.invalidInput }
            let header = try JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": input.keyID])
            let claims = try JSONSerialization.data(withJSONObject: ["iss": input.teamID, "iat": Int(Date().timeIntervalSince1970)])
            let signingInput = base64URL(header) + "." + base64URL(claims)
            let key = try P256.Signing.PrivateKey(pemRepresentation: String(contentsOfFile: input.keyPath, encoding: .utf8))
            let signature = try key.signature(for: Data(signingInput.utf8))
            let jwt = signingInput + "." + base64URL(signature.rawRepresentation)
            let deviceName = input.topic.hasSuffix(".watch") ? "Apple Watch" : "iPhone"
            // "available" is sent when Apple makes the build available to internal testers;
            // TestFlight, not this tool, then installs it.
            let alert = input.kind == "available"
                ? ["title": "Ironroad update ready", "body": "Version \(input.version) (\(input.build)) is ready to install from TestFlight."]
                : ["title": "Ironroad updated", "body": "Version \(input.version) (\(input.build)) is installed on your \(deviceName)."]
            let payload: [String: Any] = [
                "aps": ["alert": alert,
                        "category": "IRONROAD_APP_UPDATE_V1", "thread-id": "ironroad-app-updates"],
                "app_update": ["version": input.version, "build": input.build, "revision": input.revision]
            ]
            // A token only works with the APNs environment its build was signed for:
            // direct Xcode installs register sandbox, TestFlight builds production.
            let host = input.environment == "production" ? "api.push.apple.com" : "api.sandbox.push.apple.com"
            var request = URLRequest(url: URL(string: "https://" + host + "/3/device/" + input.token)!)
            request.httpMethod = "POST"
            request.timeoutInterval = 30
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            for (name, value) in ["authorization": "bearer " + jwt, "apns-topic": input.topic,
                                  "apns-push-type": "alert", "apns-priority": "10", "apns-expiration": "0",
                                  "apns-id": input.notificationID, "apns-collapse-id": input.notificationID,
                                  "content-type": "application/json"] {
                request.setValue(value, forHTTPHeaderField: name)
            }
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw Failure.transport }
            // No raw provider response, URL, JWT, token or key is logged.
            let receipt: [String: Any] = ["accepted": response.statusCode == 200,
                                           "status": response.statusCode, "apnsID": input.notificationID]
            FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: receipt, options: .sortedKeys))
            if response.statusCode != 200 { exit(1) }
        } catch {
            FileHandle.standardError.write(Data("Update push could not be sent; check the configured key, registration and connection.\n".utf8))
            exit(1)
        }
    }

    enum Failure: Error { case invalidInput, transport }
}
