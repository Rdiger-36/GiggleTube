import SwiftUI

/// The full player: video on top, everything about it below. Turning the phone fills the screen.
struct PlayerScreen: View {
    @Environment(PlayerModel.self) private var player
    @State private var drag: Double = 0
    @State private var padFullscreen = false

    var body: some View {
        GeometryReader { box in
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            let isFullscreen = isPad ? padFullscreen : box.size.width > box.size.height
            let sideBySide = isPad && !isFullscreen && box.size.width > box.size.height
            let layout = sideBySide ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                video(isFullscreen: isFullscreen, isPad: isPad)
                    .frame(width: sideBySide ? box.size.width * 0.64 : nil,
                           height: isFullscreen ? nil : videoHeight(width: sideBySide ? box.size.width * 0.64 : box.size.width, limit: box.size.height * 0.55))
                    .frame(maxHeight: isFullscreen ? .infinity : nil)
                if !isFullscreen {
                    PlayerDetails().id(player.video?.id)
                }
            }
            .frame(width: box.size.width, height: box.size.height, alignment: .top)
            .background(isFullscreen ? .black : Color(.systemBackground))
            .statusBarHidden(isFullscreen)
            .persistentSystemOverlays(isFullscreen ? .hidden : .automatic)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .mask { RoundedRectangle(cornerRadius: drag > 0 ? 28 : 0).ignoresSafeArea() }
        .scaleEffect(1 - min(0.25, drag / 2400), anchor: .bottom)
        .offset(y: drag)
        .environment(\.isInsidePlayer, true)
        .accessibilityIdentifier("playerScreen")
    }

    /// Keeps the height of a wide video fixed and gives tall ones more room.
    private func videoHeight(width: Double, limit: Double) -> Double {
        min(limit, width / min(player.aspect, 16 / 9))
    }

    /// The picture with its controls. Dragging it down returns to the mini player.
    private func video(isFullscreen: Bool, isPad: Bool) -> some View {
        ZStack {
            Color.black.ignoresSafeArea(edges: isFullscreen ? .all : .top)
            PlayerSurface(surface: player.surface, active: player.isExpanded).ignoresSafeArea(edges: isFullscreen ? .all : [])
            PlayerStill()
            PlayerControls(isFullscreen: isFullscreen) {
                if isFullscreen { leaveFullscreen(isPad: isPad) } else { collapse() }
            } toggleFullscreen: {
                if isFullscreen { leaveFullscreen(isPad: isPad) } else { enterFullscreen(isPad: isPad) }
            }
        }
        .simultaneousGesture(MagnifyGesture().onEnded { value in
            // Pinching fills the screen in full screen, and opens or leaves full screen otherwise.
            if value.magnification > 1.1 {
                if isFullscreen { withAnimation { player.fillsScreen = true } } else { enterFullscreen(isPad: isPad) }
            } else if value.magnification < 0.9, isFullscreen {
                if player.fillsScreen { withAnimation { player.fillsScreen = false } } else { leaveFullscreen(isPad: isPad) }
            }
        })
        .onChange(of: isFullscreen) { _, full in if !full { player.fillsScreen = false } }
        .simultaneousGesture(DragGesture(minimumDistance: 24)
            .onChanged { value in
                guard !isFullscreen, value.startLocation.y < 180, value.translation.height > abs(value.translation.width) else { return }
                drag = max(0, value.translation.height)
            }
            .onEnded { value in
                if !isFullscreen, value.startLocation.y < 260, value.translation.height < -50, abs(value.translation.width) < 70 {
                    enterFullscreen(isPad: isPad)
                } else if isFullscreen {
                    if value.translation.height > 80, abs(value.translation.width) < 80 { leaveFullscreen(isPad: isPad) }
                } else if drag > 120 || (drag > 0 && value.predictedEndTranslation.height > 320) { collapse() }
                withAnimation(.snappy) { drag = 0 }
            })
    }

