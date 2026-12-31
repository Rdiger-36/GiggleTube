import SwiftUI

/// A corner of the screen where the small player can rest.
enum Corner: String {
    case topLeading, topTrailing, bottomLeading, bottomTrailing

    var alignment: Alignment {
        switch self {
        case .topLeading: .topLeading
        case .topTrailing: .topTrailing
        case .bottomLeading: .bottomLeading
        case .bottomTrailing: .bottomTrailing
        }
    }

    var isLeading: Bool { self == .topLeading || self == .bottomLeading }
    var isTop: Bool { self == .topLeading || self == .topTrailing }

    /// Picks the corner whose quarter of the area contains a point.
    static func nearest(to point: CGPoint, in size: CGSize) -> Corner {
        let leading = point.x < size.width / 2
        return point.y < size.height / 2 ? (leading ? .topLeading : .topTrailing) : (leading ? .bottomLeading : .bottomTrailing)
    }
}

/// The small player that stays on screen while browsing. It moves into any corner and changes its size
/// with two fingers or by the grip at its inner corner. A quick swipe down closes it.
struct FloatingPlayer: View {
    @Environment(PlayerModel.self) private var player
    @AppStorage("miniCorner") private var corner = Corner.bottomTrailing
    @AppStorage("miniWidth") private var storedWidth = FloatingPlayer.standardWidth
    @State private var offset = CGSize.zero
    /// The width while two fingers or the grip change it.
    @State private var liveWidth: Double?

    /// The buttons follow once the picture has arrived.
    @State private var showsButtons = false

    static let minimum = 150.0
    static let radius = 14.0
    static let standardWidth = UIDevice.isPad ? 340.0 : 210.0
    /// Room for the title bar above and the tab bar below. An iPad has both at the top.
    static let margins = UIDevice.isPad ? EdgeInsets(top: 64, leading: 20, bottom: 16, trailing: 20) : EdgeInsets(top: 54, leading: 12, bottom: 64, trailing: 12)

    var body: some View {
        GeometryReader { box in
            let size = Self.size(width: Self.clamp(liveWidth ?? storedWidth, in: box.size), aspect: player.aspect)
            window(in: box.size)
                .frame(width: size.width, height: size.height)
                .offset(offset)
                .gesture(move(in: box.size, size: size))
                .simultaneousGesture(pinch(in: box.size))
                .padding(Self.margins)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
        }
        .ignoresSafeArea(.keyboard)
        .onAppear { withAnimation(.easeOut(duration: 0.2)) { showsButtons = true } }
    }

