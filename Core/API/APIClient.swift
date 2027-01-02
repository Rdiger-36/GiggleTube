import CryptoKit
import Foundation

nonisolated struct APIError: LocalizedError, Sendable {
    var status: Int
    var message: String

    var errorDescription: String? {
        switch status {
        case 401: String(localized: "The session has expired. Please pair the app again.")
        case 403: String(localized: "This profile is not allowed to do that.")
        case 409, 503: String(localized: "This video cannot be played in the app.")
        default: message
        }
    }
}

/// Talks to one YT Zero instance on behalf of one paired session.
nonisolated struct APIClient: Sendable {
    let base: URL
    let token: String?

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        // The bearer token is the only credential. Cookies would let the server pick another session.
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 45
        configuration.urlCache = URLCache(memoryCapacity: 32 << 20, diskCapacity: 400 << 20)
        return URLSession(configuration: configuration)
    }()

    private struct Failure: Decodable { var error: String? }
    private struct Empty: Decodable {}

    // MARK: Transport

    /// Builds an authorized request for an API path.
    private func request(_ path: String, method: String, query: [String: String], body: [String: any Sendable]?) throws -> URLRequest {
        guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw URLError(.badURL) }
        parts.percentEncodedPath = "/api" + path
        if !query.isEmpty {
            parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            // URLComponents leaves a plus sign alone, which servers read as a space.
            let encoded = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            parts.percentEncodedQuery = encoded
        }
        guard let url = parts.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if method != "GET" {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body ?? [:])
        }
        return request
    }

    /// Sends a request and returns status and raw body.
    private func raw(_ path: String, method: String = "GET", query: [String: String] = [:], body: [String: any Sendable]? = nil) async throws -> (Int, Data) {
        let (data, response) = try await Self.session.data(for: request(path, method: method, query: query, body: body))
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    /// Sends a request and decodes the answer, or throws the error the server names.
    private func send<T: Decodable>(_ path: String, method: String = "GET", query: [String: String] = [:], body: [String: any Sendable]? = nil) async throws -> T {
        let (status, data) = try await raw(path, method: method, query: query, body: body)
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error
            throw APIError(status: status, message: message ?? "HTTP \(status)")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Sends a request whose answer carries nothing of interest.
    private func perform(_ path: String, method: String, body: [String: any Sendable]? = nil) async throws {
        let _: Empty = try await send(path, method: method, body: body)
    }

    /// Escapes an id for use as one path segment.
    private func segment(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? id
    }

    // MARK: Connection

    private struct Health: Decodable { var status: String; var version: String? }

    /// Reads the version of the server.
    func version() async throws -> String? {
        let health: Health = try await send("/health")
        return health.version
    }

    /// Checks that the address really is a healthy YT Zero instance.
    func checkHealth() async throws {
        let health: Health = try await send("/health")
        guard health.status == "ok" else { throw APIError(status: 502, message: "unhealthy instance") }
    }

    /// Starts device pairing and returns the code to confirm in the browser.
    func beginPairing(deviceName: String) async throws -> Pairing {
        try await send("/auth/device/code", method: "POST", body: ["device_name": deviceName])
    }

    private struct Grant: Decodable {
        var accessToken: String
        private enum CodingKeys: String, CodingKey { case accessToken = "access_token" }
    }

    /// Asks once whether the code was confirmed. Returns nil while it is still pending.
    func pollPairing(_ pairing: Pairing) async throws -> String? {
        let (status, data) = try await raw("/auth/device/token", method: "POST", body: ["device_code": pairing.deviceCode])
        if status == 428 { return nil }
        guard status == 200 else { throw APIError(status: 400, message: String(localized: "The pairing code has expired.")) }
        return try JSONDecoder().decode(Grant.self, from: data).accessToken
    }

    /// Ends the session on the server.
    func logout() async throws { try await perform("/auth/logout", method: "POST") }

    private struct Profiles: Decodable { var profiles: [Profile] }

    /// Lists the profiles this session can see.
    func profiles() async throws -> [Profile] {
        let result: Profiles = try await send("/profiles")
        return result.profiles
    }

    /// Switches the session to another profile.
    func switchProfile(_ id: Int, pin: String?) async throws {
        var body: [String: any Sendable] = ["id": id]
        if let pin, !pin.isEmpty { body["pin"] = pin }
        try await perform("/profiles/switch", method: "POST", body: body)
    }

    /// Reads the profile settings as plain strings.
    func settings() async throws -> [String: String] {
        let (status, data) = try await raw("/settings")
        guard status == 200, let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let values = root["settings"] as? [String: Any] else { throw APIError(status: status, message: "HTTP \(status)") }
        return values.compactMapValues { $0 as? String }
    }

    /// Stores changed settings of the profile.
    func updateSettings(_ changes: [String: String]) async throws { try await perform("/settings", method: "PUT", body: changes) }

    /// Tells whether the active profile administrates the server.
    func isAdmin() async throws -> Bool {
        struct Status: Decodable { var is_admin: Bool? }
        let status: Status = try await send("/auth/status")
        return status.is_admin ?? false
    }

    /// Lists the areas the active profile may change.
    func permissions() async throws -> [String] {
        struct Answer: Decodable { struct Access: Decodable { var effective: [String] }; var permissions: Access }
        let answer: Answer = try await send("/profile-permissions")
        return answer.permissions.effective
    }

    // MARK: Filters and plugins

    private struct Rules: Decodable { var rules: [FilterRule] }

    /// Lists the filter rules of the profile.
    func filterRules() async throws -> [FilterRule] {
        let result: Rules = try await send("/filter-rules")
        return result.rules
    }

    /// Adds a filter rule, which the server applies to the stored videos right away.
    func addFilterRule(pattern: String, matchType: String, field: String, action: String) async throws {
        try await perform("/filter-rules", method: "POST", body: ["pattern": pattern, "match_type": matchType, "field": field, "action": action])
    }

    /// Deletes a filter rule.
    func deleteFilterRule(_ id: Int) async throws { try await perform("/filter-rules/\(id)", method: "DELETE") }

    private struct Plugins: Decodable { var plugins: [Plugin] }

    /// Lists the plugins of the server.
    func plugins() async throws -> [Plugin] {
        let result: Plugins = try await send("/plugins")
        return result.plugins
    }

    /// Switches a plugin for the whole server and returns the new list.
    func setPlugin(_ id: String, enabled: Bool) async throws -> [Plugin] {
        let result: Plugins = try await send("/plugins/\(segment(id))", method: "PUT", body: ["enabled": enabled])
        return result.plugins
    }

    /// Reads the settings of a plugin.
    func pluginSettings(_ id: String) async throws -> PluginSettings { try await send("/plugins/\(segment(id))/settings") }

    /// Changes one setting of a plugin.
    func updatePlugin(_ id: String, key: String, value: PluginValue) async throws {
        try await perform("/plugins/\(segment(id))/settings", method: "PUT", body: [key: value.json])
    }

    // MARK: Lists

    private struct VideoPage: Decodable { var videos: [Video] }

    /// The endpoints that return a list of videos.
    enum Listing: Hashable, Sendable {
        case feed(tags: [Int], byArrival: Bool)
        case shorts
        case channel(String)
        case channelShorts(String), channelLive(String), channelPlaylist(String)
        case library(String)
        case liked, watchLater, history, live, inProgress
        case playlist(Int)
    }

    static let pageSize = 30

    /// Loads one page of a listing. Listings the server returns in full are empty from the second page on.
    func videos(_ listing: Listing, page: Int = 0, limit: Int = pageSize) async throws -> [Video] {
        var query = ["page": String(page), "limit": String(limit)]
        var path = "/feed"
        switch listing {
        case .feed(let tags, let byArrival):
            if byArrival { query["sort"] = "arrival" }
            if !tags.isEmpty { query["tags"] = tags.map(String.init).joined(separator: ",") }
        case .shorts:
            query.merge(["shorts": "1", "only_shorts": "1"]) { $1 }
        case .channel(let id):
            query.merge(["channel": id, "status": "all", "shorts": "0"]) { $1 }
        case .channelShorts(let id):
            query.merge(["channel": id, "status": "all", "shorts": "1", "only_shorts": "1"]) { $1 }
        case .library(let text):
            query.merge(["q": text, "status": "all"]) { $1 }
        case .liked:
            query.merge(["liked": "1", "status": "all", "all_sources": "1", "shorts": "1"]) { $1 }
        case .history:
            path = "/history"
        case .watchLater, .live, .inProgress, .playlist, .channelLive, .channelPlaylist:
            if page > 0 { return [] }
            query = [:]
            path = switch listing {
            case .watchLater: "/watchlist"
            case .live: "/live"
            case .playlist(let id): "/playlists/\(id)"
            case .channelLive(let id): "/channels/\(segment(id))/live"
            case .channelPlaylist(let id): "/channel-playlists/\(segment(id))/videos"
            default: "/in-progress"
            }
        }
        let result: VideoPage = try await send(path, query: query)
        return result.videos
    }

    private struct Channels: Decodable { var channels: [Channel] }

    /// Lists the followed channels, newest upload first.
    func channels() async throws -> [Channel] {
        let result: Channels = try await send("/channels")
        return result.channels.sorted { ($0.latestVideoAt ?? .distantPast) > ($1.latestVideoAt ?? .distantPast) }
    }

    /// Loads the public profile of a channel.
    func about(_ id: String) async throws -> ChannelAbout { try await send("/channels/\(segment(id))/about") }

    private struct OneChannel: Decodable { var channel: Channel }

    /// Loads one channel, importing it first when the server does not know it yet.
    func channel(_ id: String) async throws -> Channel {
        do {
            let result: OneChannel = try await send("/channels/\(segment(id))")
            return result.channel
        } catch let error as APIError where error.status == 404 {
            _ = try await about(id)
            let result: OneChannel = try await send("/channels/\(segment(id))")
            return result.channel
        }
    }

    /// Lets the server look up the newest videos of a channel. It skips channels it has read recently.
    /// Returns once the videos are there, or after half a minute.
    func fetchNewest(ofChannel id: String) async throws {
        struct Job: Decodable { var id: String; var status: String }
        struct Answer: Decodable { var job: Job? }
        let started: Answer = try await send("/channels/\(segment(id))/sync", method: "POST", body: ["mode": "recent", "automatic": true])
        guard let job = started.job else { return }
        for _ in 0..<30 {
            try await Task.sleep(for: .seconds(1))
            let now: Answer = try await send("/channels/sync")
            guard let current = now.job, current.id == job.id, ["pending", "queued", "running"].contains(current.status) else { return }
        }
    }

    /// Lists the playlists a channel has on YouTube.
    func channelPlaylists(_ id: String) async throws -> [ChannelPlaylist] {
        struct Answer: Decodable { var playlists: [ChannelPlaylist] }
        let answer: Answer = try await send("/channels/\(segment(id))/playlists")
        return answer.playlists
    }

    /// Lists the posts of a channel. The server refuses while the profile has them switched off.
    func posts(_ id: String, refresh: Bool = false) async throws -> [ChannelPost] {
        struct Answer: Decodable { var posts: [ChannelPost] }
        let answer: Answer = try await send("/channels/\(segment(id))/posts", query: refresh ? ["refresh": "1"] : [:])
        return answer.posts
    }

    /// Follows or unfollows a channel.
    func follow(_ id: String, _ followed: Bool) async throws {
        try await perform("/channels/\(segment(id))/follow", method: "PUT", body: ["followed": followed])
    }

    private struct Tags: Decodable { var tags: [Tag] }

    /// Lists the tags of the profile.
    func tags() async throws -> [Tag] {
        let result: Tags = try await send("/tags")
        return result.tags
    }

    // MARK: Search

    private struct SearchResult: Decodable {
        struct Match: Decodable { var channelId: String; var title: String; var thumbnail: String; var subscriberCount: String? }
        var results: [SearchHit]
        var channels: [Match]?
    }

    /// Searches YouTube through the server.
    func search(_ text: String) async throws -> (videos: [Video], channels: [Channel]) {
        let result: SearchResult = try await send("/search/youtube", query: ["q": text])
        let channels = (result.channels ?? []).map {
            Channel(id: $0.channelId, title: $0.title, thumbnail: $0.thumbnail, subscribers: $0.subscriberCount)
        }
        return (result.results.map(Video.init), channels)
    }

    private struct Suggestions: Decodable { var suggestions: [String] }

    /// Completes a search text.
    func suggestions(_ text: String) async throws -> [String] {
        let result: Suggestions = try await send("/search/suggest", query: ["q": text])
        return result.suggestions
    }

    // MARK: Video

    struct Details: Decodable, Sendable { var video: Video; var related: [Video] }

    /// Loads a video with its related videos, importing it first when it only came from a search.
    func details(_ id: String) async throws -> Details {
        do { return try await send("/videos/\(segment(id))") } catch let error as APIError where error.status == 404 {
            return try await freshDetails(id)
        }
    }

    /// Lets the server ask YouTube about one video first, which also fills in views it did not know.
    func freshDetails(_ id: String) async throws -> Details {
        let _: Empty = try await send("/videos/\(segment(id))/info")
        return try await send("/videos/\(segment(id))")
    }

    /// What DeArrow suggests for a video, as far as the profile wants it.
    struct Brand: Decodable, Sendable { var title: String?; var thumbnail: String? }

    /// Looks up title and picture without clickbait.
    func branding(_ id: String) async throws -> Brand { try await send("/videos/\(segment(id))/dearrow") }

    /// Lists the qualities and sound tracks of a video.
    func streamOptions(_ id: String) async throws -> StreamOptions { try await send("/videos/\(segment(id))/direct-hls/options.json") }

    private struct Tracks: Decodable { var subtitles: [CaptionTrack] }

    /// Lists the caption tracks of a video.
    func captionTracks(_ id: String) async throws -> [CaptionTrack] {
        let result: Tracks = try await send("/videos/\(segment(id))/subtitles")
        return result.subtitles
    }

    /// Loads one caption track.
    func captions(_ id: String, language: String) async throws -> [Cue] {
        let (status, data) = try await raw("/videos/\(segment(id))/subtitles/\(segment(language))")
        guard status == 200 else { throw APIError(status: status, message: "HTTP \(status)") }
        return WebVTT.parse(String(decoding: data, as: UTF8.self))
    }

    struct Comments: Decodable, Sendable { var comments: [Comment]; var hasMore: Bool? }

    /// Loads the top comments. The limit counts replies too.
    func comments(_ id: String, limit: Int) async throws -> Comments {
        try await send("/videos/\(segment(id))/comments", query: ["sort": "top", "limit": String(limit)])
    }

    /// The answer that names everyone behind a video.
    struct Creators: Decodable, Sendable {
        struct Creator: Decodable, Sendable {
            var channelId: String
            var title: String
            var avatar: String?
            var subscriberCount: String?
            var handle: String?
            var isOwner: Bool

            private enum CodingKeys: String, CodingKey { case channelId, title, avatar, subscriberCount, handle, isOwner }

            /// Only the id is needed. One odd field must not hide everyone.
            init(from decoder: any Decoder) throws {
                let box = try decoder.container(keyedBy: CodingKeys.self)
                channelId = try box.decode(String.self, forKey: .channelId)
                handle = box.text(.handle)
                title = box.text(.title) ?? handle ?? channelId
                avatar = box.text(.avatar)
                subscriberCount = box.text(.subscriberCount)
                isOwner = box.flag(.isOwner)
            }
        }
        var creators: [Creator]

        /// The channels with the one that published the video first.
        var channels: [Channel] {
            (creators.filter(\.isOwner) + creators.filter { !$0.isOwner }).map {
                var channel = Channel(id: $0.channelId, title: $0.title, thumbnail: $0.avatar ?? "", subscribers: $0.subscriberCount)
                channel.handle = $0.handle
                return channel
            }
        }
    }

    /// Lists the channels behind a video, more than one for a collaboration. The server asks YouTube once and then knows it for a week.
    func creators(_ id: String) async throws -> [Channel] {
        let result: Creators = try await send("/videos/\(segment(id))/creators")
        return result.channels
    }

    private struct Chapters: Decodable { var chapters: [Chapter] }

    /// Loads the chapters of a video.
    func chapters(_ id: String) async throws -> [Chapter] {
        let result: Chapters = try await send("/videos/\(segment(id))/chapters")
        return result.chapters
    }

    /// Sets or clears the like.
    func like(_ id: String, _ liked: Bool) async throws {
        try await perform("/videos/\(segment(id))/like", method: "PUT", body: ["liked": liked])
    }

    /// Puts a video on the watch later list or takes it off again.
    func watchLater(_ id: String, _ queued: Bool) async throws {
        if queued { try await schedule(id, bucket: "today") }
        else { try await perform("/videos/\(segment(id))/dequeue", method: "POST") }
    }

    /// Puts a video off with one of the words the server knows.
    func schedule(_ id: String, bucket: String) async throws { try await perform("/videos/\(segment(id))/queue", method: "POST", body: ["bucket": bucket]) }

    /// Marks a video as watched or unwatched.
    func setWatched(_ id: String, _ watched: Bool) async throws {
        try await perform("/videos/\(segment(id))/complete", method: watched ? "POST" : "DELETE")
    }

    /// Hides a video from the feed.
    func archive(_ id: String) async throws { try await perform("/videos/\(segment(id))/archive", method: "POST") }

    /// Adds a history entry.
    func recordPlayback(_ id: String) async throws { try await perform("/videos/\(segment(id))/watch", method: "POST") }

    /// Stores the playback position.
    func saveProgress(_ id: String, position: Double, duration: Double) async throws {
        try await perform("/videos/\(segment(id))/progress", method: "PUT", body: ["position": position, "duration": duration])
    }

    private struct Playlists: Decodable { var playlists: [Playlist] }

    /// Lists the playlists of the profile, marking those that contain the given video.
    func playlists(containing video: String? = nil) async throws -> [Playlist] {
        let result: Playlists = try await send("/playlists", query: video.map { ["video_id": $0] } ?? [:])
        return result.playlists
    }

    /// Creates a playlist.
    func createPlaylist(_ name: String) async throws { try await perform("/playlists", method: "POST", body: ["name": name]) }

    /// Adds a video to a playlist or removes it.
    func setPlaylist(_ playlist: Int, video: String, included: Bool) async throws {
        if included { try await perform("/playlists/\(playlist)/videos", method: "POST", body: ["video_id": video]) }
        else { try await perform("/playlists/\(playlist)/videos/\(segment(video))", method: "DELETE") }
    }

    // MARK: Downloads

    private struct DownloadConfig: Decodable {
        struct Settings: Decodable { var quality: String?; var compatible_format: Int? }
        var enabled: Bool
        var settings: Settings?
    }

    /// Tells whether the profile may keep videos on the server.
    func downloadsEnabled() async throws -> Bool {
        let config: DownloadConfig = try await send("/downloads/config")
        return config.enabled
    }

    /// Allows downloads. The server would then load every planned video by itself, which nobody asked for here.
    /// The compatible form plays on the phone as it is, any other one has to be converted for minutes.
    func enableDownloads() async throws {
        try await perform("/downloads/config", method: "PUT", body: ["enabled": true, "settings": ["download_scheduled": 0, "compatible_format": 1]])
    }

    /// What the server loads: the highest quality, and whether it asks for a form that needs no conversion.
    struct DownloadForm: Equatable, Sendable { var quality: String; var isCompatible: Bool }

    /// Reads what the server loads.
    func downloadForm() async throws -> DownloadForm {
        let config: DownloadConfig = try await send("/downloads/config")
        return DownloadForm(quality: config.settings?.quality ?? "1080", isCompatible: config.settings?.compatible_format == 1)
    }

    /// Changes what the server loads.
    func setDownloadForm(_ form: DownloadForm) async throws {
        try await perform("/downloads/config", method: "PUT", body: ["settings": ["quality": form.quality, "compatible_format": form.isCompatible ? 1 : 0] as [String: any Sendable]])
    }

    /// Asks the server to keep a video before all others.
    func requestDownload(_ id: String) async throws { try await perform("/videos/\(segment(id))/download", method: "POST", body: ["priority": true]) }

    /// Reads how far the server is with a video.
    func downloadState(_ id: String) async throws -> ServerDownload { try await send("/videos/\(segment(id))/download") }

    /// Deletes the copy on the server.
    func deleteDownload(_ id: String) async throws { try await perform("/videos/\(segment(id))/download", method: "DELETE") }

    /// Builds the request for the file of a kept video, in a form the phone can play.
    func fileRequest(_ id: String) throws -> URLRequest { try request("/videos/\(segment(id))/stream", method: "GET", query: ["compat": "1"], body: nil) }

    // MARK: Playback

    /// Asks for a stream. The server answers 202 while it still converts a download.
    func playbackTicket(_ id: String) async throws -> PlaybackTicket {
        while true {
            let (status, data) = try await raw("/videos/\(segment(id))/playback-ticket", method: "POST")
            if status == 200 { return try JSONDecoder().decode(PlaybackTicket.self, from: data) }
            guard status == 202 else {
                throw APIError(status: status, message: (try? JSONDecoder().decode(Failure.self, from: data))?.error ?? "HTTP \(status)")
            }
            try await Task.sleep(for: .seconds(2))
        }
    }

    /// Extends a stream ticket, which otherwise expires after fifteen minutes.
    func renewTicket(_ id: String, _ ticket: String) async throws {
        try await perform("/videos/\(segment(id))/playback-ticket", method: "PUT", body: ["ticket": ticket])
    }

    /// Gives a stream ticket back.
    func releaseTicket(_ id: String, _ ticket: String) async throws {
        try await perform("/videos/\(segment(id))/playback-ticket", method: "DELETE", body: ["ticket": ticket])
    }

    /// Resolves the stream address and refuses any other origin than the paired server.
    func streamURL(_ ticket: PlaybackTicket, choice: String? = nil) throws -> URL {
        guard let url = URL(string: ticket.url, relativeTo: base)?.absoluteURL,
              url.host == base.host, url.port == base.port, url.scheme == base.scheme,
              url.path.hasPrefix("/api/videos/"), url.user == nil
        else { throw APIError(status: 502, message: "invalid playback source") }
        // Live streams and downloads come in one form only.
        guard let choice, url.path.contains("/direct-hls/") else { return url }
        return url.appending(queryItems: [URLQueryItem(name: "q", value: choice)])
    }

    // MARK: Pictures

    /// Wraps a remote picture in the image proxy of the server, so the phone never contacts Google.
    func imageRequest(_ source: String, strict: Bool = false) -> URLRequest? {
        guard !source.isEmpty else { return nil }
        let url: URL?
        if source.hasPrefix("http") {
            var parts = URLComponents(url: base, resolvingAgainstBaseURL: false)
            parts?.path = "/api/img"
            parts?.queryItems = [URLQueryItem(name: "u", value: source)] + (strict ? [URLQueryItem(name: "onMiss", value: "error")] : [])
            let encoded = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            parts?.percentEncodedQuery = encoded
            url = parts?.url
        } else {
            url = URL(string: source, relativeTo: base)?.absoluteURL
        }
        guard let url else { return nil }
        var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }
}

/// A part of a video that SponsorBlock users marked.
nonisolated struct SkipSegment: Hashable, Sendable {
    var start: Double
    var end: Double
    var category: String
}

nonisolated enum SponsorBlock {
    private struct Entry: Decodable {
        struct Part: Decodable { var segment: [Double]; var category: String; var actionType: String? }
        var videoID: String
        var segments: [Part]
    }

    /// Loads segments by hash prefix, so the service does not learn which video is playing.
    static func segments(for id: String, categories: [String]) async throws -> [SkipSegment] {
        let hash = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        var parts = URLComponents(string: "https://sponsor.ajay.app/api/skipSegments/\(hash.prefix(4))")!
        parts.queryItems = categories.map { URLQueryItem(name: "category", value: $0) }
        let (data, response) = try await APIClient.session.data(from: parts.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return try decode(data, id: id)
    }

    /// Picks the skippable parts of one video out of an answer that covers many.
    static func decode(_ data: Data, id: String) throws -> [SkipSegment] {
        try JSONDecoder().decode([Entry].self, from: data).filter { $0.videoID == id }.flatMap(\.segments)
            .filter { ($0.actionType ?? "skip") == "skip" && $0.segment.count == 2 && $0.segment[1] > $0.segment[0] }
            .map { SkipSegment(start: $0.segment[0], end: $0.segment[1], category: $0.category) }
            .sorted { $0.start < $1.start }
    }
}
