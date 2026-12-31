import SwiftUI

@main
struct YTZeroTVApp: App {
    @State private var session = Session()
    @State private var player = TVPlayer()
    @State private var branding = Branding()
    @State private var later = Later()
    @AppStorage(DeviceSetting.accent) private var accent = Accent.server

    var body: some Scene {
        WindowGroup {
            TVRootView()
                .environment(session).environment(player).environment(branding).environment(later)
                .preferredColorScheme(.dark)
                .tint(Accent.color(accent, server: session.settings["app_icon_color"]))
        }
    }
}

/// The places a list can lead to.
enum TVRoute: Hashable {
    case channel(Channel)
    case videos(String, APIClient.Listing)
}

/// Shows the pairing screen or the pages, and the player on top of them.
struct TVRootView: View {
    enum Page: Hashable { case home, search, subscriptions, library, settings }

    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    @Environment(Branding.self) private var branding
    @Environment(Later.self) private var later
    @State private var page = Page.home
    @State private var paths: [Page: [TVRoute]] = [:]

    var body: some View {
        Group {
            if session.api == nil { TVConnectView() } else { pages.id(session.generation) }
        }
        .task(id: session.generation) {
            branding.reset()
            await session.refresh()
            later.use(session)
            #if DEBUG
            // Opens a video directly, as in the app for the iPhone.
            if let id = UserDefaults.standard.string(forKey: "open") { await open(id) }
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
        TabView(selection: $page) {
            Tab("Home", systemImage: "house.fill", value: Page.home) { stack(.home) { TVHomeView() } }
            Tab("Search", systemImage: "magnifyingglass", value: Page.search) { stack(.search) { TVSearchView() } }
            Tab("Subscriptions", systemImage: "rectangle.stack.fill", value: Page.subscriptions) { stack(.subscriptions) { TVSubscriptionsView() } }
            Tab("Library", systemImage: "books.vertical.fill", value: Page.library) { stack(.library) { TVLibraryView() } }
            Tab("Settings", systemImage: "gearshape.fill", value: Page.settings) { stack(.settings) { TVSettingsView() } }
        }
    }

    /// Wraps a page in its own navigation stack.
    private func stack(_ page: Page, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack(path: Binding(get: { paths[page] ?? [] }, set: { paths[page] = $0 })) {
            content().navigationDestination(for: TVRoute.self) { route in
                switch route {
                case .channel(let channel): TVChannelView(channel: channel)
                case .videos(let title, let listing): TVListView(title: title, listing: listing)
                }
            }
        }
    }

    /// Opens the video behind an id.
    private func open(_ id: String, at position: Double? = nil) async {
        guard let api = session.api, let video = try? await api.details(id).video else { return }
        player.open(video, at: position, session: session)
    }
}
