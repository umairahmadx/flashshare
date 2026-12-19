import receive_sharing_intent

/// Receives files from the iOS share sheet and immediately hands them to the
/// host app (auto-redirect, same behaviour as Android's share intent flow).
class ShareViewController: RSIShareViewController {
  override func shouldAutoRedirect() -> Bool {
    return true
  }
}
