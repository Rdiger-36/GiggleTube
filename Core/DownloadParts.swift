import SwiftUI

/// Says in words how far a download is.
struct DownloadState: View {
    let item: Download

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line).font(.caption).foregroundStyle(item.stage == .failed ? .red : .secondary).lineLimit(2).multilineTextAlignment(.leading)
            if item.stage == .fetching || item.stage == .transferring { ProgressView(value: min(1, max(0, item.share))) }
        }
    }

    #if os(tvOS)
    private static var again: String { String(localized: "Press to try again") }
    #else
    private static var again: String { String(localized: "Tap to try again") }
    #endif

    private var line: String {
        switch item.stage {
        case .waiting: String(localized: "Waiting for the server")
        case .fetching: String(localized: "Server is loading")
        case .converting: String(localized: "Server is converting")
        case .transferring: String(localized: "Copying to this device")
        case .done: item.size.formatted(.byteCount(style: .file))
        case .failed: [item.failure, Self.again].compactMap { $0 }.joined(separator: "\n")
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
    /// Only the view in front may ask, because another one would block the alert.
    var isActive = true

    /// Adds both alerts.
    func body(content: Content) -> some View {
        content
            .alert("Allow downloads?", isPresented: Binding(get: { isActive && downloads.asksToEnable != nil }, set: { if !$0 { downloads.asksToEnable = nil } }), presenting: downloads.asksToEnable) { video in
                Button("Cancel", role: .cancel) {}
                Button("Allow") { downloads.enable(for: video) }
            } message: { _ in
                Text("Downloads are switched off for your profile. The server first keeps its own copy and then passes it on. Automatic downloads of planned videos stay off.")
            }
            .alert("That did not work", isPresented: Binding(get: { isActive && downloads.failure != nil }, set: { if !$0 { downloads.failure = nil } })) {} message: { Text(downloads.failure ?? "") }
    }
}
