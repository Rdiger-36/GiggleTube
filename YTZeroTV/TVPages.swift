import SwiftUI

/// The start page: planned and started videos, the last days as rows and everything older as a grid.
struct TVHomeView: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    @Environment(Later.self) private var later
    @Environment(Downloads.self) private var downloads
    /// Grows when the user asks for a fresh feed.
    let reloads: Int
    @State private var pager = VideoPager(keptAs: "feed")
    @State private var stage = TVStageModel()
    @State private var started: [Video] = []
    @State private var due: [Video] = []
    @State private var tags: [Tag] = []
    @State private var selected: Int?
    @State private var loaded: [Int]?
    @StoredArrangement(.feed) private var arrangement

    var body: some View {
        TVStagePage(stage: stage) {
            // Without the server these videos are all there is.
            if pager.isOffline { TVDownloadShelf() }
            if selected == nil {
                if !started.isEmpty { TVShelf(title: Text("Continue watching"), videos: started, all: .videos(String(localized: "Continue watching"), .inProgress)) }
                if !due.isEmpty { TVShelf(title: Text("Planned for now"), videos: due) }
            }
            filters
            if arrangement.order == .newest {
                let days = Self.joined(DayGroup.split(pager.videos, byArrival: session.preferences.sortsByArrival))
                ForEach(days.filter { !Self.isOld($0) }) { day in
                    TVShelf(title: Text(day.title), videos: day.videos, onHide: { pager.remove($0.id) }, onAppear: { await pager.loadMore(after: $0, api: session.api) })
                }
                if let old = days.first(where: Self.isOld) {
                    Text(old.title).font(.headline)
                    grid(old.videos)
                }
            } else { grid(pager.videos) }
            ListStatus(pager: pager, empty: "You are all caught up") { Task { await reload() } }
            // The end of a row lies out of sight, so reaching the end of the page loads more as well.
            Color.clear.frame(height: 1).task(id: pager.videos.count) { if let last = pager.videos.last, pager.hasAsked { await pager.loadMore(after: last, api: session.api) } }
        }
        // Coming back keeps the list, as in the app for the iPhone.
        .task(id: [selected ?? -1, session.listRevision, reloads]) {
            let wanted = [selected ?? -1, session.listRevision, reloads]
            guard loaded != wanted else { return }
            await reload()
            if !Task.isCancelled, pager.failure == nil { loaded = wanted }
        }
        .onChange(of: arrangement) { Task { await loadFeed() } }
        .onChange(of: later.revision) { Task { await loadDue() } }
        .onChange(of: player.isOpen) { _, open in if !open { Task { await loadStarted(); await loadDue() } } }
    }

    /// Tells whether a group holds everything beyond the last week.
    private static func isOld(_ day: DayGroup) -> Bool { day.title == String(localized: "Earlier") }

    /// Joins the days before yesterday into one row when most of them have only a few videos.
    private static func joined(_ days: [DayGroup]) -> [DayGroup] {
        let recent = [String(localized: "Today"), String(localized: "Yesterday")]
        let middle = days.filter { !recent.contains($0.title) && !isOld($0) }
        guard middle.count > 1, middle.reduce(0, { $0 + $1.videos.count }) < middle.count * 5 else { return days }
        return days.filter { recent.contains($0.title) } + [DayGroup(title: String(localized: "This week"), videos: middle.flatMap(\.videos))] + days.filter(isOld)
    }

    /// Videos in columns.
    private func grid(_ videos: [Video]) -> some View {
        TVGrid {
            ForEach(videos) { video in
                TVCard(video: video, onHide: { pager.remove(video.id) }).task { await pager.loadMore(after: video, api: session.api) }
            }
        }
    }

    /// Order and tags of the feed.
    private var filters: some View {
        TVRow {
            HStack(spacing: 18) {
                ArrangementMenu(scope: .feed, arrangement: $arrangement) { pager.reshuffle(); Task { await loadFeed() } }
                    .labelStyle(.iconOnly).buttonStyle(TVPillStyle(isSelected: arrangement != Arrangement()))
                if !tags.isEmpty {
                    chip(Text("All"), id: nil)
                    ForEach(tags) { chip(Text($0.name), id: $0.id) }
                }
            }
        }
    }

    /// One tag to choose.
    private func chip(_ title: Text, id: Int?) -> some View {
        Button { selected = id } label: { title }.buttonStyle(TVPillStyle(isSelected: selected == id)).accessibilityAddTraits(selected == id ? .isSelected : [])
    }

    /// Reloads every part of the page.
    private func reload() async {
        async let feed: Void = loadFeed()
        async let shelf: Void = loadStarted()
        async let planned: Void = loadDue()
        if let list = try? await session.api?.tags() { tags = list }
        _ = await (feed, shelf, planned)
        stage.propose((pager.isOffline ? downloads.items.first?.video : nil).map { TVStageItem($0) })
        stage.propose((started.first ?? due.first ?? pager.videos.first).map { TVStageItem($0) })
    }

    /// Reloads the feed in the chosen order.
    private func loadFeed() async {
        var arrangement = arrangement
        arrangement.byArrival = session.preferences.sortsByArrival
        if arrangement.order == .random { pager.reshuffle() }
        await pager.load(.feed(tags: selected.map { [$0] } ?? [], byArrival: arrangement.byArrival), arrangement: arrangement, api: session.api, keeps: selected == nil)
    }

    /// Reloads the videos whose time has come.
    private func loadDue() async {
        guard let api = session.api, let list = try? await later.videos(api) else { return }
        due = list.filter { (later.date($0) ?? .distantPast) <= .now }
    }

    /// Reloads the started videos.
    private func loadStarted() async {
        if let list = try? await session.api?.videos(.inProgress) { started = list.filter { !$0.isShort } }
    }
}

