import SwiftUI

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
