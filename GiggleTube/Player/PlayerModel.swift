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
    /// The videos the user has lined up.
    private(set) var queue = PlayQueue() { didSet { if queue != oldValue { queue.store() } } }
    /// What was found for after this video, before anything was taken out of it.
    private var found: [Video] = []
    /// Whether the app chose the open video and not the user.
    private var isChosenByApp = false
    private(set) var chapters: [Chapter] = []
    private(set) var segments: [SkipSegment] = []
    /// The channels behind a collaboration, empty for a video of a single channel.
    private(set) var creators: [Channel] = []
    /// How YouTube names everyone behind a collaboration in a list, such as "Blender and 2 more". Shown until the channels themselves arrive.
    private(set) var credit: String?
    /// Why the channels behind a collaboration are missing, nil while they load or once they are there.
    private(set) var creatorProblem: String?
    @ObservationIgnored private var creatorLoad: Task<Void, Never>?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var time: Double = 0
    private(set) var duration: Double = 0
    private(set) var buffered: Double = 0
    private(set) var failure: String?
    private(set) var ended = false
    private(set) var aspect: Double = 16 / 9
    private(set) var isPictureInPicture = false
    /// Whether the video has shown its first frame. Until then its still stands in for it.
    private(set) var hasPicture = false
    /// Whether the video comes from this device.
    private(set) var isLocal = false
    /// A short message above the controls, for example after a skipped segment.
    private(set) var notice: String?
    /// Seconds until the next video starts by itself, nil when nothing is waiting.
    private(set) var countdown: Int?
    /// Plays at double speed while the user holds a finger on the video.
    private(set) var isBoosted = false
    /// Whether the picture fills a full screen and loses its edges.
    var fillsScreen = false { didSet { surface.playerLayer.videoGravity = fillsScreen ? .resizeAspectFill : .resizeAspect } }
    private(set) var isExpanded = false
    /// True while the full player shrinks into the small one.
    private(set) var isCollapsing = false
    /// A channel to show after leaving the player.
    var requestedChannel: Channel?
    var speed: Float = 1 { didSet { applySpeed() } }
    var autoplay = UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoplay, forKey: "autoplay") }
    }

    // MARK: Tools

    /// Starts the video again when it ends.
    var loops = false
    /// Whether marked segments of this video are skipped.
    var skipsSegments = true
    /// Segments the user wants to see in this video.
    var keptSegments: Set<SkipSegment> = []
    /// When playback pauses by itself.
    private(set) var sleepsAt: Date?
    private(set) var sleepsAtEnd = false
    /// What the server can stream for this video, nil until it has answered.
    private(set) var options: StreamOptions?
    /// The chosen quality, nil for the one the server picks.
    private(set) var quality: String?
    /// The chosen sound track, nil for the one of the profile.
    private(set) var audioTrack: String?
    /// The lines of the picture that is playing now.
    private(set) var resolution: Int?
    private(set) var captionTracks: [CaptionTrack] = []
    private(set) var captionLanguage: String?
    private(set) var captionsOn = false
    private(set) var isLoadingCaptions = false
    /// The caption at the current position.
    private(set) var caption: String?
    /// A picture taken from the video, ready to be shared.
    var capture: Capture?
    private(set) var preferences = Preferences()
    /// The part of a live stream that can be played, in seconds of the stream.
    private(set) var liveWindow: ClosedRange<Double>?

    /// Whether a live stream plays its newest part.
    var isAtLiveEdge: Bool { liveWindow.map { time > $0.upperBound - 20 } ?? true }

    struct Capture: Identifiable { let id = UUID(); let url: URL }

    var hasPrevious: Bool { !history.isEmpty }
    /// What follows by itself, without the videos that are lined up or not wanted. An entry leaves at once when the user is not interested.
    var related: [Video] { found.filter { !queue.contains($0.id) && discover?.isHidden($0) != true } }
    var next: Video? { queue.videos.first ?? related.first { !$0.isLive && !$0.isUpcoming } }
    /// The next two videos, for the end cards.
    var upcoming: [Video] { Array((queue.videos + related.filter { !$0.isLive && !$0.isUpcoming }).prefix(2)) }
    /// Whether end cards fit: not for a live stream, when the video starts over, or when the user wants to stop here or has hidden them.
    var allowsEndCards: Bool { !hidesEndCards && !loops && !sleepsAtEnd && !isPictureInPicture && countdown == nil && failure == nil && video?.isLive == false }
    /// Whether the user has hidden the end cards of the open video.
    private var hidesEndCards = false
    /// Whether the open video is a suggestion the user can turn down.
    var isSuggestion: Bool {
        guard let video, let discover, !discover.isHidden(video) else { return false }
        return isChosenByApp || discover.suggests(video)
    }

    // MARK: Internals

    @ObservationIgnored let surface = PlayerLayerView()
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var pip: AVPictureInPictureController?
    @ObservationIgnored private var api: APIClient?
    /// The videos kept on this device.
    @ObservationIgnored weak var downloads: Downloads?
    /// Suggestions of other channels, which may follow a video.
    @ObservationIgnored weak var discover: Discover?
    /// What the server suggests for the open video.
    @ObservationIgnored private var suggested: [Video] = []
    /// True from the wish to play until the stream was handed over. The late pause of the old video must not end the waiting.
    @ObservationIgnored private var isStarting = false
    /// The next video the server was asked to prepare.
    @ObservationIgnored private var warmed: String?
    @ObservationIgnored private var passed: Set<SkipSegment> = []
    @ObservationIgnored private var cues: [Cue] = []
    @ObservationIgnored private var captionTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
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
        QualityPreference.prepare()
        surface.playerLayer.player = player
        surface.playerLayer.videoGravity = .resizeAspect
        player.allowsExternalPlayback = true
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] status in
            guard let self else { return }
            isPlaying = status != .paused
            isBuffering = isStarting || status == .waitingToPlayAtSpecifiedRate
            if status == .paused { saveProgress() }
            updateNowPlaying()
        }.store(in: &observers)
        surface.playerLayer.publisher(for: \.isReadyForDisplay).receive(on: DispatchQueue.main).sink { [weak self] isReady in
            if isReady, self?.player.currentItem != nil { withAnimation(.easeOut(duration: 0.15)) { self?.hasPicture = true } }
        }.store(in: &observers)
        player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        let center = NotificationCenter.default
        center.publisher(for: UIApplication.didEnterBackgroundNotification).sink { [weak self] _ in
            guard let self else { return }
            saveProgress()
        }.store(in: &observers)
        // Applies a changed choice at once, not only at the next start.
        center.publisher(for: UserDefaults.didChangeNotification).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.applyLeavingAction() }.store(in: &observers)
        applyLeavingAction()
        registerRemoteCommands()
    }

    /// Tells the system whether to show Picture in Picture, to go on with the sound or to pause.
    private func applyLeavingAction() {
        let action = LeavingAction.current()
        // A large player goes into Picture in Picture even without this permission, as long as a controller exists.
        if action == .picture {
            preparePictureInPicture()
            if pip?.canStartPictureInPictureAutomaticallyFromInline == false { pip?.canStartPictureInPictureAutomaticallyFromInline = true }
        } else if !isPictureInPicture { pip = nil }
        // The sound also goes on with Picture in Picture, because a locked phone has none.
        let policy: AVPlayerAudiovisualBackgroundPlaybackPolicy = action == .pause ? .automatic : .continuesIfPossible
        if player.audiovisualBackgroundPlaybackPolicy != policy { player.audiovisualBackgroundPlaybackPolicy = policy }
    }

    /// Creates the controller for Picture in Picture unless there is one.
    private func preparePictureInPicture() {
        guard pip == nil, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        pip = AVPictureInPictureController(playerLayer: surface.playerLayer)
        pip?.delegate = self
    }

    /// Hands over the connection and the settings of the profile. Choices made in the player last until the setting changes.
    func configure(api: APIClient?, preferences: Preferences) {
        if self.api?.base != api?.base || self.api?.token != api?.token { close() }
        self.api = api
        let old = self.preferences
        self.preferences = preferences
        if old.speed != preferences.speed { speed = preferences.speed }
        if old.captionsOn != preferences.captionsOn, captionsOn != preferences.captionsOn { toggleCaptions() }
    }

    // MARK: Opening and closing

    /// Shows the full player, also when it is just leaving.
    func expand() {
        isCollapsing = false
        isExpanded = true
    }

    /// Lets the full player shrink into the small one.
    func collapse() { if isExpanded { isCollapsing = true } }

    /// Notes that the picture has arrived in its corner, unless the user has changed their mind on the way.
    func finishCollapse() {
        guard isCollapsing else { return }
        isCollapsing = false
        isExpanded = false
    }

    /// Opens a video in the full player and starts it.
    func open(_ target: Video, at position: Double? = nil) {
        expand()
        if target.id == video?.id, failure == nil {
            if let position { seek(to: position) }
            play()
            return
        }
        if let video { history.append(video) }
        start(target, at: position ?? target.resumePosition, plays: preferences.startsOnOpen)
    }

    /// Replaces the running video without touching the history.
    private func start(_ target: Video, at position: Double, plays: Bool = true) {
        guard let api else { return }
        finishCurrent()
        video = target
        queue.remove(target.id)
        isChosenByApp = false
        hidesEndCards = false
        hasPicture = false
        found = []
        suggested = []
        creators = []
        credit = Collaborations.shared.credit(of: target)
        creatorLoad?.cancel()
        creatorProblem = nil
        chapters = []
        segments = []
        passed = []
        keptSegments = []
        skipsSegments = true
        liveWindow = nil
        options = nil
        quality = nil
        audioTrack = nil
        resolution = nil
        resetCaptions()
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
        load(target, at: position, plays: plays, picksQuality: true)
        if captionsOn { loadCaptions() }
        extras = Task { [categories = preferences.skipCategories] in
            async let details = api.details(target.id)
            if let details = try? await details, !Task.isCancelled {
                // The position on screen belongs to this session, everything else may be fresher on the server.
                video = details.video
                suggested = details.related
                findRelated()
                if details.video.views == nil { loadViews(target.id) }
            }
            // Comes after the details, because they make the server know the video, but does not need them.
            if !Task.isCancelled { loadCreators(target.id) }
            if let kept = downloads?[target.id]?.chapters, !kept.isEmpty { self.chapters = kept }
            async let chapters = api.chapters(target.id)
            async let segments = categories.isEmpty || target.isLive ? [] : SponsorBlock.segments(for: target.id, categories: categories)
            if let chapters = try? await chapters, !Task.isCancelled { self.chapters = chapters }
            if let segments = try? await segments, !Task.isCancelled { self.segments = segments }
            await loadArtwork(target)
        }
    }

    /// Asks who made the open video together. Asks again after an error, and when the list named several channels but the server only one.
    private func loadCreators(_ id: String) {
        guard let api else { return }
        creatorLoad?.cancel()
        creatorProblem = nil
        creatorLoad = Task {
            var problem = ""
            for pause in [0, 3, 10] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled else { return }
                do {
                    let channels = try await api.creators(id)
                    guard !Task.isCancelled else { return }
                    if channels.count > 1 {
                        Collaborations.shared.learn(id, channels: channels)
                        return withAnimation { creators = channels }
                    }
                    if credit == nil { return }
                    problem = String(localized: "Your server only names one channel for this video.")
                } catch { problem = error.localizedDescription }
            }
            if !Task.isCancelled { creatorProblem = problem }
        }
    }

    /// Asks once more for the channels behind the open video.
    func retryCreators() { if let video { loadCreators(video.id) } }

    /// Asks for the views of the open video when the server does not know them. That costs a request to YouTube, so lists never do it.
    private func loadViews(_ id: String) {
        guard let api else { return }
        Task {
            guard let views = try? await api.freshDetails(id).video.views, video?.id == id else { return }
            update { $0.views = views }
        }
    }

    /// Looks for what follows the open video. Sorting a long list takes a moment, so nothing waits for it.
    private func findRelated() {
        guard let api, let video else { return }
        Task {
            let list = await UpNext.videos(after: video, suggested: suggested, api: api, preferences: preferences, discover: discover)
            if self.video?.id == video.id { found = list }
        }
    }

    /// Fetches a ticket and hands the stream to the player.
    private func load(_ target: Video, at position: Double, plays: Bool = true, picksQuality: Bool = false) {
        guard let api else { return }
        isStarting = true
        isBuffering = true
        activateAudio()
        loading?.cancel()
        let file = downloads?.playable(target.id)
        isLocal = file != nil
        loading = Task {
            do {
                if let file { return await begin(AVPlayerItem(url: file), of: target, at: position, plays: plays) }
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
                if let old = self.ticket { Task { try? await api.releaseTicket(target.id, old.ticket) } }
                self.ticket = ticket
                if picksQuality, !target.isLive, let wanted = QualityPreference.resolution(preferences) {
                    let options = try? await api.streamOptions(target.id)
                    guard !Task.isCancelled else { return }
                    self.options = options
                    if let best = options?.best(upTo: wanted), best.id != options?.defaultQuality { quality = best.id }
                }
                keepTicketAlive(target.id, ticket.ticket)
                await begin(AVPlayerItem(url: try api.streamURL(ticket, choice: choice)), of: target, at: position, plays: plays)
            } catch {
                guard !Task.isCancelled else { return }
                show(error)
            }
        }
    }

    /// Hands a stream or a file to the player and starts it.
    private func begin(_ item: AVPlayerItem, of target: Video, at position: Double, plays: Bool) async {
        item.audioTimePitchAlgorithm = .timeDomain
        observe(item)
        player.replaceCurrentItem(with: item)
        if position > 0 { await player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
        guard !Task.isCancelled else { return }
        player.defaultRate = target.isLive ? 1 : speed
        isStarting = false
        if plays { player.play() } else { isBuffering = false }
    }

    /// Lets the server look up the next video shortly before it starts. It is asked for anyway, so YouTube sees no extra request.
    private func warmNext() {
        guard autoplay, !loops, !sleepsAtEnd, duration > 60, duration - time < 25, let api, let next, warmed != next.id, downloads?.playable(next.id) == nil else { return }
        warmed = next.id
        Task { _ = try? await api.streamOptions(next.id) }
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
            resolution = Int(min(size.width, size.height))
        }.store(in: &itemObservers)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reachedEnd() }.store(in: &itemObservers)
    }

    /// Loads the stream once more after a failure, because a ticket may have expired in the background.
    private func recover(from error: (any Error)?) {
        guard let video, !retried else { return show(error ?? URLError(.unknown)) }
        retried = true
        if quality != nil || audioTrack != nil {
            // The chosen stream may be gone, the standard one is the safest second try.
            quality = nil
            audioTrack = nil
            announce(String(localized: "Quality not available"))
        }
        load(video, at: time)
    }

    /// The chosen stream in the form the server expects, for example "1440-av01~de".
    private var choice: String? {
        let text = (quality ?? "") + (audioTrack.map { "~" + $0 } ?? "")
        return text.isEmpty ? nil : text
    }

    /// Loads the list for the quality menu.
    func loadOptions() async {
        guard options == nil, !isLocal, let api, let video, !video.isLive, let loaded = try? await api.streamOptions(video.id), self.video?.id == video.id else { return }
        options = loaded
    }

    /// Changes quality or sound track and goes on at the same position.
    func select(quality: String?, audioTrack: String?) {
        guard let video, quality != self.quality || audioTrack != self.audioTrack else { return }
        self.quality = quality
        self.audioTrack = audioTrack
        retried = false
        load(video, at: time, plays: isPlaying)
    }

    /// Shows an error in place of the video.
    private func show(_ error: any Error) {
        isStarting = false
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
    private func finishCurrent(unloads: Bool = true) {
        loading?.cancel()
        extras?.cancel()
        renewal?.cancel()
        cancelCountdown()
        isBoosted = false
        if !ended { saveProgress() }
        player.pause()
        if unloads { player.replaceCurrentItem(with: nil) }
        itemObservers = []
        if let api, let video, let ticket {
            Task { try? await api.releaseTicket(video.id, ticket.ticket) }
        }
        ticket = nil
    }

    /// Stops playback and removes the mini player.
    func close() {
        guard video != nil else { return }
        finishCurrent(unloads: false)
        pip?.stopPictureInPicture()
        withAnimation(.easeOut(duration: 0.2)) {
            video = nil
            isCollapsing = false
            isExpanded = false
        }
        found = []
        suggested = []
        history = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        Task {
            // Unloading and giving back the sound take a moment, so the window goes first.
            try? await Task.sleep(for: .milliseconds(250))
            guard video == nil else { return }
            player.replaceCurrentItem(with: nil)
            await Self.releaseAudio()
            // Another video may have been opened in the meantime.
            if video != nil { activateAudio() }
        }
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
        player.defaultRate = video?.isLive == true ? 1 : speed
        player.play()
    }

    /// Pauses playback.
    func pause() { player.pause() }

    /// Switches between playing and paused.
    func toggle() { isPlaying ? pause() : play() }

    /// Jumps to a position.
    func seek(to position: Double) {
        cancelCountdown()
        let target = liveWindow.map { min(max(position, $0.lowerBound), $0.upperBound) } ?? max(0, duration > 0 ? min(position, duration) : position)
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

    /// Returns to the newest part of a live stream.
    func jumpToLive() {
        guard let liveWindow else { return }
        seek(to: liveWindow.upperBound - 6)
        play()
    }

    /// Jumps to the next chapter, or to the start of this one and then to the one before.
    func jumpChapter(forward: Bool) {
        let target = forward ? chapters.first { $0.start > time + 0.5 } : chapters.last { $0.start < time - 3 }
        if let target { seek(to: target.start) } else if !forward { seek(to: 0) }
    }

    /// Moves by one picture and stays paused.
    func stepFrame(forward: Bool) {
        pause()
        guard let item = player.currentItem else { return }
        let step = CMTime(seconds: 1 / preferences.frameRate, preferredTimescale: 90_000)
        let target = forward ? item.currentTime() + step : item.currentTime() - step
        time = max(0, target.seconds)
        Task { await player.seek(to: CMTimeMaximum(.zero, target), toleranceBefore: .zero, toleranceAfter: .zero) }
    }

    /// Takes the current picture out of the video and offers it for sharing.
    func captureFrame() {
        guard let item = player.currentItem, let video else { return }
        let position = time, preferences = preferences
        Task {
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            item.add(output)
            defer { item.remove(output) }
            // A paused player hands out nothing new until it is asked for the same picture again.
            if player.timeControlStatus == .paused { await player.seek(to: item.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero) }
            for _ in 0..<40 {
                if let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) {
                    let image = CIImage(cvPixelBuffer: buffer)
                    guard let picture = CIContext().createCGImage(image, from: image.extent),
                          let url = try? Screenshot.write(UIImage(cgImage: picture), video: video, position: position, preferences: preferences) else { break }
                    capture = Capture(url: url)
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            announce(String(localized: "The picture could not be saved"))
        }
    }

    // MARK: Sleep timer

    /// Pauses after a number of minutes. Nil switches the timer off.
    func sleep(after minutes: Int?) {
        sleepTask?.cancel()
        sleepsAtEnd = false
        sleepsAt = minutes.map { Date.now.addingTimeInterval(Double($0) * 60) }
        guard let sleepsAt else { return }
        sleepTask = Task {
            try? await Task.sleep(for: .seconds(sleepsAt.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self.sleepsAt = nil
            cancelCountdown()
            pause()
        }
    }

    /// Stops after the running video.
    func sleepAtEnd() {
        sleep(after: nil)
        sleepsAtEnd = true
    }

    // MARK: Captions

    /// Shows or hides captions.
    func toggleCaptions() {
        captionsOn.toggle()
        if captionsOn { loadCaptions() } else { caption = nil }
    }

    /// Shows another caption track.
    func selectCaptions(_ language: String) {
        captionLanguage = language
        cues = []
        caption = nil
        captionsOn = true
        loadCaptions()
    }

    /// Forgets the captions of the last video.
    private func resetCaptions() {
        captionTask?.cancel()
        captionTracks = []
        captionLanguage = nil
        cues = []
        caption = nil
        isLoadingCaptions = false
    }

    /// Loads the list of tracks and then the chosen one.
    private func loadCaptions() {
        guard let api, let video, !video.isLive, cues.isEmpty else { return }
        captionTask?.cancel()
        if captionLanguage == nil, let kept = downloads?[video.id]?.cues, !kept.isEmpty { return cues = kept }
        isLoadingCaptions = true
        captionTask = Task {
            do {
                if captionTracks.isEmpty {
                    let tracks = try await api.captionTracks(video.id)
                    guard !Task.isCancelled else { return }
                    captionTracks = tracks
                }
                if captionLanguage == nil { captionLanguage = CaptionTrack.preferred(preferences.captionLanguage, in: captionTracks)?.lang }
                if let captionLanguage {
                    let loaded = try await api.captions(video.id, language: captionLanguage)
                    guard !Task.isCancelled else { return }
                    cues = loaded
                } else { announce(String(localized: "No captions available")) }
            } catch {
                guard !Task.isCancelled else { return }
                announce(String(localized: "No captions available"))
            }
            isLoadingCaptions = false
        }
    }

    /// Plays the video that follows.
    func playNext() {
        guard next != nil else { return }
        if let video { history.append(video) }
        advance()
    }

    /// Plays a video the user picked from the end cards.
    func playNow(_ target: Video) {
        if let video { history.append(video) }
        start(target, at: target.resumePosition)
    }

    /// Hides the end cards until another video is open.
    func hideEndCards() { hidesEndCards = true }

    /// Starts the video that follows and notes whether the user had lined it up.
    private func advance() {
        guard let next else { return }
        let isQueued = queue.contains(next.id)
        start(next, at: next.resumePosition)
        isChosenByApp = !isQueued
    }

    // MARK: Queue and suggestions

    /// Takes over the queue of the profile from the last start.
    func restoreQueue() { queue = .stored() }

    /// Lines a video up, either right behind the open one or at the end.
    func enqueue(_ video: Video, first: Bool) {
        if first { queue.putFirst(video) } else { queue.append(video) }
    }

    /// Takes a video out of the queue.
    func dequeue(_ video: Video) { adjust { queue.remove(video.id) } }

    /// Empties the queue.
    func clearQueue() { adjust { queue = PlayQueue() } }

    /// Never suggests a video again and takes it out of what follows.
    func reject(_ video: Video) {
        adjust {
            queue.remove(video.id)
            discover?.hide(video)
        }
    }

    /// Never suggests a channel again. Videos of it that the user has lined up stay.
    func rejectChannel(_ id: String, title: String) { adjust { discover?.hideChannel(id, title: title) } }

    /// Turns the open video down and goes on with the next one. It does not count as the previous video.
    func rejectOpen() {
        guard let video else { return }
        discover?.hide(video)
        if next != nil { advance() } else { announce(String(localized: "This video will not be suggested again")) }
    }

    /// Changes what follows. A running countdown starts over for another video, and an emptied list is filled again.
    private func adjust(_ change: () -> Void) {
        let before = next?.id
        change()
        if related.isEmpty { findRelated() }
        guard countdown != nil, next?.id != before else { return }
        cancelCountdown()
        if next != nil { startCountdown() }
    }

    /// Restarts the video, or goes back to the previous one near its beginning.
    func playPrevious() {
        guard time < 4, let previous = history.popLast() else { return seek(to: 0) }
        start(previous, at: 0)
    }

    /// Starts Picture in Picture.
    func startPictureInPicture() {
        preparePictureInPicture()
        Task {
            // A fresh controller needs a moment until it is ready.
            for _ in 0..<20 where pip?.isPictureInPicturePossible == false { try? await Task.sleep(for: .milliseconds(100)) }
            guard let pip, pip.isPictureInPicturePossible else {
                announce(String(localized: "Picture in Picture is not available right now"))
                return applyLeavingAction()
            }
            pip.startPictureInPicture()
        }
    }

    /// Applies the chosen speed to the running playback.
    private func applySpeed() {
        guard video?.isLive != true else { return }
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
        if video?.isLive == true, let range = item.seekableTimeRanges.last?.timeRangeValue, range.duration.seconds > 30 {
            liveWindow = range.start.seconds...range.end.seconds
        }
        if captionsOn {
            let text = cues.last { $0.start <= seconds && seconds < $0.end }?.text
            if text != caption { caption = text }
        }
        guard player.timeControlStatus == .playing else { return }
        if !recorded, let api, let video {
            recorded = true
            Task { try? await api.recordPlayback(video.id) }
        }
        if skipsSegments, let segment = segments.first(where: { seconds >= $0.start && seconds < $0.end - 0.5 && !passed.contains($0) && !keptSegments.contains($0) }) {
            // Going back into a skipped segment is a wish to see it.
            passed.insert(segment)
            seek(to: segment.end)
            announce(String(localized: "Skipped: \(segment.name)"))
        }
        if abs(seconds - lastSaved) >= 10 { saveProgress() }
        warmNext()
    }

    /// Sends the position to the server, one request at a time.
    private func saveProgress() {
        guard let api, let video, !video.isLive, recorded, duration > 0, time > 0, time <= duration + 1 else { return }
        lastSaved = time
        let position = time, length = duration, previous = saving
        update { $0.watchPosition = position; $0.watchDuration = length }
        saving = Task {
            await previous?.value
            let sent = (try? await api.saveProgress(video.id, position: position, duration: length)) != nil
            downloads?.record(video.id, sent: sent) { $0.watchPosition = position; $0.watchDuration = length }
        }
    }

    /// Marks the video as watched and goes on with the next one.
    private func reachedEnd() {
        guard let api, let video, !video.isLive else { return }
        ended = true
        let previous = saving
        saving = Task {
            await previous?.value
            let sent = (try? await api.setWatched(video.id, true)) != nil
            downloads?.record(video.id, sent: sent) { $0.watched = true }
        }
        update { $0.watched = true }
        if sleepsAtEnd {
            sleepsAtEnd = false
            return
        }
        if loops {
            play()
            return
        }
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
    func announce(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { notice = nil }
        }
    }

    // MARK: System integration

    /// Lets other apps go on with their sound. The system blocks the caller while it does this, so it runs beside the interface.
    @concurrent nonisolated private static func releaseAudio() async {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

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
        MainActor.assumeIsolated {
            isPictureInPicture = false
            // Lets go of a controller that only the button had asked for, after the system is done with it.
            Task { applyLeavingAction() }
        }
    }

    /// Cleans up when the system refuses to start.
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) {
        MainActor.assumeIsolated {
            isPictureInPicture = false
            Task { applyLeavingAction() }
        }
    }

    /// Brings the full player back when the user returns from the floating window.
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated { expand() }
        done(true)
    }
}
