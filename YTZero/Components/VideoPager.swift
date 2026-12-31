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
    private var page = 0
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
    /// Only a load that says so replaces what is kept for the next start.
    func load(_ listing: APIClient.Listing, arrangement: Arrangement = Arrangement(), api: APIClient?, keeps: Bool = false) async {
        if self.listing != nil, self.listing != listing || self.arrangement != arrangement { videos = [] }
        self.listing = listing
        self.arrangement = arrangement
        page = 0
        isComplete = false
        await fetch(api, replacing: true)
        if keeps, let name, failure == nil, self.listing == listing { LocalStore.save(Array(videos.prefix(APIClient.pageSize)), name) }
    }

    /// Gives a random list another order at the next load.
    func reshuffle() { seed = .random(in: .min ... .max) }

    /// Loads the next page when the user gets close to the end.
    func loadMore(after video: Video, api: APIClient?) async {
        guard !isLoading, !isComplete, videos.suffix(6).contains(where: { $0.id == video.id }) else { return }
        page += 1
        await fetch(api, replacing: false)
    }

    /// Takes a video out of the list.
    func remove(_ id: String) { videos.removeAll { $0.id == id } }

    /// Runs one request and merges its answer.
    private func fetch(_ api: APIClient?, replacing: Bool) async {
        guard let api, let listing else { return }
        turn += 1
        let current = turn
        let first = page
        isLoading = true
        failure = nil
        do {
            let known = Set(replacing ? [] : videos.map(\.id))
            let start = arrangement.start()
            var fresh: [Video] = []
            var ended = false
            // A filter can empty whole pages, and another order needs the complete list.
            for _ in 0..<Self.pageLimit {
                let result = try await api.videos(listing, page: page, limit: arrangement == Arrangement(byArrival: arrangement.byArrival) ? APIClient.pageSize : 100)
                guard current == turn else { return }
                // Paging shifts when new videos arrive, so an entry can come twice.
                fresh += result.filter { video in !known.contains(video.id) && arrangement.includes(video, since: start) && !fresh.contains { $0.id == video.id } }
                // The server sends the newest first, so nothing after the start of the period can follow.
                ended = result.isEmpty || start.map { (result.last.flatMap(arrangement.date) ?? .distantPast) < $0 } ?? false
                if ended || (!arrangement.needsAll && !fresh.isEmpty) { break }
                page += 1
            }
            videos = arrangement.sorted(replacing ? fresh : videos + fresh, seed: seed)
            isComplete = ended || arrangement.needsAll
            isOffline = false
        } catch {
            guard current == turn else { return }
            if !replacing { page = first - 1 }
            if !Task.isCancelled {
                failure = error.localizedDescription
                isOffline = (error as? URLError)?.isOffline == true
            }
        }
        isLoading = false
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

/// Lays out cards in one column on a phone and in several on an iPad.
struct CardGrid<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 18, alignment: .top)], spacing: 24) { content }.padding(.horizontal, 14)
    }
}

/// Compact rows, side by side where the screen is wide enough.
struct RowGrid<Content: View>: View {
    var spacing: Double = 16
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 28, alignment: .top)], alignment: .leading, spacing: spacing) { content }
    }
}

extension UIDevice {
    /// Whether the app runs on an iPad.
    static var isPad: Bool { current.userInterfaceIdiom == .pad }
}
