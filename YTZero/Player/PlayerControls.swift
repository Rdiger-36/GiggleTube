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

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                tapArea(-10)
                tapArea(10)
            }
            if visible || scrub != nil || player.failure != nil { overlay.transition(.opacity) }
            if jump != 0 { jumpLabel }
            if let notice = player.notice {
                Text(notice).font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7).glassEffect()
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 54).transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.18), value: visible)
        .animation(.easeOut(duration: 0.18), value: player.notice)
        .onAppear { scheduleHide() }
        .onChange(of: player.isPlaying) { scheduleHide() }
        .onChange(of: player.video?.id) { scrub = nil; visible = true; scheduleHide() }
    }

    /// Half of the video: one tap toggles the controls, two taps jump.
    private func tapArea(_ seconds: Double) -> some View {
        Color.clear.contentShape(.rect)
            .onTapGesture(count: 2) { collect(seconds) }
            .onTapGesture {
                // Further taps right after a double tap keep adding up, as people expect it.
                if jump != 0 { collect(seconds) } else { visible.toggle(); scheduleHide() }
            }
            .accessibilityHidden(true)
    }

    /// Jumps and shows how far.
    private func collect(_ seconds: Double) {
        guard player.video?.isLive != true else { return }
        jump = (jump * seconds > 0 ? jump : 0) + seconds
        player.skip(seconds)
        jumpReset?.cancel()
        jumpReset = Task {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { withAnimation { jump = 0 } }
        }
    }

    private var jumpLabel: some View {
        Label("\(Int(abs(jump))) seconds", systemImage: jump < 0 ? "backward.fill" : "forward.fill")
            .font(.footnote.weight(.semibold)).padding(12).background(.black.opacity(0.5), in: .capsule)
            .frame(maxWidth: .infinity, alignment: jump < 0 ? .leading : .trailing).padding(.horizontal, 30)
            .allowsHitTesting(false)
    }

    private var overlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea(edges: isFullscreen ? .all : []).allowsHitTesting(false)
            VStack {
                topBar
                Spacer()
                if player.failure == nil { bottomBar }
            }
            center
        }
    }

    private var topBar: some View {
        HStack(spacing: 4) {
            icon("Minimize", "chevron.down", action: collapse)
            if isFullscreen, let video = player.video {
                Text(video.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            Spacer()
            icon(player.autoplay ? "Autoplay is on" : "Autoplay is off", player.autoplay ? "play.square.stack.fill" : "play.square.stack") { player.autoplay.toggle() }
            AirPlayButton().frame(width: 40, height: 40)
            icon("Picture in Picture", "pip.enter") { player.startPictureInPicture() }
            speedMenu
        }
        .padding(.horizontal, 8).padding(.top, 4)
    }

    private var speedMenu: some View {
        @Bindable var player = player
        return Menu {
            Picker("Speed", selection: $player.speed) {
                ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2] as [Float], id: \.self) { value in
                    Text(verbatim: "\(value.formatted())×").tag(value)
                }
            }
        } label: {
            Text(verbatim: "\(player.speed.formatted())×").font(.footnote.weight(.bold)).frame(width: 44, height: 40).contentShape(.rect)
        }
        .accessibilityLabel("Speed")
    }

    @ViewBuilder private var center: some View {
        if let failure = player.failure {
            VStack(spacing: 12) {
                Text(failure).font(.footnote).multilineTextAlignment(.center)
                Button("Try again") { player.retry() }.buttonStyle(.glass)
            }
            .padding(.horizontal, 40)
        } else {
            HStack(spacing: 44) {
                icon("Previous", "backward.end.fill", size: 22) { player.playPrevious() }.opacity(player.hasPrevious ? 1 : 0.4)
                ZStack {
                    if player.isBuffering { ProgressView().controlSize(.large).tint(.white) } else {
                        icon(player.isPlaying ? "Pause" : "Play", player.ended ? "arrow.counterclockwise" : player.isPlaying ? "pause.fill" : "play.fill", size: 38) { player.toggle(); scheduleHide() }
                            .contentTransition(.symbolEffect(.replace)).accessibilityIdentifier("playPause")
                    }
                }
                .frame(width: 64, height: 64)
                icon("Next", "forward.end.fill", size: 22) { player.playNext() }.opacity(player.next == nil ? 0.4 : 1).disabled(player.next == nil)
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            HStack {
                if player.video?.isLive == true {
                    Label("LIVE", systemImage: "circle.fill").font(.caption.weight(.bold)).imageScale(.small).foregroundStyle(.red)
                } else {
                    Text(verbatim: "\(Format.clock(scrub ?? player.time)) / \(Format.clock(player.duration))").font(.caption.weight(.medium)).monospacedDigit()
                    if let chapter { Text(chapter.title).font(.caption).lineLimit(1).opacity(0.85) }
                }
                Spacer()
                icon(isFullscreen ? "Exit full screen" : "Full screen", isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", action: toggleFullscreen)
            }
            .padding(.leading, 14).padding(.trailing, 6)
            if player.video?.isLive != true {
                Scrubber(position: scrub) { value, finished in
                    if finished { player.seek(to: value); scrub = nil; scheduleHide() } else { scrub = value; hiding?.cancel() }
                }
                .padding(.horizontal, 14).padding(.bottom, isFullscreen ? 14 : 2)
            }
        }
    }

    private var chapter: Chapter? {
        let position = scrub ?? player.time
        return player.chapters.last { $0.start <= position }
    }

    /// One round button with a comfortable touch area.
    private func icon(_ title: LocalizedStringKey, _ symbol: String, size: Double = 17, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(minWidth: 40, minHeight: 40).contentShape(.rect) }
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

/// The timeline with buffer, chapters and marked segments.
struct Scrubber: View {
    @Environment(PlayerModel.self) private var player
    /// The position under the finger, nil while nobody drags.
    let position: Double?
    let change: (Double, Bool) -> Void

    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            let length = max(player.duration, 1)
            let share = min(1, max(0, (position ?? player.time) / length))
            let height: Double = position == nil ? 3 : 6
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28)).frame(height: height)
                Capsule().fill(.white.opacity(0.35)).frame(width: width * min(1, player.buffered / length), height: height)
                Capsule().fill(.tint).frame(width: width * share, height: height)
                ForEach(player.segments, id: \.self) { segment in
                    Rectangle().fill(.green).frame(width: max(2, width * (segment.end - segment.start) / length), height: height).offset(x: width * segment.start / length)
                }
                ForEach(player.chapters.filter { $0.start > 0 }, id: \.self) { chapter in
                    Rectangle().fill(.black).frame(width: 2, height: height).offset(x: width * chapter.start / length)
                }
                Circle().fill(.tint).frame(width: position == nil ? 12 : 18).offset(x: width * share - (position == nil ? 6 : 9))
            }
            .frame(maxHeight: .infinity).contentShape(.rect)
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
