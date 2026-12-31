import Foundation
import Network
import VideoToolbox

/// The pictures and sound tracks the server can stream for one video.
nonisolated struct StreamOptions: Decodable, Sendable {
    struct Quality: Identifiable, Hashable, Decodable, Sendable {
        var id: String
        var resolution: Int
        var fps: Int
        var codec: String

        var name: String { fps > 30 ? "\(resolution)p\(fps)" : "\(resolution)p" }
    }
    struct AudioTrack: Identifiable, Hashable, Decodable, Sendable {
        var id: String
        var original: Bool
        var `default`: Bool
    }
    var qualities: [Quality]
    var audioTracks: [AudioTrack]
    var defaultQuality: String

    /// Keeps one entry for each resolution. H.264 plays everywhere, AV1 only where the chip decodes it.
    func playable(av1: Bool = Self.decodesAV1) -> [Quality] {
        var result: [Quality] = []
        for quality in qualities where quality.codec == "avc1" || av1 {
            if let index = result.firstIndex(where: { $0.resolution == quality.resolution }) {
                if quality.codec == "avc1" { result[index] = quality }
            } else { result.append(quality) }
        }
        return result.sorted { $0.resolution > $1.resolution }
    }

    /// Picks the best entry that is not above the wanted resolution, or the smallest one.
    func best(upTo resolution: Int, av1: Bool = Self.decodesAV1) -> Quality? {
        let list = playable(av1: av1)
        return list.first { $0.resolution <= resolution } ?? list.last
    }

    static let decodesAV1 = VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)
}

/// The resolution to start with. It depends on the network the phone uses.
nonisolated enum QualityPreference {
    static let wifi = "qualityWifi"
    static let mobile = "qualityMobile"
    static let resolutions = [2160, 1440, 1080, 720, 480, 360]

    /// Watches the network for the whole life of the app.
    private static let monitor: NWPathMonitor = {
        let monitor = NWPathMonitor()
        monitor.start(queue: DispatchQueue(label: "network"))
        return monitor
    }()

    /// Starts watching, so the first video already knows the network.
    static func prepare() { _ = monitor }

    /// Returns the wanted resolution, or nil when the server should decide.
    static func resolution(_ preferences: Preferences) -> Int? {
        let path = monitor.currentPath
        let isMobile = path.usesInterfaceType(.cellular) || path.isConstrained
        let value = UserDefaults.standard.string(forKey: isMobile ? mobile : wifi) ?? "profile"
        return value == "profile" ? profile(preferences.values["player_quality"]) : Int(value)
    }

    /// Reads the names of the web player, for example "hd1080".
    static func profile(_ name: String?) -> Int? {
        switch name {
        case "hd2160", "highres": 2160
        case "hd1440": 1440
        case "hd1080": 1080
        case "hd720": 720
        case "large": 480
        case "medium": 360
        case "small": 240
        default: nil
        }
    }
}
