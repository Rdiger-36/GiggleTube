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
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        guard let link = await VideoLink.first(in: providers) else {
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
}
