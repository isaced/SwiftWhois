//
//  WhoisDateParser.swift
//
//  A Whois record has no schema, so the same fact arrives as "2028-09-14T04:00:00Z",
//  "2024-05-04 18:59:17" or "14-Feb-2027" depending on the registry.
//

import Foundation

public enum WhoisDateParser {
    /// A value that carries no clock is read at the start of that day in UTC, so a countdown
    /// cannot move with the traveler.
    static let zone = TimeZone(identifier: "UTC")!

    /// Tried most explicit first, and every one of them has to account for the whole value: a
    /// format that reads only the date half of a date and a time would silently drop the time.
    static let formats = [
        "yyyy-MM-dd'T'HH:mm:ss",
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd HH:mm:ss zzz",
        "dd-MMM-yyyy HH:mm:ss",
        "dd-MMM-yyyy",
        "yyyy-MM-dd",
        "yyyy.MM.dd HH:mm:ss",
        "yyyy.MM.dd",
    ]

    /// The instant a field names, or nothing when it names none.
    public static func date(from value: String?) -> Date? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let date = internetDateTime(raw) { return date }

        for format in formats {
            let formatter = makeFormatter(format)
            guard let date = formatter.date(from: raw) else { continue }
            if formatter.string(from: date).lowercased() == raw.lowercased() { return date }
        }
        return nil
    }

    /// The ISO 8601 forms that carry their own offset, which is the one shape where guessing UTC
    /// would be wrong.
    private static func internetDateTime(_ raw: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: raw) { return date }

        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }

    private static func makeFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.isLenient = false
        formatter.dateFormat = format
        return formatter
    }
}
