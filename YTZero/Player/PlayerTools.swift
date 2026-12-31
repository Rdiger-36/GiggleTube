import SwiftUI

/// Writes pictures taken from a video, in the format and with the name the profile wants.
nonisolated enum Screenshot {
    /// Stores the picture in the temporary folder.
    static func write(_ image: UIImage, video: Video, position: Double, preferences: Preferences) throws -> URL {
        let isPNG = preferences.values["player_screenshot_format"] == "png"
        let quality = preferences.number("player_screenshot_quality", default: 0.92, in: 0.1...1)
        guard let data = isPNG ? image.pngData() : image.jpegData(compressionQuality: quality) else { throw CocoaError(.fileWriteUnknown) }
        let folder = URL.temporaryDirectory.appending(path: "screenshots")
        // Only the newest picture is needed, sharing makes its own copy.
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name(preferences.values["player_screenshot_filename"] ?? "", video: video, position: position) + (isPNG ? ".png" : ".jpg"))
        try data.write(to: url)
        return url
    }

    /// Fills the name template and removes what file names do not allow.
    static func name(_ template: String, video: Video, position: Double) -> String {
        var name = template.isEmpty ? "{channel}_{title}_{timestamp_ms}" : template
        let clock = Format.clock(position).replacingOccurrences(of: ":", with: ".")
        for (field, value) in [("{channel}", video.channelTitle), ("{title}", video.title), ("{video_id}", video.id),
                               ("{timestamp_ms}", String(Int(position * 1000))), ("{timestamp}", clock)] {
            name = name.replacingOccurrences(of: field, with: value)
        }
        name = name.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)).joined(separator: "_")
        return name.isEmpty ? video.id : String(name.prefix(120))
    }
}

/// The system sheet for sharing or saving a file.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    /// Creates the sheet.
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }

    /// The file never changes.
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

nonisolated extension SkipSegment {
    /// All categories with the names people know from SponsorBlock.
    static let categories = ["sponsor", "selfpromo", "interaction", "intro", "outro", "preview", "music_offtopic", "filler"]

    /// The name of a category.
    static func name(_ category: String) -> String {
        switch category {
        case "sponsor": String(localized: "Sponsor")
        case "selfpromo": String(localized: "Self promotion")
        case "interaction": String(localized: "Interaction reminder")
        case "intro": String(localized: "Intro")
        case "outro": String(localized: "Outro")
        case "preview": String(localized: "Preview")
        case "music_offtopic": String(localized: "Not music")
        case "filler": String(localized: "Filler")
        default: category
        }
    }

    /// The color of a category, as SponsorBlock uses it.
    static func color(_ category: String) -> Color {
        switch category {
        case "selfpromo": .yellow
        case "interaction": .purple
        case "intro": .cyan
        case "outro": .blue
        case "preview": .indigo
        case "music_offtopic": .orange
        case "filler": .brown
        default: .green
        }
    }

    var name: String { Self.name(category) }
    var color: Color { Self.color(category) }
}

