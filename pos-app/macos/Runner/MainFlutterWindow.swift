import AVFoundation
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    BbSes.bagla(flutterViewController.engine.binaryMessenger)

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