    /// The picture with its buttons.
    private func window(in area: CGSize) -> some View {
        ZStack {
            Color.black
            PlayerSurface(surface: player.surface, active: !player.isExpanded)
            PlayerStill()
            LinearGradient(colors: [.black.opacity(0.45), .clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false).opacity(showsButtons ? 1 : 0)
            if player.isBuffering { ProgressView().tint(.white) }
        }
        .contentShape(.rect)
        .onTapGesture { player.expand() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(player.video?.title ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { player.expand() }
        .accessibilityAction(named: "Close") { player.close() }
        .overlay(alignment: .bottom) {
            GeometryReader { box in
                Rectangle().fill(.tint).modifier(TimelineTint()).frame(width: player.duration > 0 ? box.size.width * min(1, player.time / player.duration) : 0)
            }
            .frame(height: 3).allowsHitTesting(false)
        }
        // The grip sits at the corner that points to the middle of the screen, so the buttons use the others.
        .overlay(alignment: corner.isLeading ? .topLeading : .topTrailing) { button("Close", "xmark") { player.close() }.opacity(showsButtons ? 1 : 0) }
        .overlay(alignment: corner.isLeading ? .bottomLeading : .bottomTrailing) {
            button(player.isPlaying ? "Pause" : "Play", player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }.opacity(showsButtons ? 1 : 0)
        }
        .overlay(alignment: gripAlignment) { grip(in: area).opacity(showsButtons ? 1 : 0) }
        .clipShape(.rect(cornerRadius: Self.radius))
        .overlay { RoundedRectangle(cornerRadius: Self.radius).strokeBorder(.white.opacity(showsButtons ? 0.18 : 0)) }
        .shadow(color: .black.opacity(showsButtons ? 0.5 : 0), radius: 14, y: 5)
        .foregroundStyle(.white)
        .accessibilityIdentifier("floatingPlayer")
    }

    private var gripAlignment: Alignment {
        switch corner {
        case .topLeading: .bottomTrailing
        case .topTrailing: .bottomLeading
        case .bottomLeading: .topTrailing
        case .bottomTrailing: .topLeading
        }
    }

    /// One small button.
    private func button(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .bold)).frame(width: 40, height: 40).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(title)
    }

    /// The handle that changes the size with one finger.
    private func grip(in area: CGSize) -> some View {
        Image(systemName: corner == .bottomTrailing || corner == .topLeading ? "arrow.up.left.and.arrow.down.right" : "arrow.up.right.and.arrow.down.left")
            .font(.system(size: 12, weight: .bold)).opacity(0.85).frame(width: 40, height: 40).contentShape(.rect)
            .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    let outward = corner.isLeading ? value.translation.width : -value.translation.width
                    liveWidth = Self.clamp(storedWidth + outward, in: area)
                }
                .onEnded { _ in commitWidth() })
            .accessibilityElement()
            .accessibilityLabel("Size")
            .accessibilityAdjustableAction { storedWidth = Self.clamp(storedWidth + ($0 == .increment ? 40 : -40), in: area) }
    }

    /// Follows the finger and lets go into the corner the movement points to.
    private func move(in area: CGSize, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { if liveWidth == nil { offset = $0.translation } }
            .onEnded { value in
                guard liveWidth == nil else { return }
                if Self.isThrownAway(translation: value.translation, velocity: value.velocity, from: corner) { return throwAway(in: area) }
                let start = CGPoint(x: corner.isLeading ? size.width / 2 : area.width - size.width / 2,
                                    y: corner.isTop ? size.height / 2 : area.height - size.height / 2)
                let end = CGPoint(x: start.x + value.predictedEndTranslation.width, y: start.y + value.predictedEndTranslation.height)
                withAnimation(.spring(duration: 0.35, bounce: 0.2)) {
                    corner = Corner.nearest(to: end, in: area)
                    offset = .zero
                }
            }
    }

    /// Whether a movement closes the player. At the top a swipe down leads to the lower corner instead.
    static func isThrownAway(translation: CGSize, velocity: CGSize, from corner: Corner) -> Bool {
        !corner.isTop && translation.height > 15 && velocity.height > 700 && velocity.height > abs(velocity.width) * 1.5
    }

    /// Lets the window fall off the screen and closes it there.
    private func throwAway(in area: CGSize) {
        let id = player.video?.id
        player.pause()
        withAnimation(.easeOut(duration: 0.22)) { offset.height = area.height } completion: {
            // Another video may have been opened during the fall.
            if player.video?.id == id, !player.isExpanded { player.close() } else { offset = .zero }
        }
    }

    /// Scales with two fingers.
    private func pinch(in area: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { liveWidth = Self.clamp(storedWidth * $0.magnification, in: area); offset = .zero }
            .onEnded { _ in commitWidth() }
    }

    /// Keeps the new size for the next start.
    private func commitWidth() {
        if let liveWidth { storedWidth = liveWidth }
        liveWidth = nil
    }

    /// Where the small player rests, which is also where the full one flies to.
    static func frame(in area: CGSize, width: Double, aspect: Double, corner: Corner) -> CGRect {
        let size = size(width: clamp(width, in: area), aspect: aspect)
        return CGRect(x: corner.isLeading ? margins.leading : area.width - margins.trailing - size.width,
                      y: corner.isTop ? margins.top : area.height - margins.bottom - size.height, width: size.width, height: size.height)
    }

    /// Limits the width to what is usable and fits the screen.
    static func clamp(_ width: Double, in area: CGSize) -> Double {
        min(max(width, minimum), max(minimum, min(area.width - 24, 560)))
    }

    /// Calculates the window for a picture format. Tall videos would otherwise cover the whole screen.
    static func size(width: Double, aspect: Double) -> CGSize {
        aspect >= 1 ? CGSize(width: width, height: width / aspect) : CGSize(width: max(110, width * aspect), height: max(110, width * aspect) / aspect)
    }
}
