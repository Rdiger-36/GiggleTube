import SwiftUI

/// The start page: tags, started videos and the feed.
struct FeedView: View {
    /// Changes when the user taps the entry of the open start page again.
    let refreshes: Int
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @State private var pager = VideoPager(keptAs: "feed")
    @State private var started: [Video] = []
    @State private var tags: [Tag] = []
    @State private var selected: Int?
    @State private var showsSettings = false
    /// What the page was last loaded for. Coming back to it does not load it again.
    @State private var loaded: [Int]?
    @State private var isRefreshing = false
    @AppStorage(DeviceSetting.showsStarted) private var showsStarted = true
    @AppStorage(DeviceSetting.showsPlanned) private var showsPlanned = true
    @State private var due: [Video] = []
    @Environment(Later.self) private var later
    @Environment(\.scenePhase) private var phase
    @StoredArrangement(.feed) private var arrangement
    @State private var position = ScrollPosition()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if isRefreshing { ProgressView().frame(maxWidth: .infinity) }
                if pager.isOffline { OfflineNote { Task { await reload() } } }
                if !tags.isEmpty { chips }
                if showsPlanned, !due.isEmpty, selected == nil { shelf("Planned for now", due, link: .scheduled) { showsPlanned = false } }
                if showsStarted, !started.isEmpty, selected == nil { shelf("Continue watching", started, link: .videos(String(localized: "Continue watching"), .inProgress)) { showsStarted = false } }
                if arrangement.order != .random, session.preferences.isOn("feed_day_dividers") {
                    ForEach(DayGroup.split(pager.videos, byArrival: session.preferences.sortsByArrival)) { day in
                        Text(day.title).font(.title3.weight(.bold)).padding(.horizontal, 14).accessibilityAddTraits(.isHeader)
                        cards(day.videos)
                    }
                } else { cards(pager.videos) }
                ListStatus(pager: pager, empty: "You are all caught up") { Task { await reload() } }
            }
            .padding(.vertical, 8)
        }
        .scrollPosition($position)
        .overlay(alignment: .top) { if pager.hasArrivals { arrivals } }
        .onAppear(perform: restore)
        .refreshable { pager.reshuffle(); await reload() }
        .navigationTitle(Text(verbatim: "GiggleTube"))
        .navigationBarTitleDisplayMode(.inline)
        // The name stays for the back button, on the page itself the logo stands for it.
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Logo().frame(width: 34, height: 34) }.sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) {
                ArrangementMenu(scope: .feed, arrangement: $arrangement) { pager.reshuffle(); Task { await loadFeed() } }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsSettings = true } label: { ProfileAvatar(profile: session.profile, size: 28) }.accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .task(id: [selected ?? -1, session.listRevision]) {
            let wanted = [selected ?? -1, session.listRevision]
            guard loaded != wanted else { return }
            // At the start the videos of the last time are on the screen, and one of them may just have caught the eye.
            await reload(holds: loaded == nil)
            if !Task.isCancelled, pager.failure == nil { loaded = wanted }
        }
        .onChange(of: refreshes) {
            guard !isRefreshing else { return }
            withAnimation { isRefreshing = true }
            Task {
                pager.reshuffle()
                await reload()
                withAnimation { isRefreshing = false }
            }
        }
        .onChange(of: arrangement) { Task { await loadFeed() } }
        .onChange(of: later.revision) { Task { await loadDue() } }
        .onChange(of: phase) { if phase == .active { Task { if pager.isOffline { await reload(holds: true) } else { await loadDue() } } } }
        .onChange(of: player.isExpanded) { _, expanded in if !expanded { Task { await loadStarted(); await loadDue() } } }
    }

    /// Leads to the videos that came in since the last start.
    private var arrivals: some View {
        Button {
            withAnimation {
                pager.showArrivals()
                position.scrollTo(edge: .top)
            }
        } label: { Label("New videos", systemImage: "arrow.up").font(.subheadline.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2) }
            .buttonStyle(.glassProminent).padding(.top, 8).transition(.move(edge: .top).combined(with: .opacity))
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

    /// A row of videos that scrolls sideways.
    private func shelf(_ title: LocalizedStringKey, _ videos: [Video], link: Route, hide: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                NavigationLink("Show all", value: link).font(.subheadline)
                Menu {
                    Button("Hide from Home", systemImage: "eye.slash") { withAnimation { hide() } }
                    Text("You can bring it back in the settings under Home.")
                } label: { Image(systemName: "ellipsis").frame(width: 32, height: 28).contentShape(.rect) }
                    .foregroundStyle(.secondary).accessibilityLabel("More")
            }
            .padding(.horizontal, 14)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(videos) { video in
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

    /// Shows the parts above the feed as they were the last time. Coming in later they would push the videos down.
    private func restore() {
        guard loaded == nil, tags.isEmpty, started.isEmpty, due.isEmpty else { return }
        tags = LocalStore.load([Tag].self, "tags") ?? []
        started = LocalStore.load([Video].self, "started") ?? []
        due = LocalStore.load([Video].self, "due") ?? []
    }

    /// Reloads every part of the page. With `holds` the videos on the screen stay until the user asks for the new ones.
    private func reload(holds: Bool = false) async {
        async let feed: Void = loadFeed(holds: holds)
        async let shelf: Void = loadStarted()
        async let planned: Void = loadDue()
        if let list = try? await session.api?.tags() {
            tags = list
            LocalStore.save(list, "tags")
        }
        _ = await (feed, shelf, planned)
    }

    /// Reloads the feed in the chosen order.
    private func loadFeed(holds: Bool = false) async {
        var arrangement = arrangement
        arrangement.byArrival = session.preferences.sortsByArrival
        await pager.load(.feed(tags: selected.map { [$0] } ?? [], byArrival: arrangement.byArrival), arrangement: arrangement, api: session.api, keeps: selected == nil, holds: holds)
    }

    /// Reloads the videos whose time has come.
    private func loadDue() async {
        guard let api = session.api, let list = try? await later.videos(api) else { return }
        withAnimation { due = list.filter { (later.date($0) ?? .distantPast) <= .now } }
        LocalStore.save(due, "due")
    }

    /// Reloads the started videos.
    private func loadStarted() async {
        guard let list = try? await session.api?.videos(.inProgress) else { return }
        withAnimation { started = list.filter { !$0.isShort } }
        LocalStore.save(started, "started")
    }
}

/// Says that the server is out of reach and leads to what can be watched anyway.
struct OfflineNote: View {
    @Environment(Downloads.self) private var downloads
    let retry: () -> Void

    var body: some View {
        let count = downloads.items.count { $0.stage == .done }
        VStack(alignment: .leading, spacing: 12) {
            Label("No connection to your server", systemImage: "wifi.slash").font(.subheadline.weight(.semibold))
            HStack(spacing: 10) {
                if count > 0 {
                    NavigationLink(value: Route.downloads) { Label("Downloads (\(count))", systemImage: "arrow.down.circle.fill") }.buttonStyle(.glassProminent)
                }
                Button("Try again", action: retry).buttonStyle(.glass)
            }
            .font(.subheadline)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 14)).padding(.horizontal, 14)
    }
}

/// The icon of the server, which draws it in the color chosen there.
struct Logo: View {
    @Environment(Session.self) private var session
    @State private var image = UIImage(contentsOfFile: Logo.file.path)
    /// The last icon, so it is there at once and without a connection.
    private static let file = URL.cachesDirectory.appending(path: "server-icon.png")

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable() } else {
                Rectangle().fill(.tint).overlay { Image(systemName: "play.fill").foregroundStyle(.white) }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        // The same corners as on the web page of the server.
        .clipShape(.rect(cornerRadius: 7.5))
        .accessibilityElement().accessibilityLabel(Text(verbatim: "GiggleTube")).accessibilityAddTraits(.isHeader)
        .task {
            guard let request = session.api?.imageRequest("/icon-192.png"),
                  let (data, response) = try? await APIClient.session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200, let loaded = UIImage(data: data) else { return }
            image = loaded
            try? data.write(to: Self.file, options: .atomic)
        }
    }
}
