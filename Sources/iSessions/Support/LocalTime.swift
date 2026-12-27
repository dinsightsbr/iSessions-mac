import Foundation

/// Everything the UI shows is in the time zone of this Mac, and in pt-BR like the rest of the text.
enum LocalTime {
    /// Follows the system, also when it changes while the app runs. Only the tests set another one.
    static var timeZone = TimeZone.autoupdatingCurrent
    static let locale = Locale(identifier: "pt_BR")

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        return calendar
    }

    private static let formatters = NSCache<NSString, DateFormatter>()

    /// One formatter per format and zone, so that a change of zone never meets an old formatter.
    private static func string(_ date: Date, _ format: String) -> String {
        let identifier = timeZone.identifier
        let key = "\(identifier)|\(format)" as NSString
        if let formatter = formatters.object(forKey: key) { return formatter.string(from: date) }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(identifier: identifier) ?? timeZone
        formatter.dateFormat = format
        formatters.setObject(formatter, forKey: key)
        return formatter.string(from: date)
    }

    /// "14:30"
    static func time(_ date: Date) -> String {
        string(date, "HH:mm")
    }

    /// "seg" (without the abbreviation dot)
    static func weekday(_ date: Date) -> String {
        string(date, "EEE").replacingOccurrences(of: ".", with: "")
    }

    /// "14/10"
    static func dayMonth(_ date: Date) -> String {
        string(date, "dd/MM")
    }

    /// "hoje 14:30", "amanhã 09:00", "qui 20:00", "19/09 09:00"
    static func dayTime(_ date: Date, now: Date = Date()) -> String {
        let calendar = Self.calendar
        if calendar.isDate(date, inSameDayAs: now) {
            return "hoje " + time(date)
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "amanhã " + time(date)
        }
        if abs(date.timeIntervalSince(now)) < 6 * 86_400 {
            return string(date, "EEE HH:mm").replacingOccurrences(of: ".", with: "")
        }
        return string(date, "dd/MM HH:mm")
    }

    /// "em 2h 13min", "em 3d 4h", "em 5min", "agora"
    static func countdown(to date: Date, from now: Date = Date()) -> String {
        let seconds = Int(date.timeIntervalSince(now).rounded())
        if seconds <= 0 { return "agora" }
        return "em " + duration(TimeInterval(seconds))
    }

    /// For the menu bar: "2h13", "4h05", "47min" (never "0min").
    static func shortCountdown(to date: Date, from now: Date = Date()) -> String {
        let minutes = max(1, Int(date.timeIntervalSince(now)) / 60)
        if minutes < 60 { return "\(minutes)min" }
        return "\(minutes / 60)h" + String(format: "%02d", minutes % 60)
    }

    /// "2h 13min", "3d 4h", "5min"
    static func duration(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded()))
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3600
        let minutes = (seconds % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)min" }
        return "\(max(minutes, 1))min"
    }

    /// For tight columns: "16:40" today, "sáb 10:00" within the week, "19/10 10:00" later.
    static func compactDayTime(_ date: Date, now: Date = Date()) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return time(date)
        }
        if abs(date.timeIntervalSince(now)) < 6 * 86_400 {
            return string(date, "EEE HH:mm").replacingOccurrences(of: ".", with: "")
        }
        return string(date, "dd/MM HH:mm")
    }

    /// "agora mesmo", "há 2 min", "há 1 h 5 min", "há 2 d"
    static func ago(_ date: Date, now: Date = Date()) -> String {
        let seconds = Int(now.timeIntervalSince(date).rounded())
        if seconds < 45 { return "agora mesmo" }
        let minutes = seconds / 60
        if minutes < 60 { return "há \(minutes) min" }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest == 0 ? "há \(hours) h" : "há \(hours) h \(rest) min"
        }
        return "há \(hours / 24) d"
    }
}
