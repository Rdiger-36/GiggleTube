import Observation
import SwiftUI

/// Loads a listing page by page.
@Observable
final class VideoPager {
    private(set) var videos: [Video] = []
    private(set) var isLoading = false
    private(set) var failure: String?
    /// Whether the last request did not reach the server.
    private(set) var isOffline = false
    private(set) var isComplete = false
    /// Whether anything was asked for yet. Before that an empty list says nothing.
    var hasAsked: Bool { listing != nil }
    /// The list as the server has it now, while the page still shows the one of the last start. Nil when both are the same.
    private var latest: [Video]?
    /// Whether newer videos wait until the user asks for them.
    var hasArrivals: Bool { latest != nil }
    private var page = 0
    /// How many loaded entries the server has dropped from the listing since the last request. Everything behind them moved up.
    private var dropped = 0
    private var listing: APIClient.Listing?
    private var arrangement = Arrangement()
    private var seed = UInt64.random(in: .min ... .max)
    /// Stops very large libraries at 2000 videos.
    private static let pageLimit = 20
    /// Marks the newest request. Answers to older ones are dropped.
    private var turn = 0

    private let name: String?

    /// With a name the first entries are kept on the device and shown at once the next time.
    init(keptAs name: String? = nil) {
        self.name = name
        if let name { videos = LocalStore.load([Video].self, name) ?? [] }
    }

    /// Starts over with a listing. Existing entries stay visible until the answer arrives.
    /// Only a load that says so replaces what is kept for the next start. With `holds` the entries on the screen stay where they are,
    /// and new ones wait for `showArrivals()`.
    func load(_ listing: APIClient.Listing, arrangement: Arrangement = Arrangement(), api: APIClient?, keeps: Bool = false, holds: Bool = false) async {
        if self.listing != nil, self.listing != listing || self.arrangement != arrangement { videos = [] }
        self.listing = listing
        self.arrangement = arrangement
        page = 0
        dropped = 0
        isComplete = false
        if let list = await fetch(api, replacing: true, holds: holds && !videos.isEmpty), keeps, let name { LocalStore.save(Array(list.prefix(APIClient.pageSize)), name) }
    }

    /// Shows the list as the server has it now.
    func showArrivals() {
        if let latest { videos = latest }
        latest = nil
    }

    /// Keeps the shown entries in place, with fresh values, and adds what follows behind them. Tells whether newer entries have to wait.
    /// A random list has no newer entries, so the others just follow.
    nonisolated static func hold(_ shown: [Video], latest: [Video], isRandom: Bool) -> (videos: [Video], hasArrivals: Bool) {
        let ids = Set(shown.map(\.id)), fresh = Dictionary(latest.map { ($0.id, $0) }) { first, _ in first }
        let kept = shown.map { fresh[$0.id] ?? $0 }
        if isRandom { return (kept + latest.filter { !ids.contains($0.id) }, false) }
        let end = latest.lastIndex { ids.contains($0.id) }.map { $0 + 1 } ?? 0
        return end == 0 ? (kept, !latest.isEmpty) : (kept + latest[end...], latest[..<end].contains { !ids.contains($0.id) })
    }

    /// Gives a random list another order at the next load.
    func reshuffle() { seed = .random(in: .min ... .max) }

    /// Loads the next page when the user gets close to the end.
    func loadMore(after video: Video, api: APIClient?) async {
        guard !isLoading, !isComplete, videos.suffix(6).contains(where: { $0.id == video.id }) else { return }
        page = Self.next(after: page, dropped: dropped, size: pageSize)
        dropped = 0
        await fetch(api, replacing: false, holds: hasArrivals)
    }

    /// Takes a video out of the list, after the server has done the same.
    func remove(_ id: String) {
        videos.removeAll { $0.id == id }
        latest?.removeAll { $0.id == id }
        drop()
    }

    /// Notes that the server no longer lists a video which stays visible here.
    func drop() { dropped += 1 }

    /// The page with the first entry that is not known yet. Entries that were dropped pull it forward.
    nonisolated static func next(after page: Int, dropped: Int, size: Int) -> Int { max(0, (page + 1) * size - dropped) / size }

    private var pageSize: Int { arrangement == Arrangement(byArrival: arrangement.byArrival) ? APIClient.pageSize : 100 }

    /// Runs one request and merges its answer. Returns the list as the server has it, nil after a failure.
    @discardableResult private func fetch(_ api: APIClient?, replacing: Bool, holds: Bool) async -> [Video]? {
        guard let api, let listing else { return nil }
        turn += 1
        let current = turn
        let first = page
        isLoading = true
        failure = nil
        do {
            let base = replacing ? [] : latest ?? videos
            let known = Set(base.map(\.id))
            let start = arrangement.start()
            var fresh: [Video] = []
            var ended = false
            // A filter can empty whole pages, and another order needs the complete list.
            for _ in 0..<Self.pageLimit {
                let result = try await api.videos(listing, page: page, limit: pageSize)
                guard current == turn else { return nil }
                // Paging shifts when new videos arrive, so an entry can come twice.
                fresh += result.filter { video in !known.contains(video.id) && arrangement.includes(video, since: start) && !fresh.contains { $0.id == video.id } }
                // The server sends the newest first, so nothing after the start of the period can follow.
                ended = result.isEmpty || start.map { (result.last.flatMap(arrangement.date) ?? .distantPast) < $0 } ?? false
                // While new videos wait, a page may only hold such ones, and the end of the shown list would stay the end.
                let grows = replacing || !holds ? !fresh.isEmpty : Self.hold(videos, latest: base + fresh, isRandom: false).videos.count > videos.count
                if ended || (!arrangement.needsAll && grows) { break }
                page += 1
            }
            let list = arrangement.sorted(base + fresh, seed: seed)
            // The user may have asked for the new videos in the meantime.
            if holds, replacing || hasArrivals {
                let held = Self.hold(videos, latest: list, isRandom: arrangement.order == .random)
                videos = held.videos
                latest = held.hasArrivals ? list : nil
            } else {
                videos = list
                latest = nil
            }
            isComplete = ended || arrangement.needsAll
            isOffline = false
            isLoading = false
            return list
        } catch {
            guard current == turn else { return nil }
            if !replacing { page = first - 1 }
            if !Task.isCancelled {
                failure = error.localizedDescription
                isOffline = (error as? URLError)?.isOffline == true
            }
        }
        isLoading = false
        return nil
    }
}

/// Shows what stands in place of an empty list.
struct ListStatus: View {
    let pager: VideoPager
    var empty: LocalizedStringKey = "No videos here"
    let retry: () -> Void

    var body: some View {
        if let failure = pager.failure {
            ContentUnavailableView {
                Label("Could not load", systemImage: "wifi.exclamationmark")
            } description: { Text(failure) } actions: { Button("Try again", action: retry).buttonStyle(.glass) }
        } else if pager.isLoading || !pager.hasAsked {
            ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(40)
        } else if pager.videos.isEmpty {
            ContentUnavailableView(empty, systemImage: "play.rectangle").padding(.top, 60)
        }
    }
}
