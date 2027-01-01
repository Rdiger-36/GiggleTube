import SafariServices
import SwiftUI

/// Asks for the server and pairs the app with a profile.
struct ConnectView: View {
    @Environment(Session.self) private var session
    @AppStorage("lastAddress") private var address = ""
    @State private var pairing: Pairing?
    @State private var page: BrowserPage?
    @State private var failure: String?
    @State private var working: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "play.circle.fill").font(.system(size: 76)).foregroundStyle(.tint)
            VStack(spacing: 8) {
                Text(verbatim: "GiggleTube").font(.largeTitle.bold())
                Text("Connect the app with your own server.").foregroundStyle(.secondary)
            }
            if let pairing { waiting(pairing) } else { form }
            if let failure { Text(failure).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center) }
            Spacer()
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: 460)
        .sheet(item: $page) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    private var form: some View {
        VStack(spacing: 14) {
            TextField("Server address", text: $address, prompt: Text(verbatim: "yt.example.com"))
                .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.go).onSubmit(connect)
                .padding(14).background(.fill.tertiary, in: .rect(cornerRadius: 14))
                .accessibilityIdentifier("serverAddress")
            Button(action: connect) {
                Group { if working == nil { Text("Connect") } else { ProgressView() } }.frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .disabled(address.isEmpty || working != nil)
        }
    }

    /// Shows the code while the user confirms it in the browser.
    private func waiting(_ pairing: Pairing) -> some View {
        VStack(spacing: 14) {
            Text("Confirm this code on your server").font(.headline)
            Text(pairing.userCode).font(.system(.largeTitle, design: .monospaced).bold()).textSelection(.enabled)
                .accessibilityIdentifier("pairingCode")
            Button { openBrowser(pairing) } label: { Text("Open confirmation page").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.glassProminent)
            Button("Cancel", role: .cancel) { cancel() }
        }
    }

    /// Checks the server, starts pairing and waits for the confirmation.
    private func connect() {
        guard working == nil else { return }
        failure = nil
        guard let url = InstanceURL.normalize(address) else {
            failure = String(localized: "This address is not valid.")
            return
        }
        working = Task {
            defer { working = nil }
            let api = APIClient(base: url, token: nil)
            do {
                try await api.checkHealth()
                let pairing = try await api.beginPairing(deviceName: UIDevice.current.name)
                self.pairing = pairing
                openBrowser(pairing)
                let deadline = Date.now.addingTimeInterval(pairing.expiresIn)
                while Date.now < deadline {
                    try await Task.sleep(for: .seconds(max(1, pairing.interval)))
                    // Coming back from the browser can break one request. The next one decides.
                    let token: String?
                    do { token = try await api.pollPairing(pairing) } catch is URLError { continue }
                    if let token {
                        page = nil
                        session.connect(url: url, token: token)
                        return
                    }
                }
                throw APIError(status: 400, message: String(localized: "The pairing code has expired."))
            } catch {
                pairing = nil
                page = nil
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }

    /// Opens the confirmation page inside the app, where the user signs in with the usual login of the server.
    private func openBrowser(_ pairing: Pairing) {
        guard let url = URL(string: pairing.verificationUriComplete), ["http", "https"].contains(url.scheme) else { return }
        page = BrowserPage(url: url)
    }

    /// Stops waiting.
    private func cancel() {
        working?.cancel()
        pairing = nil
    }
}

struct BrowserPage: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The system browser as a sheet.
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    /// Creates the browser.
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }

    /// Nothing to update.
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
