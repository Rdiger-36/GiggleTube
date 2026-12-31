import SwiftUI

/// Searches YouTube through the server, or only the own library.
struct SearchView: View {
    enum Scope: Hashable { case youtube, library }

    /// Changes whenever the user wants to start over.
    let resets: Int
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @State private var text = ""
    @FocusState private var isTyping: Bool
    @State private var scope = Scope.youtube
    @State private var submitted = ""
    @State private var suggestions: [String] = []
    @State private var videos: [Video] = []
    @State private var channels: [Channel] = []
    @State private var isLoading = false
    @AppStorage(DeviceSetting.findsForeignChannels) private var findsForeign = true
    @State private var failure: String?
    @State private var recent = UserDefaults.standard.stringArray(forKey: "recentSearches") ?? []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if submitted.isEmpty || text != submitted { proposals } else { results }
            }
            .padding(14)
        }
        .navigationTitle("Search").toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: $text, prompt: "Search YouTube")
        .searchFocused($isTyping)
        .onChange(of: resets) { startOver() }
        .searchScopes($scope) {
            Text(verbatim: "YouTube").tag(Scope.youtube)
            Text("Library").tag(Scope.library)
        }
        .onSubmit(of: .search) { submit(text) }
        .task(id: text) {
            guard text.count >= 2, text != submitted else { return }
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { suggestions = (try? await session.api?.suggestions(text)) ?? [] }
        }
        .task(id: [submitted, "\(scope)", "\(findsForeign)"]) { await search() }
    }

    @ViewBuilder private var proposals: some View {
        ForEach(text.isEmpty ? recent : suggestions, id: \.self) { item in
            Button { submit(item) } label: {
                HStack(spacing: 14) {
                    Image(systemName: text.isEmpty ? "clock" : "magnifyingglass").foregroundStyle(.secondary)
                    Text(item)
                    Spacer()
                }
                .padding(.vertical, 4).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var results: some View {
        if isLoading { ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(40) }
        if let failure { ContentUnavailableView("Could not load", systemImage: "wifi.exclamationmark", description: Text(failure)) }
        // Name lookalikes can fill a whole screen, so only the best hits stand above the videos.
        rows(channels.prefix(2))
        ForEach(videos) { VideoRow(video: $0) }
        if channels.count > 2 {
            Text("Channels").font(.headline).padding(.top, 8)
            rows(channels.dropFirst(2))
        }
        if !isLoading, failure == nil, videos.isEmpty, channels.isEmpty { ContentUnavailableView.search(text: submitted) }
    }

    /// Channel entries that open the channel.
    private func rows(_ list: ArraySlice<Channel>) -> some View {
        ForEach(list) { channel in
            NavigationLink(value: Route.channel(channel)) { ChannelRow(channel: channel) }.buttonStyle(.plain)
        }
    }

    /// Empties the search and opens the keyboard.
    private func startOver() {
        text = ""
        submitted = ""
        suggestions = []
        failure = nil
        isTyping = true
        // When a page still has to slide away, the field only takes the keyboard afterwards.
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if text.isEmpty { isTyping = true }
        }
    }

    /// Starts a search and remembers its text.
    private func submit(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        // A pasted link leads straight to its video.
        if let link = VideoLink(query) {
            Task {
                do {
                    guard let video = try await session.api?.details(link.id).video else { return }
                    player.open(video, at: link.start)
                    text = ""
                } catch { failure = error.localizedDescription }
            }
            return
        }
        text = query
        submitted = query
        recent = Array(([query] + recent.filter { $0 != query }).prefix(12))
        UserDefaults.standard.set(recent, forKey: "recentSearches")
    }

    /// Loads the results for the submitted text.
    private func search() async {
        guard !submitted.isEmpty, let api = session.api else { return }
        isLoading = true
        failure = nil
        videos = []
        channels = []
        do {
            if scope == .youtube {
                let found = try await api.search(submitted)
                guard !Task.isCancelled else { return }
                videos = found.videos
                if findsForeign { channels = found.channels } else if !found.channels.isEmpty {
                    let followed = Set(try await api.channels().map(\.id))
                    guard !Task.isCancelled else { return }
                    channels = found.channels.filter { followed.contains($0.id) }
                }
            } else {
                let found = try await api.videos(.library(submitted))
                guard !Task.isCancelled else { return }
                videos = found
            }
        } catch {
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
        isLoading = false
    }
}
