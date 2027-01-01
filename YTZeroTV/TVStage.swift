import SwiftUI

/// Sizes and shapes that give the app its own look.
enum TVStyle {
    /// Width the closed rail takes.
    static let rail: Double = 100
    /// Space between the rail and a page. The ring around the first card needs it, because a page cuts off at its edge.
    static let gap: Double = 50
    static let trailing: Double = 70
    static let headline: Double = 400
    static let radius: Double = 24
}

/// What the stage shows: a video, or a channel or page by its name.
struct TVStageItem: Equatable {
    var id: String
    var title = ""
    var detail = ""
    var image: String?
    var video: Video?

    /// Shows a video.
    init(_ video: Video) { id = video.id; self.video = video }

    /// Shows a channel with its large picture.
    init(_ channel: Channel) {
        id = channel.id
        title = channel.title
        detail = channel.subscribers.flatMap { $0.isEmpty ? nil : String(localized: "\($0) subscribers") } ?? ""
        image = channel.thumbnail
    }

    /// Shows only a name.
    init(title: String) { id = title; self.title = title }
}

/// Follows the focus of one page. The stage waits a moment, so it stays calm while someone scrolls.
@Observable
final class TVStageModel {
    private(set) var item: TVStageItem?
    /// The card that should take the focus.
    private(set) var wanted: UUID?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var cards: [(token: UUID, id: String)] = []
    @ObservationIgnored private var last: UUID?
    @ObservationIgnored private var isEntering = false

    /// Notes a card that is on the page, or forgets it.
    func register(_ token: UUID, _ id: String, isPresent: Bool) {
        cards.removeAll { $0.token == token }
        guard isPresent else { return }
        cards.append((token, id))
        if isEntering { enter() }
    }

    /// Moves the focus to the card it was on before, or to the one on the stage. An empty page does it once it has cards.
    func enter() {
        let target = cards.first { $0.token == last } ?? cards.first { $0.id == item?.id }
        isEntering = target == nil
        wanted = target?.token
    }

    /// Notes that a card has the focus.
    func arrive(_ token: UUID) {
        last = token
        wanted = nil
        isEntering = false
    }

    /// Fills an empty stage.
    func propose(_ new: TVStageItem?) { if item == nil { item = new } }

    /// Shows what the focus rests on.
    func show(_ new: TVStageItem) {
        waiting?.cancel()
        guard new != item else { return }
        waiting = Task {
            try? await Task.sleep(for: .milliseconds(180))
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.35)) { item = new } }
        }
    }
}

extension EnvironmentValues {
    /// Grows whenever the focus should move from the rail to the page.
    @Entry var railExits = 0
}

/// Shows on the stage what a card stands for while it has the focus, and takes the focus when the page asks for it.
struct TVStaged: ViewModifier {
    @Environment(TVStageModel.self) private var stage: TVStageModel?
    @State private var token = UUID()
    let item: TVStageItem
    var focus: FocusState<Bool>.Binding

    /// Connects a card with the stage of its page.
    func body(content: Content) -> some View {
        content
            .onAppear { stage?.register(token, item.id, isPresent: true) }
            .onDisappear { stage?.register(token, item.id, isPresent: false) }
            .onChange(of: stage?.wanted) { _, wanted in if wanted == token { focus.wrappedValue = true } }
            // Coming back from the player changes the time that is left.
            .onChange(of: item) { _, new in if focus.wrappedValue { stage?.show(new) } }
            .onChange(of: focus.wrappedValue) { _, focused in
                guard focused else { return }
                stage?.arrive(token)
                stage?.show(item)
            }
    }
}

/// A page whose upper part belongs to whatever is in focus.
struct TVStagePage<Content: View>: View {
    @Environment(\.railExits) private var railExits
    let stage: TVStageModel
    @ViewBuilder var content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            TVBackdrop(item: stage.item)
            VStack(alignment: .leading, spacing: 0) {
                TVHeadline(item: stage.item).frame(maxWidth: 980, alignment: .leading).frame(height: TVStyle.headline, alignment: .bottomLeading).padding(.bottom, 14)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 44) { content }.padding(.top, 34).padding(.bottom, 80)
                }
                .scrollClipDisabled()
                // Rows fade out below the headline instead of running through it.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 30)
                        Color.black
                    }
                    .padding(.horizontal, -400).padding(.bottom, -200)
                }
            }
            .padding(.leading, TVStyle.gap).ignoresSafeArea(edges: .horizontal)
        }
        .environment(stage)
        .onChange(of: railExits, initial: true) { if railExits > 0 { stage.enter() } }
        // The first proposal decides which card is the first one.
        .onChange(of: stage.item?.id) { old, _ in if old == nil, railExits > 0 { stage.enter() } }
    }
}

/// Lets a row run to both edges of the page while its first entry stays in line.
struct TVRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal) { content }
            .contentMargins(.leading, TVStyle.gap, for: .scrollContent).contentMargins(.trailing, TVStyle.trailing, for: .scrollContent)
            .padding(.leading, -TVStyle.gap)
            .scrollClipDisabled().focusSection()
    }
}

