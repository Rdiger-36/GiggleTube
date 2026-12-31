import SwiftUI

/// The followed channels and what is live right now.
struct SubscriptionsView: View {
    @Environment(Session.self) private var session
    @State private var channels: [Channel] = []
    @State private var live: [Video] = []
    @State private var filter = ""
    @State private var failure: String?
    @State private var loaded = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if !live.isEmpty, filter.isEmpty {
                    Text("Live now").font(.headline).padding(.bottom, 6)
                    RowGrid { ForEach(live) { VideoRow(video: $0) } }.padding(.bottom, 12)
                    Text("Channels").font(.headline).padding(.vertical, 6)
                }
                RowGrid(spacing: 4) {
                    ForEach(shown) { channel in
                        NavigationLink(value: Route.channel(channel)) { ChannelRow(channel: channel) }.buttonStyle(.plain)
                    }
                }
                if !loaded, failure == nil { ProgressView().frame(maxWidth: .infinity).padding(40) }
                if let failure { ContentUnavailableView("Could not load", systemImage: "wifi.exclamationmark", description: Text(failure)) }
                if loaded, channels.isEmpty, failure == nil {
                    ContentUnavailableView("No subscriptions yet", systemImage: "rectangle.stack", description: Text("Search for a channel and follow it."))
                }
            }
            .padding(14)
        }
        .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Filter channels")
        .refreshable { await reload() }
        .navigationTitle("Subscriptions").toolbarTitleDisplayMode(.inlineLarge)
        .task { await reload() }
    }

    private var shown: [Channel] {
        filter.isEmpty ? channels : channels.filter { $0.title.localizedStandardContains(filter) }
    }

    /// Loads channels and live streams.
    private func reload() async {
        guard let api = session.api else { return }
        async let streams = api.videos(.live)
        do {
            channels = try await api.channels()
            failure = nil
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        live = (try? await streams)?.filter(\.isLive) ?? []
        loaded = true
    }
}

/// One channel in a list.
struct ChannelRow: View {
    let channel: Channel
    var body: some View {
        HStack(spacing: 14) {
            Avatar(source: channel.thumbnail, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(channel.title).font(.body.weight(.medium)).lineLimit(1)
                if let subscribers = channel.subscribers, !subscribers.isEmpty {
                    Text("\(subscribers) subscribers").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6).contentShape(.rect)
    }
}
