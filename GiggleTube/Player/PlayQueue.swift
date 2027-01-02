import SwiftUI

/// The videos the user has lined up. They play before everything the app finds by itself.
nonisolated struct PlayQueue: Equatable, Sendable {
    private(set) var videos: [Video] = []
    /// The name of the stored list. It lies in the folder of the profile and goes away with it.
    static let name = "queue"

    /// Tells whether a video is waiting.
    func contains(_ id: String) -> Bool { videos.contains { $0.id == id } }

    /// Tells whether a tapped video could also be lined up: others wait, and it is neither among them nor open nor still to come.
    func leavesChoice(for video: Video, open: String?) -> Bool { !videos.isEmpty && !contains(video.id) && video.id != open && !video.isUpcoming }

    /// Puts a video at the front, also when it was already waiting further back.
    mutating func putFirst(_ video: Video) {
        remove(video.id)
        videos.insert(video, at: 0)
    }

    /// Puts a video at the end, unless it is already waiting.
    mutating func append(_ video: Video) { if !contains(video.id) { videos.append(video) } }

    /// Takes a video out.
    mutating func remove(_ id: String) { videos.removeAll { $0.id == id } }

    /// Reads the list of the last start.
    static func stored() -> PlayQueue { PlayQueue(videos: LocalStore.load([Video].self, name) ?? []) }

    /// Keeps the list for the next start.
    func store() { LocalStore.save(videos, Self.name) }
}

/// The lined up videos above the suggestions, nothing while none is waiting.
struct QueueSection: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        if !player.queue.videos.isEmpty {
            HStack {
                Text("Queue").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Clear") { withAnimation { player.clearQueue() } }.font(.subheadline)
            }
            .padding(.top, 4)
            RowGrid { ForEach(player.queue.videos) { VideoRow(video: $0) } }
        }
    }
}
