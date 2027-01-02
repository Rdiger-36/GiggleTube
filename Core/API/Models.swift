import Foundation

nonisolated extension KeyedDecodingContainer {
    /// Reads an optional string and treats a missing key, null or another type as nil.
    func text(_ key: Key) -> String? {
        (try? decodeIfPresent(String.self, forKey: key)) ?? nil
    }

    /// Reads a number that some database backends return as a string.
    func number(_ key: Key) -> Double? {
        if let value = (try? decodeIfPresent(Double.self, forKey: key)) ?? nil { return value }
        if let flag = (try? decodeIfPresent(Bool.self, forKey: key)) ?? nil { return flag ? 1 : 0 }
        return text(key).flatMap(Double.init)
    }

    /// Reads a flag the server stores as 0, 1 or null.
    func flag(_ key: Key) -> Bool { (number(key) ?? 0) != 0 }
}

/// One video as every list endpoint of the server returns it.
nonisolated struct Video: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var channelId: String?
    var title: String
    var description: String
    var thumbnail: String
    var channelTitle: String
    var channelThumbnail: String?
    var channelSubscribers: String?
    var publishedAt: Date?
    /// When the server first saw the video.
    var foundAt: Date?
    var duration: String?
    var liveStatus: String
    var isShort: Bool
    var external: Bool
    var watched: Bool
    var liked: Bool
    var queued: Bool
    /// The word the server keeps for a video that is put off, and the moment it stands for.
    var bucket: String?
    var showFrom: Date?
    var views: Int?
    var likes: Int?
    var watchPosition: Double?
    var watchDuration: Double?

    var isLive: Bool { liveStatus == "live" }
    var isUpcoming: Bool { liveStatus == "upcoming" }

    /// Watched share from 0 to 1, or nil when there is nothing to show.
    var progress: Double? {
        if watched { return 1 }
        guard let watchPosition, let watchDuration, watchDuration > 0, watchPosition >= 3 else { return nil }
        return min(1, watchPosition / watchDuration)
    }

    /// The position playback should continue from. A finished video starts over.
    var resumePosition: Double {
        guard !watched, !isLive, let position = watchPosition, position >= 5 else { return 0 }
        if let watchDuration, watchDuration > 0, position >= watchDuration - 5 { return 0 }
        return position
    }

    private enum CodingKeys: String, CodingKey {
        case id = "video_id", channelId = "channel_id", title, description, thumbnail
        case channelTitle = "channel_title", channelThumbnail = "channel_thumbnail"
        case channelSubscribers = "channel_subscriber_count", publishedAt = "published_at", foundAt = "found_at", duration
        case liveStatus = "live_status", isShort = "is_short", external, watched, liked, status, bucket, showFrom = "show_from", views, likes
        case watchPosition = "watch_position", watchDuration = "watch_duration"
    }

    /// Decodes leniently: only the id is required, because endpoints return different subsets.
    init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        channelId = box.text(.channelId).flatMap { $0.isEmpty ? nil : $0 }
        title = box.text(.title) ?? ""
        description = box.text(.description) ?? ""
        thumbnail = box.text(.thumbnail) ?? ""
        channelTitle = box.text(.channelTitle) ?? ""
        channelThumbnail = box.text(.channelThumbnail)
        channelSubscribers = box.text(.channelSubscribers)
        publishedAt = box.text(.publishedAt).flatMap(ServerDate.parse)
        foundAt = box.text(.foundAt).flatMap(ServerDate.parse)
        duration = box.text(.duration)
        liveStatus = box.text(.liveStatus) ?? "none"
        isShort = box.flag(.isShort)
        external = box.flag(.external)
        watched = box.flag(.watched)
        liked = box.flag(.liked)
        queued = box.text(.status) == "queued"
        bucket = box.text(.bucket)
        showFrom = box.text(.showFrom).flatMap(ServerDate.parse)
        views = box.number(.views).map { Int($0) }
        likes = box.number(.likes).map { Int($0) }
        watchPosition = box.number(.watchPosition)
        watchDuration = box.number(.watchDuration)
    }

    /// Encodes everything in the form the server uses, so a stored video reads like a fresh one.
    func encode(to encoder: any Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(id, forKey: .id)
        try box.encode(title, forKey: .title)
        try box.encode(thumbnail, forKey: .thumbnail)
        try box.encode(channelTitle, forKey: .channelTitle)
        try box.encodeIfPresent(channelId, forKey: .channelId)
        try box.encode(description, forKey: .description)
        try box.encodeIfPresent(channelThumbnail, forKey: .channelThumbnail)
        try box.encodeIfPresent(channelSubscribers, forKey: .channelSubscribers)
        try box.encodeIfPresent(publishedAt?.formatted(.iso8601), forKey: .publishedAt)
        try box.encodeIfPresent(foundAt?.formatted(.iso8601), forKey: .foundAt)
        try box.encodeIfPresent(duration, forKey: .duration)
        try box.encode(liveStatus, forKey: .liveStatus)
        for (flag, key) in [(isShort, CodingKeys.isShort), (external, .external), (watched, .watched), (liked, .liked)] { try box.encode(flag ? 1 : 0, forKey: key) }
        if queued { try box.encode("queued", forKey: .status) }
        try box.encodeIfPresent(bucket, forKey: .bucket)
        try box.encodeIfPresent(showFrom?.formatted(.iso8601), forKey: .showFrom)
        try box.encodeIfPresent(views, forKey: .views)
        try box.encodeIfPresent(likes, forKey: .likes)
        try box.encodeIfPresent(watchPosition, forKey: .watchPosition)
        try box.encodeIfPresent(watchDuration, forKey: .watchDuration)
    }

    /// The names YouTube gives a collaboration in a list. Such a hit belongs to several channels, so it comes without the id of one.
    var collaborationCredit: String? { channelId == nil && !channelTitle.isEmpty ? channelTitle : nil }

    /// Builds a video from a YouTube search hit, which uses its own field names.
    init(_ hit: SearchHit) {
        id = hit.videoId
        channelId = hit.channelId.isEmpty ? nil : hit.channelId
        title = hit.title
        description = ""
        thumbnail = hit.thumbnail
        channelTitle = hit.channelTitle
        channelThumbnail = hit.channelAvatar
        channelSubscribers = nil
        publishedAt = hit.published?.date()
        duration = hit.duration.flatMap { $0.isEmpty ? nil : $0 }
        liveStatus = "none"
        isShort = false
        external = true
        watched = hit.watched == 1
        liked = false
        queued = false
        views = hit.viewCount
        likes = nil
        watchPosition = hit.watchPosition
        watchDuration = hit.watchDuration
    }
}

