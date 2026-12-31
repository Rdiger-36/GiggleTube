import SwiftUI

/// A channel with its videos.
struct ChannelView: View {
    @Environment(Session.self) private var session
    @State var channel: Channel
    @State private var about: ChannelAbout?
    @State private var pager = VideoPager()
    @State private var known = false
    @State private var showsAbout = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if let banner = about?.banner, !banner.isEmpty {
                    RemoteImage(source: banner).aspectRatio(6.2, contentMode: .fit).clipShape(.rect(cornerRadius: 12)).padding(.horizontal, 14)
                }
                header
                CardGrid {
                    ForEach(pager.videos) { video in
                        VideoCard(video: video, showsChannel: false).task { await pager.loadMore(after: video, api: session.api) }
                    }
                }
                ListStatus(pager: pager) { Task { await load() } }
            }
            .padding(.vertical, 8)
        }
        .refreshable { await load() }
        .navigationTitle(channel.title).navigationBarTitleDisplayMode(.inline)
        .task { if !known { await load() } }
        .sheet(isPresented: $showsAbout) {
            NavigationStack {
                ScrollView { Text(about?.description ?? "").frame(maxWidth: .infinity, alignment: .leading).padding().textSelection(.enabled) }
                    .navigationTitle(channel.title).navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Avatar(source: channel.thumbnail.isEmpty ? about?.avatar : channel.thumbnail, size: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Text(channel.title).font(.title2.bold()).lineLimit(2)
                    if let line = subtitle { Text(line).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            if let text = about?.description, !text.isEmpty {
                Button { showsAbout = true } label: { Text(text).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }.buttonStyle(.plain)
            }
            FollowButton(channel: $channel, wide: true).disabled(!known)
        }
        .padding(.horizontal, 14)
    }

    private var subtitle: String? {
        let count = channel.subscribers ?? about?.subscriberCount
        let parts = [about?.handle ?? channel.handle, count.map { String(localized: "\($0) subscribers") }].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Loads the channel first, because the server may have to import it before it knows its videos.
    private func load() async {
        guard let api = session.api else { return }
        if let fresh = try? await api.channel(channel.id) { channel = fresh; known = true }
        async let profile = api.about(channel.id)
        await pager.load(.channel(channel.id), api: api)
        if let profile = try? await profile { about = profile }
    }
}

/// Follows or unfollows a channel.
struct FollowButton: View {
    @Environment(Session.self) private var session
    @Binding var channel: Channel
    var wide = false
    @State private var busy = false

    var body: some View {
        Button {
            busy = true
            Task {
                let target = !channel.followed
                if (try? await session.api?.follow(channel.id, target)) != nil { channel.followed = target }
                busy = false
            }
        } label: {
            Text(channel.followed ? "Following" : "Follow").font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).padding(.vertical, 9).frame(maxWidth: wide ? .infinity : nil)
        }
        .buttonStyle(.plain)
        .background(channel.followed ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.white), in: .capsule)
        .foregroundStyle(channel.followed ? .white : .black)
        .disabled(busy)
    }
}