/// Searches YouTube through the server. Every search costs a request there, so it starts only when the text is confirmed.
struct TVSearchView: View {
    @Environment(Session.self) private var session
    @Environment(\.railExits) private var railExits
    @State private var stage = TVStageModel()
    @State private var text = ""
    @State private var videos: [Video] = []
    @State private var channels: [Channel] = []
    @State private var isLoading = false
    @State private var failure: String?
    @State private var running: Task<Void, Never>?
    @FocusState private var isTyping: Bool

    var body: some View {
        TVStagePage(stage: stage) {
            TVField(title: "Search YouTube", hint: Text("Search YouTube"), text: $text).focused($isTyping).autocorrectionDisabled().frame(maxWidth: 900).focusSection()
                .onSubmit { search() }
            if isLoading { ProgressView().frame(maxWidth: .infinity) }
            if let failure { ContentUnavailableView("Could not load", systemImage: "wifi.exclamationmark", description: Text(failure)) }
            if !channels.isEmpty { TVChannelRow(channels: channels) }
            TVGrid { ForEach(videos) { TVCard(video: $0) } }
        }
        .onAppear {
            stage.propose(TVStageItem(title: String(localized: "Search")))
            #if DEBUG
            // The simulator cannot type on the keyboard of the television.
            if text.isEmpty, let query = UserDefaults.standard.string(forKey: "search") {
                text = query
                search()
            }
            #endif
        }
        // Without results the field is the only thing to go to.
        .onChange(of: railExits, initial: true) { if railExits > 0, videos.isEmpty { Task { isTyping = true } } }
    }

    /// Loads the results.
    private func search() {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard let api = session.api, !query.isEmpty else { return }
        running?.cancel()
        running = Task {
            isLoading = true
            failure = nil
            do {
                let found = try await api.search(query)
                guard !Task.isCancelled else { return }
                videos = found.videos
                channels = Array(found.channels.prefix(8))
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
            }
            isLoading = false
        }
    }
}

/// Channels in one row.
struct TVChannelRow: View {
    let channels: [Channel]

    var body: some View {
        TVRow { HStack(alignment: .top, spacing: 36) { ForEach(channels) { TVChannelButton(channel: $0) } } }
    }
}

/// One channel, framed by the upright ring of the app icon.
struct TVChannelButton: View {
    let channel: Channel
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 22) {
            NavigationLink(value: TVRoute.channel(channel)) { RemoteImage(source: channel.thumbnail).frame(width: 170, height: 210) }
                .buttonStyle(TVRingStyle(shape: .rect(cornerRadius: 85), scale: 1.08)).focused($isFocused).accessibilityLabel(channel.title)
            Text(channel.title).font(.caption2.weight(.semibold)).lineLimit(1).opacity(isFocused ? 1 : 0.7).accessibilityHidden(true)
        }
        .frame(width: 200)
        .modifier(TVStaged(item: TVStageItem(channel), focus: $isFocused))
    }
}

/// What is live right now and the followed channels.
struct TVSubscriptionsView: View {
    @Environment(Session.self) private var session
    @State private var stage = TVStageModel()
    @State private var channels: [Channel] = []
    @State private var live: [Video] = []
    @State private var failure: String?

    var body: some View {
        TVStagePage(stage: stage) {
            if !live.isEmpty { TVShelf(title: Text("Live now"), videos: live) }
            if let failure { ContentUnavailableView("Could not load", systemImage: "wifi.exclamationmark", description: Text(failure)) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 30, alignment: .top)], spacing: 44) { ForEach(channels) { TVChannelButton(channel: $0) } }.padding(.trailing, TVStyle.trailing).focusSection()
        }
        .task {
            guard let api = session.api else { return }
            do { channels = try await api.channels(); failure = nil } catch { if !Task.isCancelled { failure = error.localizedDescription } }
            live = (try? await api.videos(.live))?.filter(\.isLive) ?? []
            stage.propose(live.first.map { TVStageItem($0) } ?? TVStageItem(title: String(localized: "Subscriptions")))
        }
    }
}