nonisolated struct Channel: Identifiable, Hashable, Decodable, Sendable {
    var id: String
    var title: String
    var thumbnail: String
    var subscribers: String?
    var handle: String?
    var followed: Bool
    var latestVideoAt: Date?

    private enum CodingKeys: String, CodingKey {
        case id = "channel_id", title, thumbnail, subscribers = "subscriber_count", handle, followed
        case latestVideoAt = "latest_video_at"
    }

    /// Creates a channel from what a video or a search hit knows about it.
    init(id: String, title: String, thumbnail: String?, subscribers: String? = nil, followed: Bool = false) {
        self.id = id
        self.title = title
        self.thumbnail = thumbnail ?? ""
        self.subscribers = subscribers
        self.followed = followed
    }

    /// Decodes a channel row. The search suggestions carry only id, title and picture.
    init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        title = box.text(.title) ?? ""
        thumbnail = box.text(.thumbnail) ?? ""
        subscribers = box.text(.subscribers)
        handle = box.text(.handle)
        followed = box.flag(.followed)
        latestVideoAt = box.text(.latestVideoAt).flatMap(ServerDate.parse)
    }
}

nonisolated struct ChannelAbout: Decodable, Sendable {
    var title: String
    var description: String
    var banner: String?
    var avatar: String?
    var subscriberCount: String?
    var handle: String?
}

nonisolated struct Tag: Identifiable, Hashable, Codable, Sendable {
    var id: Int
    var name: String
}

nonisolated struct Comment: Identifiable, Hashable, Decodable, Sendable {
    var id: String
    var parent: String?
    var text: String
    var author: String
    var authorThumbnail: String?
    var timestamp: Double?
    var likeCount: Int?
    var isPinned: Bool?
    var authorIsUploader: Bool?
}

nonisolated struct Chapter: Hashable, Codable, Sendable {
    var title: String
    var start: Double
}

nonisolated struct Playlist: Identifiable, Hashable, Decodable, Sendable {
    var id: Int
    var name: String
    var icon: String?
    var videoCount: Int
    var hasVideo: Bool

    private enum CodingKeys: String, CodingKey {
        case id, name, icon, videoCount = "video_count", hasVideo = "has_video"
    }

    /// Decodes a playlist row. `has_video` is only present when asked for one video.
    init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = Int(box.number(.id) ?? 0)
        name = box.text(.name) ?? ""
        icon = box.text(.icon)
        videoCount = Int(box.number(.videoCount) ?? 0)
        hasVideo = box.flag(.hasVideo)
    }
}

/// A playlist a channel has on YouTube.
nonisolated struct ChannelPlaylist: Identifiable, Hashable, Decodable, Sendable {
    var playlistId: String
    var title: String
    var thumbnail: String?
    var videoCount: String?
    var id: String { playlistId }
}

/// A text a channel has posted.
nonisolated struct ChannelPost: Identifiable, Decodable, Sendable {
    struct Picture: Hashable, Decodable, Sendable { var url: String; var width: Double?; var height: Double? }
    struct Choice: Hashable, Decodable, Sendable { var text: String; var votes: String? }
    struct Attachment: Decodable, Sendable {
        var type: String
        var id: String?
        var title: String
        var thumbnail: String?
        var choices: [Choice]?
    }
    var id: String
    var text: String
    var publishedText: String
    var likeCount: String
    var images: [Picture]
    var attachment: Attachment?
    var url: String
    /// The attached video when the server knows it.
    var localVideo: Video?
}

