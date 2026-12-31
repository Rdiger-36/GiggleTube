import AVFoundation
import Combine
import SwiftUI

/// Prepares and plays one Short.
@Observable
final class ShortPlayer {
    let id: String
    let player = AVPlayer()
    private(set) var isReady = false
    private(set) var failure: String?
    private(set) var share: Double = 0
    private(set) var isPaused = false
    private(set) var aspect: Double = 9 / 16
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var observers: Set<AnyCancellable> = []
    @ObservationIgnored private var timer: Any?
    @ObservationIgnored private var ticket: String?
    @ObservationIgnored private var recorded = false
    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private var wanted = false

    /// Starts loading the stream right away.
    init(id: String, api: APIClient) {
        self.id = id
        self.api = api
        task = Task { [weak self] in
            do {
                let ticket = try await api.playbackTicket(id)
                let url = try api.streamURL(ticket)
                guard !Task.isCancelled, let self else {
                    try? await api.releaseTicket(id, ticket.ticket)
                    return
                }
                self.ticket = ticket.ticket
                attach(AVPlayerItem(url: url))
            } catch { if !Task.isCancelled { self?.failure = error.localizedDescription } }
        }
    }

    /// Hands the item to the player and loops it.
    private func attach(_ item: AVPlayerItem) {
        item.preferredForwardBufferDuration = 6
        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self, weak item] status in
            if status == .readyToPlay { self?.isReady = true }
            if status == .failed { self?.failure = item?.error?.localizedDescription ?? "" }
        }.store(in: &observers)
        item.publisher(for: \.presentationSize).receive(on: DispatchQueue.main).sink { [weak self] size in
            if size.width > 0, size.height > 0 { self?.aspect = size.width / size.height }
        }.store(in: &observers)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item).receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            Task { [api, id] in try? await api.setWatched(id, true) }
            player.seek(to: .zero)
            if wanted { player.play() }
        }.store(in: &observers)
        timer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, let length = self.player.currentItem?.duration, length.isNumeric, length.seconds > 0 else { return }
                self.share = time.seconds / length.seconds
            }
        }
        player.replaceCurrentItem(with: item)
        if wanted { play() }
    }

    /// Plays now, or as soon as the stream is there.
    func play() {
        wanted = true
        isPaused = false
        guard player.currentItem != nil else { return }
        player.play()
        if !recorded {
            recorded = true
            Task { [api, id] in try? await api.recordPlayback(id) }
        }
    }

    /// Pauses. A pause by the user shows the play symbol.
    func pause(byUser: Bool = false) {
        wanted = false
        isPaused = byUser
        player.pause()
    }

    /// Stops loading and gives the ticket back.
    func dispose() {
        task?.cancel()
        player.pause()
        if let timer { player.removeTimeObserver(timer) }
        timer = nil
        observers = []
        player.replaceCurrentItem(with: nil)
        if let ticket { Task { [api, id] in try? await api.releaseTicket(id, ticket) } }
        ticket = nil
    }
}

