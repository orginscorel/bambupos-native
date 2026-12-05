import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let r = engineBridge.pluginRegistry.registrar(forPlugin: "BbSes") {
      BbSes.bagla(r.messenger())
    }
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
      // Sessiz moda saygılı, başka sesleri kesmez.
      try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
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
