import SwiftUI

/// The color of buttons, progress and selections. Stored is nothing for the standard, "server" or a color like "#rrggbb".
enum Accent {
    static let server = "server"
    /// The red of the app icon. `Color.accentColor` would follow the choice of the user.
    static let standard = Color(hex: "#f2293a")
    static let presets = ["#ff8a1f", "#ffc53d", "#34c759", "#2ec4b6", "#3d8bff", "#8e6bff", "#ff5fa2"]

    /// Reads a stored choice.
    static func color(_ stored: String, server color: String?) -> Color {
        switch stored {
        case "": standard
        case server: color.map { readable(Color(hex: $0)) } ?? standard
        default: readable(Color(hex: stored))
        }
    }

    /// Lifts colors that would vanish on the black background.
    static func readable(_ color: Color) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        guard UIColor(color).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil), brightness < 0.6 else { return color }
        return Color(hue: hue, saturation: saturation, brightness: 0.6)
    }

    /// Writes a color in the stored form.
    static func hex(_ color: Color) -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        let parts = [red, green, blue].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", parts[0], parts[1], parts[2])
    }

    /// Passes the color on to everything that is drawn by UIKit.
    static func applyToWindows(_ color: Color) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { scene.windows.forEach { $0.tintColor = UIColor(color) } }
    }
}

/// Colors a timeline red or leaves it in the accent color, as the user wants it.
struct TimelineTint: ViewModifier {
    @AppStorage(DeviceSetting.redTimeline) private var isRed = false

    /// Sets the color for shapes that are filled with the tint.
    func body(content: Content) -> some View {
        if isRed { content.tint(Accent.standard) } else { content }
    }
}