/// How far the server is with keeping a video.
nonisolated struct ServerDownload: Decodable, Sendable {
    struct Entry: Decodable, Sendable { var status: String; var error: String? }
    struct Progress: Decodable, Sendable { var percent: Double }
    var download: Entry?
    var progress: Progress?

    var isDone: Bool { download?.status == "done" }
    /// Why the server gave up, nil while it still works.
    var failure: String? {
        guard let download, !["queued", "downloading", "done"].contains(download.status) else { return nil }
        return download.error ?? download.status
    }
}

nonisolated struct Profile: Identifiable, Hashable, Codable, Sendable {
    var id: Int
    var name: String
    var active: Bool
    var hasPin: Bool?
    /// Path of the uploaded picture, empty without one.
    var avatar: String?
    /// Stands behind the first letter when there is no picture.
    var avatarColor: String?

    private enum CodingKeys: String, CodingKey {
        case id, name, active, avatar
        case hasPin = "has_pin", avatarColor = "avatar_color"
    }
}

nonisolated struct SearchHit: Decodable, Sendable {
    var videoId: String
    var title: String
    var thumbnail: String
    var duration: String?
    var channelId: String
    var channelTitle: String
    var channelAvatar: String?
    var viewCount: Int?
    var watched: Int?
    var watchPosition: Double?
    var watchDuration: Double?
    var published: Age?

    /// How long ago a video came out. YouTube only names one rounded unit here.
    struct Age: Decodable, Sendable {
        var value: Int
        var unit: String

        /// The moment this age points to, nil for an unknown unit.
        func date(before now: Date = .now) -> Date? {
            let units: [String: Calendar.Component] = ["second": .second, "minute": .minute, "hour": .hour, "day": .day, "week": .weekOfYear, "month": .month, "year": .year]
            return units[unit].flatMap { Calendar.current.date(byAdding: $0, value: -value, to: now) }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case videoId, title, thumbnail, duration, channelId, channelTitle, channelAvatar, viewCount, watched, published
        case watchPosition = "watch_position", watchDuration = "watch_duration"
    }
}

nonisolated struct PlaybackTicket: Decodable, Sendable {
    var ticket: String
    var url: String
    var contentType: String
    var expiresIn: Double

    private enum CodingKeys: String, CodingKey {
        case ticket, url, contentType = "content_type", expiresIn = "expires_in"
    }
}

nonisolated struct Pairing: Decodable, Sendable {
    var deviceCode: String
    var userCode: String
    var verificationUriComplete: String
    var interval: Double
    var expiresIn: Double

    private enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code", userCode = "user_code", interval
        case verificationUriComplete = "verification_uri_complete", expiresIn = "expires_in"
    }
}

/// The server mixes ISO 8601 with the plain UTC form of its database.
nonisolated enum ServerDate {
    /// Parses either form, or returns nil for anything else.
    static func parse(_ text: String) -> Date? {
        if text.count == 19, text.contains(" ") {
            return try? Date(text.replacingOccurrences(of: " ", with: "T") + "Z", strategy: .iso8601)
        }
        if let date = try? Date(text, strategy: .iso8601) { return date }
        return try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}

/// A rule that hides videos from the feed or keeps only matching ones.
nonisolated struct FilterRule: Identifiable, Decodable, Sendable {
    var id: Int
    var pattern: String
    var matchType: String
    var field: String
    var action: String
    var channelTitle: String?

    private enum CodingKeys: String, CodingKey { case id, pattern, matchType = "match_type", field, action, channelTitle = "channel_title" }

    /// Decodes a rule. Some database backends return ids as text.
    init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = Int(box.number(.id) ?? 0)
        pattern = box.text(.pattern) ?? ""
        matchType = box.text(.matchType) ?? "contains"
        field = box.text(.field) ?? "title"
        action = box.text(.action) ?? "reject"
        channelTitle = box.text(.channelTitle)
    }
}

/// A built in extension of the server.
nonisolated struct Plugin: Identifiable, Decodable, Sendable {
    var id: String
    var name: String
    var description: String
    var enabled: Bool
}

/// A plugin setting is either a number or a text.
nonisolated enum PluginValue: Hashable, Decodable, Sendable {
    case number(Double)
    case text(String)

    /// Decodes whichever of the two is there.
    init(from decoder: any Decoder) throws {
        let box = try decoder.singleValueContainer()
        if let number = try? box.decode(Double.self) { self = .number(number) } else { self = .text(try box.decode(String.self)) }
    }

    var number: Double { if case .number(let value) = self { value } else { 0 } }
    var text: String { if case .text(let value) = self { value } else { "" } }
    var json: any Sendable { if case .number(let value) = self { value } else { text } }
}

nonisolated struct PluginSettings: Decodable, Sendable {
    struct Option: Hashable, Decodable, Sendable { var value: String; var label: String }
    struct Definition: Identifiable, Decodable, Sendable {
        var key: String
        var type: String?
        var label: String
        var description: String?
        var min: Double?
        var max: Double?
        var step: Double?
        var options: [Option]?
        var adminOnly: Bool?
        var id: String { key }
    }
    var definitions: [Definition]
    var settings: [String: PluginValue]
}
