import SwiftUI

/// The parts of a channel page.
nonisolated enum ChannelTab: String, CaseIterable, Sendable {
    case overview, videos, shorts, live, playlists, posts, about

    var title: LocalizedStringResource {
        switch self {
        case .overview: "Overview"
        case .videos: "Videos"
        case .shorts: "Shorts"
        case .live: "Live"
        case .playlists: "Playlists"
        case .posts: "Posts"
        case .about: "About"
        }
    }

    /// The parts that have something to show. Posts stay, because they may only be switched off.
    static func visible(shorts: Bool, live: Bool, playlists: Bool, about: Bool) -> [ChannelTab] {
        allCases.filter {
            switch $0 {
            case .shorts: shorts
            case .live: live
            case .playlists: playlists
            case .about: about
            default: true
            }
        }
    }
}

/// A channel with everything the server knows about it.
struct ChannelView: View {
    @Environment(Session.self) private var session
    @State var channel: Channel
    @State private var tab = ChannelTab.overview
    @State private var about: ChannelAbout?
    @State private var videos = VideoPager()
    @State private var shorts = VideoPager()
    @State private var live: [Video] = []
    @State private var playlists: [ChannelPlaylist] = []
    @State private var posts: [ChannelPost] = []
    @State private var postsFailure: String?
    @State private var loadsPosts = false
    @State private var known = false
    /// Whether the server is reading a channel it knew nothing about.
    @State private var fetches = false
    @AppStorage(DeviceSetting.readsForeignChannels) private var readsForeign = true

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18, pinnedViews: .sectionHeaders) {
                if let banner = about?.banner, !banner.isEmpty {
                    RemoteImage(source: banner).aspectRatio(6.2, contentMode: .fit).clipShape(.rect(cornerRadius: 12)).padding(.horizontal, 14)
                }
                header
                Section { content } header: { tabs }
            }
            .padding(.vertical, 8)
        }
        .refreshable { await load(refresh: true) }
        .navigationTitle(channel.title).navigationBarTitleDisplayMode(.inline)
        .task { if !known { await load() } }
        .task(id: "\(tab) \(known) \(showsPosts)") { if known, tab == .posts || tab == .overview, posts.isEmpty { await loadPosts() } }
    }

    /// Whether the profile has posts switched on.
    private var showsPosts: Bool { session.preferences.showsPosts }

    /// The buttons that switch between the parts.
    private var tabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ChannelTab.visible(shorts: session.preferences.showsShorts && !shorts.videos.isEmpty, live: !live.isEmpty, playlists: !playlists.isEmpty, about: about != nil), id: \.self) { entry in
                    Button { tab = entry } label: { Text(entry.title).font(.subheadline.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 7) }
                        .background(tab == entry ? AnyShapeStyle(.white) : AnyShapeStyle(Color(.secondarySystemBackground)), in: .rect(cornerRadius: 9))
                        .foregroundStyle(tab == entry ? .black : .white)
                        .buttonStyle(.plain).accessibilityAddTraits(tab == entry ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
        }
        .background(Color(.systemBackground))
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .overview: overview
        case .videos:
            CardGrid {
                ForEach(videos.videos) { video in
                    VideoCard(video: video, showsChannel: false).task { await videos.loadMore(after: video, api: session.api) }
                }
            }
            status
        case .shorts: ShortsGrid(pager: shorts)
        case .live: CardGrid { ForEach(live) { VideoCard(video: $0, showsChannel: false) } }
        case .playlists: VStack(spacing: 14) { ForEach(playlists) { PlaylistRow(playlist: $0) } }.padding(.horizontal, 14)
        case .posts: postList
        case .about: aboutText
        }
    }

    /// The newest of everything, each with a way to the rest.
    @ViewBuilder private var overview: some View {
        if !live.isEmpty { CardGrid { ForEach(live.prefix(1)) { VideoCard(video: $0, showsChannel: false) } } }
        if let newest = videos.videos.first {
            CardGrid { VideoCard(video: newest, showsChannel: false) }
            if videos.videos.count > 1 {
                heading("Videos", .videos)
                RowGrid(spacing: 14) { ForEach(videos.videos.dropFirst().prefix(4)) { VideoRow(video: $0) } }.padding(.horizontal, 14)
            }
        }
        if session.preferences.showsShorts, !shorts.videos.isEmpty {
            heading("Shorts", .shorts)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) { ForEach(shorts.videos.prefix(12)) { ShortCard(video: $0).frame(width: 130) } }.padding(.horizontal, 14)
            }
        }
        if !playlists.isEmpty {
            heading("Playlists", .playlists)
            VStack(spacing: 14) { ForEach(playlists.prefix(3)) { PlaylistRow(playlist: $0) } }.padding(.horizontal, 14)
        }
        if let post = posts.first {
            heading("Posts", .posts)
            PostCard(post: post).padding(.horizontal, 14)
        }
        if videos.videos.isEmpty { status }
    }

    /// What stands below or in place of the videos.
    @ViewBuilder private var status: some View {
        if fetches {
            VStack(spacing: 12) {
                ProgressView().controlSize(.large)
                Text("Your server is reading this channel").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(40)
        } else { ListStatus(pager: videos) { Task { await load() } } }
    }

    /// The title of a part of the overview.
    private func heading(_ title: LocalizedStringKey, _ target: ChannelTab) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Button("Show all") { tab = target }.font(.subheadline)
        }
        .padding(.horizontal, 14).padding(.top, 4)
    }

    @ViewBuilder private var postList: some View {
        if !showsPosts {
            ContentUnavailableView {
                Label("Posts are switched off", systemImage: "text.bubble")
            } description: { Text("Your profile does not load posts of channels yet.") } actions: {
                Button("Switch on") { session.set([Preferences.postsKey: "1"]) }.buttonStyle(.glass)
            }
        } else if !posts.isEmpty {
            VStack(spacing: 14) { ForEach(posts) { PostCard(post: $0) } }.padding(.horizontal, 14)
        } else if loadsPosts {
            ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(40)
        } else if let postsFailure {
            ContentUnavailableView {
                Label("Could not load", systemImage: "wifi.exclamationmark")
            } description: { Text(postsFailure) } actions: { Button("Try again") { Task { await loadPosts() } }.buttonStyle(.glass) }
        } else { ContentUnavailableView("No posts", systemImage: "text.bubble") }
    }

    private var aboutText: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(PostCard.linked(about?.description ?? "")).textSelection(.enabled)
            if let url = URL(string: "https://www.youtube.com/channel/\(channel.id)") { ShareLink("Share channel", item: url).buttonStyle(.glass) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Avatar(source: channel.thumbnail.isEmpty ? about?.avatar : channel.thumbnail, size: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Text(channel.title).font(.title2.bold()).lineLimit(2)
                    if let line = subtitle { Text(line).font(.footnote).foregroundStyle(.secondary) }
                    HStack(spacing: 8) {
                        FollowButton(channel: $channel).disabled(!known)
                        Menu { SuggestChannelButton(id: channel.id, title: channel.title) } label: {
                            Image(systemName: "ellipsis").frame(width: 36, height: 32).contentShape(.rect)
                        }
                        .foregroundStyle(.secondary).accessibilityLabel("More")
                    }
                    .padding(.top, 6)
                }
            }
            if let text = about?.description, !text.isEmpty {
                Button { tab = .about } label: { Text(text).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
    }

    private var subtitle: String? {
        let count = channel.subscribers ?? about?.subscriberCount
        let parts = [about?.handle ?? channel.handle, count.map { String(localized: "\($0) subscribers") }].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Loads the channel first, because the server may have to import it before it knows its videos.
    private func load(refresh: Bool = false) async {
        guard let api = session.api else { return }
        if let fresh = try? await api.channel(channel.id) { channel = fresh; known = true }
        async let profile = api.about(channel.id)
        async let streams = api.videos(.channelLive(channel.id))
        async let lists = api.channelPlaylists(channel.id)
        async let short: Void = shorts.load(.channelShorts(channel.id), api: api)
        await videos.load(.channel(channel.id), api: api)
        await short
        if let profile = try? await profile { about = profile }
        live = (try? await streams) ?? []
        if let lists = try? await lists { playlists = lists }
        // The server only reads followed channels by itself.
        if readsForeign || channel.followed, videos.videos.isEmpty, shorts.videos.isEmpty, videos.failure == nil {
            fetches = true
            try? await api.fetchNewest(ofChannel: channel.id)
            fetches = false
            guard !Task.isCancelled else { return }
            await videos.load(.channel(channel.id), api: api)
            await shorts.load(.channelShorts(channel.id), api: api)
        }
        if refresh { await loadPosts(refresh: true) }
    }

    /// Loads the posts, which the server reads from YouTube at the first time.
    private func loadPosts(refresh: Bool = false) async {
        guard showsPosts, let api = session.api, !loadsPosts else { return }
        loadsPosts = true
        postsFailure = nil
        do { posts = try await api.posts(channel.id, refresh: refresh) } catch { if !Task.isCancelled { postsFailure = error.localizedDescription } }
        loadsPosts = false
    }
}

/// Shorts side by side, with more loading at the end.
struct ShortsGrid: View {
    @Environment(Session.self) private var session
    let pager: VideoPager

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8, alignment: .top)], spacing: 14) {
            ForEach(pager.videos) { video in ShortCard(video: video).task { await pager.loadMore(after: video, api: session.api) } }
        }
        .padding(.horizontal, 14)
    }
}

