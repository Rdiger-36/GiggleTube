import SwiftUI

/// Everything the profile saved or already watched.
struct LibraryView: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @State private var recent: [Video] = []
    @State private var playlists: [Playlist] = []

    var body: some View {
        List {
            if !recent.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(recent.prefix(20)) { video in
                                Button { player.open(video) } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Thumbnail(video: video, radius: 9)
                                        Text(video.title).font(.caption).lineLimit(2).multilineTextAlignment(.leading)
                                    }
                                    .frame(width: 150)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .listRowInsets(.init()).listRowBackground(Color.clear)
                } header: { Text("Recently watched") }
            }
            Section {
                link("History", "clock.arrow.circlepath", .history)
                NavigationLink(value: Route.discover) { Label("Discover", systemImage: "sparkles") }
                NavigationLink(value: Route.scheduled) { Label("Planned", systemImage: "clock") }
                NavigationLink(value: Route.downloads) { Label("Downloads", systemImage: "arrow.down.circle") }
                link("Liked videos", "hand.thumbsup", .liked)
                link("Continue watching", "play.circle", .inProgress)
            }
            if !playlists.isEmpty {
                Section("Playlists") {
                    ForEach(playlists) { playlist in
                        NavigationLink(value: Route.playlist(playlist)) {
                            Label { Text(playlist.name) } icon: { Image(systemName: "list.and.film") }.badge(playlist.videoCount)
                        }
                    }
                }
            }
        }
        .navigationTitle("Library").toolbarTitleDisplayMode(.inlineLarge)
        .refreshable { await reload() }
        .task { await reload() }
        .onChange(of: player.isExpanded) { _, expanded in if !expanded { Task { await reload() } } }
    }

    /// One entry that opens a listing.
    private func link(_ title: LocalizedStringResource, _ symbol: String, _ listing: APIClient.Listing) -> some View {
        NavigationLink(value: Route.videos(String(localized: title), listing)) { Label { Text(title) } icon: { Image(systemName: symbol) } }
    }

    /// Loads the history shelf and the playlists.
    private func reload() async {
        guard let api = session.api else { return }
        async let lists = api.playlists()
        if let list = try? await api.videos(.history) { recent = list }
        if let lists = try? await lists { playlists = lists }
    }
}
