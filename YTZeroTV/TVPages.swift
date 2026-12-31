import SwiftUI

/// The start page: tags, planned and started videos and the feed.
struct TVHomeView: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    @Environment(Later.self) private var later
    @State private var pager = VideoPager(keptAs: "feed")
    @State private var started: [Video] = []
    @State private var due: [Video] = []
    @State private var tags: [Tag] = []
    @State private var selected: Int?
    @State private var loaded: [Int]?
    @StoredArrangement(.feed) private var arrangement

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 56) {
                filters
                if !due.isEmpty, selected == nil { TVShelf(title: "Planned for now", videos: due) }
                if !started.isEmpty, selected == nil { TVShelf(title: "Continue watching", videos: started) }
                TVPagerGrid(pager: pager, hides: true)
                ListStatus(pager: pager, empty: "You are all caught up") { Task { await reload() } }
            }
        }
        .scrollClipDisabled()
        // Coming back keeps the list, as in the app for the iPhone.
        .task(id: [selected ?? -1, session.listRevision]) {
            let wanted = [selected ?? -1, session.listRevision]
            guard loaded != wanted else { return }
            await reload()
            if !Task.isCancelled, pager.failure == nil { loaded = wanted }
        }
        .onChange(of: arrangement) { Task { await loadFeed() } }
        .onChange(of: later.revision) { Task { await loadDue() } }
        .onChange(of: player.isOpen) { _, open in if !open { Task { await loadStarted(); await loadDue() } } }
    }

    /// Tags, order and a way to load the page again.
    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 24) {
                Button("Reload", systemImage: "arrow.clockwise") { pager.reshuffle(); Task { await reload() } }.labelStyle(.iconOnly)
                ArrangementMenu(scope: .feed, arrangement: $arrangement) { pager.reshuffle(); Task { await loadFeed() } }.labelStyle(.iconOnly)
                if !tags.isEmpty {
                    chip(Text("All"), id: nil)
                    ForEach(tags) { chip(Text($0.name), id: $0.id) }
                }
            }
            // The accent color would be hard to read on the dark buttons.
            .tint(.white)
        }
        .scrollClipDisabled().focusSection()
    }

    /// One tag to choose.
    private func chip(_ title: Text, id: Int?) -> some View {
        Button { selected = id } label: { if selected == id { Label { title } icon: { Image(systemName: "checkmark") } } else { title } }
            .accessibilityAddTraits(selected == id ? .isSelected : [])
    }

    /// Reloads every part of the page.
    private func reload() async {
        async let feed: Void = loadFeed()
        async let shelf: Void = loadStarted()
        async let planned: Void = loadDue()
        if let list = try? await session.api?.tags() { tags = list }
        _ = await (feed, shelf, planned)
    }

    /// Reloads the feed in the chosen order.
    private func loadFeed() async {
        var arrangement = arrangement
        arrangement.byArrival = session.preferences.sortsByArrival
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

/// Searches YouTube through the server.
struct TVSearchView: View {
    @Environment(Session.self) private var session
    @State private var text = ""
    @State private var videos: [Video] = []
    @State private var channels: [Channel] = []
    @State private var isLoading = false
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 50) {
                if isLoading { ProgressView().frame(maxWidth: .infinity) }
                if let failure { ContentUnavailableView("Could not load", systemImage: "wifi.exclamationmark", description: Text(failure)) }
                if !channels.isEmpty { TVChannelRow(channels: channels) }
                TVGrid { ForEach(videos) { TVCard(video: $0) } }
            }
        }
        .scrollClipDisabled()
        .searchable(text: $text, prompt: "Search YouTube")
        // Every search costs the server a request to YouTube, so it waits until the typing pauses.
        .task(id: text) {
            let query = text.trimmingCharacters(in: .whitespaces)
            guard query.count > 2 else { videos = []; channels = []; return }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { await search(query) }
        }
    }

    /// Loads the results.
    private func search(_ query: String) async {
        guard let api = session.api else { return }
        isLoading = true
        failure = nil
        do {
            let found = try await api.search(query)
            guard !Task.isCancelled else { return }
            videos = found.videos
            channels = Array(found.channels.prefix(8))
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        isLoading = false
    }
}

/// Channels as round pictures in one row.
struct TVChannelRow: View {
    let channels: [Channel]

    var body: some View {
        ScrollView(.horizontal) { HStack(alignment: .top, spacing: 40) { ForEach(channels) { TVChannelButton(channel: $0) } } }.scrollClipDisabled().focusSection()
    }
}