    /// Turns the phone interface to landscape, or enlarges the video on an iPad.
    private func enterFullscreen(isPad: Bool) {
        if isPad { padFullscreen = true } else { AppDelegate.setLandscape(allowed: true, rotateTo: .landscapeRight) }
    }

    /// Returns to the small player.
    private func collapse() { withAnimation(.snappy) { player.isExpanded = false } }

    /// Turns the phone interface back, or shrinks the video on an iPad.
    private func leaveFullscreen(isPad: Bool) {
        if isPad { padFullscreen = false } else { AppDelegate.setLandscape(allowed: true, rotateTo: .portrait) }
    }
}

/// The still of the video until its first frame is there, so a tap shows something at once.
struct PlayerStill: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Branding.self) private var branding

    var body: some View {
        if let video = player.video, !player.hasPicture, player.failure == nil {
            RemoteImage(source: branding.entry(video.id).thumbnail ?? video.thumbnail).aspectRatio(16 / 9, contentMode: .fit)
                .allowsHitTesting(false).transition(.opacity)
        }
    }
}

/// Title, channel, actions, comments and suggestions of the open video.
struct PlayerDetails: View {
    @Environment(Session.self) private var session
    @Environment(Downloads.self) private var downloads
    @Environment(PlayerModel.self) private var player
    @State private var channel: Channel?
    @State private var showsDescription = false
    @State private var showsComments = false
    @State private var showsPlaylists = false
    @State private var picksTime = false
    @State private var comments = CommentLoader()

