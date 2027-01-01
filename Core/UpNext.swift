import SwiftUI

/// Decides which videos follow the open one.
enum UpNext {
    nonisolated enum Source: String, CaseIterable, Sendable {
        /// What the server suggests: the same tags, then the same channel, then everything else.
        case automatic
        case channel, subscriptions, discover
        static let key = "upNextSource"
    }

    nonisolated enum Order: String, CaseIterable, Sendable {
        /// The order of the start page, with its period and length.
        case home
        case newest, oldest, random
        static let key = "upNextOrder"
    }

    /// A list that was loaded before. Sorting needs all pages, which is too much for every single video.
    private struct Loaded {
        var listing: APIClient.Listing
        var arrangement: Arrangement
        var token: String?
        var videos: [Video]
        var date: Date
    }

    private static var loaded: Loaded?
    /// The videos that were opened since the start, because a loaded list does not learn that they are watched.
    private static var opened: Set<String> = []
    private nonisolated static let limit = 20

    /// The chosen order as an arrangement.
    nonisolated static func arrangement(_ defaults: UserDefaults = .standard) -> Arrangement {
        switch defaults.string(forKey: Order.key).flatMap(Order.init) ?? .home {
        case .home: .stored(.feed, in: defaults)
        case .newest: Arrangement(order: .newest)
        case .oldest: Arrangement(order: .oldest)
        case .random: Arrangement(order: .random)
        }
    }

    /// Collects what follows a video. Whenever the chosen source has nothing, the suggestions of the server step in.
    static func videos(after video: Video, suggested: [Video], api: APIClient, preferences: Preferences, discover: Discover?) async -> [Video] {
        opened.insert(video.id)
        let suggested = suggested.filter { $0.id != video.id }
        var arrangement = arrangement()
        arrangement.byArrival = preferences.sortsByArrival
        let listing: APIClient.Listing
        switch UserDefaults.standard.string(forKey: Source.key).flatMap(Source.init) ?? .automatic {
        case .automatic: return suggested
        case .channel:
            guard let channel = video.channelId else { return suggested }
            listing = .channel(channel)
        case .subscriptions: listing = .feed(tags: [], byArrival: arrangement.byArrival)
        case .discover:
            await discover?.load(api)
            let line = line(discover?.videos ?? [], after: video.id, opened: opened)
            return Discover.isOn && !line.isEmpty ? line : suggested
        }
        let line = line(await list(listing, arrangement, api), after: video.id, opened: opened)
        return line.isEmpty ? suggested : line
    }

    /// Loads a sorted list, or takes the one of the last minutes.
    private static func list(_ listing: APIClient.Listing, _ arrangement: Arrangement, _ api: APIClient) async -> [Video] {
        if let loaded, loaded.listing == listing, loaded.arrangement == arrangement, loaded.token == api.token, Date.now.timeIntervalSince(loaded.date) < 600 { return loaded.videos }
        let pager = VideoPager()
        await pager.load(listing, arrangement: arrangement, api: api)
        if pager.failure == nil, !Task.isCancelled { loaded = Loaded(listing: listing, arrangement: arrangement, token: api.token, videos: pager.videos, date: .now) }
        return pager.videos
    }

    /// Goes on behind the open video, and with the beginning of the list after its end. Leaves out what was watched or opened already.
    nonisolated static func line(_ videos: [Video], after id: String, opened: Set<String>) -> [Video] {
        let place = videos.firstIndex { $0.id == id }.map { $0 + 1 } ?? 0
        return Array((videos[place...] + videos[..<place]).lazy.filter { $0.id != id && !$0.watched && !$0.isShort && !opened.contains($0.id) }.prefix(limit))
    }
}

/// The choices for what follows a video.
struct UpNextPickers: View {
    @AppStorage(UpNext.Source.key) private var source = UpNext.Source.automatic
    @AppStorage(UpNext.Order.key) private var order = UpNext.Order.home
    @AppStorage(DeviceSetting.discovers) private var discovers = false

    var body: some View {
        Picker("Suggestions from", selection: $source) {
            Text("Automatic").tag(UpNext.Source.automatic)
            Text("The same channel").tag(UpNext.Source.channel)
            Text("All subscriptions").tag(UpNext.Source.subscriptions)
            if discovers || source == .discover { Text("Discover").tag(UpNext.Source.discover) }
        }
        // The other two sources come in an order of their own.
        if source == .channel || source == .subscriptions {
            Picker("Order", selection: $order) {
                Text("As on the start page").tag(UpNext.Order.home)
                Text("Newest first").tag(UpNext.Order.newest)
                Text("Oldest first").tag(UpNext.Order.oldest)
                Text("Random").tag(UpNext.Order.random)
            }
        }
    }
}