/// Everything around playback, opened by the gear.
struct PlaybackSettings: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var player = player
        NavigationStack {
            Form {
                if player.video?.isLive != true {
                    quality
                    speed
                }
                captions
                Section {
                    Toggle("Autoplay next video", isOn: $player.autoplay)
                    Toggle("Repeat video", isOn: $player.loops)
                    sleepTimer
                }
                Section { LeavingPicker() } footer: { Text("Sound only keeps playing on the locked phone and in other apps.") }
                Section("Picture") {
                    HStack {
                        tool("Previous frame", "backward.frame.fill") { player.stepFrame(forward: false) }
                        tool("Next frame", "forward.frame.fill") { player.stepFrame(forward: true) }
                        tool("Save picture", "camera.fill") { player.captureFrame() }
                    }
                }
                if !player.chapters.isEmpty {
                    Section("Chapters") {
                        HStack {
                            tool("Previous chapter", "backward.end.alt.fill") { player.jumpChapter(forward: false) }
                            tool("Next chapter", "forward.end.alt.fill") { player.jumpChapter(forward: true) }
                        }
                    }
                }
                if !player.segments.isEmpty { segments }
            }
            .navigationTitle("Playback").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $player.capture) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        }
        .task(id: player.video?.id) { await player.loadOptions() }
        .presentationDetents([.medium, .large])
        // The video above stays visible and usable, which frame stepping needs.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationContentInteraction(.scrolls)
    }

    private var quality: some View {
        Section {
            if player.isLocal {
                LabeledContent("Quality") { Text("Downloaded") }
            } else if let options = player.options {
                Picker("Quality", selection: Binding(get: { player.quality ?? "" }, set: { player.select(quality: $0.isEmpty ? nil : $0, audioTrack: player.audioTrack) })) {
                    Text("Automatic").tag("")
                    ForEach(options.playable()) { Text($0.name).tag($0.id) }
                }
                if options.audioTracks.count > 1 {
                    Picker("Audio track", selection: Binding(get: { player.audioTrack ?? "" }, set: { player.select(quality: player.quality, audioTrack: $0.isEmpty ? nil : $0) })) {
                        Text("Automatic").tag("")
                        ForEach(options.audioTracks) { track in
                            let name = Locale.current.localizedString(forIdentifier: track.id) ?? track.id
                            Text(track.original ? String(localized: "\(name) (original)") : name).tag(track.id)
                        }
                    }
                }
            } else { LabeledContent("Quality") { ProgressView() } }
        } footer: {
            if let resolution = player.resolution { Text("Playing in \("\(resolution)p")") }
        }
    }

    private var speed: some View {
        @Bindable var player = player
        return Section("Speed") {
            HStack {
                Button("Slower", systemImage: "minus") { player.speed = max(0.25, player.speed - 0.25) }
                Slider(value: $player.speed, in: 0.25...3, step: 0.05)
                Button("Faster", systemImage: "plus") { player.speed = min(4, player.speed + 0.25) }
                Text(verbatim: "\(player.speed.formatted())×").monospacedDigit().fontWeight(.semibold).frame(width: 52, alignment: .trailing)
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(session.preferences.speeds, id: \.self) { value in
                        Button { player.speed = value } label: { Text(verbatim: "\(value.formatted())×").font(.footnote.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 8) }
                            .buttonStyle(.plain).background(player.speed == value ? AnyShapeStyle(.white) : AnyShapeStyle(.fill.tertiary), in: .capsule)
                            .foregroundStyle(player.speed == value ? .black : .white)
                    }
                }
            }
        }
    }

    private var captions: some View {
        Section("Captions") {
            Toggle("Captions", isOn: Binding(get: { player.captionsOn }, set: { if $0 != player.captionsOn { player.toggleCaptions() } }))
            if player.captionsOn {
                if player.isLoadingCaptions { ProgressView().frame(maxWidth: .infinity) }
                if !player.captionTracks.isEmpty {
                    Picker("Language", selection: Binding(get: { player.captionLanguage ?? "" }, set: { player.selectCaptions($0) })) {
                        ForEach(player.captionTracks) { Text($0.label ?? $0.lang).tag($0.lang) }
                    }
                }
                CaptionSizeStepper()
            }
        }
    }

    private var sleepTimer: some View {
        Menu {
            Button("Off") { player.sleep(after: nil) }
            ForEach([10, 15, 30, 45, 60, 90], id: \.self) { minutes in Button("\(minutes) min") { player.sleep(after: minutes) } }
            Button("End of video") { player.sleepAtEnd() }
        } label: {
            LabeledContent("Sleep timer") {
                if player.sleepsAtEnd { Text("End of video") }
                else if let date = player.sleepsAt { Text(timerInterval: Date.now...max(.now, date), countsDown: true).monospacedDigit() }
                else { Text("Off") }
            }
        }
        .foregroundStyle(.primary)
    }

    private var segments: some View {
        @Bindable var player = player
        return Section {
            Toggle("Skip in this video", isOn: $player.skipsSegments)
            ForEach(player.segments, id: \.self) { segment in
                Toggle(isOn: Binding(get: { !player.keptSegments.contains(segment) }, set: { skips in
                    if skips { player.keptSegments.remove(segment) } else { player.keptSegments.insert(segment) }
                })) {
                    HStack {
                        Circle().fill(segment.color).frame(width: 10, height: 10)
                        VStack(alignment: .leading) {
                            Text(segment.name)
                            Text(verbatim: "\(Format.clock(segment.start)) – \(Format.clock(segment.end))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .disabled(!player.skipsSegments)
            }
        } header: { Text(verbatim: "SponsorBlock") }
    }

    /// One large button with its name below.
    private func tool(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3)
                Text(title).font(.caption2).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 4).contentShape(.rect)
        }
        .buttonStyle(.borderless)
    }
}

/// Changes the caption size of the profile.
struct CaptionSizeStepper: View {
    @Environment(Session.self) private var session

    var body: some View {
        let size = Int(session.preferences.captionSize)
        Stepper(value: Binding(get: { size }, set: { session.set(["player_sub_size": String($0)]) }), in: 12...48) {
            LabeledContent("Caption size", value: "\(size)")
        }
    }
}
