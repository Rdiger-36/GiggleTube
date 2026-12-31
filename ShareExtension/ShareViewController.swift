import UIKit

/// Hands a shared video link to the app.
final class ShareViewController: UIViewController {
    /// Starts once the view is on screen, because only then the way to the application exists.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { await handOver() }
    }

    /// Opens the app, or explains why there is nothing to open.
    private func handOver() async {
        guard let link = await sharedLink() else {
            let alert = UIAlertController(title: String(localized: "No video found"), message: String(localized: "This is not a link to a YouTube video."), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { [weak self] _ in self?.finish() })
            return present(alert, animated: true)
        }
        // A share extension has no official call for this, the application at the end of the responder chain does it.
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                await application.open(link.appURL)
                break
            }
            responder = current.next
        }
        finish()
    }

    /// Closes the extension.
    private func finish() { extensionContext?.completeRequest(returningItems: nil) }

    /// Looks for a video link in everything that was shared.
    private func sharedLink() async -> VideoLink? {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        for provider in providers {
            if let url = await load(URL.self, from: provider), let link = VideoLink(url.absoluteString) { return link }
            if let text = await load(String.self, from: provider), let link = VideoLink.first(in: text) { return link }
        }
        return nil
    }

    /// Reads one shared object.
    private func load<Value: _ObjectiveCBridgeable & Sendable>(_ type: Value.Type, from provider: NSItemProvider) async -> Value? where Value._ObjectiveCType: NSItemProviderReading {
        guard provider.canLoadObject(ofClass: type) else { return nil }
        return await withCheckedContinuation { continuation in _ = provider.loadObject(ofClass: type) { value, _ in continuation.resume(returning: value) } }
    }
}
