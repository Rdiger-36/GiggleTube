import SwiftUI

/// The places a list or the player can lead to.
enum Route: Hashable {
    case channel(Channel)
    case videos(String, APIClient.Listing)
    case playlist(Playlist)
    case channelPlaylist(ChannelPlaylist)
    case scheduled, downloads, discover, search
}

/// Shows the pairing screen or the tabs, with the player on top of both.
struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @Environment(Branding.self) private var branding
    @Environment(Later.self) private var later
    @Environment(Downloads.self) private var downloads
    @Environment(Discover.self) private var discover
    @Environment(SettingsSync.self) private var sync
    @Environment(\.scenePhase) private var phase
    /// Counts how often the search was asked for while it was already open.
    @State private var searchResets = 0
    /// Counts the taps on the start entry while its page is already on the screen.
    @State private var homeTaps = 0
    /// Whether the bar at the top makes room while the user scrolls down.
    @State private var hidesTop = false
    /// Whether the user has scrolled down since the bar was last unfolded.
    @State private var scrolledDown = false
    @AppStorage(DeviceSetting.swipesTabs) private var swipesTabs = true
    @AppStorage(AppTab.storageKey) private var storedBar = AppTab.standard
    @State private var tab = AppTab.home
    @State private var paths: [AppTab: [Route]] = [:]
    /// How far the content follows a sideways swipe.
    @State private var slide: Double = 0

    var body: some View {
        ZStack {
            if session.api == nil {
                ConnectView()
            } else {
                tabs.id(session.generation).accessibilityHidden(player.isExpanded && player.video != nil)
                // Shorts fill the screen and pause the other video, so the small player steps aside.
                if !player.isExpanded, player.video != nil, !showsShorts { FloatingPlayer().transition(.asymmetric(insertion: .identity, removal: .opacity)).zIndex(1) }
                if player.isExpanded, player.video != nil {
                    // It animates its own way from and to the corner.
                    PlayerScreen().transition(.identity).zIndex(2)
                }
            }
        }
        .modifier(CopiedLinkOffer(isEnabled: session.api != nil && !player.isExpanded, open: { await open($0) }))
        .modifier(DownloadQuestions())
        .task {
            // The player reads this one only once.
            sync.applied = { [player] in player.autoplay = UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true }
            sync.start()
        }
        .onChange(of: phase) { sync.syncIfAutomatic() }
        .onChange(of: phase) { if phase == .active { Task { await downloads.use(session.api) } } }
        .task(id: session.generation) {
            branding.reset()
            player.downloads = downloads
            player.discover = discover
            player.restoreQueue()
            Collaborations.shared.restore()
            player.configure(api: session.api, preferences: Preferences())
            await session.refresh()
            later.use(session)
            discover.use(session)
            Task { await downloads.use(session.api) }
            if let api = session.api { Task { await later.refreshReminders(api) } }
            player.configure(api: session.api, preferences: session.preferences)
            #if DEBUG
            // Opens a video directly, which makes checking the player in the simulator repeatable.
            if let id = UserDefaults.standard.string(forKey: "open"), let video = try? await session.api?.details(id).video { player.open(video) }
            #endif
        }
        .onChange(of: session.preferences) { old, new in
            player.configure(api: session.api, preferences: new)
            if ["dearrow_titles_enabled", "dearrow_thumbnails_enabled"].contains(where: { old.values[$0] != new.values[$0] }) { branding.reset() }
        }
        .onChange(of: bar) { _, entries in if !(entries + sidebar).contains(tab) { tab = .home } }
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
            AppDelegate.setLandscape(allowed: expanded, rotateTo: expanded || UIDevice.isPad ? nil : .portrait)
        }
    }

    /// The entries of the bar from left to right.
    private var bar: [AppTab] { AppTab.bar(storedBar, showsShorts: session.preferences.showsShorts) }

    /// The pages an iPad shows in its sidebar beside those of the bar.
    private var sidebar: [AppTab] {
        UIDevice.isPad ? AppTab.choices.filter { !bar.contains($0) && ($0 != .shorts || session.preferences.showsShorts) } : []
    }

    /// One entry of the bar or the sidebar.
    private func entry(_ entry: AppTab) -> some TabContent<AppTab> {
        Tab(value: entry) { page(entry) } label: { Label { Text(entry.title) } icon: { Image(systemName: entry.symbol) } }
    }

    private var tabs: some View {
        TabView(selection: Binding(get: { tab }, set: { select($0) })) {
            ForEach(bar, id: \.self) { entry($0) }
            if !sidebar.isEmpty { TabSection("More") { ForEach(sidebar, id: \.self) { entry($0) } }.defaultVisibility(.hidden, for: .tabBar) }
        }
        .modifier(SidebarOnPad())
        // Shorts stand exactly above the bar, so it keeps its size there.
        .tabBarMinimizeBehavior(showsShorts ? .never : .onScrollDown)
        // By itself the bar only comes back at the very top of a page.
        .gesture(ScrollDirection { move in
            if move == .up { bringBackBar() } else if move == .down { scrolledDown = true }
            let hides = move == .down && !UIDevice.isPad
            let returns = hidesTop && !hides
            if hidesTop != hides { withAnimation(.snappy(duration: 0.3)) { hidesTop = hides } }
            return returns
        })
        .onChange(of: tab) { hidesTop = false }
        .onChange(of: paths) { hidesTop = false }
    }

    /// Changes the tab. Another tap goes back to the first page, and there it loads the start page again.
    private func select(_ entry: AppTab) {
        if entry == tab { if !(paths[entry] ?? []).isEmpty { paths[entry] = [] } else if entry == .home { homeTaps += 1 } }
        tab = entry
    }

    /// Unfolds the bar. Right afterwards the system takes over again, so the next scroll down folds it at once.
    private func bringBackBar() {
        guard scrolledDown, !UIDevice.isPad else { return }
        scrolledDown = false
        guard !showsShorts, let bar = UITabBarController.current, bar.isFolded else { return }
        bar.unfold()
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            bar.tabBarMinimizeBehavior = showsShorts ? .never : .onScrollDown
        }
    }

    /// Whether the Shorts themselves are on the screen and not a page opened from them.
    private var showsShorts: Bool { tab == .shorts && (paths[.shorts] ?? []).isEmpty }

    /// Opens the search on top of a tab. A search further down in the same tab is reused and starts over.
    private func openSearch(in tab: AppTab) {
        if let index = paths[tab]?.firstIndex(of: .search) {
            paths[tab]?.removeSubrange((index + 1)...)
            searchResets += 1
        } else { paths[tab, default: []].append(.search) }
    }

    /// The content of one tab.
    @ViewBuilder private func page(_ entry: AppTab) -> some View {
        switch entry {
        case .home: stack(entry) { FeedView(refreshes: homeTaps) }
        case .shorts: stack(entry) { ShortsView(isVisible: showsShorts && !player.isExpanded) { openSearch(in: .shorts) } }
        case .subscriptions: stack(entry) { SubscriptionsView() }
        case .continueWatching: stack(entry) { VideoListView(title: String(localized: entry.title), listing: .inProgress) }
        case .planned: stack(entry) { ScheduledView() }
        case .history: stack(entry) { VideoListView(title: String(localized: entry.title), listing: .history) }
        case .liked: stack(entry) { VideoListView(title: String(localized: entry.title), listing: .liked) }
        case .library: stack(entry) { LibraryView() }
        case .downloads: stack(entry) { DownloadsView() }
        case .discover: stack(entry) { DiscoverView() }
        }
    }

    /// Wraps a tab in its own navigation stack.
    private func stack(_ tab: AppTab, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack(path: Binding(get: { paths[tab] ?? [] }, set: { paths[tab] = $0 })) {
            content().toolbar { if tab != .shorts { searchItem(tab) } }
                // Shorts have their own buttons on the picture. The value changes on the way back, otherwise the bar would stay after a search.
                .toolbarVisibility((tab == .shorts && showsShorts) || hidesTop ? .hidden : .automatic, for: .navigationBar)
                // Keeps the clock readable. Pages further down keep their bar, because the swipe back needs it.
                .overlay(alignment: .top) { if hidesTop { Color.clear.frame(height: 0).background(Color(.systemBackground).opacity(0.9), ignoresSafeAreaEdges: .top) } }
                .navigationDestination(for: Route.self) { route in
                Group {
                    switch route {
                    case .search: SearchView(resets: searchResets)
                    case .channel(let channel): ChannelView(channel: channel)
                    case .videos(let title, let listing): VideoListView(title: title, listing: listing)
                    case .scheduled: ScheduledView()
                    case .downloads: DownloadsView()
                    case .discover: DiscoverView()
                    case .channelPlaylist(let playlist): VideoListView(title: playlist.title, listing: .channelPlaylist(playlist.id))
                    case .playlist(let playlist): VideoListView(title: playlist.name, listing: .playlist(playlist.id), playlist: playlist)
                    }
                }
                .toolbar { if route != .search { searchItem(tab) } }
            }
        }
        .modifier(swipe(tab))
    }

    /// The magnifying glass at the top right.
    private func searchItem(_ tab: AppTab) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { Button("Search", systemImage: "magnifyingglass") { openSearch(in: tab) } }
    }

    /// Makes a tab follow a sideways swipe. Inside a stack the system uses the same swipe to go back.
    private func swipe(_ tab: AppTab) -> TabSwipe {
        TabSwipe(slide: slide, isEnabled: swipesTabs && (paths[tab] ?? []).isEmpty, sparesRows: tab == .downloads) { distance in
            // At either end the content gives way less, to show that nothing follows.
            slide = distance * (AppTab.neighbour(in: bar, of: tab, distance < 0 ? 1 : -1) == nil ? 0.12 : 0.5)
        } ended: { distance, speed in
            let step = distance < 0 ? 1 : -1
            let isFlick = abs(speed) > 500 && speed * distance > 0
            guard abs(distance) > 110 || (isFlick && abs(distance) > 30), let target = AppTab.neighbour(in: bar, of: tab, step) else {
                withAnimation(.snappy) { slide = 0 }
                return
            }
            self.tab = target
            slide = Double(step) * 160
            withAnimation(.snappy(duration: 0.28)) { slide = 0 }
        }
    }

    /// Opens the video behind a link and tells whether that worked.
    @discardableResult private func open(_ link: VideoLink) async -> Bool {
        guard let video = try? await session.api?.details(link.id).video else { return false }
        player.open(video, at: link.start)
        return true
    }

    /// Leaves the player and shows a channel in the current tab.
    private func openChannel(_ channel: Channel) {
        player.collapse()
        paths[tab, default: []].append(.channel(channel))
    }
}

