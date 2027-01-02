import SwiftUI

/// Decides which videos follow the open one.
enum UpNext {
    nonisolated enum Source: String, CaseIterable, Sendable {
        /// What the server suggests: the same tags, then the same channel, then everything else.
        case automatic
        case channel, subscriptions, discover
        /// Subscriptions and Discover by turns.
        case mixed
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
        /// The last video of this list that was open. A video from Discover in between must not lose the place.
        var place: String?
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

    /// Collects what follows a video. When the user has turned everything down that was found, the subscriptions go on.
    static func videos(after video: Video, suggested: [Video], api: APIClient, preferences: Preferences, discover: Discover?) async -> [Video] {
        let found = await chosen(after: video, suggested: suggested, api: api, preferences: preferences, discover: discover)
        guard found.isEmpty, let discover, discover.hidesAnything else { return found }
        var arrangement = arrangement()
        arrangement.byArrival = preferences.sortsByArrival
        let list = await list(.feed(tags: [], byArrival: arrangement.byArrival), arrangement, api)
        return line(list.filter { !discover.isHidden($0) }, after: video.id, opened: opened)
    }

    /// Asks the chosen source. Whenever it has nothing, the suggestions of the server step in.
    private static func chosen(after video: Video, suggested: [Video], api: APIClient, preferences: Preferences, discover: Discover?) async -> [Video] {
        opened.insert(video.id)
        let suggested = suggested.filter { $0.id != video.id && discover?.isHidden($0) != true }
        var arrangement = arrangement()
        arrangement.byArrival = preferences.sortsByArrival
        let listing: APIClient.Listing
        let source = UserDefaults.standard.string(forKey: Source.key).flatMap(Source.init) ?? .automatic
        switch source {
        case .automatic: return suggested
        case .channel:
            guard let channel = video.channelId else { return suggested }
            listing = .channel(channel)
        case .subscriptions, .mixed: listing = .feed(tags: [], byArrival: arrangement.byArrival)
        case .discover:
            let line = await discovered(after: video.id, api, discover)
            return line.isEmpty ? suggested : line
        }
        let list = await list(listing, arrangement, api)
        // What the user turned down counts as opened, so it keeps its place in the list but never follows.
        let opened = opened.union(list.filter { discover?.isHidden($0) == true }.map(\.id))
        guard source == .mixed else {
            let line = line(list, after: video.id, opened: opened)
            return line.isEmpty ? suggested : line
        }
        let isListed = list.contains { $0.id == video.id }
        if isListed { loaded?.place = video.id }
        let own = line(list, after: isListed ? video.id : loaded?.place ?? video.id, opened: opened)
        // The list is built anew for every video, so the open one decides whose turn it is. Otherwise autoplay would never leave one of both.
        let line = mixed(own, await discovered(after: video.id, api, discover), startsWithSecond: discover?.suggests(video) != true)
        return line.isEmpty ? suggested : line
    }

    /// What Discover has to offer behind a video, nothing while it is switched off.
    private static func discovered(after id: String, _ api: APIClient, _ discover: Discover?) async -> [Video] {
        guard Discover.isOn, let discover else { return [] }
        await discover.load(api)
        return line(discover.videos, after: id, opened: opened)
    }

    /// Takes videos from two lists by turns. When one is used up, the other goes on alone.
    nonisolated static func mixed(_ first: [Video], _ second: [Video], startsWithSecond: Bool) -> [Video] {
        let (a, b) = startsWithSecond ? (second, first) : (first, second)
        var result: [Video] = [], ids: Set<String> = []
        for place in 0..<max(a.count, b.count) {
            for list in [a, b] where place < list.count && ids.insert(list[place].id).inserted { result.append(list[place]) }
        }
        return Array(result.prefix(limit))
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
            if discovers || source == .mixed { Text("Subscriptions and Discover").tag(UpNext.Source.mixed) }
        }
        // The other sources come in an order of their own.
        if [.channel, .subscriptions, .mixed].contains(source) {
            Picker("Order", selection: $order) {
                Text("As on the start page").tag(UpNext.Order.home)
                Text("Newest first").tag(UpNext.Order.newest)
                Text("Oldest first").tag(UpNext.Order.oldest)
                Text("Random").tag(UpNext.Order.random)
            }
        }
    }
}
