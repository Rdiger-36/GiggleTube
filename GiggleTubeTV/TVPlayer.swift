import AVKit
import Combine
import SwiftUI

/// Plays one video at a time on the television and keeps the server informed about it.
/// The system draws the controls, so this only cares about the stream and what belongs to it.
@Observable
final class TVPlayer {
    private(set) var video: Video?
    private(set) var related: [Video] = []
    private(set) var failure: String?
    private(set) var caption: String?
    private(set) var notice: String?
    private(set) var options: StreamOptions?
    private(set) var quality: String?
    private(set) var audioTrack: String?
    private(set) var captionsOn = false
    private(set) var chapters: [Chapter] = []
    /// Whether the end is near, so the next video can be offered.
    private(set) var isEnding = false
    private(set) var preferences = Preferences()
    /// Whether the video is on this device or on its way. Views read this one, because the list of downloads changes with every bit of progress.
    private(set) var isKept = false
    /// A channel to show after leaving the player.
    var requestedChannel: Channel?

    var isOpen: Bool { video != nil }
    var next: Video? { related.first { !$0.isLive && !$0.isUpcoming } }
    let player = AVPlayer()

    @ObservationIgnored weak var downloads: Downloads?
    @ObservationIgnored weak var discover: Discover?
    @ObservationIgnored private var session: Session?
    @ObservationIgnored private var time: Double = 0
    @ObservationIgnored private var duration: Double = 0
    @ObservationIgnored private var lastSaved: Double = 0
    @ObservationIgnored private var recorded = false
    @ObservationIgnored private var retried = false
    @ObservationIgnored private var segments: [SkipSegment] = []
    @ObservationIgnored private var passed: Set<SkipSegment> = []
    @ObservationIgnored private var cues: [Cue] = []
    @ObservationIgnored private var ticket: PlaybackTicket?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var renewal: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var observers: Set<AnyCancellable> = []
    @ObservationIgnored private var itemObservers: Set<AnyCancellable> = []

    private var api: APIClient? { session?.api }

