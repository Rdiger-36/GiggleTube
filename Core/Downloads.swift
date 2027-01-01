import Foundation
import Observation
import SwiftUI

/// A video that is kept on this device, or on its way there.
nonisolated struct Download: Identifiable, Codable, Sendable {
    enum Stage: String, Codable, Sendable {
        /// The server has the video in its queue.
        case waiting
        /// The server loads the video from YouTube.
        case fetching
        /// The server converts the video into a form the phone can play.
        case converting
        /// The phone loads the file from the server.
        case transferring
        case done, failed
    }

    var video: Video
    var stage = Stage.waiting
    /// The finished part of the current stage from 0 to 1.
    var share: Double = 0
    var size: Int64 = 0
    var added = Date.now
    var failure: String?
    /// Whether the server had this video before the app asked for it. Such a copy is never deleted.
    var existedOnServer = false
    var chapters: [Chapter] = []
    var cues: [Cue] = []
    /// Whether the position or the end was reached without a connection and still has to be sent.
    var isUnsent = false

    var id: String { video.id }
    var isActive: Bool { stage != .done && stage != .failed }
}

/// Keeps videos on the device. The server loads and converts them, the phone then copies the file.
/// The copy runs in a background session, so it goes on while the app is closed.
@Observable
final class Downloads {
    static let cellularKey = "downloadsOnCellular"
    static let cleanKey = "downloadsLeaveServer"

    private(set) var items: [Download] = []
    /// Set when the profile must allow downloads first.
    var asksToEnable: Video?
    /// Why the last request did not work.
    var failure: String?

    @ObservationIgnored private var api: APIClient?
    @ObservationIgnored private var work: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private lazy var transfers = TransferSession { [weak self] in self?.handle($0) }

    #if os(tvOS)
    /// An Apple TV gives apps no lasting storage. It may empty this folder when it runs out of space.
    private static let root = URL.cachesDirectory
    #else
    private static let root = URL.applicationSupportDirectory
    #endif

    /// Reads the list of the last start.
    init(folder: URL? = nil) {
        let folder = folder ?? Self.root.appending(path: "Downloads", directoryHint: .isDirectory)
        self.folder = folder
        items = (LocalStore.load([Download].self, "index", in: folder) ?? []).filter { $0.stage != .done || FileManager.default.fileExists(atPath: file($0.id).path) }
        for item in items { ImageLoader.shared.keep(item.video.thumbnail, at: picture(item.id)) }
    }

    // MARK: Reading

    /// The file of a video that is complete, or nil.
    func playable(_ id: String) -> URL? { self[id]?.stage == .done ? file(id) : nil }

    /// Finds one entry.
    subscript(_ id: String) -> Download? { items.first { $0.id == id } }

    /// The space all finished files take.
    var size: Int64 { items.filter { $0.stage == .done }.reduce(0) { $0 + $1.size } }

    /// Where the file of a video lies.
    private func file(_ id: String) -> URL { folder.appending(path: id + ".mp4") }

    /// Where the picture of a video lies.
    private func picture(_ id: String) -> URL { folder.appending(path: id + ".jpg") }

    // MARK: Asking for videos

    /// Takes over the connection, goes on with unfinished videos and sends what happened without one.
    func use(_ api: APIClient?) async {
        self.api = api
        guard let api else { return }
        let running = await transfers.running()
        for item in items where item.isActive && work[item.id] == nil && !running.contains(item.id) { begin(item.id) }
        for item in items where item.isUnsent {
            let video = item.video
            guard (try? await send(video, api)) != nil else { return }
            change(item.id) { $0.isUnsent = false }
        }
        save()
    }

    /// Keeps a video, or asks for permission first when the profile has downloads switched off.
    func add(_ video: Video) {
        guard self[video.id] == nil || self[video.id]?.stage == .failed, let api else { return }
        Task {
            do {
                guard try await api.downloadsEnabled() else { return asksToEnable = video }
                start(video)
            } catch { failure = error.localizedDescription }
        }
    }

