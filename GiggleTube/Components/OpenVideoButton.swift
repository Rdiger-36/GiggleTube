import SwiftUI

/// Opens a video with a tap. While other videos are lined up, it asks first whether to play this one now or to line it up too.
struct OpenVideoButton<Label: View>: View {
    @Environment(PlayerModel.self) private var player
    @AppStorage(DeviceSetting.asksWithQueue) private var asks = true
    let video: Video
    @ViewBuilder var label: Label
    @State private var isAsking = false

    var body: some View {
        Button { if asks, player.queue.leavesChoice(for: video, open: player.video?.id) { isAsking = true } else { player.open(video) } } label: { label }
            .buttonStyle(.plain)
            .confirmationDialog("Videos are waiting in your queue", isPresented: $isAsking, titleVisibility: .visible) {
                Button("Play now") { player.open(video) }
                Button("Play next") { withAnimation { player.enqueue(video, first: true) } }
                Button("Add to end of queue") { withAnimation { player.enqueue(video, first: false) } }
            }
    }
}
