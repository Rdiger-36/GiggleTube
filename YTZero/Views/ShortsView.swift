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
    @State private var pager = VideoPager()
    @State private var current: String?
    @State private var players: [String: ShortPlayer] = [:]
    @State private var comments: BrowserID?

    private struct BrowserID: Identifiable { let id: String }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(pager.videos) { video in
                    page(video).containerRelativeFrame([.horizontal, .vertical]).id(video.id)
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
        .onChange(of: current) { sync() }
        .onChange(of: isVisible) { sync() }
        .onDisappear { players.values.forEach { $0.pause() } }
        .sheet(item: $comments) { CommentsSheet(videoId: $0.id) }
    }

    /// Loads the first page.
    private func load() async {
        await pager.load(.shorts, api: session.api)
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

    /// One full screen page.
    private func page(_ video: Video) -> some View {
        let short = players[video.id]
        return ZStack(alignment: .bottom) {
            Color.black
            RemoteImage(source: video.thumbnail).blur(radius: 30).opacity(short?.isReady == true ? 0 : 0.5)
            if let short { ShortSurface(player: short.player) }
            if let failure = short?.failure { Text(failure).font(.footnote).padding(40).frame(maxHeight: .infinity) }
            else if short?.isReady != true { ProgressView().controlSize(.large).tint(.white).frame(maxHeight: .infinity) }
            if short?.isPaused == true { Image(systemName: "play.fill").font(.system(size: 60)).opacity(0.8).frame(maxHeight: .infinity) }
            // Blurs the picture behind channel and title and fades out above them.
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.25)
            }
            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.42)], startPoint: .top, endPoint: .bottom) }
            .frame(height: 290).allowsHitTesting(false)
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Avatar(source: video.channelThumbnail, size: 34)
                        Text(video.channelTitle).font(.subheadline.weight(.semibold))
                    }
                    Text(video.title).font(.subheadline).lineLimit(2)
                }
                Spacer(minLength: 0)
                VStack(spacing: 20) {
                    LikeButton(video: video)
                    Button { comments = BrowserID(id: video.id) } label: { Image(systemName: "text.bubble.fill").font(.title2) }.accessibilityLabel("Comments")
                    ShareLink(item: URL(string: "https://youtube.com/shorts/\(video.id)")!) { Image(systemName: "square.and.arrow.up").font(.title2) }.accessibilityLabel("Share")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16).padding(.bottom, 108)
            GeometryReader { box in Rectangle().fill(.tint).frame(width: box.size.width * (short?.share ?? 0)) }
                .frame(height: 2).padding(.bottom, 92)
        }
        .foregroundStyle(.white)
        .contentShape(.rect)
        .onTapGesture { if short?.isPaused == true { short?.play() } else { short?.pause(byUser: true) } }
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

    /// Creates the layer view.
    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.isUserInteractionEnabled = false
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    /// Connects the player.
    func updateUIView(_ view: PlayerLayerView, context: Context) { view.playerLayer.player = player }
}
