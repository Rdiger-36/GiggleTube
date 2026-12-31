import SwiftUI

/// The places a list or the player can lead to.
enum Route: Hashable {
    case channel(Channel)
    case videos(String, APIClient.Listing)
    case playlist(Playlist)
    case scheduled
}

enum AppTab: Int, Hashable, CaseIterable {
    case home, shorts, subscriptions, library, search

    /// The tab next to this one, or nil at either end.
    func neighbour(_ step: Int, skippingShorts: Bool = false) -> AppTab? {
        let next = AppTab(rawValue: rawValue + step)
        return skippingShorts && next == .shorts ? next?.neighbour(step) : next
    }
}

/// Shows the pairing screen or the tabs, with the player on top of both.
struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @Environment(Branding.self) private var branding
    @Environment(Later.self) private var later
    @AppStorage(DeviceSetting.swipesTabs) private var swipesTabs = true
    @State private var tab = AppTab.home
    @State private var paths: [AppTab: [Route]] = [:]
    /// How far the content follows a sideways swipe.
    @State private var slide: Double = 0
    @AppStorage("miniCorner") private var corner = Corner.bottomTrailing

    var body: some View {
        ZStack {
            if session.api == nil {
                ConnectView()
            } else {
                tabs.id(session.generation).accessibilityHidden(player.isExpanded && player.video != nil)
                // Shorts fill the screen and pause the other video, so the small player steps aside.
                if !player.isExpanded, player.video != nil, tab != .shorts { FloatingPlayer().transition(.opacity).zIndex(1) }
                if player.isExpanded, player.video != nil {
                    PlayerScreen()
                        .transition(.scale(scale: 0.4, anchor: corner.anchor).combined(with: .opacity))
                        .zIndex(2)
                }
            }
        }
        .task(id: session.generation) {
            branding.reset()
            player.configure(api: session.api, preferences: Preferences())
            await session.refresh()
            later.use(session)
            if let api = session.api { Task { await later.refreshReminders(api) } }
            player.configure(api: session.api, preferences: session.preferences)
            #if DEBUG
            // Opens a video directly, which makes checking the player in the simulator repeatable.
            if let id = UserDefaults.standard.string(forKey: "open"), let video = try? await session.api?.details(id).video { player.open(video) }
            #endif
        }
        .onChange(of: session.preferences) { old, new in
            player.configure(api: session.api, preferences: new)
            if !new.showsShorts, tab == .shorts { tab = .home }
            if ["dearrow_titles_enabled", "dearrow_thumbnails_enabled"].contains(where: { old.values[$0] != new.values[$0] }) { branding.reset() }
        }
        .onOpenURL { url in
            guard let link = VideoLink(url.absoluteString) else { return }
            Task { await open(link) }
        }
        .onChange(of: player.requestedChannel) { _, channel in
            guard let channel else { return }
            player.requestedChannel = nil
            openChannel(channel)
        }
        .onChange(of: player.isExpanded) { _, expanded in
            AppDelegate.setLandscape(allowed: expanded, rotateTo: expanded || UIDevice.current.userInterfaceIdiom == .pad ? nil : .portrait)
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: .home) { stack(.home) { FeedView() } }
            if session.preferences.showsShorts {
                Tab("Shorts", systemImage: "bolt.fill", value: .shorts) { ShortsView(isVisible: tab == .shorts && !player.isExpanded).modifier(swipe(.shorts)) }
            }
            Tab("Subscriptions", systemImage: "rectangle.stack.fill", value: .subscriptions) { stack(.subscriptions) { SubscriptionsView() } }
            Tab("Library", systemImage: "books.vertical.fill", value: .library) { stack(.library) { LibraryView() } }
            Tab(value: .search, role: .search) { stack(.search) { SearchView() } }
        }
        // Shorts stand exactly above the bar, so it keeps its size there.
        .tabBarMinimizeBehavior(tab == .shorts ? .never : .onScrollDown)
    }

    /// Wraps a tab in its own navigation stack.
    private func stack(_ tab: AppTab, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack(path: Binding(get: { paths[tab] ?? [] }, set: { paths[tab] = $0 })) {
            content().navigationDestination(for: Route.self) { route in
                switch route {
                case .channel(let channel): ChannelView(channel: channel)
                case .videos(let title, let listing): VideoListView(title: title, listing: listing)
                case .scheduled: ScheduledView()
                case .playlist(let playlist): VideoListView(title: playlist.name, listing: .playlist(playlist.id), playlist: playlist)
                }
            }
        }
        .modifier(swipe(tab))
    }

    /// Makes a tab follow a sideways swipe. Inside a stack the system uses the same swipe to go back.
    private func swipe(_ tab: AppTab) -> TabSwipe {
        TabSwipe(slide: slide, isEnabled: swipesTabs && (paths[tab] ?? []).isEmpty) { distance in
            // At either end the content gives way less, to show that nothing follows.
            slide = distance * (tab.neighbour(distance < 0 ? 1 : -1, skippingShorts: !session.preferences.showsShorts) == nil ? 0.12 : 0.5)
        } ended: { distance, speed in
            let step = distance < 0 ? 1 : -1
            let isFlick = abs(speed) > 500 && speed * distance > 0
            guard abs(distance) > 110 || (isFlick && abs(distance) > 30), let target = tab.neighbour(step, skippingShorts: !session.preferences.showsShorts) else {
                withAnimation(.snappy) { slide = 0 }
                return
            }
            self.tab = target
            slide = Double(step) * 160
            withAnimation(.snappy(duration: 0.28)) { slide = 0 }
        }
    }

    /// Opens the video behind a link.
    private func open(_ link: VideoLink) async {
        guard let video = try? await session.api?.details(link.id).video else { return }
        player.open(video, at: link.start)
    }

    /// Leaves the player and shows a channel in the current tab.
    private func openChannel(_ channel: Channel) {
        if tab == .shorts { tab = .home }
        withAnimation(.snappy) { player.isExpanded = false }
        paths[tab, default: []].append(.channel(channel))
    }
}

/// Moves the content of a tab with the finger.
struct TabSwipe: ViewModifier {
    let slide: Double
    let isEnabled: Bool
    let changed: (Double) -> Void
    let ended: (Double, Double) -> Void

    /// Adds the movement and its gesture.
    func body(content: Content) -> some View {
        content.offset(x: slide).opacity(1 - min(0.5, abs(slide) / 400))
            .gesture(SidewaysPan(isEnabled: isEnabled, changed: changed, ended: ended))
    }
}
