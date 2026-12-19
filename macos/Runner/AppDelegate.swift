import Cocoa
import FlutterMacOS

/// Bridges macOS Finder Services / CLI `--upload` requests into Flutter.
final class DesktopBridge {
  static let shared = DesktopBridge()
  private var pending: [String] = []
  private var channel: FlutterMethodChannel?

  func register(channel: FlutterMethodChannel) {
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "getPendingUploads" {
        result(self?.takePending() ?? [])
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func deliver(_ paths: [String]) {
    guard !paths.isEmpty else { return }
    if let channel = channel {
      channel.invokeMethod("uploadFiles", arguments: paths)
    } else {
      pending.append(contentsOf: paths)
    }
    DispatchQueue.main.async {
      NSApp.activate(ignoringOtherApps: true)
    }
  }

  private func takePending() -> [String] {
    let out = pending
    pending.removeAll()
    return out
  }

  func consumeCommandLineArgs() {
    let args = ProcessInfo.processInfo.arguments
    var paths: [String] = []
    var collecting = false
    for arg in args.dropFirst() {
      if arg == "--upload" {
        collecting = true
        continue
      }
      if arg.hasPrefix("--upload=") {
        paths.append(String(arg.dropFirst("--upload=".count)))
        continue
      }
      if arg.hasPrefix("--") {
        collecting = false
        continue
      }
      if collecting { paths.append(arg) }
    }
    deliver(paths)
  }
}

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    DesktopBridge.shared.consumeCommandLineArgs()
  }

  /// Finder → Services → "Upload to Flash Share".
  @objc(uploadToFlashShare:userData:error:)
  func uploadToFlashShare(
    _ pboard: NSPasteboard,
    userData: String,
    error: AutoreleasingUnsafeMutablePointer<NSString>
  ) {
    let options: [NSPasteboard.ReadingOptionKey: Any] = [
      .urlReadingFileURLsOnly: true,
    ]
    let urls = (pboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
    var paths: [String] = []
    for url in urls {
      _ = url.startAccessingSecurityScopedResource()
      paths.append(url.path)
    }
    if paths.isEmpty {
      error.pointee = "No files were selected." as NSString
      return
    }
    DesktopBridge.shared.deliver(paths)
    error.pointee = "" as NSString
  }
}
