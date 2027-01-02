import Foundation

nonisolated enum Format {
    /// Formats seconds as a clock, for example 1:02:03.
    static func clock(_ seconds: Double) -> String {
        let total = seconds.isFinite ? max(0, Int(seconds)) : 0
        let tail = String(format: "%02d", total % 60)
        return total >= 3600 ? "\(total / 3600):" + String(format: "%02d", total / 60 % 60) + ":" + tail : "\(total / 60):" + tail
    }

    /// Describes a position inside a video: how much has passed, or with a minus how much is left, and the length.
    static func position(_ time: Double, of duration: Double, remaining: Bool) -> String {
        let left = duration.isFinite ? max(0, duration.rounded(.down) - time.rounded(.down)) : 0
        return "\(remaining ? "-" + clock(left) : clock(time)) / \(clock(duration))"
    }

    /// Reads a length such as 1:02:03 and returns its seconds.
    static func seconds(_ clock: String?) -> Double? {
        guard let parts = clock?.split(separator: ":").map({ Double($0) }), !parts.isEmpty, !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    /// Shortens large numbers, for example 1.2M.
    static func count(_ value: Int) -> String {
        value.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }

    /// Builds the line below a title: channel, views and age, as far as known.
    static func subtitle(_ video: Video, channel: Bool = true) -> String {
        var parts: [String] = []
        if channel, !video.channelTitle.isEmpty { parts.append(video.channelTitle) }
        parts += [views(video), age(video)].compactMap(\.self)
        return parts.joined(separator: " · ")
    }

    /// Tells how often a video was watched, nil when unknown.
    static func views(_ video: Video) -> String? {
        video.views.flatMap { $0 > 0 ? String(localized: "\(count($0)) views") : nil }
    }

    /// Tells how long ago a video was published, nil when unknown and for live streams.
    static func age(_ video: Video) -> String? {
        video.isLive ? nil : video.publishedAt?.formatted(.relative(presentation: .named))
    }
}
