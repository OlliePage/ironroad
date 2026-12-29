import Foundation
import IronroadCore

enum BodyMassClientError: Error, LocalizedError, Equatable {
    case readNotConfigured, writeNotConfigured, invalidConfiguration, invalidInput
    /// The server answered: this player has never recorded a weight.
    case neverGiven
    case unauthorised, unavailable, conflict, rejected, malformedResponse, transport, payloadTooLarge

    var errorDescription: String? {
        switch self {
        case .readNotConfigured: "Connect Ironroad in Settings to read your recorded weight."
        case .writeNotConfigured: ConnectionCopy.needsFullAccess(to: "record your weight")
        case .invalidConfiguration: "Check the saved server connection in Settings."
        case .invalidInput: "Enter a weight from 40 to 250 kg and a valid measurement date."
        case .neverGiven: "No weight has been recorded yet."
        case .unauthorised: "The server rejected this connection. Check the saved keys in Settings."
        case .unavailable: "Recorded weight is unavailable. Try again later."
        case .conflict: "This reading ID is already used by a different measurement."
        case .rejected: "The server could not accept this reading. Check the measurement and try again."
        case .malformedResponse: "The server's reply could not confirm your recorded weight."
        case .transport: "Couldn't reach the server. Your pending reading can be retried."
        case .payloadTooLarge: "The weight request or response was too large."
        }
    }
}

struct PreparedBodyMassReading: Equatable, Sendable {
    let body: Data
    let request: BodyMassReadingRequest

    static func prepare(kilograms: Double, measuredAt: Date, readingID: String,
                        now: Date, source: BodyMassSource = .manual) throws -> Self {
        let request = BodyMassReadingRequest(readingID: readingID, kilograms: kilograms,
                                             measuredAt: measuredAt, source: source)
        do {
            try BodyMassReadings.validate(request, now: now)
            return try restore(body: APIJSONCoding.encode(request))
        } catch { throw BodyMassClientError.invalidInput }
    }

    static func restore(body: Data) throws -> Self {
        guard body.count <= BodyMass.maximumBodyBytes,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              Set(object.keys) == ["readingID", "kilograms", "measuredAt", "source"],
              let request = try? APIJSONCoding.decode(BodyMassReadingRequest.self, from: body),
              request.source == .manual || request.source == .healthKit,
              BodyMass.validate(kilograms: request.kilograms),
              BodyMass.isRepresentable(request.measuredAt),
              request.readingID.range(of: BodyMassReadings.readingIDPattern, options: .regularExpression) != nil else {
            throw BodyMassClientError.invalidInput
        }
        return .init(body: body, request: request)
    }
}

protocol BodyMassAPI: Sendable {
    func state() async throws -> BodyMassStatePayload
    func record(_ reading: PreparedBodyMassReading) async throws -> BodyMassReceiptPayload
}

struct BodyMassClient: BodyMassAPI, Sendable {
    let baseURL: URL
    let readKey: String
    let appWriteKey: String?
    let transport: WorkoutOutcomeHTTPTransport

    init(baseURL: URL, readKey: String, appWriteKey: String? = nil,
         transport: WorkoutOutcomeHTTPTransport = .init()) {
        self.baseURL = baseURL
        self.readKey = readKey
        self.appWriteKey = appWriteKey
        self.transport = transport
    }

    func state() async throws -> BodyMassStatePayload {
        let data = try await response(for: request(key: readKey, write: false))
        do {
            try BodyMassPayloadValidation.stateJSON(data)
            let value = try APIJSONCoding.decode(BodyMassStatePayload.self, from: data)
            try BodyMassPayloadValidation.state(value)
            return value
        } catch { throw BodyMassClientError.malformedResponse }
    }

    func record(_ reading: PreparedBodyMassReading) async throws -> BodyMassReceiptPayload {
        // Revalidate caller-created values; persisted intent retries supply the
        // exact original bytes, never a freshly encoded measurement date/ID.
        guard try PreparedBodyMassReading.restore(body: reading.body) == reading else {
            throw BodyMassClientError.invalidInput
        }
        var request = try request(key: appWriteKey, write: true)
        request.httpBody = reading.body
        let data = try await response(for: request)
        do {
            try BodyMassPayloadValidation.receiptJSON(data)
            let value = try APIJSONCoding.decode(BodyMassReceiptPayload.self, from: data)
            try BodyMassPayloadValidation.receipt(value, matches: reading)
            return value
        } catch { throw BodyMassClientError.malformedResponse }
    }