    /// Switches downloads on for the profile and keeps the video.
    func enable(for video: Video) {
        guard let api else { return }
        Task {
            do {
                try await api.enableDownloads()
                start(video)
            } catch { failure = error.localizedDescription }
        }
    }

    /// Puts a video on the list and starts its work.
    private func start(_ video: Video) {
        items.removeAll { $0.id == video.id }
        items.insert(Download(video: video), at: 0)
        save()
        begin(video.id)
    }

    /// Waits for the server and then starts the transfer.
    private func begin(_ id: String) {
        guard let api, let video = self[id]?.video else { return }
        work[id]?.cancel()
        work[id] = Task {
            do {
                if video.external { _ = try await api.details(id) }
                var state = try await api.downloadState(id)
                if state.download == nil || state.failure != nil {
                    try await api.requestDownload(id)
                    state = try await api.downloadState(id)
                } else if state.isDone, self[id]?.stage == .waiting { change(id) { $0.existedOnServer = true } }
                await collect(id, video, api)
                while !state.isDone {
                    if let reason = state.failure { throw APIError(status: 502, message: reason) }
                    change(id) {
                        $0.stage = state.progress == nil ? .waiting : .fetching
                        $0.share = (state.progress?.percent ?? 0) / 100
                    }
                    try await Task.sleep(for: .seconds(2))
                    state = try await api.downloadState(id)
                    guard state.download != nil else { throw APIError(status: 404, message: String(localized: "The server removed the video.")) }
                }
                change(id) { $0.stage = .converting; $0.share = 0 }
                // Answers only when the converted file is ready, so the transfer itself never waits.
                let ticket = try await api.playbackTicket(id)
                try? await api.releaseTicket(id, ticket.ticket)
                try Task.checkCancellation()
                change(id) { $0.stage = .transferring }
                save()
                transfers.start(try api.fileRequest(id), id: id, cellular: UserDefaults.standard.bool(forKey: Self.cellularKey))
            } catch {
                // Without a connection the entry stays as it is and goes on at the next start.
                if Task.isCancelled || (error as? URLError)?.isOffline == true { work[id] = nil; return }
                fail(id, error.localizedDescription)
            }
            work[id] = nil
        }
    }

    /// Keeps the picture, the chapters and the captions of a video, which would be missing without a connection.
    private func collect(_ id: String, _ video: Video, _ api: APIClient) async {
        if let image = await ImageLoader.shared.image(video.thumbnail, api: api), let data = image.jpegData(compressionQuality: 0.85) {
            prepareFolder()
            try? data.write(to: picture(id), options: .atomic)
            ImageLoader.shared.keep(video.thumbnail, at: picture(id))
        }
        let chapters = (try? await api.chapters(id)) ?? []
        change(id) { $0.chapters = chapters }
        // Captions cost a request to YouTube, so they are only kept when the profile uses them.
        guard let values = try? await api.settings(), Preferences(values: values).captionsOn,
              let tracks = try? await api.captionTracks(id), let track = CaptionTrack.preferred(Preferences(values: values).captionLanguage, in: tracks),
              let cues = try? await api.captions(id, language: track.lang) else { return }
        change(id) { $0.cues = cues }
    }

    /// Reacts to news from the transfer.
    private func handle(_ event: TransferSession.Event) {
        switch event {
        case .progress(let id, let share): change(id) { $0.stage = .transferring; $0.share = share }
        case .finished(let id, let temporary):
            guard let item = self[id] else {
                try? FileManager.default.removeItem(at: temporary)
                return
            }
            prepareFolder()
            do {
                try? FileManager.default.removeItem(at: file(id))
                try FileManager.default.moveItem(at: temporary, to: file(id))
                let size = (try? file(id).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                change(id) { $0.stage = .done; $0.share = 1; $0.size = Int64(size) }
                save()
                if UserDefaults.standard.bool(forKey: Self.cleanKey), !item.existedOnServer, let api { Task { try? await api.deleteDownload(id) } }
            } catch { fail(id, error.localizedDescription) }
        case .failed(let id, let message): if self[id] != nil { fail(id, message) }
        }
    }

    // MARK: Changing

    /// Removes a video from the device. The copy on the server stays.
    func remove(_ id: String) {
        work[id]?.cancel()
        work[id] = nil
        transfers.cancel(id)
        items.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: file(id))
        try? FileManager.default.removeItem(at: picture(id))
        save()
    }

