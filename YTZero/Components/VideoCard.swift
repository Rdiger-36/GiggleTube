import SwiftUI

/// The still of a video with its length and the watched share.
struct Thumbnail: View {
    @Environment(Session.self) private var session
    @Environment(Branding.self) private var branding
    let video: Video
    var radius: Double = 12

    var body: some View {
        let style = video.watched ? session.preferences.watchedStyle : "progress"
        let generation = branding.generation
        RemoteImage(source: branding.entry(video.id).thumbnail ?? video.thumbnail)
            .grayscale(style == "grayscale" ? 1 : 0)
            .opacity(style == "dimmed" || style == "badge_dimmed" ? 0.45 : 1)
            .background(.black)
            .task(id: "\(video.id) \(generation)") { await branding.load(video.id, session: session) }
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if style == "badge_dimmed" { Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.white, .black.opacity(0.6)) }
            }
            .overlay(alignment: .bottomTrailing) {
                if let badge {
                    Text(badge).font(.caption2.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(video.isLive ? AnyShapeStyle(.red) : AnyShapeStyle(.black.opacity(0.75)), in: .rect(cornerRadius: 5))
                        .foregroundStyle(.white).padding(7)
                }
            }
            .overlay(alignment: .bottom) {
                if let progress = video.progress {
                    GeometryReader { box in
                        Rectangle().fill(.white.opacity(0.35))
                        Rectangle().fill(.tint).modifier(TimelineTint()).frame(width: box.size.width * progress)
                    }
                    .frame(height: 3)
                }
            }
            .clipShape(.rect(cornerRadius: radius))
    }

    private var badge: String? {
        if video.isLive { return String(localized: "LIVE") }
        if video.isUpcoming { return String(localized: "UPCOMING") }
        return video.duration.flatMap { $0.isEmpty ? nil : $0 }
    }
}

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
                        Text(Format.subtitle(video, channel: showsChannel)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
                        Text(Format.subtitle(video)).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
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
    let video: Video
    /// Called after an action that removes the video from the list around it.
    var onHide: (() -> Void)?
    @State private var showsPlaylists = false
    @State private var picksTime = false
    @State private var failure: String?

    var body: some View {
        Menu {
            Menu("Show later", systemImage: "clock") { LaterItems(video: video, pick: { picksTime = true }, done: scheduled) }
            Button("Save to playlist", systemImage: "text.badge.plus") { showsPlaylists = true }
            DownloadButton(video: video)
            ShareLink(item: URL(string: "https://youtu.be/\(video.id)")!)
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
