import SwiftUI

/// A full width entry, as on the start page.
struct VideoCard: View {
    @Environment(PlayerModel.self) private var player
    let video: Video
    var showsChannel = true
    var onHide: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { player.open(video) } label: { Thumbnail(video: video) }.buttonStyle(.plain).hoverEffect(.lift)
            HStack(alignment: .top, spacing: 12) {
                if showsChannel { ChannelLink(video: video) { Avatar(source: video.channelThumbnail) } }
                Button { player.open(video) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        VideoTitle(video: video).font(.subheadline.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                        VideoFacts(video: video, showsChannel: showsChannel)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain)
                VideoMenu(video: video, onHide: onHide)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// The lines below a title: the channel with the views, then the age on a line of its own, so that a long name never pushes it away.
/// Without a channel the views and the age share one line.
struct VideoFacts: View {
    let video: Video
    var showsChannel = true

    var body: some View {
        Group {
            if showsChannel, !video.channelTitle.isEmpty {
                HStack(spacing: 4) {
                    Text(video.channelTitle)
                    // A long name gives way, the views stay whole.
                    if let views = Format.views(video) {
                        Text(verbatim: "·").accessibilityHidden(true)
                        Text(views).layoutPriority(1)
                    }
                }
                if let age = Format.age(video) { Text(age) }
            } else { Text(Format.subtitle(video, channel: false)) }
        }
        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }
}

/// A compact entry with the still on the left.
struct VideoRow: View {
    @Environment(PlayerModel.self) private var player
    let video: Video
    var onHide: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { player.open(video) } label: {
                HStack(alignment: .top, spacing: 12) {
                    Thumbnail(video: video, radius: 9).frame(width: 150)
                    VStack(alignment: .leading, spacing: 3) {
                        VideoTitle(video: video).font(.subheadline.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                        VideoFacts(video: video)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            VideoMenu(video: video, onHide: onHide)
        }
    }
}

/// Leads from a video to its channel, or does nothing when the channel is unknown.
struct ChannelLink<Label: View>: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.isInsidePlayer) private var isInsidePlayer
    let video: Video
    @ViewBuilder var label: Label

    var body: some View {
        if let id = video.channelId {
            let channel = Channel(id: id, title: video.channelTitle, thumbnail: video.channelThumbnail, subscribers: video.channelSubscribers)
            Group {
                if isInsidePlayer { Button { player.requestedChannel = channel } label: { label } } else { NavigationLink(value: Route.channel(channel)) { label } }
            }
            .buttonStyle(.plain).accessibilityLabel(video.channelTitle)
        } else { label }
    }
}

extension EnvironmentValues {
    /// The player has no navigation stack, so links to channels leave it first.
    @Entry var isInsidePlayer = false
}

/// The three dots next to a video.
struct VideoMenu: View {
    @Environment(Session.self) private var session
    @Environment(Discover.self) private var discover
    @Environment(PlayerModel.self) private var player
    @Environment(\.isInsidePlayer) private var isInsidePlayer
    let video: Video
    /// Called after an action that removes the video from the list around it.
    var onHide: (() -> Void)?
    @State private var showsPlaylists = false
    @State private var picksTime = false
    @State private var failure: String?

    var body: some View {
        Menu {
            queueItems
            Menu("Show later", systemImage: "clock") { LaterItems(video: video, pick: { picksTime = true }, done: scheduled) }
            Button("Save to playlist", systemImage: "text.badge.plus") { showsPlaylists = true }
            DownloadButton(video: video)
            ShareLink(item: URL(string: "https://youtu.be/\(video.id)")!)
            // Inside the player every entry stands below "Up next", whatever its source is.
            if isInsidePlayer || discover.suggests(video) {
                Button("Not interested", systemImage: "hand.thumbsdown") { withAnimation { player.reject(video) } }
            }
            if isInsidePlayer || video.external || discover.suggests(video), let id = video.channelId { SuggestChannelButton(id: id, title: video.channelTitle) }
            if !video.external {
                Button(video.watched ? "Mark as unwatched" : "Mark as watched", systemImage: video.watched ? "eye.slash" : "eye") {
                    run(hides: !video.watched) { try await $0.setWatched(video.id, !video.watched) }
                }
                if onHide != nil {
                    Button("Hide from feed", systemImage: "archivebox", role: .destructive) { run(hides: true) { try await $0.archive(video.id) } }
                }
            }
        } label: {
            Image(systemName: "ellipsis").rotationEffect(.degrees(90)).frame(width: 28, height: 32).contentShape(.rect)
        }
        .foregroundStyle(.secondary)
        .accessibilityLabel("More")
        .sheet(isPresented: $showsPlaylists) { PlaylistPicker(video: video) }
        .sheet(isPresented: $picksTime) { LaterPicker(video: video, done: scheduled) }
        .alert("That did not work", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {} message: { Text(failure ?? "") }
    }

    /// Lines the video up or takes it out again. A video that has not begun yet cannot follow another one.
    @ViewBuilder private var queueItems: some View {
        if !video.isUpcoming, video.id != player.video?.id {
            let isQueued = player.queue.contains(video.id)
            if !isQueued || player.queue.videos.first?.id != video.id {
                Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { withAnimation { player.enqueue(video, first: true) } }
            }
            if isQueued {
                Button("Remove from queue", systemImage: "minus.circle") { withAnimation { player.dequeue(video) } }
            } else {
                Button("Add to end of queue", systemImage: "text.append") { withAnimation { player.enqueue(video, first: false) } }
            }
        }
    }

    /// Takes a video that was put off out of the list around it.
    private func scheduled(_ result: Result<Bool, any Error>) {
        switch result {
        case .success(let isQueued): if isQueued { withAnimation { onHide?() } }
        case .failure(let error): failure = error.localizedDescription
        }
    }

    /// Runs one server action and reports a failure.
    private func run(hides: Bool = false, _ action: @escaping (APIClient) async throws -> Void) {
        guard let api = session.api else { return }
        Task {
            do {
                try await action(api)
                if hides { withAnimation { onHide?() } }
            } catch { failure = error.localizedDescription }
        }
    }
}

/// Stops the suggestions of a channel or allows them again.
struct SuggestChannelButton: View {
    @Environment(Discover.self) private var discover
    @Environment(PlayerModel.self) private var player
    let id: String
    let title: String

    var body: some View {
        if discover.hidesChannel(id) {
            Button("Suggest this channel again", systemImage: "checkmark.circle") { discover.showChannel(id) }
        } else {
            Button("Do not suggest this channel", systemImage: "nosign") { withAnimation { player.rejectChannel(id, title: title) } }
        }
    }
}

/// Adds a video to playlists or removes it.
struct PlaylistPicker: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    let video: Video
    @State private var playlists: [Playlist] = []
    @State private var name = ""
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(playlists) { playlist in
                        Button { toggle(playlist) } label: {
                            HStack {
                                Text(playlist.name)
                                Spacer()
                                Image(systemName: playlist.hasVideo ? "checkmark.circle.fill" : "circle").foregroundStyle(playlist.hasVideo ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
                Section {
                    HStack {
                        TextField("New playlist", text: $name).onSubmit(create)
                        Button("Create", action: create).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } footer: { if let failure { Text(failure).foregroundStyle(.red) } }
            }
            .navigationTitle("Save to playlist").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task { await reload() }
    }

    /// Loads the playlists with their marks.
    private func reload() async {
        do { playlists = try await session.api?.playlists(containing: video.id) ?? [] } catch { failure = error.localizedDescription }
    }

    /// Adds or removes the video.
    private func toggle(_ playlist: Playlist) {
        Task {
            do {
                if video.external { _ = try await session.api?.details(video.id) }
                try await session.api?.setPlaylist(playlist.id, video: video.id, included: !playlist.hasVideo)
            } catch { failure = error.localizedDescription }
            await reload()
        }
    }

    /// Creates a playlist from the entered name.
    private func create() {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        name = ""
        Task {
            do { try await session.api?.createPlaylist(title) } catch { failure = error.localizedDescription }
            await reload()
        }
    }
}
