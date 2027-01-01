import SwiftUI

/// Loads comments in steps. The server cannot continue where it stopped, so every step asks for a longer list.
@Observable
final class CommentLoader {
    private(set) var comments: [Comment] = []
    private(set) var isLoading = false
    private(set) var hasMore = false
    private(set) var failure: String?
    /// Tells whether an answer arrived, even an empty one.
    private(set) var isLoaded = false
    @ObservationIgnored private var videoId = ""
    /// The length of the longest list so far.
    @ObservationIgnored private var limit = 0
    private static let firstStep = 20, maximum = 1000

    /// Starts with a video unless it is loaded already. The short list and the full one are requested together,
    /// so the first comments come early without making the rest any later.
    func start(_ id: String, limit full: Int, api: APIClient?) async {
        guard let api, id != videoId || (!isLoaded && !isLoading) else { return }
        videoId = id
        comments = []
        limit = 0
        isLoaded = false
        failure = nil
        isLoading = true
        async let short: Void = step(Self.firstStep, id: id, api: api)
        async let long: Void = step(max(full, Self.firstStep * 2), id: id, api: api)
        _ = await (short, long)
        if id == videoId { isLoading = false }
    }

    /// Doubles the list when the user gets to its end.
    func loadMore(api: APIClient?) async {
        guard let api, hasMore, !isLoading else { return }
        isLoading = true
        await step(min(Self.maximum, limit * 2), id: videoId, api: api)
        isLoading = false
    }

    /// Fetches one list and adds what is new.
    private func step(_ size: Int, id: String, api: APIClient) async {
        do {
            let page = try await api.comments(id, limit: size)
            guard id == videoId, size > limit else { return }
            comments = Self.merge(comments, page.comments)
            limit = size
            hasMore = (page.hasMore ?? false) && size < Self.maximum
            isLoaded = true
            failure = nil
        } catch {
            // A failed step does not matter as long as another one brought something.
            if id == videoId, !isLoaded || size > limit { failure = Self.explain(error) }
        }
    }

    /// Sorts comments under the one that starts their thread. Answers to answers name another answer as parent.
    nonisolated static func threads(_ comments: [Comment]) -> [String: [Comment]] {
        let parents = Dictionary(comments.map { ($0.id, $0.parent ?? "root") }, uniquingKeysWith: { first, _ in first })
        return Dictionary(grouping: comments) { comment in
            var top = comment.parent ?? "root"
            // Bounded, in case the data ever contains a circle.
            for _ in 0..<20 { if let next = parents[top], next != "root" { top = next } else { break } }
            return top
        }
    }

    /// Words an error for this place, because the same codes mean something else for the player.
    private static func explain(_ error: any Error) -> String {
        switch (error as? APIError)?.status {
        case 409: String(localized: "Comments are switched off for this video.")
        case 429: String(localized: "YouTube is blocking too many requests right now. Try again later.")
        case 502, 503, 504: String(localized: "YouTube did not deliver the comments.")
        default: error.localizedDescription
        }
    }

    /// Adds new comments behind the known ones, so nothing jumps while reading.
    nonisolated static func merge(_ old: [Comment], _ new: [Comment]) -> [Comment] {
        let fresh = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Set(old.map(\.id))
        return old.map { fresh[$0.id] ?? $0 } + new.filter { !known.contains($0.id) }
    }
}

/// Top comments with their replies.
struct CommentsSheet: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    let videoId: String
    let loader: CommentLoader
    @State private var open: Set<String> = []

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if loader.isLoaded { list }
                    else if let failure = loader.failure, !loader.isLoading {
                        ContentUnavailableView {
                            Label("Comments are not available", systemImage: "text.bubble")
                        } description: { Text(failure) } actions: { Button("Try again") { Task { await start() } } }
                    } else { placeholder }
                }
                .padding()
            }
            .navigationTitle("Comments").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        // Not bound to the sheet, so closing it early does not throw the answer away.
        .onAppear { Task { await start() } }
    }

    @ViewBuilder private var list: some View {
        let replies = CommentLoader.threads(loader.comments)
        ForEach(replies["root"] ?? []) { comment in
            row(comment)
            if let answers = replies[comment.id] {
                Button("\(answers.count) replies", systemImage: open.contains(comment.id) ? "chevron.up" : "chevron.down") {
                    withAnimation { _ = open.remove(comment.id) ?? { open.insert(comment.id); return nil }() }
                }
                .font(.footnote.weight(.semibold)).padding(.leading, 44)
                if open.contains(comment.id) { ForEach(answers) { row($0, size: 24).padding(.leading, 44) } }
            }
        }
        if loader.comments.isEmpty, !loader.isLoading { ContentUnavailableView("No comments", systemImage: "text.bubble") }
        if loader.isLoading {
            HStack(spacing: 10) { ProgressView(); Text("Loading more comments").font(.footnote).foregroundStyle(.secondary) }.frame(maxWidth: .infinity).padding(8)
        } else if loader.hasMore {
            // Appears at the end of the list and loads by itself, the button stays for a failed try.
            Button("Load more comments") { Task { await loader.loadMore(api: session.api) } }
                .frame(maxWidth: .infinity).padding(8)
                .onAppear { if loader.failure == nil { Task { await loader.loadMore(api: session.api) } } }
        }
    }

    /// Grey rows that show where the comments will be.
    private var placeholder: some View {
        ForEach(0..<6, id: \.self) { index in
            HStack(alignment: .top, spacing: 12) {
                Circle().fill(.fill.tertiary).frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 7) {
                    Capsule().fill(.fill.tertiary).frame(width: 110, height: 10)
                    Capsule().fill(.fill.tertiary).frame(height: 12)
                    Capsule().fill(.fill.tertiary).frame(width: index.isMultiple(of: 2) ? 210 : 150, height: 12)
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Loading comments")
    }

    /// Loads the comments of the video.
    private func start() async { await loader.start(videoId, limit: session.preferences.commentLimit, api: session.api) }

    /// One comment.
    private func row(_ comment: Comment, size: Double = 32) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Avatar(source: comment.authorThumbnail, size: size)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if comment.isPinned == true { Image(systemName: "pin.fill").imageScale(.small) }
                    Text(comment.author).fontWeight(.medium).foregroundStyle(comment.authorIsUploader == true ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    if let time = comment.timestamp { Text(Date(timeIntervalSince1970: time).formatted(.relative(presentation: .named))) }
                }
                .font(.caption).foregroundStyle(.secondary)
                Text(comment.text).font(.subheadline).textSelection(.enabled)
                if let likes = comment.likeCount, likes > 0 {
                    Label(Format.count(likes), systemImage: "hand.thumbsup").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
