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
    if let r = engineBridge.pluginRegistry.registrar(forPlugin: "BbSimge") {
      BbSimge.bagla(r.messenger())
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

/// ÖZEL GÜN SİMGESİ (2026-12-14) — lib/core/uygulama_simgesi.dart.
/// Alternatif simgeler Assets.xcassets/Simge-<tema>.appiconset (derleme ayarı
/// ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES). iOS değişimi kullanıcıya kısa
/// bir sistem uyarısıyla bildirir; bu Apple kuralıdır, kapatılamaz.
final class BbSimge {
  static let temalar: Set<String> = [
    "yilbasi", "ramazan", "ramazan_bayrami", "kurban", "nisan23", "mayis19", "agustos30", "ekim29", "sevgililer", "kadinlar8", "kahve1", "ogretmen24", "yaz", "kurulus", "kampanya", "bayram", "milli",
  ]

  static func bagla(_ messenger: FlutterBinaryMessenger) {
    let kanal = FlutterMethodChannel(name: "bambumpos/simge", binaryMessenger: messenger)
    kanal.setMethodCallHandler { cagri, sonuc in
      let app = UIApplication.shared
      switch cagri.method {
      case "mevcut":
        let ad = app.alternateIconName ?? ""
        sonuc(ad.hasPrefix("Simge-") ? String(ad.dropFirst(6)) : "varsayilan")
      case "uygula":
        let tema = (cagri.arguments as? String) ?? "varsayilan"
        guard app.supportsAlternateIcons else { sonuc(false); return }
        let hedef: String? = temalar.contains(tema) ? "Simge-\(tema)" : nil
        if app.alternateIconName == hedef { sonuc(true); return }
        // Uygulama öndeyken çağrılmalı (arka planda iOS reddeder).
        guard app.applicationState == .active else { sonuc(false); return }
        app.setAlternateIconName(hedef) { hata in
          DispatchQueue.main.async { sonuc(hata == nil) }
        }
      default:
        sonuc(FlutterMethodNotImplemented)
      }
    }
  }
}
