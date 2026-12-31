import SwiftUI

/// Shows any listing as compact rows.
struct VideoListView: View {
    @Environment(Session.self) private var session
    let title: String
    let listing: APIClient.Listing
    var playlist: Playlist?
    @Environment(PlayerModel.self) private var player
    @State private var pager = VideoPager()

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                RowGrid {
                    ForEach(pager.videos) { video in
                        VideoRow(video: video).task { await pager.loadMore(after: video, api: session.api) }
                    }
                }
                ListStatus(pager: pager) { Task { await pager.load(listing, api: session.api) } }
            }
            .padding(14)
        }
        .refreshable { await pager.load(listing, api: session.api) }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        // Watching changes these two lists.
        .onChange(of: player.isExpanded) { _, expanded in
            if !expanded, listing == .inProgress || listing == .history { Task { await pager.load(listing, api: session.api) } }
        }
        .task { if pager.videos.isEmpty { await pager.load(listing, api: session.api) } }
    }
}
