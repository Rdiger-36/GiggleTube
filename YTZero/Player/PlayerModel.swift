import AVFoundation
import AVKit
import Combine
import MediaPlayer
import Observation
import SwiftUI

/// Plays one video at a time and keeps the server informed about it.
@Observable
final class PlayerModel: NSObject {
    // MARK: State for the views

    private(set) var video: Video?
    private(set) var related: [Video] = []
    private(set) var chapters: [Chapter] = []
    private(set) var segments: [SkipSegment] = []
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var time: Double = 0
    private(set) var duration: Double = 0
    private(set) var buffered: Double = 0
    private(set) var failure: String?
    private(set) var ended = false
    private(set) var aspect: Double = 16 / 9
    private(set) var isPictureInPicture = false
    /// A short message above the controls, for example after a skipped segment.
    private(set) var notice: String?
    /// Seconds until the next video starts by itself, nil when nothing is waiting.
    private(set) var countdown: Int?
    /// Plays at double speed while the user holds a finger on the video.
    private(set) var isBoosted = false
    /// Whether the picture fills a full screen and loses its edges.
    var fillsScreen = false { didSet { surface.playerLayer.videoGravity = fillsScreen ? .resizeAspectFill : .resizeAspect } }
    var isExpanded = false
    /// A channel to show after leaving the player.
    var requestedChannel: Channel?
    var speed: Float = 1 { didSet { applySpeed() } }
    var autoplay = UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoplay, forKey: "autoplay") }
    }

    var hasPrevious: Bool { !history.isEmpty }
    var next: Video? { related.first { !$0.isLive && !$0.isUpcoming } }

    // MARK: Internals

    @ObservationIgnored let surface = PlayerLayerView()
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var pip: AVPictureInPictureController?
    @ObservationIgnored private var api: APIClient?
    @ObservationIgnored private var categories: [String] = []
    @ObservationIgnored private var history: [Video] = []
    @ObservationIgnored private var ticket: PlaybackTicket?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var extras: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var renewal: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var itemObservers: Set<AnyCancellable> = []
    @ObservationIgnored private var observers: Set<AnyCancellable> = []
    @ObservationIgnored private var recorded = false
    @ObservationIgnored private var retried = false
    @ObservationIgnored private var seeking = false
    @ObservationIgnored private var lastSaved: Double = 0
    @ObservationIgnored private var artwork: MPMediaItemArtwork?

    /// Connects the player with its layer, Picture in Picture and the lock screen.
    override init() {
        super.init()
        surface.playerLayer.player = player
        surface.playerLayer.videoGravity = .resizeAspect
        player.allowsExternalPlayback = true
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pip = AVPictureInPictureController(playerLayer: surface.playerLayer)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
            pip?.delegate = self
        }
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] status in
            guard let self else { return }
            isPlaying = status != .paused
            isBuffering = status == .waitingToPlayAtSpecifiedRate
            if status == .paused { saveProgress() }
            updateNowPlaying()
        }.store(in: &observers)
        player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        let center = NotificationCenter.default
        center.publisher(for: UIApplication.didEnterBackgroundNotification).sink { [weak self] _ in
            guard let self else { return }
            saveProgress()
            // A layer that still owns the player pauses video in the background. Without it the sound goes on.
            if !isPictureInPicture { surface.playerLayer.player = nil }
        }.store(in: &observers)
        center.publisher(for: UIApplication.willEnterForegroundNotification).sink { [weak self] _ in
            guard let self else { return }
            surface.playerLayer.player = player
        }.store(in: &observers)
        registerRemoteCommands()
    }

    /// Hands over the connection and the categories to skip.
    func configure(api: APIClient?, categories: [String]) {
        if self.api?.base != api?.base || self.api?.token != api?.token { close() }
        self.api = api
        self.categories = categories
    }

    // MARK: Opening and closing

    /// Opens a video in the full player and starts it.
    func open(_ target: Video, at position: Double? = nil) {
        withAnimation(.snappy) { isExpanded = true }
        if target.id == video?.id, failure == nil {
            if let position { seek(to: position) }
            play()
            return
        }
        if let video { history.append(video) }
        start(target, at: position ?? target.resumePosition)
    }

    /// Replaces the running video without touching the history.
    private func start(_ target: Video, at position: Double) {
        guard let api else { return }
        finishCurrent()
        video = target
        related = []
        chapters = []
        segments = []
        failure = nil
        ended = false
        recorded = false
        retried = false
        artwork = nil
        time = position
        duration = target.watchDuration ?? 0
        buffered = 0
        lastSaved = position
        aspect = 16 / 9
        load(target, at: position)
        extras = Task { [categories] in
            async let details = api.details(target.id)
            if let details = try? await details, !Task.isCancelled {
                // The position on screen belongs to this session, everything else may be fresher on the server.
                video = details.video
                related = details.related.filter { $0.id != target.id }
            }
            async let chapters = api.chapters(target.id)
            async let segments = categories.isEmpty || target.isLive ? [] : SponsorBlock.segments(for: target.id, categories: categories)
            if let chapters = try? await chapters, !Task.isCancelled { self.chapters = chapters }
            if let segments = try? await segments, !Task.isCancelled { self.segments = segments }
            await loadArtwork(target)
        }
    }

    /// Fetches a ticket and hands the stream to the player.
    private func load(_ target: Video, at position: Double) {
        guard let api else { return }
        isBuffering = true
        activateAudio()
        loading?.cancel()
        loading = Task {
            do {
                // The server only issues tickets for videos in its library.
                if target.external { _ = try await api.details(target.id) }
                let ticket: PlaybackTicket
                do { ticket = try await api.playbackTicket(target.id) } catch let error as APIError where error.status == 404 {
                    _ = try await api.details(target.id)
                    ticket = try await api.playbackTicket(target.id)
                }
                guard !Task.isCancelled else {
                    try? await api.releaseTicket(target.id, ticket.ticket)
                    return
                }
                self.ticket = ticket
                let item = AVPlayerItem(url: try api.streamURL(ticket))
                item.audioTimePitchAlgorithm = .timeDomain
                observe(item)
                player.replaceCurrentItem(with: item)
                if position > 0 { await player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
                guard !Task.isCancelled else { return }
                player.defaultRate = speed
                player.play()
                keepTicketAlive(target.id, ticket.ticket)
            } catch {
                guard !Task.isCancelled else { return }
                show(error)
            }
        }
    }

    /// Watches one item for its size, its end and its failure.
    private func observe(_ item: AVPlayerItem) {
        itemObservers = []
        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self, weak item] status in
            guard let self, let item, item === player.currentItem, status == .failed else { return }
            recover(from: item.error)
        }.store(in: &itemObservers)
        item.publisher(for: \.presentationSize).receive(on: DispatchQueue.main).sink { [weak self] size in
            guard let self, size.width > 0, size.height > 0 else { return }
            aspect = size.width / size.height
        }.store(in: &itemObservers)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reachedEnd() }.store(in: &itemObservers)
    }

    /// Loads the stream once more after a failure, because a ticket may have expired in the background.
    private func recover(from error: (any Error)?) {
        guard let video, !retried else { return show(error ?? URLError(.unknown)) }
        retried = true
        load(video, at: time)
    }

    /// Shows an error in place of the video.
    private func show(_ error: any Error) {
        isBuffering = false
        failure = error.localizedDescription
        player.replaceCurrentItem(with: nil)
    }

    /// Tries a failed video again.
    func retry() {
        guard let video else { return }
        failure = nil
        retried = false
        load(video, at: time)
    }

    /// Saves the position and gives the ticket back.
    private func finishCurrent() {
        loading?.cancel()
        extras?.cancel()
        renewal?.cancel()
        cancelCountdown()
        isBoosted = false
        if !ended { saveProgress() }
        player.pause()
        player.replaceCurrentItem(with: nil)
        itemObservers = []
        if let api, let video, let ticket {
            Task { try? await api.releaseTicket(video.id, ticket.ticket) }
        }
        ticket = nil
    }

    /// Stops playback and removes the mini player.
    func close() {
        guard video != nil else { return }
        finishCurrent()
        pip?.stopPictureInPicture()
        video = nil
        related = []
        history = []
        withAnimation(.snappy) { isExpanded = false }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Renews the ticket every five minutes. It would expire after fifteen.
    private func keepTicketAlive(_ id: String, _ ticket: String) {
        renewal?.cancel()
        renewal = Task { [api] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                guard !Task.isCancelled else { return }
                try? await api?.renewTicket(id, ticket)
            }
        }
    }

    // MARK: Controls

    /// Starts or continues playback, from the beginning when the video has ended.
    func play() {
        activateAudio()
        if ended { seek(to: 0) }
        player.defaultRate = speed
        player.play()
    }

    /// Pauses playback.
    func pause() { player.pause() }

    /// Switches between playing and paused.
    func toggle() { isPlaying ? pause() : play() }

    /// Jumps to a position.
    func seek(to position: Double) {
        cancelCountdown()
        let target = max(0, duration > 0 ? min(position, duration) : position)
        time = target
        ended = false
        seeking = true
        Task {
            let tolerance = CMTime(seconds: 0.4, preferredTimescale: 600)
            let finished = await player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance)
            // An interrupted seek was replaced by a newer one, which clears the flag itself.
            if finished { seeking = false }
            updateNowPlaying()
        }
    }

    /// Jumps by a number of seconds.
    func skip(_ seconds: Double) { seek(to: time + seconds) }

    /// Plays the next suggested video.
    func playNext() {
        guard let next else { return }
        if let video { history.append(video) }
        start(next, at: next.resumePosition)
    }

    /// Restarts the video, or goes back to the previous one near its beginning.
    func playPrevious() {
        guard time < 4, let previous = history.popLast() else { return seek(to: 0) }
        start(previous, at: 0)
    }

    /// Starts Picture in Picture.
    func startPictureInPicture() { pip?.startPictureInPicture() }

    /// Applies the chosen speed to the running playback.
    private func applySpeed() {
        player.defaultRate = speed
        if player.timeControlStatus != .paused { player.rate = speed }
        updateNowPlaying()
    }

    /// Changes the open video, for example after a like.
    func update(_ change: (inout Video) -> Void) {
        guard var video else { return }
        change(&video)
        self.video = video
    }

    // MARK: Progress

    /// Runs four times a second while the player exists.
    private func tick(_ seconds: Double) {
        guard let item = player.currentItem, seconds.isFinite, !seeking else { return }
        time = seconds
        if item.duration.isNumeric { duration = item.duration.seconds }
        if let range = item.loadedTimeRanges.last?.timeRangeValue { buffered = range.end.seconds }
        guard player.timeControlStatus == .playing else { return }
        if !recorded, let api, let video {
            recorded = true
            Task { try? await api.recordPlayback(video.id) }
        }
        if let segment = segments.first(where: { seconds >= $0.start && seconds < $0.end - 0.5 }) {
            segments.removeAll { $0 == segment }
            seek(to: segment.end)
            announce(String(localized: "Segment skipped"))
        }
        if abs(seconds - lastSaved) >= 10 { saveProgress() }
    }

    /// Sends the position to the server, one request at a time.
    private func saveProgress() {
        guard let api, let video, !video.isLive, recorded, duration > 0, time > 0, time <= duration + 1 else { return }
        lastSaved = time
        let position = time, length = duration, previous = saving
        update { $0.watchPosition = position; $0.watchDuration = length }
        saving = Task {
            await previous?.value
            try? await api.saveProgress(video.id, position: position, duration: length)
        }
    }

    /// Marks the video as watched and goes on with the next one.
    private func reachedEnd() {
        guard let api, let video, !video.isLive else { return }
        ended = true
        let previous = saving
        saving = Task {
            await previous?.value
            try? await api.setWatched(video.id, true)
        }
        update { $0.watched = true }
        guard autoplay, next != nil else { return }
        // Nobody sees a countdown in the background or in a small window.
        if isExpanded, !isPictureInPicture, UIApplication.shared.applicationState == .active { startCountdown() } else { playNext() }
    }

    /// Counts down to the next video.
    private func startCountdown() {
        countdown = 5
        countdownTask = Task {
            while let left = countdown, left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                countdown = left - 1
            }
            playNext()
        }
    }

    /// Stops the countdown and stays with the finished video.
    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }

    /// Switches the temporary double speed on or off.
    func boost(_ active: Bool) {
        guard active != isBoosted, !active || player.timeControlStatus == .playing, video?.isLive != true else { return }
        isBoosted = active
        if player.timeControlStatus != .paused { player.rate = active ? 2 : speed }
    }

    /// Shows a short message.
    private func announce(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { notice = nil }
        }
    }

    // MARK: System integration

    /// Claims the audio session, so sound also plays with the ringer switched off.
    private func activateAudio() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// Connects the buttons on the lock screen and on headphones.
    private func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
        /// Binds one command to an action on the main actor.
        func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor (PlayerModel, Double) -> Void) {
            command.addTarget { @Sendable [weak self] event in
                let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? 0
                Task { @MainActor in if let self { action(self, position) } }
                return .success
            }
        }
        bind(center.playCommand) { model, _ in model.play() }
        bind(center.pauseCommand) { model, _ in model.pause() }
        bind(center.togglePlayPauseCommand) { model, _ in model.toggle() }
        bind(center.skipForwardCommand) { model, _ in model.skip(10) }
        bind(center.skipBackwardCommand) { model, _ in model.skip(-10) }
        bind(center.changePlaybackPositionCommand) { model, position in model.seek(to: position) }
    }

    /// Refreshes what the lock screen shows.
    private func updateNowPlaying() {
        guard let video else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: video.title,
            MPMediaItemPropertyArtist: video.channelTitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: player.timeControlStatus == .playing ? Double(speed) : 0,
            MPNowPlayingInfoPropertyIsLiveStream: video.isLive,
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Loads the picture for the lock screen.
    private func loadArtwork(_ target: Video) async {
        guard let api, let image = await ImageLoader.shared.image(target.thumbnail, api: api), video?.id == target.id else { return }
        artwork = Self.makeArtwork(image)
        updateNowPlaying()
    }

    /// Builds the artwork outside of the main actor, because the system asks for it on its own queue.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}

extension PlayerModel: AVPictureInPictureControllerDelegate {
    /// Notes that the floating window takes over.
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { isPictureInPicture = true }
    }

    /// Notes that the floating window is gone.
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { isPictureInPicture = false }
    }

    /// Brings the full player back when the user returns from the floating window.
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated { isExpanded = true }
        done(true)
    }
}
