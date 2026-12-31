import SwiftUI

/// Shows any listing as compact rows.
struct VideoListView: View {
    @Environment(Session.self) private var session
    let title: String
    let listing: APIClient.Listing
    var playlist: Playlist?
    @State private var pager = VideoPager()

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                ForEach(pager.videos) { video in
                    VideoRow(video: video).task { await pager.loadMore(after: video, api: session.api) }
                }
                ListStatus(pager: pager) { Task { await pager.load(listing, api: session.api) } }
            }
            .padding(14)
        }
        .refreshable { await pager.load(listing, api: session.api) }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task { if pager.videos.isEmpty { await pager.load(listing, api: session.api) } }
    }
}
