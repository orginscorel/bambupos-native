import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  // Pencere geri yükleme eski (küçük) boyutu getirmesin: açılışta ekranı kapla.
  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    for pencere in NSApplication.shared.windows where pencere is MainFlutterWindow {
      if let ekran = pencere.screen ?? NSScreen.main {
        pencere.setFrame(ekran.visibleFrame, display: true)
      }
    }
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
