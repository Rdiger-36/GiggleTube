import SwiftUI

/// The pages of the app.
enum TVPage: String, CaseIterable, Hashable {
    case home, search, subscriptions, library, settings

    var title: LocalizedStringKey {
        switch self {
        case .home: "Home"
        case .search: "Search"
        case .subscriptions: "Subscriptions"
        case .library: "Library"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .search: "magnifyingglass"
        case .subscriptions: "rectangle.stack.fill"
        case .library: "books.vertical.fill"
        case .settings: "gearshape.fill"
        }
    }
}

/// The slim bar on the left. It opens and names its pages while the focus is on it.
struct TVRail: View {
    let page: TVPage
    var focus: FocusState<TVPage?>.Binding
    /// Opens a page. The page that is already open is passed as well.
    let select: (TVPage) -> Void
    /// Hands the focus to the page.
    let leave: () -> Void
    @FocusState private var edge: VerticalEdge?

    var body: some View {
        let isOpen = focus.wrappedValue != nil || edge != nil
        VStack(alignment: .leading, spacing: 0) {
            stop(.top)
            entries(isOpen: isOpen)
            stop(.bottom)
        }
        .defaultFocus(focus, page)
        .onChange(of: edge) { _, new in
            guard let new else { return }
            focus.wrappedValue = new == .top ? TVPage.allCases.first : TVPage.allCases.last
        }
        // The open rail covers the first cards, and the system does not look for targets under it.
        .onMoveCommand { if $0 == .right { leave() } }
        // The open rail reaches over the page without taking room from it. A wider frame would hold the focus back.
        .padding(.leading, 24).frame(width: TVStyle.rail, alignment: .leading).frame(maxHeight: .infinity).focusSection()
        .background(alignment: .leading) {
            LinearGradient(colors: [.black.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 900).ignoresSafeArea().opacity(isOpen ? 1 : 0).allowsHitTesting(false)
        }
        .animation(.spring(duration: 0.3), value: isOpen)
    }

    /// Catches a swipe that goes past the first or last entry and sends the focus back. Without it the focus would drop onto a video of the page.
    private func stop(_ side: VerticalEdge) -> some View {
        Color.clear.frame(width: 80).frame(maxHeight: .infinity).focusable().focused($edge, equals: side).accessibilityHidden(true)
    }

    /// The entries on their plate.
    private func entries(isOpen: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(TVPage.allCases, id: \.self) { entry in
                Button { select(entry) } label: {
                    HStack(spacing: 22) {
                        Image(systemName: entry.symbol).font(.system(size: 30, weight: .semibold)).frame(width: 44)
                        if isOpen { Text(entry.title).font(.callout.weight(.semibold)).fixedSize() }
                    }
                    .padding(.horizontal, 18).frame(width: isOpen ? 330 : 80, height: 76, alignment: .leading)
                }
                .buttonStyle(TVRailStyle(isSelected: entry == page))
                .focused(focus, equals: entry)
                .accessibilityLabel(Text(entry.title)).accessibilityAddTraits(entry == page ? .isSelected : [])
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 52))
        .overlay { RoundedRectangle(cornerRadius: 52).strokeBorder(.white.opacity(0.12), lineWidth: 1) }
    }
}

/// An entry of the rail: white while in focus, accent color for the open page.
private struct TVRailStyle: ButtonStyle {
    let isSelected: Bool

    /// Hands over to a view, because only a view can read the focus.
    func makeBody(configuration: Configuration) -> some View { Entry(label: configuration.label, isSelected: isSelected) }

    private struct Entry<Label: View>: View {
        @Environment(\.isFocused) private var isFocused
        let label: Label
        let isSelected: Bool

        var body: some View {
            label.foregroundStyle(isFocused ? .black : isSelected ? .white : .white.opacity(0.6))
                .background(isFocused ? AnyShapeStyle(.white) : isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: .capsule)
        }
    }
}