/// One channel to open.
struct TVChannelButton: View {
    let channel: Channel

    var body: some View {
        NavigationLink(value: TVRoute.channel(channel)) {
            VStack(spacing: 16) {
                Avatar(source: channel.thumbnail, size: 170).hoverEffect(.highlight)
                Text(channel.title).font(.caption).lineLimit(1)
            }
            .frame(width: 220)
        }
        .buttonStyle(.borderless).buttonBorderShape(.circle)
    }
}

/// The followed channels and what is live right now.
struct TVSubscriptionsView: View {
    @Environment(Session.self) private var session
    @State private var channels: [Channel] = []
    @State private var live: [Video] = []
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 50) {
                if !live.isEmpty { TVShelf(title: "Live now", videos: live) }
                if let failure { ContentUnavailableView("Could not load", systemImage: "wifi.exclamationmark", description: Text(failure)) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 40, alignment: .top)], spacing: 50) { ForEach(channels) { TVChannelButton(channel: $0) } }.focusSection()
            }
        }
        .scrollClipDisabled()
        .task {
            guard let api = session.api else { return }
            do { channels = try await api.channels(); failure = nil } catch { if !Task.isCancelled { failure = error.localizedDescription } }
            live = (try? await api.videos(.live))?.filter(\.isLive) ?? []
        }
    }
}

/// Everything the profile saved or already watched.
struct TVLibraryView: View {
    @Environment(Session.self) private var session
    @State private var playlists: [Playlist] = []

    var body: some View {
        List {
            Section {
                link("Continue watching", "play.circle", .inProgress)
                link("Planned", "clock", .watchLater)
                link("History", "clock.arrow.circlepath", .history)
                link("Liked videos", "hand.thumbsup", .liked)
                if session.preferences.showsShorts { link("Shorts", "bolt", .shorts) }
            }
            if !playlists.isEmpty {
                Section("Playlists") {
                    ForEach(playlists) { playlist in
                        NavigationLink(value: TVRoute.videos(playlist.name, .playlist(playlist.id))) { LabeledContent(playlist.name, value: "\(playlist.videoCount)") }
                    }
                }
            }
        }
        .frame(maxWidth: 1100)
        .task { playlists = (try? await session.api?.playlists()) ?? [] }
    }

    /// One entry that opens a listing.
    private func link(_ title: LocalizedStringResource, _ symbol: String, _ listing: APIClient.Listing) -> some View {
        NavigationLink(value: TVRoute.videos(String(localized: title), listing)) { Label { Text(title) } icon: { Image(systemName: symbol) } }
    }
}

/// One channel with its videos, streams and playlists.
struct TVChannelView: View {
    enum Part: Hashable { case videos, live, playlists }

    @Environment(Session.self) private var session
    @State var channel: Channel
    @State private var part = Part.videos
    @State private var videos = VideoPager()
    @State private var live = VideoPager()
    @State private var playlists: [ChannelPlaylist] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 44) {
                HStack(spacing: 36) {
                    Avatar(source: channel.thumbnail, size: 150)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(channel.title).font(.title2.bold())
                        if let subscribers = channel.subscribers, !subscribers.isEmpty { Text("\(subscribers) subscribers").foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Button(channel.followed ? "Following" : "Follow", action: follow)
                }
                .focusSection()
                Picker("Content", selection: $part) {
                    Text("Videos").tag(Part.videos)
                    Text("Live").tag(Part.live)
                    if !playlists.isEmpty { Text("Playlists").tag(Part.playlists) }
                }
                .pickerStyle(.segmented)
                switch part {
                case .videos: grid(videos, .channel(channel.id))
                case .live: grid(live, .channelLive(channel.id))
                case .playlists:
                    TVGrid {
                        ForEach(playlists) { list in
                            NavigationLink(value: TVRoute.videos(list.title, .channelPlaylist(list.id))) {
                                VStack(alignment: .leading, spacing: 14) {
                                    RemoteImage(source: list.thumbnail ?? "").aspectRatio(16 / 9, contentMode: .fit).clipShape(.rect(cornerRadius: 16))
                                    Text(list.title).font(.callout).lineLimit(2, reservesSpace: true)
                                }
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .scrollClipDisabled()
        .task {
            guard let api = session.api else { return }
            if let known = try? await api.channel(channel.id) { channel = known }
            playlists = (try? await api.channelPlaylists(channel.id)) ?? []
        }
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
