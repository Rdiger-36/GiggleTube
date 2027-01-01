import CoreImage.CIFilterBuiltins
import SwiftUI

/// Asks for the server and shows a code that is confirmed on another device.
struct TVConnectView: View {
    @Environment(Session.self) private var session
    @AppStorage("lastAddress") private var address = ""
    @State private var pairing: Pairing?
    @State private var failure: String?
    @State private var working: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 40) {
            HStack(spacing: 36) {
                Image(systemName: "play.fill").font(.system(size: 44)).padding(.leading, 6).frame(width: 104, height: 126)
                    .overlay { RoundedRectangle(cornerRadius: 52).strokeBorder(.tint, lineWidth: 16) }.accessibilityHidden(true)
                Text(verbatim: "GiggleTube").font(.system(size: 84, weight: .heavy))
            }
            if let pairing { waiting(pairing) } else { form }
            if let failure { Text(failure).foregroundStyle(.red).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: 1100).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var form: some View {
        VStack(spacing: 30) {
            Text("Connect the app with your own server.").foregroundStyle(.secondary)
            TVField(title: "Server address", hint: Text(verbatim: "yt.example.com"), text: $address)
                .textContentType(.URL).keyboardType(.URL).autocorrectionDisabled().onSubmit(connect)
                .accessibilityIdentifier("serverAddress")
            Button(action: connect) { if working == nil { Text("Connect") } else { ProgressView() } }.buttonStyle(TVPillStyle(isSelected: true)).disabled(address.isEmpty || working != nil)
        }
    }

    /// Shows the code and its address as a picture for the camera of a phone.
    private func waiting(_ pairing: Pairing) -> some View {
        HStack(spacing: 80) {
            if let image = Self.code(pairing.verificationUriComplete) {
                Image(uiImage: image).interpolation(.none).resizable().frame(width: 360, height: 360).padding(24).background(.white, in: .rect(cornerRadius: 24))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 30) {
                Text("Scan the picture with your phone and confirm this code.").font(.headline)
                Text(pairing.userCode).font(.system(size: 80, weight: .bold, design: .monospaced)).accessibilityIdentifier("pairingCode")
                Button("Cancel", role: .cancel) { cancel() }.buttonStyle(TVPillStyle())
            }
        }
    }

    /// Draws an address as a QR code.
    private static func code(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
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
                let deadline = Date.now.addingTimeInterval(pairing.expiresIn)
                while Date.now < deadline {
                    try await Task.sleep(for: .seconds(max(1, pairing.interval)))
                    let token: String?
                    do { token = try await api.pollPairing(pairing) } catch is URLError { continue }
                    if let token { return session.connect(url: url, token: token) }
                }
                throw APIError(status: 400, message: String(localized: "The pairing code has expired."))
            } catch {
                pairing = nil
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }

    /// Stops waiting.
    private func cancel() {
        working?.cancel()
        pairing = nil
    }
}
