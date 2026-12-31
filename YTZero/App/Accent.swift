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

/// Builds a menu again after a change of the accent color, because the system keeps drawing it in the old one.
struct AccentRefresh: ViewModifier {
    @AppStorage(DeviceSetting.accent) private var accent = ""
    @State private var shown = ""

    /// Ties the identity to the color. An open sheet receives a new color a moment later than the stored value changes.
    func body(content: Content) -> some View {
        content.id(shown).task(id: accent) {
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { shown = accent }
        }
    }
}

/// Lets the user pick the accent color.
struct AccentPicker: View {
    @Environment(Session.self) private var session
    @AppStorage(DeviceSetting.accent) private var stored = ""
    @AppStorage(DeviceSetting.redTimeline) private var hasRedTimeline = false

    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 12)], spacing: 12) {
                swatch("", name: Text("Standard"))
                ForEach(Accent.presets, id: \.self) { swatch($0, name: Text(verbatim: $0)) }
            }
            .padding(.vertical, 4)
            if session.settings["app_icon_color"] != nil {
                Button { stored = Accent.server } label: {
                    HStack {
                        Text("Like the icon of the server").foregroundStyle(Color.primary)
                        Spacer()
                        if stored == Accent.server { Image(systemName: "checkmark") }
                        Circle().fill(Accent.color(Accent.server, server: session.settings["app_icon_color"])).frame(width: 26, height: 26)
                    }
                }
            }
            ColorPicker("Own color", selection: Binding(get: { Accent.color(stored, server: session.settings["app_icon_color"]) }, set: { stored = Accent.hex($0) }), supportsOpacity: false)
            Picker("Timeline", selection: $hasRedTimeline) {
                Text("Accent color").tag(false)
                Text("Red").tag(true)
            }
            .modifier(AccentRefresh())
        } header: { DeviceHeader(title: "Accent color") } footer: { Text("Very dark colors are shown a little brighter, so they stay visible.") }
    }

    /// One color to tap.
    private func swatch(_ value: String, name: Text) -> some View {
        Button { stored = value } label: {
            Circle().fill(Accent.color(value, server: nil)).frame(width: 36, height: 36)
                .overlay { if stored == value { Image(systemName: "checkmark").font(.headline).foregroundStyle(.white).shadow(radius: 2) } }
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(stored == value ? .isSelected : [])
    }
}
