import SwiftUI

/// The full player: video on top, everything about it below. Turning the phone fills the screen.
/// On the way to the small player the running picture itself shrinks into its corner. Only when it has arrived
/// there the other view takes over, at the same place and in the same size, so nothing jumps.
struct PlayerScreen: View {
    @Environment(PlayerModel.self) private var player
    @AppStorage("miniCorner") private var corner = Corner.bottomTrailing
    @AppStorage("miniWidth") private var miniWidth = FloatingPlayer.standardWidth
    @State private var drag: Double = 0
    /// How far the picture is on its way to the small player, from 0 to 1.
    @State private var morph: Double = 1
    @State private var padFullscreen = false
    /// Where the picture is while a finger moves it, or on its way to or from the full screen.
    @State private var lift = Lift()
    /// What the finger on the picture does, nil while there is none.
    @State private var pull: Pull?
    /// Ends exactly on time. A spring would go on for a moment nobody sees and hold up the small player.
    private static let motion = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.36)
    /// True while a finger pulls. The system resets it even when it takes the gesture away.
    @GestureState private var isPulling = false

    var body: some View {
        GeometryReader { box in
            let isPad = UIDevice.isPad
            let isFullscreen = isPad ? padFullscreen : box.size.width > box.size.height
            let sideBySide = isPad && !isFullscreen && box.size.width > box.size.height
            let width = sideBySide ? box.size.width * 0.68 : box.size.width
            let size = CGSize(width: width, height: isFullscreen ? box.size.height : videoHeight(width: width, limit: box.size.height * (sideBySide ? 0.7 : 0.55)))
            let flight = Flight(from: size, to: FloatingPlayer.frame(in: box.size, width: miniWidth, aspect: player.aspect, corner: corner), progress: isFullscreen ? 0 : morph)
            let radius = min(24, drag / 4)
            let edges = box.safeAreaInsets
            let screen = CGRect(x: 0, y: 0, width: box.size.width + edges.leading + edges.trailing, height: box.size.height + edges.top + edges.bottom)
            let page = Rest.fit(player.aspect, in: CGRect(origin: CGPoint(x: edges.leading, y: edges.top), size: size)), full = Rest.fit(player.aspect, in: screen)
            // Scaling happens around the middle of the safe area, which is not the middle of the full screen.
            let slip = isFullscreen ? CGSize(width: (edges.trailing - edges.leading) / 2 * (1 - lift.scale), height: (edges.bottom - edges.top) / 2 * (1 - lift.scale)) : .zero
            // The page of a phone makes room for the picture. On an iPad the picture simply lies above it.
            let fade = isPad ? 1 : 1 - min(1, max(0, lift.scale - 1) * 2)
            ZStack(alignment: .top) {
                UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius).fill(isFullscreen ? .black : Color(.systemBackground))
                    .ignoresSafeArea(edges: isFullscreen ? .all : .bottom).offset(y: morph * (box.size.height + 60))
                HStack(alignment: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        video(isFullscreen: isFullscreen, isPad: isPad, edges: edges, flight: flight, radius: radius, page: page, grows: sideBySide ? .bottomLeading : .bottom)
                            .frame(width: isFullscreen ? nil : size.width, height: isFullscreen ? nil : size.height)
                            .frame(maxWidth: isFullscreen ? .infinity : nil, maxHeight: isFullscreen ? .infinity : nil)
                            // The video layer keeps its size on the way, because it would redraw with flaws otherwise.
                            .scaleEffect(isFullscreen ? 1 : flight.scale, anchor: .topLeading)
                            .offset(isFullscreen ? .zero : flight.offset)
                            .scaleEffect(lift.scale)
                            .offset(lift.offset)
                            .offset(slip)
                            .zIndex(1)
                        if !isFullscreen {
                            PlayerDetails(showsRelated: !sideBySide).id(player.video?.id).frame(width: width).opacity(fade).offset(y: morph * (box.size.height + 60))
                        }
                    }
                    .zIndex(1)
                    if sideBySide { RelatedColumn().id(player.video?.id).opacity(fade).offset(y: morph * (box.size.height + 60)) }
                }
                .frame(width: box.size.width, height: box.size.height, alignment: .top)
            }
            .offset(y: drag)
            .onChange(of: Rest(isFullscreen: isFullscreen, frame: isFullscreen ? full : page)) { old, new in
                if old.isFullscreen != new.isFullscreen { hold(old.frame, in: new.frame) }
            }
            .statusBarHidden(isFullscreen)
            .persistentSystemOverlays(isFullscreen ? .hidden : .automatic)
        }
        // Stays in place and fades, so the page behind appears softly instead of at once.
        .background(Color(.systemBackground).opacity((1 - morph) * max(0, 1 - drag / 260)).ignoresSafeArea())
        .allowsHitTesting(morph == 0)
        .environment(\.isInsidePlayer, true)
        .accessibilityIdentifier("playerScreen")
        .background { if UIDevice.isPad { shortcuts } }
        .onAppear { withAnimation(Self.motion) { morph = 0 } }
        .onChange(of: player.isCollapsing) { _, leaves in if leaves { fly() } else if player.isExpanded { withAnimation(Self.motion) { morph = 0 } } }
        .onChange(of: isPulling) { _, pulls in
            // Still set means that the system took the gesture away before it ended.
            guard !pulls, pull != nil else { return }
            pull = nil
            withAnimation(.snappy) { drag = 0; lift = Lift() }
        }
    }

    /// Keys of a connected keyboard, the same as on the web page of the server.
    private var shortcuts: some View {
        Group {
            Button("Play") { player.toggle() }.keyboardShortcut(.space, modifiers: [])
            Button("Back") { player.skip(-DeviceSetting.jump) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Forward") { player.skip(DeviceSetting.jump) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Full screen") { if padFullscreen { leaveFullscreen(isPad: true) } else { enterFullscreen(isPad: true) } }.keyboardShortcut("f", modifiers: [])
            Button("Captions") { player.toggleCaptions() }.keyboardShortcut("c", modifiers: [])
            Button("Close") { if padFullscreen { leaveFullscreen(isPad: true) } else { collapse() } }.keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0).accessibilityHidden(true)
    }

    /// Lets the picture shrink into its corner and then hands it over to the small player.
    private func fly() {
        withAnimation(Self.motion) {
            morph = 1
            drag = 0
        } completion: { player.finishCollapse() }
    }

    /// Keeps the height of a wide video fixed and gives tall ones more room.
    private func videoHeight(width: Double, limit: Double) -> Double {
        min(limit, width / min(player.aspect, 16 / 9))
    }

    /// The picture with its controls. Dragging it down returns to the mini player.
    private func video(isFullscreen: Bool, isPad: Bool, edges: EdgeInsets, flight: Flight, radius: Double, page: CGRect, grows anchor: UnitPoint) -> some View {
        // Reaches the edges of the screen with plain numbers. `ignoresSafeArea` forgets some of them while the picture is scaled.
        let reach = isFullscreen ? EdgeInsets(top: -edges.top, leading: -edges.leading, bottom: -edges.bottom, trailing: -edges.trailing) : EdgeInsets()
        return ZStack {
            ZStack {
                Color.black.padding(reach)
                PlayerSurface(surface: player.surface, active: player.isExpanded).padding(reach)
                PlayerStill()
            }
            // Only the picture gets a shape. The knob of the timeline has to reach over its edge.
            .mask {
                if isFullscreen { Rectangle().padding(reach) } else { RoundedRectangle(cornerRadius: flight.radius(radius)).frame(width: flight.visible.width, height: flight.visible.height) }
            }
            PlayerControls(isFullscreen: isFullscreen) {
                if isFullscreen { leaveFullscreen(isPad: isPad) } else { collapse() }
            } toggleFullscreen: {
                if isFullscreen { leaveFullscreen(isPad: isPad) } else { enterFullscreen(isPad: isPad) }
            }
            .opacity(1 - min(1, morph * 4 + drag / 80 + abs(lift.scale - 1) * 20 + abs(lift.offset.height) / 40))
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
        // Measured on the screen. The view itself moves with the finger, and its own coordinates would make it tremble.
        .simultaneousGesture(DragGesture(minimumDistance: 24, coordinateSpace: .global)
            .updating($isPulling) { _, state, _ in state = true }
            .onChanged { value in
                let way = value.translation
                // The first points decide what this is. A finger on its way along the timeline must not move the picture later on.
                let kind = pull ?? (abs(way.width) >= abs(way.height) ? .nothing : isFullscreen ? (way.height > 0 ? .leaves : .nothing) : way.height < 0 ? .enters : .minimizes)
                pull = kind
                switch kind {
                case .nothing: break
                case .minimizes: drag = max(0, way.height - 24)
                case .enters:
                    let progress = Lift.progress(-way.height)
                    lift = isPad ? .grown(page, by: 0.13 * progress, from: anchor) : Lift(scale: 1 + 0.2 * progress, offset: CGSize(width: 0, height: 60 * progress))
                case .leaves:
                    if isPad {
                        // Keeps its size and stays under the finger. The page only comes back once the finger lets go.
                        lift = Lift(offset: CGSize(width: 0, height: max(0, way.height - 24)))
                    } else {
                        let progress = Lift.progress(way.height)
                        lift = Lift(scale: 1 - 0.25 * progress, offset: CGSize(width: 0, height: 40 * progress))
                    }
                }
            }
            .onEnded { value in
                let kind = pull, way = value.translation.height, goal = value.predictedEndTranslation.height
                pull = nil
                switch kind {
                case .nothing: break
                case .enters where way < -70 || goal < -200: enterFullscreen(isPad: isPad)
                case .leaves where way > 90 || goal > 220: leaveFullscreen(isPad: isPad)
                case .minimizes where drag > 120 || (drag > 0 && goal > 320): collapse()
                default: withAnimation(.snappy) { drag = 0; lift = Lift() }
                }
            })
    }

    /// Turns the phone to landscape, or takes the page of an iPad away. `hold` lets the picture glide from where it is.
    private func enterFullscreen(isPad: Bool) { if isPad { padFullscreen = true } else { turn(to: .landscapeRight) } }

    /// Lets the system turn the phone. The picture stays under the finger until then, see `hold`.
    private func turn(to mask: UIInterfaceOrientationMask) {
        AppDelegate.turn(to: mask)
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            // The system may refuse to turn. Then the picture has to go back by itself.
            if lift != Lift(), pull == nil { withAnimation(.snappy) { lift = Lift() } }
        }
    }

    /// Keeps the picture where it was on the screen when the interface turns around it, and then lets it glide to its new place.
    /// The system turns the whole screen of a phone meanwhile, so both together look like one flight.
    private func hold(_ old: CGRect, in new: CGRect) {
        lift = lift.held(from: old, to: new)
        Task { withAnimation(Self.motion) { lift = Lift() } }
    }

    /// Returns to the small player.
    private func collapse() { player.collapse() }

    /// Turns the phone back, or brings the page of an iPad back behind the picture, which then glides to its place there.
    private func leaveFullscreen(isPad: Bool) { if isPad { padFullscreen = false } else { turn(to: .portrait) } }
}

