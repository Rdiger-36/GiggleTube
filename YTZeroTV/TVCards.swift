import SwiftUI

/// One video as a card that rises when the remote reaches it.
struct TVCard: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    let video: Video
    var showsChannel = true
    /// Called after an action that takes the video out of the list around it.
    var onHide: (() -> Void)?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button { player.open(video, session: session) } label: { Thumbnail(video: video, radius: 16) }
                .buttonStyle(.card).focused($isFocused)
                .contextMenu { TVVideoMenu(video: video, showsChannel: showsChannel, onHide: onHide) }
                .accessibilityLabel(video.title)
            VStack(alignment: .leading, spacing: 4) {
                VideoTitle(video: video).font(.callout.weight(.medium)).lineLimit(2, reservesSpace: true).foregroundStyle(isFocused ? .primary : .secondary)
                Text(Format.subtitle(video, channel: showsChannel)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            // The card grows over its frame, so the text makes room.
            .offset(y: isFocused ? 10 : 0).animation(.easeOut(duration: 0.15), value: isFocused)
            .accessibilityHidden(true)
        }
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
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 48, alignment: .top), count: 4), spacing: 56) { content }
            .focusSection()
    }
}

/// A row of videos that scrolls sideways.
struct TVShelf: View {
    let title: LocalizedStringKey
    let videos: [Video]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(title).font(.headline)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 48) { ForEach(videos) { TVCard(video: $0).frame(width: 400) } }
            }
            .scrollClipDisabled().focusSection()
        }
    }
}

/// Any listing as a grid.
struct TVListView: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    let title: String
    let listing: APIClient.Listing
    @State private var pager = VideoPager()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                Text(title).font(.title2.bold())
                TVPagerGrid(pager: pager)
                ListStatus(pager: pager) { Task { await load() } }
            }
        }
        .scrollClipDisabled()
        .task { if pager.videos.isEmpty { await load() } }
        .onChange(of: player.isOpen) { _, open in if !open, listing == .inProgress || listing == .history { Task { await load() } } }
    }

    /// Loads the first page.
    private func load() async { await pager.load(listing, api: session.api) }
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
