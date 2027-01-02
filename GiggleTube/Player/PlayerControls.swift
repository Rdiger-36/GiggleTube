import SwiftUI

/// The controls on top of the video.
struct PlayerControls: View {
    @Environment(PlayerModel.self) private var player
    let isFullscreen: Bool
    let collapse: () -> Void
    let toggleFullscreen: () -> Void
    @State private var visible = true
    @State private var hiding: Task<Void, Never>?
    @State private var scrub: Double?
    /// The seconds collected by repeated double taps, negative to the left.
    @State private var jump: Double = 0
    @State private var jumpReset: Task<Void, Never>?
    @State private var showsSettings = false
    @State private var showsChapters = false
    @AppStorage(DeviceSetting.jumpSeconds) private var jumpSeconds = 10
    @AppStorage(DeviceSetting.showsRemaining) private var showsRemaining = false
    @State private var lastBoost = Date.distantPast
    @GestureState private var isHolding = false

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                tapArea(-Double(jumpSeconds))
                tapArea(Double(jumpSeconds))
            }
            if player.captionsOn, let text = player.caption, player.countdown == nil {
                CaptionText(text: text, preferences: player.preferences, isFullscreen: isFullscreen)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, isShown ? 54 : 10)
            }
            if jump != 0 { ripple }
            dim
            // Below the buttons, because its touch area reaches up to them and would jump in the video instead.
            timeline
            if let next = player.next, let left = player.countdown { upNext(next, left) }
            else if scrub != nil { scrubbing }
            else if isShown { overlay.transition(.opacity) }
            else { EndCards() }
            messages
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.18), value: visible)
        .animation(.easeOut(duration: 0.18), value: player.notice)
        .animation(.easeOut(duration: 0.18), value: player.isBoosted)
        .onAppear { scheduleHide() }
        .onChange(of: player.isPlaying) { scheduleHide() }
        .onChange(of: isHolding) { _, holding in
            if !holding, player.isBoosted { lastBoost = .now }
            player.boost(holding)
        }
        .onChange(of: player.video?.id) { scrub = nil; visible = true; scheduleHide() }
        .sheet(isPresented: $showsSettings) { PlaybackSettings() }
        .sheet(isPresented: $showsChapters) { ChapterSheet() }
    }

    private var isShown: Bool { visible || player.failure != nil }
    private var isLive: Bool { player.video?.isLive == true }

    // MARK: Gestures

    /// Half of the video: one tap toggles the controls, two taps jump, holding plays at double speed.
    private func tapArea(_ seconds: Double) -> some View {
        Color.clear.contentShape(.rect)
            .onTapGesture(count: 2) { collect(seconds) }
            .onTapGesture {
                guard Date.now.timeIntervalSince(lastBoost) > 0.4 else { return }
                // Further taps right after a double tap keep adding up, as people expect it.
                if jump != 0 { collect(seconds) } else { visible.toggle(); scheduleHide() }
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).sequenced(before: DragGesture(minimumDistance: 0))
                .updating($isHolding) { value, state, _ in if case .second(true, _) = value { state = true } })
            .accessibilityHidden(true)
    }

    /// Jumps and shows how far.
    private func collect(_ seconds: Double) {
        guard !isLive || player.liveWindow != nil else { return }
        jump = (jump * seconds > 0 ? jump : 0) + seconds
        player.skip(seconds)
        jumpReset?.cancel()
        jumpReset = Task {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { withAnimation { jump = 0 } }
        }
    }

    /// The bright half circle that answers a double tap.
    private var ripple: some View {
        GeometryReader { box in
            let isBack = jump < 0
            VStack(spacing: 6) {
                Image(systemName: isBack ? "backward.fill" : "forward.fill").font(.title3).symbolEffect(.bounce, value: jump)
                Text("\(Int(abs(jump))) seconds").font(.footnote.weight(.semibold))
            }
            .frame(width: box.size.width * 0.42, height: box.size.height)
            .background(.white.opacity(0.16), in: UnevenRoundedRectangle(
                topLeadingRadius: isBack ? 0 : box.size.height, bottomLeadingRadius: isBack ? 0 : box.size.height,
                bottomTrailingRadius: isBack ? box.size.height : 0, topTrailingRadius: isBack ? box.size.height : 0))
            .frame(maxWidth: .infinity, alignment: isBack ? .leading : .trailing)
        }
        .allowsHitTesting(false).transition(.opacity)
    }

    // MARK: Layers

    /// Short messages: double speed at the top, skipped segments at the lower left.
    private var messages: some View {
        ZStack {
            if player.isBoosted {
                Label { Text(verbatim: "2×") } icon: { Image(systemName: "forward.fill") }
                    .font(.footnote.weight(.bold)).padding(.horizontal, 12).padding(.vertical, 6).background(.black.opacity(0.6), in: .capsule)
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 12).transition(.opacity)
            }
            if let notice = player.notice {
                Text(notice).font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7).background(.black.opacity(0.7), in: .rect(cornerRadius: 8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 12).padding(.bottom, 56).transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }

    /// Darkens the picture behind the controls, but not the timeline.
    @ViewBuilder private var dim: some View {
        if player.next == nil || player.countdown == nil, isShown || scrub != nil {
            Color.black.opacity(scrub != nil ? 0.35 : 0.5).ignoresSafeArea(edges: isFullscreen ? .all : []).allowsHitTesting(false).transition(.opacity)
        }
    }

    private var overlay: some View {
        ZStack {
            VStack {
                topBar
                Spacer()
                if player.failure == nil { bottomBar }
            }
            center
        }
    }

    private var topBar: some View {
        HStack(spacing: 2) {
            icon("Minimize", "chevron.down", action: collapse)
            if isFullscreen, let video = player.video {
                VStack(alignment: .leading, spacing: 1) {
                    Text(video.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(video.channelTitle).font(.caption).opacity(0.8).lineLimit(1)
                }
            }
            Spacer()
            autoplaySwitch
            AirPlayButton().frame(width: 40, height: 40)
            if !isLive {
                icon(player.captionsOn ? "Hide captions" : "Show captions", player.captionsOn ? "captions.bubble.fill" : "captions.bubble") { player.toggleCaptions() }
            }
            icon("Picture in Picture", "pip.enter") { player.startPictureInPicture() }
            icon("Settings", "gearshape.fill") { showsSettings = true }
        }
        .padding(.horizontal, 6).padding(.top, 2)
    }

    /// The small switch that shows a play or pause symbol on its knob.
    private var autoplaySwitch: some View {
        Button { player.autoplay.toggle() } label: {
            Capsule().fill(.white.opacity(player.autoplay ? 0.45 : 0.25)).frame(width: 34, height: 14)
                .overlay(alignment: player.autoplay ? .trailing : .leading) {
                    Circle().fill(player.autoplay ? .white : Color(white: 0.75)).frame(width: 20, height: 20)
                        .overlay { Image(systemName: player.autoplay ? "play.fill" : "pause.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.black) }
                }
                .frame(width: 48, height: 40).contentShape(.rect)
        }
        .buttonStyle(.plain).animation(.snappy(duration: 0.2), value: player.autoplay)
        .accessibilityLabel(player.autoplay ? "Autoplay is on" : "Autoplay is off")
    }

    @ViewBuilder private var center: some View {
        if let failure = player.failure {
            VStack(spacing: 12) {
                Text(failure).font(.footnote).multilineTextAlignment(.center)
                Button("Try again") { player.retry() }.buttonStyle(.glass)
            }
            .padding(.horizontal, 40)
        } else {
            HStack(spacing: isFullscreen ? 64 : 36) {
                round("Previous", "backward.end.fill", size: 48) { player.playPrevious() }.opacity(player.hasPrevious ? 1 : 0.4)
                if player.isBuffering { ProgressView().controlSize(.large).tint(.white).frame(width: 64, height: 64) } else {
                    round(player.isPlaying ? "Pause" : "Play", player.ended ? "arrow.counterclockwise" : player.isPlaying ? "pause.fill" : "play.fill", size: 64) { player.toggle(); scheduleHide() }
                        .contentTransition(.symbolEffect(.replace)).accessibilityIdentifier("playPause")
                }
                round("Next", "forward.end.fill", size: 48) { player.playNext() }.opacity(player.next == nil ? 0.4 : 1).disabled(player.next == nil)
            }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 6) {
            if isLive {
                Button { player.jumpToLive() } label: {
                    Label("LIVE", systemImage: "circle.fill").font(.caption.weight(.bold)).imageScale(.small)
                        .foregroundStyle(player.isAtLiveEdge ? .red : .gray).frame(height: 40).contentShape(.rect)
                }
                .buttonStyle(.plain).disabled(player.isAtLiveEdge)
            } else {
                Button { showsRemaining.toggle(); scheduleHide() } label: {
                    Text(Format.position(player.time, of: player.duration, remaining: showsRemaining)).font(.caption.weight(.medium)).monospacedDigit()
                        .frame(height: 40).contentShape(RaisedTouchArea())
                }
                .buttonStyle(.plain).accessibilityHint("Switches between elapsed and remaining time").accessibilityIdentifier("time")
                if let chapter = chapter(at: player.time) {
                    Button { showsChapters = true } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: "·")
                            Text(chapter.title).lineLimit(1)
                            Image(systemName: "chevron.right").imageScale(.small)
                        }
                        .font(.caption.weight(.medium)).frame(height: 40).contentShape(RaisedTouchArea())
                    }
                    .buttonStyle(.plain).accessibilityHint("Chapters")
                }
            }
            Spacer(minLength: 0)
            icon(isFullscreen ? "Exit full screen" : "Full screen", isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", area: RaisedTouchArea(), action: toggleFullscreen)
        }
        .padding(.leading, 14).padding(.trailing, 4).padding(.bottom, isFullscreen ? 34 : 10)
    }

    /// While dragging, only the target position and its chapter are shown.
    private var scrubbing: some View {
        VStack(spacing: 2) {
            Text(Format.clock(scrub ?? 0)).font(.title2.weight(.bold)).monospacedDigit()
            if let chapter = chapter(at: scrub ?? 0) { Text(chapter.title).font(.footnote.weight(.medium)).lineLimit(1) }
        }
        .padding(.bottom, isFullscreen ? 60 : 38)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
    }

    /// The line at the lower edge. It stays visible in portrait and can only be dragged with the controls.
    @ViewBuilder private var timeline: some View {
        if !isLive, player.failure == nil, player.countdown == nil, isShown || scrub != nil || !isFullscreen {
            Scrubber(position: scrub, showsKnob: isShown || scrub != nil) { value, finished in
                if finished { player.seek(to: value); scrub = nil; scheduleHide() } else { scrub = value; hiding?.cancel() }
            }
            .allowsHitTesting(isShown || scrub != nil)
            .padding(.horizontal, isFullscreen ? 14 : 0).padding(.bottom, isFullscreen ? 16 : 0)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    /// Announces the next video before it starts.
    private func upNext(_ video: Video, _ left: Int) -> some View {
        ZStack {
            Color.black.opacity(0.8).ignoresSafeArea(edges: isFullscreen ? .all : [])
            VStack(spacing: 12) {
                Text("Up next in \(left)").font(.footnote.weight(.medium)).opacity(0.85).monospacedDigit()
                HStack(spacing: 12) {
                    Thumbnail(video: video, radius: 8).frame(width: 120)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(video.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                        Text(video.channelTitle).font(.caption).opacity(0.75).lineLimit(1)
                    }
                    .frame(maxWidth: 200, alignment: .leading)
                }
                HStack(spacing: 10) {
                    Button { player.cancelCountdown(); visible = true } label: { Text("Cancel").frame(width: 110).padding(.vertical, 9) }.background(.white.opacity(0.18), in: .capsule)
                    Button { player.playNext() } label: { Text("Play now").frame(width: 110).padding(.vertical, 9) }.background(.white, in: .capsule).foregroundStyle(.black)
                }
                .font(.footnote.weight(.semibold)).buttonStyle(.plain)
                // A lined up video was the choice of the user.
                if !player.queue.contains(video.id) {
                    Button { player.reject(video) } label: { Label("Not interested", systemImage: "hand.thumbsdown").padding(.horizontal, 12).padding(.vertical, 6).contentShape(.rect) }
                        .font(.footnote.weight(.medium)).buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: Parts

    /// Finds the chapter that covers a position.
    private func chapter(at position: Double) -> Chapter? { player.chapters.last { $0.start <= position } }

    /// One plain button with a comfortable touch area.
    private func icon(_ title: LocalizedStringKey, _ symbol: String, area: some Shape = Rectangle(), action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(minWidth: 40, minHeight: 40).contentShape(area) }
            .buttonStyle(.plain).accessibilityLabel(title)
    }

    /// One button on a dark circle.
    private func round(_ title: LocalizedStringKey, _ symbol: String, size: Double, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.42, weight: .bold)).frame(width: size, height: size).background(.black.opacity(0.35), in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel(title)
    }

    /// Hides the controls after a moment, but only while the video plays.
    private func scheduleHide() {
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(3))
            // Controls that vanish would be out of reach for VoiceOver.
            if !Task.isCancelled, player.isPlaying, !player.isBuffering, !UIAccessibility.isVoiceOverRunning { visible = false }
        }
    }
}

/// The touch area of a button right above the timeline. It lies a little higher, so that both are easy to hit.
private nonisolated struct RaisedTouchArea: Shape {
    /// Moves the frame of the button up.
    func path(in box: CGRect) -> Path { Path(box.offsetBy(dx: 0, dy: -7)) }
}

/// The timeline with buffer, chapters and marked segments.
struct Scrubber: View {
    @Environment(PlayerModel.self) private var player
    /// The position under the finger, nil while nobody drags.
    let position: Double?
    let showsKnob: Bool
    let change: (Double, Bool) -> Void

    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            let length = max(player.duration, 1)
            let share = min(1, max(0, (position ?? player.time) / length))
            let height: Double = position != nil ? 7 : showsKnob ? 4 : 2
            let knob: Double = position != nil ? 20 : showsKnob ? 13 : 0
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(.white.opacity(0.28)).frame(height: height)
                Rectangle().fill(.white.opacity(0.35)).frame(width: width * min(1, player.buffered / length), height: height)
                Rectangle().fill(.tint).modifier(TimelineTint()).frame(width: width * share, height: height)
                ForEach(player.segments, id: \.self) { segment in
                    Rectangle().fill(segment.color).frame(width: max(2, width * (segment.end - segment.start) / length), height: height).offset(x: width * segment.start / length)
                }
                if showsKnob {
                    ForEach(player.chapters.filter { $0.start > 0 }, id: \.self) { chapter in
                        Rectangle().fill(.black).frame(width: 2, height: height).offset(x: width * chapter.start / length)
                    }
                }
                // The knob keeps inside the picture at both ends.
                Circle().fill(.tint).modifier(TimelineTint()).frame(width: knob, height: knob)
                    .offset(x: min(max(0, width * share - knob / 2), width - knob), y: (knob - height) / 2)
            }
            .frame(maxHeight: .infinity, alignment: .bottom).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { change(min(1, max(0, $0.location.x / width)) * player.duration, false) }
                .onEnded { change(min(1, max(0, $0.location.x / width)) * player.duration, true) })
        }
        .frame(height: 26)
        .animation(.easeOut(duration: 0.12), value: position == nil)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(Format.clock(player.time))
        .accessibilityAdjustableAction { player.skip($0 == .increment ? 10 : -10) }
    }
}

/// The chapters as a list that marks the current one.
struct ChapterSheet: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let current = player.chapters.last { $0.start <= player.time }
        NavigationStack {
            List(player.chapters, id: \.self) { chapter in
                Button { player.seek(to: chapter.start); dismiss() } label: {
                    HStack {
                        Text(chapter.title).fontWeight(chapter == current ? .bold : .regular)
                        Spacer()
                        Text(Format.clock(chapter.start)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).listRowBackground(chapter == current ? Color.white.opacity(0.12) : nil)
            }
            .navigationTitle("Chapters").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