/// Everything the profile saved or already watched, one row for each list.
struct TVLibraryView: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    @Environment(Downloads.self) private var downloads
    @State private var stage = TVStageModel()
    @State private var lists: [String: [Video]] = [:]
    @State private var playlists: [Playlist] = []

    private static let listings: [(title: LocalizedStringResource, listing: APIClient.Listing)] = [
        ("Continue watching", .inProgress), ("Planned", .watchLater), ("History", .history), ("Liked videos", .liked), ("Shorts", .shorts),
    ]

    var body: some View {
        TVStagePage(stage: stage) {
            TVDownloadShelf()
            if !playlists.isEmpty {
                Text("Playlists").font(.headline)
                TVRow {
                    HStack(spacing: 18) {
                        ForEach(playlists) { playlist in
                            NavigationLink(value: TVRoute.videos(playlist.name, .playlist(playlist.id))) { HStack(spacing: 14) { Text(playlist.name); Text(verbatim: "\(playlist.videoCount)").opacity(0.6) } }.buttonStyle(TVPillStyle())
                        }
                    }
                }
            }
            ForEach(Self.listings, id: \.title.key) { entry in
                if let videos = lists[entry.title.key], !videos.isEmpty {
                    TVShelf(title: Text(entry.title), videos: Array(videos.prefix(12)), all: .videos(String(localized: entry.title), entry.listing))
                }
            }
        }
        .task { await load() }
        .onChange(of: player.isOpen) { _, open in if !open { Task { await load() } } }
    }

    /// Loads all rows from the server.
    private func load() async {
        stage.propose(downloads.items.first.map { TVStageItem($0.video) })
        guard let api = session.api else { return }
        if let found = try? await api.playlists() { playlists = found }
        for entry in Self.listings where entry.listing != .shorts || session.preferences.showsShorts {
            if let videos = try? await api.videos(entry.listing) { lists[entry.title.key] = videos }
            stage.propose(lists[entry.title.key]?.first.map { TVStageItem($0) })
        }
        stage.propose(TVStageItem(title: String(localized: "Library")))
    }
}

/// One channel with its videos, streams and playlists.
struct TVChannelView: View {
    enum Part: Hashable { case videos, live, playlists }

    @Environment(Session.self) private var session
    @State var channel: Channel
    @State private var stage = TVStageModel()
    @State private var part = Part.videos
    @State private var videos = VideoPager()
    @State private var live = VideoPager()
    @State private var playlists: [ChannelPlaylist] = []

    var body: some View {
        TVStagePage(stage: stage) {
            HStack(spacing: 18) {
                Avatar(source: channel.thumbnail, size: 60)
                choice("Videos", .videos)
                choice("Live", .live)
                if !playlists.isEmpty { choice("Playlists", .playlists) }
                Spacer().frame(width: 30)
                // The first button gets the focus, so this one must not be the first.
                Button(channel.followed ? "Following" : "Follow") { follow() }.buttonStyle(TVPillStyle())
            }
            .focusSection()
            switch part {
            case .videos: grid(videos, .channel(channel.id))
            case .live: grid(live, .channelLive(channel.id))
            case .playlists:
                TVGrid {
                    ForEach(playlists) { list in
                        VStack(alignment: .leading, spacing: 22) {
                            NavigationLink(value: TVRoute.videos(list.title, .channelPlaylist(list.id))) { RemoteImage(source: list.thumbnail ?? "").aspectRatio(16 / 9, contentMode: .fit) }
                                .buttonStyle(TVRingStyle(shape: .rect(cornerRadius: TVStyle.radius))).accessibilityLabel(list.title)
                            Text(list.title).font(.caption.weight(.semibold)).lineLimit(1).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .task {
            stage.propose(TVStageItem(channel))
            guard let api = session.api else { return }
            if let known = try? await api.channel(channel.id) { channel = known }
            playlists = (try? await api.channelPlaylists(channel.id)) ?? []
        }
    }

    /// One part to choose.
    private func choice(_ title: LocalizedStringKey, _ target: Part) -> some View {
        Button(title) { part = target }.buttonStyle(TVPillStyle(isSelected: part == target)).accessibilityAddTraits(part == target ? .isSelected : [])
    }

    /// The videos of one part.
    private func grid(_ pager: VideoPager, _ listing: APIClient.Listing) -> some View {
        VStack {
            TVPagerGrid(pager: pager, showsChannel: false)
            ListStatus(pager: pager) { Task { await pager.load(listing, api: session.api) } }
        }
        .task { if !pager.hasAsked { await pager.load(listing, api: session.api) } }
    }

    /// Follows the channel or stops that.
    private func follow() {
        let target = !channel.followed
        Task { if (try? await session.api?.follow(channel.id, target)) != nil { channel.followed = target } }
    }
}