/// Shorts one below the other, each as tall as the screen.
struct ShortsView: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var main
    let isVisible: Bool
    let search: () -> Void
    @State private var pager = VideoPager()
    @State private var current: String?
    @State private var players: [String: ShortPlayer] = [:]
    @State private var comments: BrowserID?
    @State private var commentLoader = CommentLoader()
    /// Shorts that were put off since the list was loaded.
    @State private var planned: Set<String> = []
    /// Whether the title is shown in full length.
    @State private var showsTitle = false
    @State private var picksTime: Video?
    @StoredArrangement(.shorts) private var arrangement
    @AppStorage(DeviceSetting.fillsShorts) private var fills = false

    private struct BrowserID: Identifiable { let id: String }

    var body: some View {
        // The insets have to be read outside of the list, which itself covers the whole screen.
        GeometryReader { box in list(box.safeAreaInsets) }
    }

    /// The pages, each as tall as the screen.
    private func list(_ insets: EdgeInsets) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(pager.videos) { video in
                    page(video, insets: insets).containerRelativeFrame([.horizontal, .vertical]).id(video.id)
                        .task { await pager.loadMore(after: video, api: session.api) }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .background(.black)
        .overlay { if pager.videos.isEmpty { ListStatus(pager: pager, empty: "No Shorts here") { Task { await load() } } } }
        .task(id: isVisible) { if isVisible, pager.videos.isEmpty { await load() } }
        .onChange(of: current) { showsTitle = false; sync() }
        .onChange(of: session.listRevision) { pager = VideoPager(); if isVisible { Task { await load() } } }
        .onChange(of: isVisible) { sync() }
        .onDisappear { players.values.forEach { $0.pause() } }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 10) {
                ArrangementMenu(scope: .shorts, arrangement: $arrangement) { pager.reshuffle(); Task { await load() } }
                    .frame(width: 40, height: 40).background(.ultraThinMaterial, in: .circle)
                Button(action: search) { Label("Search", systemImage: "magnifyingglass").frame(width: 40, height: 40).background(.ultraThinMaterial, in: .circle) }
            }
            .labelStyle(.iconOnly).font(.headline).foregroundStyle(.white).padding(10)
        }
        .onChange(of: arrangement) { if isVisible { Task { await load() } } else { pager = VideoPager() } }
        .sheet(item: $picksTime) { video in LaterPicker(video: video) { if case .success = $0 { planned.insert(video.id) } } }
        .sheet(item: $comments) { CommentsSheet(videoId: $0.id, loader: commentLoader) }
    }

    /// Loads the first page.
    private func load() async {
        await pager.load(.shorts, arrangement: arrangement, api: session.api)
        current = pager.videos.first?.id
        sync()
    }

    /// Keeps players for the current page and its neighbours, and plays only the visible one.
    private func sync() {
        guard let api = session.api, let index = pager.videos.firstIndex(where: { $0.id == current }) else { return }
        guard isVisible else {
            players.values.forEach { $0.pause() }
            return
        }
        main.pause()
        let near = pager.videos[max(0, index - 1)...min(pager.videos.count - 1, index + 2)].map(\.id)
        for (id, player) in players where !near.contains(id) {
            player.dispose()
            players[id] = nil
        }
        for id in near where players[id] == nil { players[id] = ShortPlayer(id: id, api: api) }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        for (id, player) in players { if id == current { player.play() } else { player.pause() } }
    }

    /// One page. The whole picture stands between the status bar and the tab bar, unless the user wants it to fill the screen.
    private func page(_ video: Video, insets: EdgeInsets) -> some View {
        let short = players[video.id]
        return ZStack {
            Color.black
            RemoteImage(source: video.thumbnail).blur(radius: 40).opacity(0.35)
            ZStack {
                if let short { ShortSurface(player: short.player, fills: fills) }
                if let failure = short?.failure { Text(failure).font(.footnote).padding(40) }
                else if short?.isReady != true { ProgressView().controlSize(.large).tint(.white) }
                if short?.isPaused == true { Image(systemName: "play.fill").font(.system(size: 60)).opacity(0.8) }
            }
            .aspectRatio(fills ? nil : short?.aspect ?? 9 / 16, contentMode: .fit)
            .clipShape(.rect(cornerRadius: fills ? 0 : 14))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(fills ? EdgeInsets() : insets)
            VStack(spacing: 10) {
                HStack(alignment: .bottom, spacing: 12) {
                    caption(video)
                    Spacer(minLength: 0)
                    buttons(video)
                }
                .padding(.horizontal, 10)
                GeometryReader { box in
                    Rectangle().fill(.white.opacity(0.3))
                    Rectangle().fill(.tint).modifier(TimelineTint()).frame(width: box.size.width * (short?.share ?? 0))
                }
                .frame(height: 2)
            }
            // On a wide screen everything stays close to the picture, and beside the sidebar.
            .frame(maxWidth: UIDevice.isPad ? 620 : .infinity).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.leading, insets.leading).padding(.trailing, insets.trailing).padding(.bottom, insets.bottom + 2)
        }
        .foregroundStyle(.white)
        .contentShape(.rect)
        .onTapGesture { if short?.isPaused == true { short?.play() } else { short?.pause(byUser: true) } }
    }

    /// Channel and title on a small blurred card, which covers no more of the picture than the text needs.
    private func caption(_ video: Video) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if let id = video.channelId { main.requestedChannel = Channel(id: id, title: video.channelTitle, thumbnail: video.channelThumbnail) }
            } label: {
                HStack(spacing: 8) {
                    Avatar(source: video.channelThumbnail, size: 28)
                    Text(video.channelTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                .contentShape(.rect)
            }
            Button { withAnimation(.snappy) { showsTitle.toggle() } } label: {
                VideoTitle(video: video).font(.footnote).lineLimit(showsTitle ? nil : 1).multilineTextAlignment(.leading).contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .padding(10)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 14))
    }

    /// Like, comments and share.
    private func buttons(_ video: Video) -> some View {
        VStack(spacing: 18) {
            LikeButton(video: video)
            Button { comments = BrowserID(id: video.id) } label: { Image(systemName: "text.bubble.fill").font(.title2) }.accessibilityLabel("Comments")
            Menu { LaterItems(video: video, pick: { picksTime = video }) { if case .success(true) = $0 { planned.insert(video.id) } else { planned.remove(video.id) } } } label: {
                Image(systemName: planned.contains(video.id) ? "clock.badge.checkmark.fill" : "clock.fill").font(.title2)
            }
            .accessibilityLabel("Show later")
            ShareLink(item: URL(string: "https://youtube.com/shorts/\(video.id)")!) { Image(systemName: "square.and.arrow.up").font(.title2) }.accessibilityLabel("Share")
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.6), radius: 5)
        .padding(.bottom, 8)
    }
}

/// The like button of a Short, with its own state because the list is not reloaded.
private struct LikeButton: View {
    @Environment(Session.self) private var session
    let video: Video
    @State private var liked: Bool?

    var body: some View {
        let shown = liked ?? video.liked
        Button {
            liked = !shown
            Task { do { try await session.api?.like(video.id, !shown) } catch { liked = shown } }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "hand.thumbsup.fill").font(.title2).foregroundStyle(shown ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
                if let likes = video.likes, likes > 0 { Text(Format.count(likes)).font(.caption2.weight(.semibold)) }
            }
        }
        .accessibilityLabel("Like").accessibilityAddTraits(shown ? .isSelected : [])
    }
}

/// Shows the player of one Short.
private struct ShortSurface: UIViewRepresentable {
    let player: AVPlayer
    let fills: Bool

    /// Creates the layer view.
    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.isUserInteractionEnabled = false
        return view
    }

    /// Connects the player.
    func updateUIView(_ view: PlayerLayerView, context: Context) {
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fills ? .resizeAspectFill : .resizeAspect
    }
}