    /// Watches the player for its position and its pauses.
    init() {
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] in if $0 == .paused { self?.saveProgress() } }.store(in: &observers)
        player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
    }

    // MARK: Opening and closing

    /// Opens a video and starts it.
    func open(_ target: Video, at position: Double? = nil, session: Session) {
        finishCurrent()
        self.session = session
        preferences = session.preferences
        captionsOn = preferences.captionsOn
        video = target
        related = []; chapters = []; segments = []; passed = []; cues = []
        caption = nil; failure = nil; options = nil; quality = nil; audioTrack = nil
        if let kept = downloads?[target.id], kept.stage == .done { chapters = kept.chapters; cues = kept.cues }
        isEnding = false; recorded = false; retried = false
        time = position ?? target.resumePosition
        duration = target.watchDuration ?? 0
        lastSaved = time
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        load(target, at: time, picksQuality: true)
        tasks = [Task { await loadExtras(target) }]
        if captionsOn, cues.isEmpty { loadCaptions() }
    }

    /// Stops playback and leaves the player.
    func close() {
        guard video != nil else { return }
        finishCurrent()
        video = nil
        related = []
    }

    /// Goes on with the next video.
    func playNext() { if let next, let session { open(next, session: session) } }

    /// Saves the position, stops everything and gives the ticket back.
    private func finishCurrent() {
        saveProgress()
        loading?.cancel()
        renewal?.cancel()
        tasks.forEach { $0.cancel() }
        player.pause()
        player.replaceCurrentItem(with: nil)
        itemObservers = []
        if let api, let video, let ticket { Task { try? await api.releaseTicket(video.id, ticket.ticket) } }
        ticket = nil
    }

    /// Looks up suggestions, chapters and the parts to skip.
    private func loadExtras(_ target: Video) async {
        guard let api else { return }
        if let details = try? await api.details(target.id), !Task.isCancelled {
            video = details.video
            // Sorting a long list takes a moment, so nothing else waits for it.
            Task {
                let list = await UpNext.videos(after: details.video, suggested: details.related, api: api, preferences: preferences, discover: discover)
                if video?.id == target.id { related = list }
            }
        }
        let categories = preferences.skipCategories
        async let chapters = api.chapters(target.id)
        async let segments = categories.isEmpty || target.isLive ? [] : SponsorBlock.segments(for: target.id, categories: categories)
        if let list = try? await chapters, !Task.isCancelled, !list.isEmpty { self.chapters = list }
        if let list = try? await segments, !Task.isCancelled { self.segments = list }
        // A kept file has only one form, so nothing is left to choose.
        guard downloads?.playable(target.id) == nil else { return }
        let options = try? await api.streamOptions(target.id)
        if !Task.isCancelled, self.options == nil { self.options = options }
    }

    /// Fetches a ticket and hands the stream to the player.
    private func load(_ target: Video, at position: Double, picksQuality: Bool = false) {
        guard let api else { return }
        loading?.cancel()
        if !retried, quality == nil, audioTrack == nil, let file = downloads?.playable(target.id) {
            loading = Task { await play(AVPlayerItem(url: file), target, at: position) }
            return
        }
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
                if let old = self.ticket { Task { try? await api.releaseTicket(target.id, old.ticket) } }
                self.ticket = ticket
                keepTicketAlive(target.id, ticket.ticket)
                if picksQuality, !target.isLive, let wanted = QualityPreference.resolution(preferences) {
                    let options = try? await api.streamOptions(target.id)
                    guard !Task.isCancelled else { return }
                    self.options = options
                    if let best = options?.best(upTo: wanted), best.id != options?.defaultQuality { quality = best.id }
                }
                await play(AVPlayerItem(url: try api.streamURL(ticket, choice: choice)), target, at: position)
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }

    /// Hands a stream or a kept file to the player.
    private func play(_ item: AVPlayerItem, _ target: Video, at position: Double) async {
        item.externalMetadata = Self.metadata(target)
        observe(item)
        player.replaceCurrentItem(with: item)
        if position > 0 { await player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
        guard !Task.isCancelled else { return }
        player.defaultRate = target.isLive ? 1 : preferences.speed
        player.play()
        await addArtwork(target, to: item)
    }

    /// The chosen stream in the form the server expects.
    private var choice: String? {
        let text = (quality ?? "") + (audioTrack.map { "~" + $0 } ?? "")
        return text.isEmpty ? nil : text
    }

    /// Watches one item for its end and its failure.
    private func observe(_ item: AVPlayerItem) {
        itemObservers = []
        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self, weak item] status in
            guard let self, let item, status == .failed, item === player.currentItem, let video else { return }
            // A ticket may have expired, or the chosen quality is gone. The standard one is the safest second try.
            guard !retried else { failure = item.error?.localizedDescription ?? ""; return }
            retried = true
            quality = nil
            audioTrack = nil
            load(video, at: time)
        }.store(in: &itemObservers)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reachedEnd() }.store(in: &itemObservers)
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

    // MARK: Choices

    /// Changes quality or sound track and goes on at the same position.
    func select(quality: String?, audioTrack: String?) {
        guard let video, quality != self.quality || audioTrack != self.audioTrack else { return }
        self.quality = quality
        self.audioTrack = audioTrack
        retried = false
        load(video, at: time)
    }

    /// Shows or hides captions for this video.
    func toggleCaptions() {
        captionsOn.toggle()
        caption = nil
        if captionsOn, cues.isEmpty { loadCaptions() }
    }

    /// Loads the captions in the language of the profile.
    private func loadCaptions() {
        guard let api, let video else { return }
        let language = preferences.captionLanguage
        tasks.append(Task {
            guard let tracks = try? await api.captionTracks(video.id), let track = CaptionTrack.preferred(language, in: tracks),
                  let cues = try? await api.captions(video.id, language: track.lang), !Task.isCancelled else {
                if !Task.isCancelled { announce(String(localized: "No captions")) }
                return
            }
            self.cues = cues
        })
    }

    /// Looks up whether the open video is kept.
    private func refreshKept() {
        let kept = video.flatMap { downloads?[$0.id] }.map { $0.stage != .failed } ?? false
        if kept != isKept { isKept = kept }
    }

    /// Keeps the video on this device or removes it. A kept file that is playing stays until the end.
    func toggleDownload() {
        guard let video, let downloads else { return }
        defer {
            // The clock stands still while the video is paused, so this looks by itself.
            Task { for _ in 0..<8 { try? await Task.sleep(for: .milliseconds(400)); refreshKept() } }
        }
        if !isKept { return downloads.add(video) }
        guard (player.currentItem?.asset as? AVURLAsset)?.url.isFileURL != true else { return announce(String(localized: "This download is playing right now.")) }
        downloads.remove(video.id)
    }

    /// Likes the video or takes that back.
    func toggleLike() {
        guard let api, let video else { return }
        self.video?.liked = !video.liked
        Task { do { try await api.like(video.id, !video.liked) } catch { if self.video?.id == video.id { self.video?.liked = video.liked } } }
    }

    // MARK: Progress

    /// Runs four times a second while the player exists.
    private func tick(_ seconds: Double) {
        guard let item = player.currentItem, item.status == .readyToPlay, seconds.isFinite, let video else { return }
        time = seconds
        if item.duration.isNumeric { duration = item.duration.seconds }
        refreshKept()
        let text = captionsOn ? cues.last { $0.start <= seconds && seconds < $0.end }?.text : nil
        if text != caption { caption = text }
        guard player.timeControlStatus == .playing else { return }
        if !recorded {
            recorded = true
            Task { [api] in try? await api?.recordPlayback(video.id) }
        }
        if let segment = segments.first(where: { seconds >= $0.start && seconds < $0.end - 0.5 && !passed.contains($0) }) {
            // Going back into a skipped part is a wish to see it.
            passed.insert(segment)
            player.seek(to: CMTime(seconds: segment.end, preferredTimescale: 600))
            announce(String(localized: "Skipped: \(SkipSegment.name(segment.category))"))
        }
        let ending = !video.isLive && duration > 60 && duration - seconds < 20
        if ending != isEnding { isEnding = ending }
        if abs(seconds - lastSaved) >= 10 { saveProgress() }
    }

    /// Sends the position to the server, one request at a time.
    private func saveProgress() {
        guard let api, let video, !video.isLive, recorded, duration > 0, time > 0, time <= duration + 1 else { return }
        lastSaved = time
        let position = time, length = duration, previous = saving
        saving = Task {
            await previous?.value
            let sent = (try? await api.saveProgress(video.id, position: position, duration: length)) != nil
            downloads?.record(video.id, sent: sent) { $0.watchPosition = position; $0.watchDuration = length }
        }
    }

    /// Marks the video as watched and goes on with the next one, or leaves the player.
    private func reachedEnd() {
        guard let api, let video, !video.isLive else { return }
        let previous = saving
        saving = Task {
            await previous?.value
            let sent = (try? await api.setWatched(video.id, true)) != nil
            downloads?.record(video.id, sent: sent) { $0.watched = true }
        }
        // The position at the end must not follow the mark.
        recorded = false
        if UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true, next != nil { playNext() } else { close() }
    }

    /// Shows a short message.
    private func announce(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { notice = nil }
        }
    }

    // MARK: Information for the system

    /// Title, channel and description for the panel of the system.
    private static func metadata(_ video: Video) -> [AVMetadataItem] {
        [(AVMetadataIdentifier.commonIdentifierTitle, video.title), (.iTunesMetadataTrackSubTitle, video.channelTitle), (.commonIdentifierDescription, video.description)]
            .filter { !$0.1.isEmpty }.map { item($0.0, $0.1 as NSString) }
    }

    /// Builds one entry.
    private static func item(_ identifier: AVMetadataIdentifier, _ value: any NSCopying & NSObjectProtocol) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value
        item.extendedLanguageTag = "und"
        return item
    }

    /// Adds the still once it is loaded.
    private func addArtwork(_ video: Video, to item: AVPlayerItem) async {
        guard let api, let data = await ImageLoader.shared.image(video.thumbnail, api: api)?.jpegData(compressionQuality: 0.85) else { return }
        item.externalMetadata.append(Self.item(.commonIdentifierArtwork, data as NSData))
    }
}
