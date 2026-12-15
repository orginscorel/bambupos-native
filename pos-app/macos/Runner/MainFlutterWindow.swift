import AVFoundation
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    // BamBumPOS (2026-12-16): pencere modunda değil, ekranı kaplayarak açılır.
    let windowFrame = NSScreen.main?.visibleFrame ?? self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    BbSes.bagla(flutterViewController.engine.binaryMessenger)
    BbSimge.bagla(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// Barkod okuma / ürün ekleme bipi (lib/core/ses.dart → BildirimSesi.okuma).
/// Dart bellekte WAV üretir; AVAudioPlayer çalar. Eklenti yok.
final class BbSes {
  static var oyuncu: AVAudioPlayer?

  static func bagla(_ messenger: FlutterBinaryMessenger) {
    let kanal = FlutterMethodChannel(name: "bambumpos/ses", binaryMessenger: messenger)
    kanal.setMethodCallHandler { cagri, sonuc in
      guard cagri.method == "cal", let veri = cagri.arguments as? FlutterStandardTypedData else {
        sonuc(FlutterMethodNotImplemented)
        return
      }
            if let o = try? AVAudioPlayer(data: veri.data) {
        o.volume = 1
        o.prepareToPlay()
        o.play()
        oyuncu = o
      }
      sonuc(nil)
    }
  }
}

/// ÖZEL GÜN SİMGESİ (2026-12-14) — lib/core/uygulama_simgesi.dart.
/// macOS'ta Dock simgesi çalışma anında değişir (uygulama açıkken); nil = paket simgesi.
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
