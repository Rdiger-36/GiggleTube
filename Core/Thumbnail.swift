import SwiftUI

/// The still of a video with its length and the watched share.
struct Thumbnail: View {
    @Environment(Session.self) private var session
    @Environment(Branding.self) private var branding
    let video: Video
    var radius: Double = 12

    var body: some View {
        let style = video.watched ? session.preferences.watchedStyle : "progress"
        let generation = branding.generation
        RemoteImage(source: branding.entry(video.id).thumbnail ?? video.thumbnail)
            .grayscale(style == "grayscale" ? 1 : 0)
            .opacity(style == "dimmed" || style == "badge_dimmed" ? 0.45 : 1)
            .background(.black)
            .task(id: "\(video.id) \(generation)") { await branding.load(video.id, session: session) }
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if style == "badge_dimmed" { Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.white, .black.opacity(0.6)) }
            }
            .overlay(alignment: .bottomTrailing) {
                if let badge {
                    Text(badge).font(.caption2.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(video.isLive ? AnyShapeStyle(.red) : AnyShapeStyle(.black.opacity(0.75)), in: .rect(cornerRadius: 5))
                        .foregroundStyle(.white).padding(7)
                }
            }
            .overlay(alignment: .bottom) {
                if let progress = video.progress {
                    GeometryReader { box in
                        Rectangle().fill(.white.opacity(0.35))
                        Rectangle().fill(.tint).modifier(TimelineTint()).frame(width: box.size.width * progress)
                    }
                    .frame(height: 3)
                }
            }
            .clipShape(.rect(cornerRadius: radius))
    }

    private var badge: String? {
        if video.isLive { return String(localized: "LIVE") }
        if video.isUpcoming { return String(localized: "UPCOMING") }
        return video.duration.flatMap { $0.isEmpty ? nil : $0 }
    }
}
