import SwiftUI

/// The start page: tags, started videos and the feed.
struct FeedView: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @State private var pager = VideoPager()
    @State private var started: [Video] = []
    @State private var tags: [Tag] = []
    @State private var selected: Int?
    @State private var showsSettings = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if !tags.isEmpty { chips }
                if !started.isEmpty, selected == nil { shelf }
                if session.preferences.isOn("feed_day_dividers") {
                    ForEach(DayGroup.split(pager.videos, byArrival: session.preferences.sortsByArrival)) { day in
                        Text(day.title).font(.title3.weight(.bold)).padding(.horizontal, 14).accessibilityAddTraits(.isHeader)
                        cards(day.videos)
                    }
                } else { cards(pager.videos) }
                ListStatus(pager: pager, empty: "You are all caught up") { Task { await reload() } }
            }
            .padding(.vertical, 8)
        }
        .refreshable { await reload() }
        .navigationTitle(Text(verbatim: "YT Zero"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Settings", systemImage: "person.crop.circle") { showsSettings = true } }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .task(id: [selected ?? -1, session.listRevision]) { await reload() }
        .onChange(of: player.isExpanded) { _, expanded in if !expanded { Task { await loadStarted() } } }
    }

    /// The cards of a part of the feed.
    private func cards(_ videos: [Video]) -> some View {
        CardGrid {
            ForEach(videos) { video in
                VideoCard(video: video) { pager.remove(video.id) }
                    .task { await pager.loadMore(after: video, api: session.api) }
            }
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(Text("All"), id: nil)
                ForEach(tags) { chip(Text($0.name), id: $0.id) }
            }
            .padding(.horizontal, 14)
        }
    }

    /// One filter button.
    private func chip(_ title: Text, id: Int?) -> some View {
        Button { selected = id } label: { title.font(.subheadline.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 7) }
            .background(selected == id ? AnyShapeStyle(.white) : AnyShapeStyle(.fill.tertiary), in: .rect(cornerRadius: 9))
            .foregroundStyle(selected == id ? .black : .white)
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected == id ? .isSelected : [])
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Continue watching").font(.headline).padding(.horizontal, 14)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(started) { video in
                        Button { player.open(video) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Thumbnail(video: video)
                                VideoTitle(video: video).font(.caption.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            .frame(width: 200)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
            }
        }
    }

    /// Reloads every part of the page.
    private func reload() async {
        async let feed: Void = pager.load(.feed(tags: selected.map { [$0] } ?? [], byArrival: session.preferences.sortsByArrival), api: session.api)
        async let shelf: Void = loadStarted()
        if let list = try? await session.api?.tags() { tags = list }
        _ = await (feed, shelf)
    }

    /// Reloads the started videos.
    private func loadStarted() async {
        if let list = try? await session.api?.videos(.inProgress) { withAnimation { started = list.filter { !$0.isShort } } }
    }
}