    /// Removes every video from the device.
    func removeAll() { for id in items.map(\.id) { remove(id) } }

    /// Tries a failed video again.
    func retry(_ id: String) {
        change(id) { $0.stage = .waiting; $0.failure = nil; $0.share = 0 }
        begin(id)
    }

    /// Notes how far a kept video was watched.
    func record(_ id: String, sent: Bool, _ edit: (inout Video) -> Void) {
        guard self[id] != nil else { return }
        change(id) { edit(&$0.video); $0.isUnsent = !sent }
        save()
    }

    /// Sends the watched part of a video.
    private func send(_ video: Video, _ api: APIClient) async throws {
        if video.watched { return try await api.setWatched(video.id, true) }
        if let position = video.watchPosition, let length = video.watchDuration { try await api.saveProgress(video.id, position: position, duration: length) }
    }

    /// Marks an entry as failed.
    private func fail(_ id: String, _ message: String) {
        change(id) { $0.stage = .failed; $0.failure = message }
        save()
    }

    /// Edits one entry.
    private func change(_ id: String, _ edit: (inout Download) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        edit(&items[index])
    }

    /// Creates the folder and keeps it out of the backup, because the videos can be loaded again.
    private func prepareFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = folder
        try? target.setResourceValues(values)
    }

    /// Writes the list to disk.
    private func save() {
        prepareFolder()
        LocalStore.save(items, "index", in: folder)
    }
}

/// Copies files in a session that belongs to the system and outlives the app.
nonisolated final class TransferSession: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case progress(String, Double)
        case finished(String, URL)
        case failed(String, String)
    }

    static let identifier = (Bundle.main.bundleIdentifier ?? "giggletube") + ".downloads"
    /// Tells the system that all news of a background start were handled.
    @MainActor static var completion: (() -> Void)?

    private let report: @MainActor @Sendable (Event) -> Void
    private var session: URLSession!

    /// Connects to the session, which may still have running tasks from the last start.
    init(report: @escaping @MainActor @Sendable (Event) -> Void) {
        self.report = report
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        #if os(iOS)
        configuration.sessionSendsLaunchEvents = true
        #endif
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    /// Starts copying one file.
    func start(_ request: URLRequest, id: String, cellular: Bool) {
        var request = request
        request.allowsCellularAccess = cellular
        let task = session.downloadTask(with: request)
        task.taskDescription = id
        task.resume()
    }

    /// Lists the videos that are being copied.
    func running() async -> Set<String> { Set(await session.allTasks.compactMap(\.taskDescription)) }

    /// Stops copying one file.
    func cancel(_ id: String) {
        session.getAllTasks { tasks in for task in tasks where task.taskDescription == id { task.cancel() } }
    }

    /// Passes the progress on.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData written: Int64, totalBytesWritten total: Int64, totalBytesExpectedToWrite expected: Int64) {
        guard let id = downloadTask.taskDescription, expected > 0 else { return }
        send(.progress(id, Double(total) / Double(expected)))
    }

    /// Saves the file from the system, which deletes it as soon as this method returns.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 || status == 206 else { return send(.failed(id, "HTTP \(status)")) }
        let kept = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mp4")
        do {
            try FileManager.default.moveItem(at: location, to: kept)
            send(.finished(id, kept))
        } catch { send(.failed(id, error.localizedDescription)) }
    }

    /// Reports an interrupted copy. A copy the user stopped needs no message.
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let id = task.taskDescription, let error, (error as? URLError)?.code != .cancelled else { return }
        send(.failed(id, error.localizedDescription))
    }

    /// Tells the system that the app is done, so it may sleep again.
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            Self.completion?()
            Self.completion = nil
        }
    }

    /// Hands news to the main actor in the order they came.
    private func send(_ event: Event) { DispatchQueue.main.async { [report] in MainActor.assumeIsolated { report(event) } } }
}