/// A Short as a tall picture.
struct ShortCard: View {
    @Environment(PlayerModel.self) private var player
    let video: Video

    var body: some View {
        Button { player.open(video) } label: {
            VStack(alignment: .leading, spacing: 5) {
                RemoteImage(source: video.thumbnail).aspectRatio(9 / 16, contentMode: .fit).clipShape(.rect(cornerRadius: 10))
                VideoTitle(video: video).font(.caption.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A playlist of a channel.
struct PlaylistRow: View {
    let playlist: ChannelPlaylist

    var body: some View {
        NavigationLink(value: Route.channelPlaylist(playlist)) {
            HStack(alignment: .top, spacing: 12) {
                RemoteImage(source: playlist.thumbnail ?? "").aspectRatio(16 / 9, contentMode: .fit).clipShape(.rect(cornerRadius: 9)).frame(width: 150)
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.title).font(.subheadline.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                    if let count = playlist.videoCount { Text(count).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// One post with its pictures, its poll or its video.
struct PostCard: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    let post: ChannelPost

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(post.publishedText).font(.caption).foregroundStyle(.secondary)
            if !post.text.isEmpty { Text(Self.linked(post.text)).font(.subheadline).textSelection(.enabled) }
            if post.images.count == 1 { self.picture(post.images[0]) } else if !post.images.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(post.images, id: \.self) { self.picture($0).frame(height: 240) } }
                }
            }
            if let attachment = post.attachment { self.attachment(attachment) }
            HStack(spacing: 16) {
                if !post.likeCount.isEmpty { Label(Int(post.likeCount).map(Format.count) ?? post.likeCount, systemImage: "hand.thumbsup").foregroundStyle(.secondary) }
                Spacer()
                if let url = URL(string: post.url), url.scheme == "https" { ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Share") }
            }
            .font(.footnote)
        }
        .padding(14).background(.fill.quaternary, in: .rect(cornerRadius: 14))
    }

    /// One picture in its own shape. Very tall ones are cut.
    private func picture(_ picture: ChannelPost.Picture) -> some View {
        let shape = if let width = picture.width, let height = picture.height, height > 0 { width / height } else { 1.0 }
        return RemoteImage(source: picture.url).aspectRatio(max(0.7, shape), contentMode: .fit).clipShape(.rect(cornerRadius: 10))
    }

    /// What hangs on the post.
    @ViewBuilder private func attachment(_ item: ChannelPost.Attachment) -> some View {
        if item.type == "poll" {
            // Votes need an account at YouTube, so the choices are only shown.
            ForEach(item.choices ?? [], id: \.self) { choice in
                HStack {
                    Text(choice.text)
                    Spacer()
                    if let votes = choice.votes { Text(votes).foregroundStyle(.secondary) }
                }
                .font(.footnote).padding(10).background(.fill.tertiary, in: .rect(cornerRadius: 9))
            }
        } else if item.type == "video", let id = item.id {
            Button { open(id) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    RemoteImage(source: item.thumbnail ?? "").aspectRatio(16 / 9, contentMode: .fit).clipShape(.rect(cornerRadius: 10))
                    Text(item.title).font(.footnote.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else if item.type == "playlist", let id = item.id {
            PlaylistRow(playlist: ChannelPlaylist(playlistId: id, title: item.title, thumbnail: item.thumbnail))
        }
    }

    /// Opens the attached video, which the server may have to look up first.
    private func open(_ id: String) {
        if let video = post.localVideo { return player.open(video) }
        Task { if let video = try? await session.api?.details(id).video { player.open(video) } }
    }

    /// Makes the addresses in a text tappable. Links to videos open in this app.
    static func linked(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, let range = Range(match.range, in: text), let target = Range(range, in: result) else { continue }
            result[target].link = VideoLink(url.absoluteString)?.appURL ?? url
        }
        return result
    }
}

/// Follows or unfollows a channel.
struct FollowButton: View {
    @Environment(Session.self) private var session
    @Binding var channel: Channel
    @State private var busy = false

    var body: some View {
        Button {
            busy = true
            Task {
                let target = !channel.followed
                if (try? await session.api?.follow(channel.id, target)) != nil { channel.followed = target }
                busy = false
            }
        } label: {
            Text(channel.followed ? "Following" : "Follow").font(.subheadline.weight(.semibold))
                .foregroundStyle(channel.followed ? Color.primary : Color(.systemBackground))
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(channel.followed ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.primary), in: .capsule)
                // Belongs to the label, otherwise only the text itself can be tapped. Reaches over the edge for the finger.
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }
}
