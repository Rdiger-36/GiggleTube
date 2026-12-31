import SwiftUI

/// Marks a card whose video is on this device or on its way.
struct TVDownloadBadge: View {
    @Environment(Downloads.self) private var downloads
    let id: String

    var body: some View {
        if let item = downloads[id], item.stage != .failed {
            Image(systemName: item.stage == .done ? "arrow.down.circle.fill" : "arrow.down.circle.dotted")
                .font(.callout).foregroundStyle(.white, .black.opacity(0.6)).shadow(radius: 4).padding(12)
        }
    }
}

/// The newest downloads in one row.
struct TVDownloadShelf: View {
    @Environment(Downloads.self) private var downloads

    var body: some View {
        if !downloads.items.isEmpty {
            VStack(alignment: .leading, spacing: 26) {
                Text("Downloads").font(.headline)
                TVRow {
                    LazyHStack(alignment: .top, spacing: 40) {
                        ForEach(downloads.items.prefix(12)) { TVDownloadCard(item: $0).frame(width: 370) }
                        TVAllCard(route: .downloads)
                    }
                }
            }
        }
    }
}

/// One download with its state. Pressing plays it or tries it again.
struct TVDownloadCard: View {
    @Environment(Session.self) private var session
    @Environment(TVPlayer.self) private var player
    @Environment(Downloads.self) private var downloads
    let item: Download
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Button {
                if item.stage == .done { player.open(item.video, session: session) } else if item.stage == .failed { downloads.retry(item.id) }
            } label: { Thumbnail(video: item.video, radius: 0) }
                .buttonStyle(TVRingStyle(shape: .rect(cornerRadius: TVStyle.radius))).focused($isFocused)
                .contextMenu { TVVideoMenu(video: item.video, showsChannel: true) }
                .accessibilityLabel(item.video.title)
            VStack(alignment: .leading, spacing: 6) {
                VideoTitle(video: item.video).font(.caption.weight(.semibold)).lineLimit(1)
                DownloadState(item: item)
            }
            .opacity(isFocused ? 1 : 0.7)
        }
        .modifier(TVStaged(item: TVStageItem(item.video), focus: $isFocused))
    }
}

/// Every video on this device.
struct TVDownloadsView: View {
    @Environment(Downloads.self) private var downloads
    @State private var stage = TVStageModel()
    @State private var confirmsRemoval = false

    var body: some View {
        TVStagePage(stage: stage) {
            if downloads.items.isEmpty {
                ContentUnavailableView("No downloads", systemImage: "arrow.down.circle", description: Text("Hold down the button on a video and choose Download to watch it without a connection.")).focusable()
            } else {
                TVGrid { ForEach(downloads.items) { TVDownloadCard(item: $0) } }
                HStack(spacing: 30) {
                    Button("Remove all", role: .destructive) { confirmsRemoval = true }.buttonStyle(TVPillStyle())
                    Text("\(downloads.size.formatted(.byteCount(style: .file))) on this device").foregroundStyle(.secondary)
                }
                .focusSection()
                Text("The Apple TV may delete downloads by itself when it runs out of space.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { stage.propose(downloads.items.first.map { TVStageItem($0.video) } ?? TVStageItem(title: String(localized: "Downloads"))) }
        .onChange(of: downloads.items.isEmpty) { _, empty in if empty { stage.show(TVStageItem(title: String(localized: "Downloads"))) } }
        .confirmationDialog("Remove all downloads from this device?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button("Remove all", role: .destructive) { withAnimation { downloads.removeAll() } }
        }
    }
}