/// Lets the bar of an iPad open into a sidebar.
private struct SidebarOnPad: ViewModifier {
    /// Leaves the bar of an iPhone as it is.
    func body(content: Content) -> some View {
        if UIDevice.isPad { content.tabViewStyle(.sidebarAdaptable) } else { content }
    }
}

/// Moves the content of a tab with the finger.
struct TabSwipe: ViewModifier {
    let slide: Double
    let isEnabled: Bool
    let sparesRows: Bool
    let changed: (Double) -> Void
    let ended: (Double, Double) -> Void

    /// Adds the movement and its gesture.
    func body(content: Content) -> some View {
        content.offset(x: slide).opacity(1 - min(0.5, abs(slide) / 400))
            .gesture(SidewaysPan(isEnabled: isEnabled, sparesRows: sparesRows, changed: changed, ended: ended))
    }
}

extension UITabBarController {
    /// The controller behind the tabs of the app.
    static var current: UITabBarController? {
        let roots = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
        return roots.lazy.compactMap(find).first
    }

    /// Whether only the first entry is left of the bar. Touches on its right half then reach the page behind it.
    var isFolded: Bool {
        let spot = CGPoint(x: view.bounds.width * 0.7, y: view.bounds.maxY - max(view.safeAreaInsets.bottom, 60) + 10)
        return view.hitTest(spot, with: nil)?.isDescendant(of: tabBar) != true
    }

    /// Shows the whole bar. The system jumps there without a transition, so the bar grows out of the folded one by itself.
    func unfold() {
        UIView.performWithoutAnimation {
            tabBarMinimizeBehavior = .never
            view.layoutIfNeeded()
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            // The first entry stays roughly where the folded bar was.
            let share = 0.3, fixed = 44.0
            tabBar.transform = CGAffineTransform(translationX: (fixed - tabBar.bounds.midX) * (1 - share), y: 0).scaledBy(x: share, y: 0.8)
            tabBar.alpha = 0.4
        }
        UIView.animate(springDuration: 0.4, bounce: 0.15, options: .allowUserInteraction) {
            tabBar.transform = .identity
            tabBar.alpha = 1
        }
    }

    /// Looks for a tab bar controller below another controller.
    private static func find(in parent: UIViewController) -> UITabBarController? {
        parent as? UITabBarController ?? parent.children.lazy.compactMap(find).first
    }
}
