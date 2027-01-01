import SwiftUI

@main
struct GiggleTubeTVApp: App {
    @State private var session = Session()
    @State private var player = TVPlayer()
    @State private var branding = Branding()
    @State private var later = Later()
    @State private var downloads = Downloads()
    @State private var discover = Discover()
    @State private var sync = SettingsSync()
    @AppStorage(DeviceSetting.accent) private var accent = Accent.server

    var body: some Scene {
        WindowGroup {
            TVRootView()
                .environment(session).environment(player).environment(branding).environment(later).environment(downloads).environment(discover).environment(sync)
                .preferredColorScheme(.dark)
                .tint(Accent.color(accent, server: session.settings["app_icon_color"]))
        }
    }
}

/// The places a list can lead to.
enum TVRoute: Hashable {
    case channel(Channel)
    case videos(String, APIClient.Listing)
    case downloads, about
}

/// Shows the pairing screen or the pages, and the player on top of them.
struct TVRootView: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    @Environment(Branding.self) private var branding
    @Environment(Later.self) private var later
    @Environment(Downloads.self) private var downloads
    @Environment(Discover.self) private var discover
    @Environment(SettingsSync.self) private var sync
    @Environment(\.scenePhase) private var phase
    @State private var page = TVPage.home
    /// Pages that were open once keep their place.
    @State private var visited: Set<TVPage> = [.home]
    @State private var paths: [TVPage: [TVRoute]] = [:]
    @State private var reloads = 0
    @State private var isRailReady = false
    @State private var railExits = 0
    @FocusState private var railFocus: TVPage?

    var body: some View {
        Group {
            if session.api == nil { TVConnectView() } else { pages.id(session.generation) }
        }
        .background(Color.black.ignoresSafeArea())
        .modifier(DownloadQuestions(isActive: !player.isOpen))
        .task { sync.start() }
        .onChange(of: phase) { sync.syncIfAutomatic() }
        .onChange(of: phase) { if phase == .active { Task { await downloads.use(session.api) } } }
        .task(id: session.generation) {
            player.downloads = downloads
            player.discover = discover
            branding.reset()
            await session.refresh()
            later.use(session)
            discover.use(session)
            Task { await downloads.use(session.api) }
            #if DEBUG
            // Opens a video directly, as in the app for the iPhone.
            if let id = UserDefaults.standard.string(forKey: "open") { await open(id) }
            // Keeps a video, because the simulator cannot hold down the button that opens the menu.
            if let id = UserDefaults.standard.string(forKey: "download"), let video = try? await session.api?.details(id).video {
                await downloads.use(session.api)
                downloads.add(video)
            }
            #endif
        }
        .onOpenURL { url in if let link = VideoLink(url.absoluteString) { Task { await open(link.id, at: link.start) } } }
        .onChange(of: player.requestedChannel) { _, channel in
            guard let channel else { return }
            player.requestedChannel = nil
            player.close()
            paths[page, default: []].append(.channel(channel))
        }
        .fullScreenCover(isPresented: Binding(get: { player.isOpen }, set: { if !$0 { player.close() } })) { TVPlayerScreen() }
    }

    private var pages: some View {
        HStack(spacing: 0) {
            // The first focus belongs to the videos, so the rail joins in a moment later.
            TVRail(page: page, focus: $railFocus, select: { select($0) }, leave: { railExits += 1 }).disabled(!isRailReady).zIndex(1)
            ZStack {
                ForEach(TVPage.allCases, id: \.self) { entry in
                    if visited.contains(entry) {
                        // A disabled page cannot take the focus.
                        stack(entry).environment(\.railExits, entry == page ? railExits : 0).opacity(entry == page ? 1 : 0).disabled(entry != page).accessibilityHidden(entry != page)
                    }
                }
            }
        }
        .ignoresSafeArea(edges: .horizontal)
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            isRailReady = true
        }
    }

    /// Opens a page. Choosing the open one again goes back to its start, and there it loads the feed again.
    private func select(_ target: TVPage) {
        if target != page {
            visited.insert(target)
            page = target
        } else if paths[target]?.isEmpty == false { paths[target] = [] } else if target == .home { reloads += 1 }
        railExits += 1
    }

    /// Wraps a page in its own navigation stack.
    private func stack(_ entry: TVPage) -> some View {
        NavigationStack(path: Binding(get: { paths[entry] ?? [] }, set: { paths[entry] = $0 })) {
            start(entry)
                // The back button leads to the rail first, and from there out of the app.
                .onExitCommand { railFocus = entry }
                .navigationDestination(for: TVRoute.self) { route in
                    switch route {
                    case .channel(let channel): TVChannelView(channel: channel)
                    case .videos(let title, let listing): TVListView(title: title, listing: listing)
                    case .downloads: TVDownloadsView()
                    case .about: TVAboutView()
                    }
                }
        }
    }

    /// The first view of a page.
    @ViewBuilder
    private func start(_ entry: TVPage) -> some View {
        switch entry {
        case .home: TVHomeView(reloads: reloads)
        case .search: TVSearchView()
        case .subscriptions: TVSubscriptionsView()
        case .library: TVLibraryView()
        case .settings: TVSettingsView()
        }
    }

    /// Opens the video behind an id.
    private func open(_ id: String, at position: Double? = nil) async {
        guard let api = session.api, let video = try? await api.details(id).video else { return }
        player.open(video, at: position, session: session)
    }
}
