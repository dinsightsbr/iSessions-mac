import Foundation

/// Lenient ISO-8601 parsing. Anthropic returns both `2026-01-01T05:00:00Z` and
/// `2026-01-01T04:59:59.900000+00:00` (six fractional digits), so we normalise before parsing.
enum ISO8601 {
    private static let withFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func parse(_ raw: Any?) -> Date? {
        if let number = raw as? NSNumber {
            let value = number.doubleValue
            guard value > 0 else { return nil }
            return Date(timeIntervalSince1970: value > 1_000_000_000_000 ? value / 1000 : value)
        }
        guard let string = raw as? String else { return nil }
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // Normalise fractional seconds to exactly three digits.
        if let tIndex = text.firstIndex(of: "T"),
           let dot = text[tIndex...].firstIndex(of: ".") {
            var end = text.index(after: dot)
            while end < text.endIndex, text[end].isNumber {
                end = text.index(after: end)
            }
            let digits = String(text[text.index(after: dot)..<end])
            let kept = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
            text.replaceSubrange(dot..<end, with: "." + kept)
        }

        if let date = withFraction.date(from: text) { return date }
        if let date = plain.date(from: text) { return date }
        if let value = Double(text), value > 0 {
            return Date(timeIntervalSince1970: value > 1_000_000_000_000 ? value / 1000 : value)
        }
        return nil
    }

    static func string(_ date: Date) -> String {
        plain.string(from: date)
    }
}
