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
    var duration: String?
    var liveStatus: String
    var isShort: Bool
    var external: Bool
    var watched: Bool
    var liked: Bool
    var queued: Bool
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
        case channelSubscribers = "channel_subscriber_count", publishedAt = "published_at", duration
        case liveStatus = "live_status", isShort = "is_short", external, watched, liked, status, views, likes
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
        duration = box.text(.duration)
        liveStatus = box.text(.liveStatus) ?? "none"
        isShort = box.flag(.isShort)
        external = box.flag(.external)
        watched = box.flag(.watched)
        liked = box.flag(.liked)
        queued = box.text(.status) == "queued"
        views = box.number(.views).map { Int($0) }
        likes = box.number(.likes).map { Int($0) }
        watchPosition = box.number(.watchPosition)
        watchDuration = box.number(.watchDuration)
    }

    /// Encodes the fields a session restore needs.
    func encode(to encoder: any Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(id, forKey: .id)
        try box.encode(title, forKey: .title)
        try box.encode(thumbnail, forKey: .thumbnail)
        try box.encode(channelTitle, forKey: .channelTitle)
        try box.encodeIfPresent(channelId, forKey: .channelId)
    }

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
        publishedAt = nil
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

nonisolated struct Tag: Identifiable, Hashable, Decodable, Sendable {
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

nonisolated struct Chapter: Hashable, Decodable, Sendable {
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

nonisolated struct Profile: Identifiable, Hashable, Decodable, Sendable {
    var id: Int
    var name: String
    var active: Bool
    var hasPin: Bool?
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

    private enum CodingKeys: String, CodingKey {
        case videoId, title, thumbnail, duration, channelId, channelTitle, channelAvatar, viewCount, watched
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
