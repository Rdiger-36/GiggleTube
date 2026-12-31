import Foundation

/// Videos of one day in the feed.
nonisolated struct DayGroup: Identifiable, Sendable {
    var title: String
    var videos: [Video]
    var id: String { title }

    /// Splits a sorted feed into the days of the last week and one group for everything older.
    static func split(_ videos: [Video], byArrival: Bool, now: Date = .now, calendar: Calendar = .current) -> [DayGroup] {
        var groups: [DayGroup] = []
        for video in videos {
            let title = title((byArrival ? video.foundAt : nil) ?? video.publishedAt, now: now, calendar: calendar)
            if let index = groups.firstIndex(where: { $0.title == title }) { groups[index].videos.append(video) } else { groups.append(DayGroup(title: title, videos: [video])) }
        }
        return groups
    }

    /// Names a day relative to today.
    private static func title(_ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date, let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day, days < 7 else {
            return String(localized: "Earlier")
        }
        if days <= 0 { return String(localized: "Today") }
        if days == 1 { return String(localized: "Yesterday") }
        return date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide))
    }
}