    var body: some View {
        if let video = player.video {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Button { showsDescription = true } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            VideoTitle(video: video).font(.title3.weight(.semibold)).multilineTextAlignment(.leading)
                            HStack(spacing: 6) {
                                Text(Format.subtitle(video, channel: false))
                                Text("More").foregroundStyle(.primary).fontWeight(.medium)
                            }
                            .font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    channelRow(video)
                    actions(video)
                    commentTeaser
                    if session.preferences.showsRelated, !player.related.isEmpty {
                        Text("Up next").font(.headline).padding(.top, 4)
                        ForEach(player.related) { VideoCard(video: $0) }
                    }
                }
                .padding(14)
            }
            .task(id: video.channelId) {
                if let id = video.channelId { channel = try? await session.api?.channel(id) }
            }
            .task {
                // Reading comments keeps the server busy for seconds, so it depends on the setting of the profile.
                guard session.preferences.loadsCommentsEarly else { return }
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { await comments.start(video.id, limit: session.preferences.commentLimit, api: session.api) }
            }
            .sheet(isPresented: $showsDescription) { DescriptionSheet(video: video) }
            .sheet(isPresented: $showsComments) { CommentsSheet(videoId: video.id, loader: comments) }
            .sheet(isPresented: $showsPlaylists) { PlaylistPicker(video: video) }
            .sheet(isPresented: $picksTime) { LaterPicker(video: video, done: scheduled) }
        }
    }

    /// The box that opens the comments and shows the first one when it is known.
    private var commentTeaser: some View {
        Button { showsComments = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Comments").font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
                if let first = comments.comments.first(where: { ($0.parent ?? "root") == "root" }) {
                    HStack(alignment: .top, spacing: 10) {
                        Avatar(source: first.authorThumbnail, size: 24)
                        Text(first.text).font(.footnote).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
            }
            .padding(12).background(.fill.tertiary, in: .rect(cornerRadius: 12)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("Comments")
    }

    /// Channel picture, name and the follow button.
    private func channelRow(_ video: Video) -> some View {
        HStack(spacing: 12) {
            Button {
                if let id = video.channelId { player.requestedChannel = channel ?? Channel(id: id, title: video.channelTitle, thumbnail: video.channelThumbnail) }
            } label: {
                HStack(spacing: 12) {
                    Avatar(source: video.channelThumbnail ?? channel?.thumbnail, size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(video.channelTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let subscribers = channel?.subscribers ?? video.channelSubscribers, !subscribers.isEmpty {
                            Text("\(subscribers) subscribers").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Spacer()
            if let known = channel { FollowButton(channel: Binding(get: { channel ?? known }, set: { channel = $0 })) }
        }
    }

    /// The row of round actions.
    private func actions(_ video: Video) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                let count = video.likes.flatMap { $0 > 0 ? Format.count($0) : nil }
                pill(count.map { Text($0) } ?? Text("Like"), video.liked ? "hand.thumbsup.fill" : "hand.thumbsup") {
                    change({ $0.liked = !video.liked }, back: { $0.liked = video.liked }) { try await $0.like(video.id, !video.liked) }
                }
                .accessibilityLabel("Like").accessibilityAddTraits(video.liked ? .isSelected : [])
                Menu { LaterItems(video: video, pick: { picksTime = true }, done: scheduled) } label: {
                    pillLabel(Text(video.queued ? "Planned" : "Show later"), video.queued ? "clock.fill" : "clock")
                }
                .buttonStyle(.plain)
                if !video.isLive { downloadPill(video) }
                pill(Text("Save"), "text.badge.plus") { showsPlaylists = true }
                ShareLink(item: URL(string: "https://youtu.be/\(video.id)")!) { pillLabel(Text("Share"), "square.and.arrow.up") }.buttonStyle(.plain)
            }
        }
        .scrollClipDisabled()
    }

    /// Keeps the video on this device, or offers to remove it again.
    @ViewBuilder private func downloadPill(_ video: Video) -> some View {
        let item = downloads[video.id]
        if let item, item.stage != .failed {
            Menu { DownloadButton(video: video) } label: {
                pillLabel(Text(item.stage == .done ? "Downloaded" : "Loading"), item.stage == .done ? "checkmark.circle.fill" : "arrow.down.circle.dotted")
            }
            .buttonStyle(.plain)
        } else { pill(Text("Download"), "arrow.down.circle") { downloads.add(video) } }
    }

    /// Shows whether the open video is put off.
    private func scheduled(_ result: Result<Bool, any Error>) {
        if case .success(let isQueued) = result { player.update { $0.queued = isQueued } } else { player.announce(String(localized: "That did not work")) }
    }

    /// One action button.
    private func pill(_ title: Text, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { pillLabel(title, symbol) }.buttonStyle(.plain)
    }

    /// The look shared by all action buttons.
    private func pillLabel(_ title: Text, _ symbol: String) -> some View {
        Label { title } icon: { Image(systemName: symbol) }.font(.footnote.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 9).background(.fill.tertiary, in: .capsule)
    }

    /// Shows a change at once and takes it back when the server refuses it.
    private func change(_ apply: (inout Video) -> Void, back: @escaping (inout Video) -> Void, _ action: @escaping (APIClient) async throws -> Void) {
        guard let api = session.api, let id = player.video?.id else { return }
        player.update(apply)
        Task {
            do { try await action(api) } catch { if player.video?.id == id { player.update(back) } }
        }
    }
}

/// The full description with tappable chapters.
struct DescriptionSheet: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    let video: Video

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(video.title).font(.headline)
                    if !player.chapters.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Chapters").font(.subheadline.weight(.semibold))
                            ForEach(player.chapters, id: \.self) { chapter in
                                Button { player.seek(to: chapter.start); dismiss() } label: {
                                    HStack(alignment: .top) {
                                        Text(Format.clock(chapter.start)).monospacedDigit().foregroundStyle(.tint).frame(minWidth: 52, alignment: .leading)
                                        Text(chapter.title).multilineTextAlignment(.leading)
                                    }
                                    .font(.footnote)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Text(linked).font(.footnote).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle("Description").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    /// Makes the addresses in the description tappable.
    private var linked: AttributedString {
        var text = AttributedString(video.description)
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        for match in detector?.matches(in: video.description, range: NSRange(video.description.startIndex..., in: video.description)) ?? [] {
            if let range = Range(match.range, in: video.description), let url = match.url, let target = Range(range, in: text) { text[target].link = url }
        }
        return text
    }
}
