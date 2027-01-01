import SwiftUI

/// Version, license and thanks. A television has no browser, so a picture for the phone leads to the source code.
struct TVAboutView: View {
    var body: some View {
        HStack(alignment: .center, spacing: 90) {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: "GiggleTube").font(.system(size: 76, weight: .heavy))
                    Text("Version \(AppInfo.version)").foregroundStyle(.secondary)
                    Text(verbatim: AppInfo.copyright).foregroundStyle(.secondary)
                }
                part("Special thanks", Text("Without YT Zero there would be no GiggleTube. This server collects the videos, plays them and keeps your history."), by: "YT Zero, \(AppInfo.serverAuthor)")
                part("License", Text("This is free software without any warranty. You may share and change it under the terms of this license."), by: AppInfo.license)
                part("Data of others", Text("GiggleTube is a private project and not affiliated with YT Zero or YouTube. YouTube is a trademark of Google LLC."), by: "SponsorBlock, DeArrow: Ajay Ramachandran, CC BY-NC-SA 4.0")
            }
            .frame(maxWidth: 1000, alignment: .leading)
            VStack(spacing: 20) {
                if let image = AppInfo.code(AppInfo.source.absoluteString) {
                    Image(uiImage: image).interpolation(.none).resizable().frame(width: 300, height: 300).padding(24).background(.white, in: .rect(cornerRadius: 24)).accessibilityHidden(true)
                }
                Text("Source code and help").font(.headline)
                Text(verbatim: "github.com/Rdiger-36/GiggleTube").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Takes the focus, so the way back with the remote starts on this page.
        .focusable()
    }

    /// A heading, who it is about, and a text.
    private func part(_ title: LocalizedStringKey, _ text: Text, by name: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(verbatim: name).font(.callout)
            text.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
