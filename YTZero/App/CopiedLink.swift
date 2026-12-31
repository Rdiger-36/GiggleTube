import SwiftUI
import UniformTypeIdentifiers

/// Offers to open a link that was copied in another app.
///
/// The system only says that there is some link. Its text stays hidden until the user taps the paste button, so nothing asks for permission.
struct CopiedLinkOffer: ViewModifier {
    /// Whether there is room for the offer.
    let isEnabled: Bool
    /// Opens the video and tells whether that worked.
    let open: (VideoLink) async -> Bool

    @Environment(\.scenePhase) private var phase
    @AppStorage(DeviceSetting.offersCopiedLinks) private var isWanted = true
    /// The state of the clipboard the user has already been asked about.
    @AppStorage("seenClipboard") private var seen = -1
    @State private var isShown = false
    @State private var message: LocalizedStringKey?
    /// Counts the changes of the offer, so that each gets its full time on the screen.
    @State private var round = 0

    /// Puts the offer above the content.
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) { if isShown, isEnabled { banner.transition(.move(edge: .top).combined(with: .opacity)) } }
            .onChange(of: phase, initial: true) {
                if phase == .active { Task { await look() } }
                // What was copied inside the app needs no offer.
                if phase == .background { seen = UIPasteboard.general.changeCount; isShown = false }
            }
            .task(id: round) {
                guard isShown, (try? await Task.sleep(for: .seconds(message == nil ? 10 : 3))) != nil else { return }
                hide()
            }
    }

    private var banner: some View {
        HStack(spacing: 10) {
            Image(systemName: "link").foregroundStyle(.secondary)
            Text(message ?? "Open copied link?").font(.subheadline.weight(.medium)).lineLimit(2)
            Spacer(minLength: 0)
            if message == nil {
                PasteButton(supportedContentTypes: [.url, .plainText]) { providers in Task { await use(providers) } }
                    .labelStyle(.titleAndIcon).buttonBorderShape(.capsule)
            }
            Button("Close", systemImage: "xmark", action: hide).labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 32, height: 40).contentShape(.rect)
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: 480).padding(.horizontal, 12)
        .accessibilityElement(children: .contain).accessibilityIdentifier("copiedLink")
    }

    /// Shows the offer when the clipboard holds a new link.
    private func look() async {
        let board = UIPasteboard.general
        let count = board.changeCount
        guard isWanted, count != seen else { return }
        seen = count
        guard let found = try? await board.detectedPatterns(for: [\.probableWebURL]), !found.isEmpty else { return }
        show(nil)
    }

    /// Opens what the user has pasted.
    private func use(_ providers: [NSItemProvider]) async {
        guard let link = await VideoLink.first(in: providers) else { return show("This is not a link to a YouTube video.") }
        hide()
        if !(await open(link)) { show("The video could not be opened.") }
    }

    /// Shows the offer, or a message in its place.
    private func show(_ text: LocalizedStringKey?) {
        withAnimation(.snappy) {
            message = text
            isShown = true
        }
        round += 1
    }

    /// Takes the offer away.
    private func hide() { withAnimation(.snappy) { isShown = false } }
}