/// What a finger on the picture is about to do.
enum Pull { case nothing, minimizes, enters, leaves }

/// How far the picture is away from where it rests.
struct Lift: Equatable {
    var scale: Double = 1
    var offset = CGSize.zero

    /// Lets a picture grow while one point of its frame stays in place.
    static func grown(_ frame: CGRect, by growth: Double, from anchor: UnitPoint) -> Lift {
        Lift(scale: 1 + growth, offset: CGSize(width: frame.width * growth * (0.5 - anchor.x), height: frame.height * growth * (0.5 - anchor.y)))
    }

    /// Turns the way of a finger into progress. The first points only decided that this is a pull.
    static func progress(_ way: Double) -> Double { min(1, max(0, (way - 24) / 220)) }

    /// Describes the same spot of the screen after the resting place has changed. Both places are frames of the visible picture.
    func held(from old: CGRect, to new: CGRect) -> Lift {
        guard old.height > 0, new.height > 0 else { return Lift() }
        return Lift(scale: scale * old.height / new.height, offset: CGSize(width: offset.width + old.midX - new.midX, height: offset.height + old.midY - new.midY))
    }
}

/// Where the visible picture rests, measured from the upper left corner of the screen.
struct Rest: Equatable {
    var isFullscreen: Bool
    var frame: CGRect

