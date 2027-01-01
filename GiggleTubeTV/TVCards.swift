import SwiftUI

/// One video. The stage above tells the rest, so the card itself stays plain.
struct TVCard: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    let video: Video
    var showsChannel = true
    /// Called after an action that takes the video out of the list around it.
    var onHide: (() -> Void)?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Button { player.open(video, session: session) } label: { Thumbnail(video: video, radius: 0).overlay(alignment: .topTrailing) { TVDownloadBadge(id: video.id) } }
                .buttonStyle(TVRingStyle(shape: .rect(cornerRadius: TVStyle.radius))).focused($isFocused)
                .contextMenu { TVVideoMenu(video: video, showsChannel: showsChannel, onHide: onHide) }
                .accessibilityLabel(video.title)
            VStack(alignment: .leading, spacing: 2) {
                VideoTitle(video: video).font(.caption.weight(.semibold)).lineLimit(1)
                if showsChannel { Text(video.channelTitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
            .opacity(isFocused ? 1 : 0.7).accessibilityHidden(true)
        }
        .modifier(TVStaged(item: TVStageItem(video), focus: $isFocused))
    }
}

/// What a long press on a card offers.
struct TVVideoMenu: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    let video: Video
    let showsChannel: Bool
    var onHide: (() -> Void)?

    var body: some View {
        if showsChannel, let id = video.channelId {
            Button("Open channel", systemImage: "person.crop.rectangle") { player.requestedChannel = Channel(id: id, title: video.channelTitle, thumbnail: video.channelThumbnail) }
        }
        Menu("Show later", systemImage: "clock") { LaterItems(video: video) { if case .success(true) = $0 { onHide?() } } }
        DownloadButton(video: video)
        if !video.external {
            Button(video.watched ? "Mark as unwatched" : "Mark as watched", systemImage: video.watched ? "eye.slash" : "eye") {
                run { try await $0.setWatched(video.id, !video.watched) }
            }
            if onHide != nil { Button("Hide from feed", systemImage: "archivebox", role: .destructive) { run { try await $0.archive(video.id) } } }
        }
    }

    /// Runs one server action and takes the video out of the list.
    private func run(_ action: @escaping (APIClient) async throws -> Void) {
        guard let api = session.api else { return }
        Task { if (try? await action(api)) != nil { withAnimation { onHide?() } } }
    }
}

/// Cards in four columns.
struct TVGrid<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 40, alignment: .top), count: 4), spacing: 44) { content }.padding(.trailing, TVStyle.trailing).focusSection()
    }
}

/// A row of videos that scrolls sideways.
struct TVShelf: View {
    let title: Text
    let videos: [Video]
    /// Leads to the complete list.
    var all: TVRoute?
    var onHide: ((Video) -> Void)?
    var onAppear: ((Video) async -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            title.font(.headline)
            TVRow {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(videos) { video in
                        TVCard(video: video, onHide: onHide.map { hide in { hide(video) } }).frame(width: 370).task { await onAppear?(video) }
                    }
                    if let all {
                        TVAllCard(route: all)
                    }
                }
            }
        }
    }
}

/// The last card of a row, which leads to the complete list.
struct TVAllCard: View {
    let route: TVRoute

    var body: some View {
        NavigationLink(value: route) { Label("Show all", systemImage: "arrow.right").font(.callout.weight(.semibold)).frame(width: 260, height: 208).background(.white.opacity(0.1)) }
            .buttonStyle(TVRingStyle(shape: .rect(cornerRadius: TVStyle.radius)))
    }
}

/// Any listing as a grid.
struct TVListView: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    let title: String
    let listing: APIClient.Listing
    @State private var pager = VideoPager()
    @State private var stage = TVStageModel()

    var body: some View {
        TVStagePage(stage: stage) {
            Text(title).font(.headline)
            TVPagerGrid(pager: pager)
            ListStatus(pager: pager) { Task { await load() } }
        }
        .task { if !pager.hasAsked { await load() } }
        .onChange(of: player.isOpen) { _, open in if !open, listing == .inProgress || listing == .history { Task { await load() } } }
    }

    /// Loads the first page.
    private func load() async {
        await pager.load(listing, api: session.api)
        stage.propose(pager.videos.first.map { TVStageItem($0) } ?? TVStageItem(title: title))
    }
}

/// The videos of a pager, which loads more towards the end.
struct TVPagerGrid: View {
    @Environment(Session.self) private var session
    let pager: VideoPager
    var showsChannel = true
    var hides = false

    var body: some View {
        TVGrid {
            ForEach(pager.videos) { video in
                TVCard(video: video, showsChannel: showsChannel, onHide: hides ? { pager.remove(video.id) } : nil)
                    .task { await pager.loadMore(after: video, api: session.api) }
            }
        }
    }
}
