import SwiftUI

/// The videos on this device and those on their way.
struct DownloadsView: View {
    @Environment(Downloads.self) private var downloads
    @Environment(PlayerModel.self) private var player
    @State private var confirmsRemoval = false

    var body: some View {
        List {
            ForEach(downloads.items) { item in
                Button { if item.stage == .done { player.open(item.video) } else if item.stage == .failed { downloads.retry(item.id) } } label: { row(item) }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            .onDelete { offsets in for id in offsets.map({ downloads.items[$0].id }) { downloads.remove(id) } }
            if !downloads.items.isEmpty {
                Text("\(downloads.size.formatted(.byteCount(style: .file))) on this device").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .overlay {
            if downloads.items.isEmpty {
                ContentUnavailableView("No downloads", systemImage: "arrow.down.circle", description: Text("Choose Download in the menu of a video to watch it without a connection."))
            }
        }
        .navigationTitle("Downloads").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !downloads.items.isEmpty { ToolbarItem(placement: .topBarTrailing) { Button("Remove all", systemImage: "trash") { confirmsRemoval = true } } }
        }
        .confirmationDialog("Remove all downloads from this device?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button("Remove all", role: .destructive) { withAnimation { downloads.removeAll() } }
        }
    }

    /// One video with its state.
    private func row(_ item: Download) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Thumbnail(video: item.video, radius: 9).frame(width: 150)
            VStack(alignment: .leading, spacing: 4) {
                VideoTitle(video: item.video).font(.subheadline.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                Text(item.video.channelTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                DownloadState(item: item)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect)
    }
}

/// Says in words how far a download is.
struct DownloadState: View {
    let item: Download

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line).font(.caption).foregroundStyle(item.stage == .failed ? .red : .secondary).lineLimit(2).multilineTextAlignment(.leading)
            if item.stage == .fetching || item.stage == .transferring { ProgressView(value: min(1, max(0, item.share))) }
        }
    }

    private var line: String {
        switch item.stage {
        case .waiting: String(localized: "Waiting for the server")
        case .fetching: String(localized: "Server is loading")
        case .converting: String(localized: "Server is converting")
        case .transferring: String(localized: "Copying to this device")
        case .done: item.size.formatted(.byteCount(style: .file))
        case .failed: [item.failure, String(localized: "Tap to try again")].compactMap { $0 }.joined(separator: "\n")
        }
    }
}

/// The menu entry that keeps a video or removes it again.
struct DownloadButton: View {
    @Environment(Downloads.self) private var downloads
    let video: Video

    var body: some View {
        if let item = downloads[video.id], item.stage != .failed {
            Button(item.stage == .done ? "Remove download" : "Cancel download", systemImage: "xmark.circle") { downloads.remove(video.id) }
        } else if !video.isLive, !video.isUpcoming {
            Button("Download", systemImage: "arrow.down.circle") { downloads.add(video) }
        }
    }
}

/// Asks before downloads are switched on for the profile, and reports what went wrong.
struct DownloadQuestions: ViewModifier {
    @Environment(Downloads.self) private var downloads

    /// Adds both alerts.
    func body(content: Content) -> some View {
        content
            .alert("Allow downloads?", isPresented: Binding(get: { downloads.asksToEnable != nil }, set: { if !$0 { downloads.asksToEnable = nil } }), presenting: downloads.asksToEnable) { video in
                Button("Cancel", role: .cancel) {}
                Button("Allow") { downloads.enable(for: video) }
            } message: { _ in
                Text("Downloads are switched off for your profile. The server first keeps its own copy and then passes it on. Automatic downloads of planned videos stay off.")
            }
            .alert("That did not work", isPresented: Binding(get: { downloads.failure != nil }, set: { if !$0 { downloads.failure = nil } })) {} message: { Text(downloads.failure ?? "") }
    }
}

/// Everything about downloads. The quality belongs to the profile, the rest to this device.
struct DownloadSettings: View {
    @Environment(Session.self) private var session
    @Environment(Downloads.self) private var downloads
    @AppStorage(Downloads.cellularKey) private var usesCellular = false
    @AppStorage(Downloads.cleanKey) private var leavesServer = false
    @State private var form: APIClient.DownloadForm?
    @State private var failure: String?

    var body: some View {
        SettingsPage(title: "Downloads", area: "playback") {
            Section { NavigationLink { DownloadsView() } label: { Label("Downloaded videos", systemImage: "arrow.down.circle").badge(downloads.items.count) } }
            Section {
                Toggle("Also use mobile data", isOn: $usesCellular)
                Toggle("Delete the copy on the server afterwards", isOn: $leavesServer)
                LabeledContent("Used space", value: downloads.size.formatted(.byteCount(style: .file)))
            } header: { DeviceHeader(title: "On this device") } footer: { Text("Copies that were on the server before are never deleted.") }
        } content: {
            if let form {
                Section {
                    Picker("Highest quality", selection: Binding(get: { form.quality }, set: { change(.init(quality: $0, isCompatible: form.isCompatible)) })) {
                        Text("Best available").tag("best")
                        ForEach(["1440", "1080", "720", "480"], id: \.self) { Text(verbatim: "\($0)p").tag($0) }
                    }
                    Toggle("Load without conversion", isOn: Binding(get: { form.isCompatible }, set: { change(.init(quality: form.quality, isCompatible: $0)) }))
                } header: { Text("Profile") } footer: {
                    if let failure { Text(failure).foregroundStyle(.red) } else { Text("The quality also limits what the server streams. Without conversion downloads are ready much sooner, but end at 1080p.") }
                }
            }
        }
        .task { form = try? await session.api?.downloadForm() }
    }

    /// Stores a change and takes it back when the server refuses it.
    private func change(_ value: APIClient.DownloadForm) {
        let before = form
        form = value
        failure = nil
        Task {
            do { try await session.api?.setDownloadForm(value) } catch {
                form = before
                failure = error.localizedDescription
            }
        }
    }
}
