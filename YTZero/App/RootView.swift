import SwiftUI

/// The places a list or the player can lead to.
enum Route: Hashable {
    case channel(Channel)
    case videos(String, APIClient.Listing)
    case playlist(Playlist)
}

enum AppTab: Hashable { case home, shorts, subscriptions, library, search }

/// Shows the pairing screen or the tabs, with the player on top of both.
struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @State private var tab = AppTab.home
    @State private var paths: [AppTab: [Route]] = [:]

    var body: some View {
        ZStack {
            if session.api == nil {
                ConnectView()
            } else {
                tabs.id(session.generation).accessibilityHidden(player.isExpanded && player.video != nil)
                if player.isExpanded, player.video != nil {
                    PlayerScreen(openChannel: openChannel)
                        .transition(.move(edge: .bottom))
                        .zIndex(1)
                }
            }
        }
        .task(id: session.generation) {
            player.configure(api: session.api, categories: [])
            await session.refresh()
            player.configure(api: session.api, categories: session.skipCategories)
            #if DEBUG
            // Opens a video directly, which makes checking the player in the simulator repeatable.
            if let id = UserDefaults.standard.string(forKey: "open"), let video = try? await session.api?.details(id).video { player.open(video) }
            #endif
        }
        .onChange(of: player.isExpanded) { _, expanded in
            AppDelegate.setLandscape(allowed: expanded, rotateTo: expanded || UIDevice.current.userInterfaceIdiom == .pad ? nil : .portrait)
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: .home) { stack(.home) { FeedView() } }
            Tab("Shorts", systemImage: "bolt.fill", value: .shorts) { ShortsView(isVisible: tab == .shorts && !player.isExpanded) }
            Tab("Subscriptions", systemImage: "rectangle.stack.fill", value: .subscriptions) { stack(.subscriptions) { SubscriptionsView() } }
            Tab("Library", systemImage: "books.vertical.fill", value: .library) { stack(.library) { LibraryView() } }
            Tab(value: .search, role: .search) { stack(.search) { SearchView() } }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: player.video != nil && tab != .shorts) { MiniPlayer() }
    }

    /// Wraps a tab in its own navigation stack.
    private func stack(_ tab: AppTab, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack(path: Binding(get: { paths[tab] ?? [] }, set: { paths[tab] = $0 })) {
            content().navigationDestination(for: Route.self) { route in
                switch route {
                case .channel(let channel): ChannelView(channel: channel)
                case .videos(let title, let listing): VideoListView(title: title, listing: listing)
                case .playlist(let playlist): VideoListView(title: playlist.name, listing: .playlist(playlist.id), playlist: playlist)
                }
            }
        }
    }

    /// Leaves the player and shows a channel in the current tab.
    private func openChannel(_ channel: Channel) {
        if tab == .shorts { tab = .home }
        withAnimation(.snappy) { player.isExpanded = false }
        paths[tab, default: []].append(.channel(channel))
    }
}

/// The bar above the tabs that keeps the running video visible.
struct MiniPlayer: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        if let video = player.video {
            HStack(spacing: 10) {
                PlayerSurface(surface: player.surface, active: !player.isExpanded)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 6))
                    .padding(.vertical, 5)
                VStack(alignment: .leading, spacing: 1) {
                    Text(video.title).font(.footnote.weight(.semibold)).lineLimit(1)
                    Text(video.channelTitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 32, height: 40)
                Button("Close", systemImage: "xmark") { player.close() }.frame(width: 32, height: 40)
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .overlay(alignment: .bottom) {
                if player.duration > 0 {
                    GeometryReader { box in
                        Capsule().fill(.tint).frame(width: box.size.width * min(1, player.time / player.duration))
                    }
                    .frame(height: 2).padding(.horizontal, 16)
                }
            }
            .contentShape(.rect)
            .onTapGesture { withAnimation(.snappy) { player.isExpanded = true } }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("miniPlayer")
        }
    }
}
