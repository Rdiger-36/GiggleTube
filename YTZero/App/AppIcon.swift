import SwiftUI

/// An icon for the home screen. The pictures are made by `dev/icons.swift`, because the system only takes icons that came with the app.
struct AppIcon: Hashable {
    enum Shape: String, CaseIterable { case ring = "Ring", plain = "Plain" }

    /// The same colors as in `dev/icons.swift`.
    static let colors = ["f2293a", "ff8a1f", "ffc53d", "34c759", "2ec4b6", "3d8bff", "8e6bff", "ff5fa2", "0a5fff"]
    static let standard = AppIcon(shape: .ring, color: "f2293a")

    let shape: Shape
    let color: String

    /// The name in the asset catalog, nil for the icon the app comes with.
    var name: String? { self == Self.standard ? nil : "\(shape.rawValue)-\(color)" }

    /// Finds the icon behind a name of the system.
    static func named(_ name: String?) -> AppIcon {
        Shape.allCases.flatMap { shape in colors.map { AppIcon(shape: shape, color: $0) } }.first { $0.name == name } ?? standard
    }
}

/// Draws an icon small, as the catalog does not hand out its icons as pictures.
struct AppIconPreview: View {
    let icon: AppIcon
    let size: Double

    var body: some View {
        let color = Color(hex: icon.color)
        ZStack {
            if icon.shape == .ring {
                LinearGradient(colors: [Color(white: 0.14), Color(white: 0.03)], startPoint: .top, endPoint: .bottom)
                RoundedRectangle(cornerRadius: size * 0.26).stroke(color, lineWidth: size * 0.09).frame(width: size * 0.547, height: size * 0.664)
            } else { color }
            Image(systemName: "play.fill").font(.system(size: size * (icon.shape == .ring ? 0.27 : 0.46))).foregroundStyle(.white).offset(x: size * 0.02)
        }
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.225))
    }
}

/// Lets the user pick the icon on the home screen.
struct AppIconPicker: View {
    @State private var chosen = AppIcon.named(UIApplication.shared.alternateIconName)
    @State private var failure: String?

    var body: some View {
        Section {
            ForEach(AppIcon.Shape.allCases, id: \.self) { shape in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) { ForEach(AppIcon.colors, id: \.self) { button(AppIcon(shape: shape, color: $0)) } }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                }
                .listRowInsets(EdgeInsets())
            }
            if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
        } header: { DeviceHeader(title: "App icon") } footer: { Text("The lower row looks like the icon of the server.") }
    }

    /// One icon to tap.
    private func button(_ icon: AppIcon) -> some View {
        Button { choose(icon) } label: {
            AppIconPreview(icon: icon, size: 58).padding(4)
                .overlay { if icon == chosen { RoundedRectangle(cornerRadius: 17).stroke(.white, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: icon.name ?? "Standard")).accessibilityAddTraits(icon == chosen ? .isSelected : [])
    }

    /// Changes the icon. The system confirms it with a message of its own.
    private func choose(_ icon: AppIcon) {
        guard icon != chosen else { return }
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(icon.name)
                chosen = icon
                failure = nil
            } catch { failure = error.localizedDescription }
        }
    }
}
