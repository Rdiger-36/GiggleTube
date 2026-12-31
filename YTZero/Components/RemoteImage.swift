import SwiftUI

/// Loads pictures through the server and keeps the decoded ones in memory.
final class ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSString, UIImage>()
    private var running: [String: Task<UIImage?, Never>] = [:]
    /// Pictures that are kept on this device together with their video.
    private var kept: [String: URL] = [:]

    /// Limits the memory the pictures may take.
    private init() { cache.totalCostLimit = 120 << 20 }

    /// Notes where a picture lies on this device.
    func keep(_ source: String, at file: URL) { kept[source] = file }

    /// Returns a picture that is already decoded.
    func cached(_ source: String) -> UIImage? { cache.object(forKey: source as NSString) }

    /// Returns a picture, sharing one request between all views that want it.
    func image(_ source: String, api: APIClient, strict: Bool = false) async -> UIImage? {
        if let hit = cached(source) { return hit }
        if let task = running[source] { return await task.value }
        let file = kept[source]
        let task = Task { () -> UIImage? in
            if let file, let data = try? Data(contentsOf: file), let image = await UIImage(data: data)?.byPreparingForDisplay() { return image }
            for candidate in Self.candidates(source) {
                guard let request = api.imageRequest(candidate, strict: strict || candidate != source),
                      let (data, response) = try? await APIClient.session.data(for: request),
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      let image = await UIImage(data: data)?.byPreparingForDisplay() else { continue }
                return image
            }
            return nil
        }
        running[source] = task
        let image = await task.value
        running[source] = nil
        if let image { cache.setObject(image, forKey: source as NSString, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4)) }
        return image
    }

    /// Tries the sharp 16:9 still first. The feed names a small one with black bars.
    nonisolated static func candidates(_ source: String) -> [String] {
        guard source.contains("ytimg.com/vi/"), source.hasSuffix("/hqdefault.jpg") else { return [source] }
        return [source.replacingOccurrences(of: "/hqdefault.jpg", with: "/hq720.jpg"), source]
    }
}

/// Shows a remote picture that fills its frame.
struct RemoteImage: View {
    @Environment(Session.self) private var session
    let source: String
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                if let shown = image ?? ImageLoader.shared.cached(source) {
                    Image(uiImage: shown).resizable().scaledToFill().transition(.opacity)
                }
            }
            .clipped()
            .task(id: source) {
                image = ImageLoader.shared.cached(source)
                guard image == nil, let api = session.api else { return }
                let loaded = await ImageLoader.shared.image(source, api: api)
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = loaded } }
            }
            .accessibilityHidden(true)
    }
}

/// A round channel picture.
struct Avatar: View {
    let source: String?
    var size: Double = 36

    var body: some View {
        RemoteImage(source: source ?? "").frame(width: size, height: size).clipShape(.circle)
    }
}

/// The picture of a profile, or its first letter on the color the server chose, like on the web page.
struct ProfileAvatar: View {
    @Environment(Session.self) private var session
    let profile: Profile?
    let size: Double
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).renderingMode(.original).resizable().scaledToFill()
            } else if let profile {
                Circle().fill(profile.avatarColor.map { Color(hex: $0) } ?? .gray).overlay {
                    Text(profile.name.prefix(1).uppercased()).font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(.white)
                }
            } else {
                Image(systemName: "person.crop.circle").resizable()
            }
        }
        .frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
        .task(id: profile?.avatar) {
            guard let source = profile?.avatar, !source.isEmpty, let api = session.api else { image = nil; return }
            let loaded = await ImageLoader.shared.image(source, api: api)
            // The picture may have been changed or removed in the meantime.
            if !Task.isCancelled { image = loaded }
        }
    }
}
