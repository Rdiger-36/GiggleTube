import AVKit
import SwiftUI

/// The player of the system with captions, messages and a way out when a video fails.
struct TVPlayerScreen: View {
    @Environment(Session.self) private var session
    @Environment(Branding.self) private var branding
    @Environment(TVPlayer.self) private var player
    @Environment(Downloads.self) private var downloads

    var body: some View {
        if let failure = player.failure {
            ContentUnavailableView {
                Label("Could not load", systemImage: "exclamationmark.triangle")
            } description: { Text(failure) } actions: { Button("Close") { player.close() } }
        } else {
            TVSystemPlayer(model: player, session: session, branding: branding, downloads: downloads).ignoresSafeArea().modifier(DownloadQuestions())
        }
    }
}

/// What lies between the picture and the controls.
private struct TVOverlay: View {
    let model: TVPlayer

    var body: some View {
        ZStack {
            if let caption = model.caption { CaptionText(text: caption, preferences: model.preferences, isFullscreen: true).scaleEffect(2, anchor: .bottom).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 90) }
            if let notice = model.notice {
                Text(notice).font(.callout.weight(.medium)).padding(.horizontal, 28).padding(.vertical, 14).background(.ultraThinMaterial, in: .capsule)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(60)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
    }
}

/// The suggestions in the panel below the picture.
private struct TVUpNext: View {
    let model: TVPlayer
    let session: Session
    @AppStorage(DeviceSetting.accent) private var accent = Accent.server

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 40) { ForEach(model.related) { TVCard(video: $0).frame(width: 340) } }.padding(.vertical, 24)
        }
        .scrollClipDisabled()
        // The panel of the system does not pass the color on.
        .tint(Accent.color(accent, server: session.settings["app_icon_color"]))
    }
}

/// Connects the player of the system with the model.
private struct TVSystemPlayer: UIViewControllerRepresentable {
    let model: TVPlayer
    let session: Session
    let branding: Branding
    let downloads: Downloads

    /// Creates the player with its overlay and the panel for the suggestions.
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = model.player
        controller.speeds = model.preferences.speeds.map { AVPlaybackSpeed(rate: $0, localizedName: $0.formatted() + "×") }
        // The captions come from the server and have their own button.
        controller.allowedSubtitleOptionLanguages = []
        let overlay = UIHostingController(rootView: TVOverlay(model: model))
        overlay.view.backgroundColor = .clear
        overlay.view.isUserInteractionEnabled = false
        overlay.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if let content = controller.contentOverlayView {
            overlay.view.frame = content.bounds
            content.addSubview(overlay.view)
            controller.addChild(overlay)
            overlay.didMove(toParent: controller)
        }
        return controller
    }

    /// Follows the choices and what is known about the video.
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.transportBarCustomMenuItems = menus
        if model.related.isEmpty { controller.customInfoViewControllers = [] } else if controller.customInfoViewControllers.isEmpty {
            let panel = UIHostingController(rootView: AnyView(TVUpNext(model: model, session: session).environment(session).environment(branding).environment(model).environment(downloads)))
            panel.title = String(localized: "Up next")
            panel.preferredContentSize = CGSize(width: 0, height: 380)
            controller.customInfoViewControllers = [panel]
        }
        controller.contextualActions = model.isEnding && model.next != nil ? [UIAction(title: String(localized: "Next video"), image: UIImage(systemName: "forward.end.fill")) { _ in model.playNext() }] : []
        if let item = model.player.currentItem, item.navigationMarkerGroups.isEmpty, !model.chapters.isEmpty { item.navigationMarkerGroups = [markers] }
    }

    /// The chapters as marks on the timeline.
    private var markers: AVNavigationMarkersGroup {
        AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: model.chapters.enumerated().map { index, chapter in
            let end = model.chapters.indices.contains(index + 1) ? model.chapters[index + 1].start : chapter.start + 1
            let title = AVMutableMetadataItem()
            title.identifier = .commonIdentifierTitle
            title.value = chapter.title as NSString
            title.extendedLanguageTag = "und"
            return AVTimedMetadataGroup(items: [title], timeRange: CMTimeRange(start: CMTime(seconds: chapter.start, preferredTimescale: 600), end: CMTime(seconds: max(end, chapter.start + 1), preferredTimescale: 600)))
        })
    }

    /// The buttons beside the timeline.
    private var menus: [UIMenuElement] {
        guard let video = model.video else { return [] }
        var result: [UIMenuElement] = [
            UIAction(title: String(localized: "Like"), image: UIImage(systemName: video.liked ? "hand.thumbsup.fill" : "hand.thumbsup"), state: video.liked ? .on : .off) { _ in model.toggleLike() },
            UIAction(title: String(localized: "Captions"), image: UIImage(systemName: model.captionsOn ? "captions.bubble.fill" : "captions.bubble"), state: model.captionsOn ? .on : .off) { _ in model.toggleCaptions() },
        ]
        if !video.isLive {
            result.append(UIAction(title: String(localized: model.isKept ? "Remove download" : "Download"), image: UIImage(systemName: model.isKept ? "arrow.down.circle.fill" : "arrow.down.circle"), state: model.isKept ? .on : .off) { _ in model.toggleDownload() })
        }
        if let id = video.channelId {
            result.append(UIAction(title: String(localized: "Open channel"), image: UIImage(systemName: "person.crop.rectangle")) { _ in
                model.requestedChannel = Channel(id: id, title: video.channelTitle, thumbnail: video.channelThumbnail)
            })
        }
        if let options = model.options {
            let automatic = UIAction(title: String(localized: "Automatic"), state: model.quality == nil ? .on : .off) { _ in model.select(quality: nil, audioTrack: model.audioTrack) }
            let list = options.playable().map { quality in
                UIAction(title: quality.name, state: model.quality == quality.id ? .on : .off) { _ in model.select(quality: quality.id, audioTrack: model.audioTrack) }
            }
            result.append(UIMenu(title: String(localized: "Quality"), image: UIImage(systemName: "sparkles.tv"), options: .singleSelection, children: [automatic] + list))
            if options.audioTracks.count > 1 {
                let tracks = options.audioTracks.map { track in
                    UIAction(title: Locale.current.localizedString(forIdentifier: track.id) ?? track.id, state: (model.audioTrack ?? options.audioTracks.first(where: \.default)?.id) == track.id ? .on : .off) { _ in model.select(quality: model.quality, audioTrack: track.id) }
                }
                result.append(UIMenu(title: String(localized: "Sound track"), image: UIImage(systemName: "waveform"), options: .singleSelection, children: tracks))
            }
        }
        return result
    }
}
