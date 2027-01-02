import SwiftUI

/// Searches YouTube through the server, or only the own library.
struct SearchView: View {
    enum Scope: Hashable { case youtube, library }

    /// Changes whenever the user wants to start over.
    let resets: Int
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @State private var text = ""
    @State private var wantsFocus = false
    @State private var width: Double = 0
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
        Group {
            if submitted.isEmpty || text != submitted { proposals } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        scopes
                        results
                    }
                    .padding(14)
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
        // The search field of the system brings a page of its own with it, which gets in the way of going back.
        .toolbar {
            ToolbarItem(placement: .principal) {
                SearchField(text: $text, wantsFocus: $wantsFocus) { submit(text) }.frame(width: min(640, max(200, width - 92)))
            }
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .onAppear { if submitted.isEmpty { startOver() } }
        .onChange(of: resets) { startOver() }
        .task(id: text) {
            guard text.count >= 2, text != submitted else { return }
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { suggestions = (try? await session.api?.suggestions(text)) ?? [] }
        }
        .task(id: [submitted, "\(scope)", "\(findsForeign)"]) { await search() }
    }

    /// Where to search.
    private var scopes: some View {
        Picker("Search in", selection: $scope) {
            Text(verbatim: "YouTube").tag(Scope.youtube)
            Text("Library").tag(Scope.library)
        }
        .pickerStyle(.segmented)
    }

    /// Earlier searches, or what completes the text. Only a list lets its rows be swiped away.
    private var proposals: some View {
        List {
            Group {
                scopes.padding(.top, 6)
                ForEach(text.isEmpty ? recent : suggestions, id: \.self) { item in
                    proposal(item).swipeActions {
                        if text.isEmpty { Button("Delete", systemImage: "trash", role: .destructive) { forget(item) } }
                    }
                }
            }
            .listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)).listRowBackground(Color.clear)
        }
        .listStyle(.plain)
    }

    /// One earlier search or one suggestion.
    private func proposal(_ item: String) -> some View {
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

    /// Takes one entry out of the earlier searches.
    private func forget(_ item: String) {
        withAnimation { recent.removeAll { $0 == item } }
        UserDefaults.standard.set(recent, forKey: "recentSearches")
    }

    @ViewBuilder private var results: some View {
        if isLoading { ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(40) }
        if let failure { ContentUnavailableView("Could not load", systemImage: "wifi.exclamationmark", description: Text(failure)) }
        // Name lookalikes can fill a whole screen, so only the best hits stand above the videos.
        rows(channels.prefix(2))
        RowGrid { ForEach(videos) { VideoRow(video: $0) } }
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
                .contextMenu { SuggestChannelButton(id: channel.id, title: channel.title) }
        }
    }

    /// Empties the search and opens the keyboard.
    private func startOver() {
        text = ""
        submitted = ""
        suggestions = []
        failure = nil
        wantsFocus = true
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
        wantsFocus = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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
                Collaborations.shared.learn(from: found.videos)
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

/// The search field next to the back button.
private struct SearchField: View {
    @Binding var text: String
    /// Asks for the keyboard and is taken back once it is there.
    @Binding var wantsFocus: Bool
    let submit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            SearchInput(text: $text, wantsFocus: $wantsFocus, submit: submit)
            if !text.isEmpty {
                Button("Clear text", systemImage: "xmark.circle.fill") { text = ""; wantsFocus = true }
                    .labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 44).glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// The text field of UIKit, because SwiftUI cannot open the keyboard for a field in a toolbar.
private struct SearchInput: UIViewRepresentable {
    @Binding var text: String
    @Binding var wantsFocus: Bool
    let submit: () -> Void

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: SearchInput

        /// Keeps the values the field writes to.
        init(_ parent: SearchInput) { self.parent = parent }

        /// Passes on what was typed.
        @objc func edited(_ field: UITextField) { parent.text = field.text ?? "" }

        /// Starts the search with the key of the keyboard.
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.submit()
            return false
        }
    }

    /// Creates the delegate.
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    /// Creates the field.
    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = String(localized: "Search YouTube")
        field.font = .preferredFont(forTextStyle: .body)
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.edited), for: .editingChanged)
        return field
    }

    /// Takes over a new text and opens the keyboard if that is wanted.
    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        guard wantsFocus else { return }
        Task {
            // While a page is still sliding, the field does not take the keyboard yet.
            for _ in 0..<15 where context.coordinator.parent.wantsFocus {
                if field.window != nil, field.isFirstResponder || field.becomeFirstResponder() { context.coordinator.parent.wantsFocus = false } else { try? await Task.sleep(for: .milliseconds(80)) }
            }
        }
    }
}
