import SwiftUI

/// Version, developer, license and thanks.
struct AboutView: View {
    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    AppIconPreview(icon: .named(UIApplication.shared.alternateIconName), size: 76).padding(.bottom, 6).accessibilityHidden(true)
                    Text(verbatim: "GiggleTube").font(.title2.bold())
                    Text("Version \(AppInfo.version)").font(.subheadline).foregroundStyle(.secondary)
                    Text(verbatim: AppInfo.copyright).font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            }
            .listRowBackground(Color.clear)
            Section("Developer") {
                Label { Text(verbatim: AppInfo.developer) } icon: { Image(systemName: "person") }
                link("Support the developer", "cup.and.saucer", AppInfo.support)
                link("Report a problem", "ladybug", AppInfo.issues)
            }
            Section {
                link("YT Zero", "server.rack", AppInfo.server, by: AppInfo.serverAuthor)
            } header: { Text("Special thanks") } footer: {
                Text("Without YT Zero there would be no GiggleTube. This server collects the videos, plays them and keeps your history.")
            }
            Section {
                NavigationLink { LicenseView() } label: { row("License", "doc.text", AppInfo.license) }
                link("Source code", "chevron.left.forwardslash.chevron.right", AppInfo.source)
            } header: { Text("License") } footer: { Text("The app contains no packages of others.") }
            Section {
                link("SponsorBlock", "forward.end", AppInfo.sponsorBlock, by: "Ajay Ramachandran")
                link("DeArrow", "textformat", AppInfo.deArrow, by: "Ajay Ramachandran")
                link("License of the data", "doc.text", AppInfo.dataLicense, by: "CC BY-NC-SA 4.0")
            } header: { Text("Data of others") } footer: {
                Text("GiggleTube is a private project and not affiliated with YT Zero or YouTube. YouTube is a trademark of Google LLC.")
            }
        }
        .navigationTitle("About GiggleTube").navigationBarTitleDisplayMode(.inline)
    }

    /// An entry that opens the browser.
    private func link(_ title: LocalizedStringKey, _ symbol: String, _ target: URL, by detail: String? = nil) -> some View {
        Link(destination: target) {
            HStack {
                row(title, symbol, detail)
                Spacer()
                Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
    }

    /// A title with a picture and a line below.
    private func row(_ title: LocalizedStringKey, _ symbol: String, _ detail: String?) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary) }
            }
        } icon: { Image(systemName: symbol).foregroundStyle(.tint) }
    }
}

/// The notice of the license and the way to its full text.
struct LicenseView: View {
    var body: some View {
        Form {
            Section { Text(verbatim: AppInfo.notice).font(.footnote).textSelection(.enabled) }
            Section {
                Link("Read the full license", destination: AppInfo.licenseText)
                Link("Source code", destination: AppInfo.source)
            }
        }
        .navigationTitle("License").navigationBarTitleDisplayMode(.inline)
    }
}