    /// Fits a picture into the middle of a frame.
    static func fit(_ aspect: Double, in frame: CGRect) -> CGRect {
        let width = min(frame.width, frame.height * aspect)
        return CGRect(x: frame.midX - width / 2, y: frame.midY - width / aspect / 2, width: width, height: width / aspect)
    }
}

/// The way of the picture from the full to the small player.
struct Flight: Equatable {
    var from: CGSize
    var to: CGRect
    var progress: Double

    /// The size at the end compared to the beginning. The height counts, because tall videos have black sides at first.
    private var target: Double { from.height > 0 ? to.height / from.height : 1 }
    var scale: Double { 1 + (target - 1) * progress }

    /// The part of the picture that stays visible, in its original size.
    var visible: CGSize {
        let end = target > 0 ? min(from.width, to.width / target) : from.width
        return CGSize(width: from.width + (end - from.width) * progress, height: from.height)
    }

    /// How far the upper left corner has moved.
    var offset: CGSize {
        let middle = CGPoint(x: from.width / 2 + (to.midX - from.width / 2) * progress, y: from.height / 2 + (to.midY - from.height / 2) * progress)
        return CGSize(width: middle.x - from.width * scale / 2, height: middle.y - from.height * scale / 2)
    }

    /// Rounds the corners so that they arrive in the shape of the small player.
    func radius(_ start: Double) -> Double { start + (FloatingPlayer.radius / max(0.01, target) - start) * progress }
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
    /// Whether the suggestions follow below. On a wide screen they have a column of their own.
    var showsRelated = true
    @Environment(Session.self) private var session
    @Environment(Downloads.self) private var downloads
    @Environment(PlayerModel.self) private var player
    @State private var channel: Channel?
    @State private var showsDescription = false
    @State private var showsComments = false
    @State private var showsPlaylists = false
    @State private var showsCreators = false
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
                    if showsRelated { QueueSection() }
                    if showsRelated, session.preferences.showsRelated, !player.related.isEmpty {
                        Text("Up next").font(.headline).padding(.top, 4)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 18, alignment: .top)], spacing: 16) {
                            ForEach(player.related) { VideoCard(video: $0) }
                        }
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
            .sheet(isPresented: $showsCreators) { CreatorSheet(publisher: publisher(video)) }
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

    /// The name of the channel, or of everyone who made the video together.
    private func creatorNames(_ video: Video) -> Text {
        Text(Collaborations.credit(for: player.creators) ?? player.credit ?? video.channelTitle)
    }

    /// The channel that published the video. A hit of the search does not know it until the details arrive.
    private func publisher(_ video: Video) -> Channel? {
        channel ?? video.channelId.map { Channel(id: $0, title: video.channelTitle, thumbnail: video.channelThumbnail) }
    }

    /// Channel picture, name and the follow button.
    private func channelRow(_ video: Video) -> some View {
        HStack(spacing: 12) {
            Button {
                if !player.creators.isEmpty || player.credit != nil { showsCreators = true } else if let publisher = publisher(video) { player.requestedChannel = publisher }
            } label: {
                HStack(spacing: 12) {
                    if player.creators.isEmpty { Avatar(source: video.channelThumbnail ?? channel?.thumbnail, size: 40) } else {
                        HStack(spacing: -12) {
                            ForEach(player.creators.prefix(3)) { Avatar(source: $0.thumbnail, size: 34).overlay { Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5) } }
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        creatorNames(video).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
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
                if player.isSuggestion { pill(Text("Not interested"), "hand.thumbsdown") { player.rejectOpen() } }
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

/// Everyone who made a video together, each leading to the channel. Follows the player, because the channels may still be on their way.
struct CreatorSheet: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    /// The channel that published the video, shown until the others are known.
    let publisher: Channel?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(player.creators.isEmpty ? [publisher].compactMap(\.self) : player.creators) { channel in
                        Button {
                            dismiss()
                            player.requestedChannel = channel
                        } label: { ChannelRow(channel: channel) }
                            .buttonStyle(.plain)
                    }
                    if player.creators.isEmpty { missing }
                }
                .padding(.horizontal, 18)
            }
            .navigationTitle("Channels in this video").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    /// Stands in for the other channels while they load, or tells why they are missing.
    @ViewBuilder private var missing: some View {
        if let problem = player.creatorProblem {
            VStack(spacing: 12) {
                Text("The other channels could not be loaded.").font(.subheadline.weight(.medium))
                Text(problem).font(.footnote).foregroundStyle(.secondary)
                Button("Try again") { player.retryCreators() }.buttonStyle(.glass)
            }
            .multilineTextAlignment(.center).padding(.top, 20)
        } else { ProgressView().padding(.top, 20) }
    }
}

/// The suggestions beside the video.
struct RelatedColumn: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                QueueSection()
                if session.preferences.showsRelated, !player.related.isEmpty {
                    Text("Up next").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(player.related) { VideoRow(video: $0) }
                }
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity)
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
