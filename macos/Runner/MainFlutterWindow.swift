import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    // Patron telefon düzeninde tasarlandı: Mac'te dikey, telefon/tablet genişliğinde pencere.
    var windowFrame = self.frame
    windowFrame.size = NSSize(width: 520, height: 880)
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.minSize = NSSize(width: 380, height: 600)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    BbSimge.bagla(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// ÖZEL GÜN SİMGESİ (2026-12-25, POS'tan uyarlandı) — lib/core/uygulama_simgesi.dart.
/// macOS'ta Dock simgesi çalışma anında değişir (uygulama açıkken); nil = paket simgesi.
/// Görseller Assets.xcassets/Simge-<tema>.imageset.
final class BbSimge {
  static var mevcut = "varsayilan"

  static func bagla(_ messenger: FlutterBinaryMessenger) {
    let kanal = FlutterMethodChannel(name: "bambumpos/simge", binaryMessenger: messenger)
    kanal.setMethodCallHandler { cagri, sonuc in
      switch cagri.method {
      case "mevcut":
        sonuc(mevcut)
      case "uygula":
        let tema = (cagri.arguments as? String) ?? "varsayilan"
        let resim = tema == "varsayilan" ? nil : NSImage(named: "Simge-\(tema)")
        if tema != "varsayilan" && resim == nil { sonuc(false); return }
        NSApplication.shared.applicationIconImage = resim
        mevcut = tema
        sonuc(true)
      default:
        sonuc(FlutterMethodNotImplemented)
      }
    }
  }
}