/// The picture behind the headline. It melts into black towards the text and the rows.
struct TVBackdrop: View {
    @Environment(Branding.self) private var branding
    let item: TVStageItem?

    var body: some View {
        GeometryReader { box in
            Color.black
            if let item, let source = item.video.map({ branding.entry($0.id).thumbnail ?? $0.thumbnail }) ?? item.image, !source.isEmpty {
                RemoteImage(source: source)
                    // The picture of a channel is small and square, so it only gives its colors.
                    .blur(radius: item.video == nil ? 60 : 0)
                    .frame(width: box.size.width * 0.72, height: box.size.width * 0.72 * 9 / 16)
                    .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.12), location: 0.18), .init(color: .black.opacity(0.5), location: 0.4), .init(color: .black, location: 0.7)], startPoint: .leading, endPoint: .trailing) }
                    .mask { LinearGradient(stops: [.init(color: .black, location: 0.35), .init(color: .black.opacity(0.12), location: 0.85), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .id(item.id).transition(.opacity)
            }
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }
}

/// Title and facts about what is in focus.
struct TVHeadline: View {
    let item: TVStageItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let video = item?.video {
                HStack(spacing: 16) {
                    if let picture = video.channelThumbnail { Avatar(source: picture, size: 44) }
                    Text(video.channelTitle).font(.headline)
                    if video.isLive { Text("LIVE").font(.caption2.bold()).padding(.horizontal, 12).padding(.vertical, 4).background(.red, in: .capsule) }
                }
                VideoTitle(video: video).font(.system(size: 54, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.8)
                HStack(spacing: 20) {
                    if let left = Self.left(video) {
                        TVProgress(share: video.progress ?? 0)
                        Text("\(left) left")
                    }
                    Text(Format.subtitle(video, channel: false))
                }
                .font(.callout).foregroundStyle(.secondary)
            } else if let item {
                Text(item.title).font(.system(size: 72, weight: .heavy)).lineLimit(2)
                if !item.detail.isEmpty { Text(item.detail).font(.callout).foregroundStyle(.secondary) }
            }
        }
        .shadow(color: .black.opacity(0.7), radius: 12)
        .id(item?.id).transition(.opacity)
    }

    /// The time that is left of a started video.
    private static func left(_ video: Video) -> String? {
        guard !video.watched, video.progress != nil, let position = video.watchPosition, let duration = video.watchDuration, duration > position else { return nil }
        return Format.clock(duration - position)
    }
}

/// A short bar with the watched share.
private struct TVProgress: View {
    let share: Double

    var body: some View {
        Capsule().fill(.white.opacity(0.25)).frame(width: 180, height: 8)
            .overlay(alignment: .leading) { Capsule().fill(.tint).modifier(TimelineTint()).frame(width: 180 * share) }
    }
}

/// Draws a ring in the accent color around whatever is in focus. The ring is the zero of the name.
struct TVRingStyle<Ring: InsettableShape>: ButtonStyle {
    let shape: Ring
    var scale = 1.06

    /// Hands over to a view, because only a view can read the focus.
    func makeBody(configuration: Configuration) -> some View { TVRing(label: configuration.label, isPressed: configuration.isPressed, shape: shape, scale: scale) }
}

private struct TVRing<Label: View, Ring: InsettableShape>: View {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let label: Label
    let isPressed: Bool
    let shape: Ring
    let scale: Double

    var body: some View {
        label.clipShape(shape)
            .overlay { shape.strokeBorder(.tint, lineWidth: 6).padding(-12).opacity(isFocused ? 1 : 0) }
            .shadow(color: .black.opacity(isFocused ? 0.6 : 0), radius: 24, y: 14)
            .scaleEffect(isPressed ? 0.97 : isFocused && !reduceMotion ? scale : 1)
            .animation(.spring(duration: 0.28, bounce: 0.25), value: isFocused).animation(.easeOut(duration: 0.12), value: isPressed)
    }
}

/// A pill to press or to choose, filled while in focus.
struct TVPillStyle: ButtonStyle {
    var isSelected = false

    /// Hands over to a view, because only a view can read the focus.
    func makeBody(configuration: Configuration) -> some View { TVPill(label: configuration.label, isSelected: isSelected) }
}

private struct TVPill<Label: View>: View {
    @Environment(\.isFocused) private var isFocused
    let label: Label
    let isSelected: Bool

    var body: some View {
        label.font(.callout.weight(.semibold)).padding(.horizontal, 30).frame(minWidth: 72, minHeight: 60)
            .foregroundStyle(isFocused ? .black : .white)
            .background(isFocused ? AnyShapeStyle(.white) : isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.12)), in: .capsule)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// A text field that stays visible on black. The field of the system has no plate of its own until it has the focus, and its hint is too pale on white.
struct TVField: View {
    @FocusState private var isFocused: Bool
    let title: LocalizedStringKey
    let hint: Text
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text, prompt: hint.foregroundStyle(isFocused ? Color.black.opacity(0.6) : Color.white.opacity(0.7)))
            .focused($isFocused)
            .background(Color(white: 0.2), in: .capsule)
            .overlay { Capsule().strokeBorder(.white.opacity(isFocused ? 0 : 0.45), lineWidth: 2) }
    }
}