    private func request(key: String?, write: Bool) throws -> URLRequest {
        guard let key, !key.isEmpty, key == key.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw write ? BodyMassClientError.writeNotConfigured : .readNotConfigured
        }
        guard baseURL.scheme?.lowercased() == "https", baseURL.host?.isEmpty == false,
              baseURL.user == nil, baseURL.password == nil, baseURL.query == nil,
              baseURL.fragment == nil else { throw BodyMassClientError.invalidConfiguration }
        var request = URLRequest(url: baseURL.appendingPathComponent("body-mass"))
        request.httpMethod = write ? "POST" : "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if write { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return request
    }

    private func response(for request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do { (data, response) = try await transport.data(for: request) }
        catch { throw BodyMassClientError.transport }
        guard data.count <= 32 * 1_024 else { throw BodyMassClientError.payloadTooLarge }
        guard let http = response as? HTTPURLResponse, let url = http.url,
              url.scheme?.lowercased() == "https", url.host?.lowercased() == baseURL.host?.lowercased(),
              (url.port ?? 443) == (baseURL.port ?? 443) else { throw BodyMassClientError.malformedResponse }
        switch http.statusCode {
        case 200: return data
        case 400: throw BodyMassClientError.rejected
        case 401, 403: throw BodyMassClientError.unauthorised
        case 404 where request.httpMethod == "GET": throw BodyMassClientError.neverGiven
        case 409: throw BodyMassClientError.conflict
        case 413: throw BodyMassClientError.payloadTooLarge
        default: throw BodyMassClientError.unavailable
        }
    }
}

enum BodyMassPayloadValidation {
    static func state(_ value: BodyMassStatePayload) throws {
        guard value.schemaVersion == 1, BodyMass.isRepresentable(value.asOf),
              value.averageKilograms.isFinite, value.averageKilograms > 0,
              value.windowDays == BodyMass.windowDays else { throw BodyMassClientError.malformedResponse }
        switch value.source {
        case .configured:
            // Existing configured fallback accepts any finite positive value;
            // the manual input range is narrower and must not alter this API.
            guard value.latest == nil else { throw BodyMassClientError.malformedResponse }
        case .measured:
            guard BodyMass.validate(kilograms: value.averageKilograms), let latest = value.latest,
                  BodyMass.validate(kilograms: latest.kilograms),
                  BodyMass.isRepresentable(latest.measuredAt), latest.measuredAt <= value.asOf,
                  latest.readingID.range(of: BodyMassReadings.readingIDPattern, options: .regularExpression) != nil else {
                throw BodyMassClientError.malformedResponse
            }
        }
    }

    static func receipt(_ value: BodyMassReceiptPayload, matches reading: PreparedBodyMassReading) throws {
        let request = reading.request
        guard value.schemaVersion == 1, value.readingID == request.readingID,
              value.kilograms == request.kilograms, value.measuredAt == request.measuredAt,
              value.source == request.source, value.projectionRunID > 0,
              !value.duplicate || !value.replayed else { throw BodyMassClientError.malformedResponse }
        try state(value.state)
    }

    static func stateJSON(_ data: Data) throws {
        try validateStateObject(object(data))
    }

    static func receiptJSON(_ data: Data) throws {
        let value = try object(data)
        try exactKeys(value, ["schemaVersion", "readingID", "kilograms", "measuredAt", "source",
                              "duplicate", "replayed", "projectionRunID", "state"])
        guard let state = value["state"] as? [String: Any] else { throw BodyMassClientError.malformedResponse }
        try validateStateObject(state)
    }

    private static func validateStateObject(_ value: [String: Any]) throws {
        try exactKeys(value, ["schemaVersion", "asOf", "averageKilograms", "latest", "windowDays", "source"])
        if let latest = value["latest"] as? [String: Any] {
            try exactKeys(latest, ["readingID", "kilograms", "measuredAt", "source"])
        } else if !(value["latest"] is NSNull) { throw BodyMassClientError.malformedResponse }
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BodyMassClientError.malformedResponse
        }
        return value
    }

    private static func exactKeys(_ value: [String: Any], _ keys: Set<String>) throws {
        guard Set(value.keys) == keys else { throw BodyMassClientError.malformedResponse }
    }
}

extension ReadSnapshotCache where Value == BodyMassStatePayload {
    static func bodyMass(rootURL: URL? = nil) -> Self {
        .init(kind: "body-mass", rootURL: rootURL, validate: BodyMassPayloadValidation.state)
    }
}
