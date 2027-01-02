import SwiftUI

/// The next two videos on top of the last seconds of the open one.
struct EndCards: View {
    @Environment(PlayerModel.self) private var player
    @AppStorage(DeviceSetting.showsEndCards) private var isOn = true
    private nonisolated static let seconds = 10.0

    /// Tells whether the last seconds have begun. A very short video would be covered for most of its length.
    nonisolated static func isDue(at time: Double, of duration: Double) -> Bool { duration >= 30 && time >= duration - seconds && time < duration }

    var body: some View {
        let videos = isOn && player.allowsEndCards && Self.isDue(at: player.time, of: player.duration) ? player.upcoming : []
        GeometryReader { box in
            if !videos.isEmpty {
                let width = min(240, box.size.width * 0.35)
                HStack(alignment: .top, spacing: min(56, box.size.width * 0.09)) { ForEach(videos) { card($0, width: width) } }
                    .overlay(alignment: .topTrailing) { close.offset(x: 18, y: -18) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: videos.map(\.id))
    }

    /// One video that starts with a tap.
    private func card(_ video: Video, width: Double) -> some View {
        Button { player.playNow(video) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Thumbnail(video: video, radius: 0).opacity(0.6)
                VideoTitle(video: video).font(.caption.weight(.semibold)).lineLimit(1).shadow(color: .black, radius: 2).padding(.horizontal, 8).padding(.vertical, 6)
            }
            .frame(width: width, alignment: .leading)
            .background(.black.opacity(0.3)).clipShape(.rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.35)) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// Hides the cards for this video.
    private var close: some View {
        Button { player.hideEndCards() } label: {
            Image(systemName: "xmark").font(.caption.weight(.bold)).frame(width: 26, height: 26).background(.black.opacity(0.5), in: .circle)
                .overlay { Circle().strokeBorder(.white.opacity(0.35)) }
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("Hide end cards")
    }
}
