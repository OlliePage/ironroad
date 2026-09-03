import Foundation

/// The date and JSON policy used by notification/outcome schema v1.
///
/// Existing endpoints retain their current codecs. New outcome routes use this
/// explicitly so dates cannot silently fall back to Foundation's numeric form.
public enum APIJSONCoding {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            guard date.timeIntervalSince1970.isFinite else {
                throw EncodingError.invalidValue(
                    date,
                    .init(codingPath: encoder.codingPath, debugDescription: "Date must be finite.")
                )
            }
            var container = encoder.singleValueContainer()
            try container.encode(rfc3339Milliseconds(date))
        }
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = parseRFC3339(value) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Expected UTC RFC 3339 with whole seconds or exactly milliseconds."
                )
            }
            return date
        }
        return decoder
    }

    public static func encode<Value: Encodable>(_ value: Value) throws -> Data {
        try makeEncoder().encode(value)
    }

    public static func decode<Value: Decodable>(
        _ type: Value.Type,
        from data: Data
    ) throws -> Value {
        try makeDecoder().decode(type, from: data)
    }

    private static func rfc3339Milliseconds(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [
            .withInternetDateTime,
            .withDashSeparatorInDate,
            .withColonSeparatorInTime,
            .withTimeZone,
            .withFractionalSeconds
        ]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    private static func parseRFC3339(_ value: String) -> Date? {
        let isWholeSeconds = value.range(
            of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$"#,
            options: .regularExpression
        ) != nil
        let isMilliseconds = value.range(
            of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$"#,
            options: .regularExpression
        ) != nil
        guard isWholeSeconds || isMilliseconds else { return nil }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = isMilliseconds
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.date(from: value)
    }
}
