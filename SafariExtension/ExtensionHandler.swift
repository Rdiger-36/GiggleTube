import SafariServices

/// Safari needs a native part in every web extension. This one has nothing to answer.
final class ExtensionHandler: NSObject, NSExtensionRequestHandling {
    /// Ends every request right away.
    nonisolated func beginRequest(with context: NSExtensionContext) { context.completeRequest(returningItems: nil) }
}
