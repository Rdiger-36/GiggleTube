import SwiftUI

/// Lays out cards in one column on a phone and in several on an iPad.
struct CardGrid<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 18, alignment: .top)], spacing: 24) { content }.padding(.horizontal, 14)
    }
}

/// Compact rows, side by side where the screen is wide enough.
struct RowGrid<Content: View>: View {
    var spacing: Double = 16
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 28, alignment: .top)], alignment: .leading, spacing: spacing) { content }
    }
}

extension UIDevice {
    /// Whether the app runs on an iPad.
    static var isPad: Bool { current.userInterfaceIdiom == .pad }
}
