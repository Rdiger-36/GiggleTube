import SwiftUI

/// All videos that are put off, split into what is due and what comes later.
struct ScheduledView: View {
    @Environment(Session.self) private var session
    @Environment(Later.self) private var later
    @State private var videos: [Video] = []
    @State private var isLoading = true
    @State private var failure: String?

    var body: some View {
        let due = videos.filter { (later.date($0) ?? .distantPast) <= .now }
        let ahead = videos.filter { (later.date($0) ?? .distantPast) > .now }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if !due.isEmpty { section("Due now", due, showsDate: false) }
                if !ahead.isEmpty { section("Later", ahead, showsDate: true) }
                if let failure { ContentUnavailableView("Could not load", systemImage: "wifi.exclamationmark", description: Text(failure)) }
                else if isLoading, videos.isEmpty { ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(40) }
                else if videos.isEmpty { ContentUnavailableView("Nothing planned", systemImage: "clock", description: Text("Put videos off with the menu next to them.")) }
            }
            .padding(14)
        }
        .navigationTitle("Planned").navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: later.revision) { await load() }
    }

    /// One heading with its videos.
    @ViewBuilder private func section(_ title: LocalizedStringKey, _ list: [Video], showsDate: Bool) -> some View {
        Text(title).font(.headline).accessibilityAddTraits(.isHeader)
        RowGrid {
            ForEach(list) { video in
                VStack(alignment: .leading, spacing: 6) {
                    if showsDate, let date = later.date(video) {
                        Label { Text(date, format: .dateTime.weekday(.wide).day().month().hour().minute()) } icon: { Image(systemName: "clock") }
                            .font(.caption.weight(.semibold)).foregroundStyle(.tint)
                    }
                    VideoRow(video: video)
                }
            }
        }
    }

    /// Loads the list.
    private func load() async {
        guard let api = session.api else { return }
        isLoading = true
        do {
            videos = try await later.videos(api)
            failure = nil
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        isLoading = false
    }
}
