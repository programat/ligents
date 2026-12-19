import Foundation

enum DisplayFormatters {
    static func limitDuration(_ minutes: Double?, fallback: String) -> String {
        guard let minutes, minutes > 0, minutes < 1e9 else { return fallback }
        if minutes == 10080 { return "Week" }
        if minutes.truncatingRemainder(dividingBy: 1440) == 0 { return "\(Int(minutes / 1440))d" }
        if minutes.truncatingRemainder(dividingBy: 60) == 0 { return "\(Int(minutes / 60))h" }
        return "\(minutes.formatted())m"
    }

    static func menuReset(_ date: Date, now: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let parts = calendar.dateComponents([.day, .month, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        return String(format: "%02d.%02d ", parts.day ?? 0, parts.month ?? 0) + time
    }

    static func resetLabel(for date: Date?) -> String {
        guard let date else {
            return "unknown"
        }

        let formatter = DateFormatter()
        formatter.doesRelativeDateFormatting = true
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM HH:mm")
        return formatter.string(from: date)
    }

    static func syncAgeLabel(for date: Date?) -> String {
        guard let date else {
            return "never"
        }

        if abs(date.timeIntervalSinceNow) < 60 {
            return "just now"
        }

        let relative = RelativeDateTimeFormatter()
        relative.unitsStyle = .short
        return relative.localizedString(for: date, relativeTo: .now)
    }

    static func syncTimestampLabel(for date: Date?) -> String {
        guard let date else {
            return "Never synced"
        }

        let formatter = DateFormatter()
        formatter.doesRelativeDateFormatting = true
        formatter.setLocalizedDateFormatFromTemplate("d MMM HH:mm")
        return formatter.string(from: date)
    }

    static func timeLabel(minutesAfterMidnight: Int) -> String {
        let safeMinutes = min(max(minutesAfterMidnight, 0), (24 * 60) - 1)
        let date = Calendar.autoupdatingCurrent.startOfDay(for: .now)
            .addingTimeInterval(TimeInterval(safeMinutes * 60))

        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("HH:mm")
        return formatter.string(from: date)
    }
}
