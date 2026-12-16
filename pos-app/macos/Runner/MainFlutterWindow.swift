import AVFoundation
import Cocoa
import FlutterMacOS
import video_player_avfoundation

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
    BbMusteriEkrani.bagla(flutterViewController.engine.binaryMessenger)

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

/// MÜŞTERİ EKRANI (2026-12-16) — lib/core/musteri_ekrani.dart (kanal Android köprüsüyle aynı).
/// İkinci monitörde kenarlıksız tam ekran pencere; içinde AYNI süreçte ikinci Flutter
/// motoru `secondaryDisplayMain` girişini çalıştırır. Sepet "gonder" ile gelir ve motorun
/// "presentation_displays_plugin_engine" kanalına "DataTransfer" olarak iletilir.
/// Tek monitörde elle açılırsa ana ekranda normal (taşınabilir) bir pencere açılır.
final class BbMusteriEkrani {
  static var pencere: NSWindow?
  static var motor: FlutterEngine?
  static var motorKanal: FlutterMethodChannel?

  static func bagla(_ messenger: FlutterBinaryMessenger) {
    let kanal = FlutterMethodChannel(name: "bambumpos/musteri_ekrani", binaryMessenger: messenger)
    kanal.setMethodCallHandler { cagri, sonuc in
      switch cagri.method {
      case "ekranSayisi":
        sonuc(max(0, NSScreen.screens.count - 1))
      case "ac":
        sonuc(ac())
      case "acikMi":
        sonuc(pencere?.isVisible == true)
      case "gonder":
        motorKanal?.invokeMethod("DataTransfer", arguments: cagri.arguments)
        sonuc(true)
      case "kapat":
        kapat()
        sonuc(true)
      default:
        sonuc(FlutterMethodNotImplemented)
      }
    }
  }

  static func ac() -> Bool {
    if pencere?.isVisible == true { return true }
    kapat()
    let ana = NSApplication.shared.mainWindow?.screen ?? NSScreen.main
    let ikinci = NSScreen.screens.first { $0 != ana }
    let m = FlutterEngine(name: "musteri_ekrani", project: nil, allowHeadlessExecution: true)
    guard m.run(withEntrypoint: "secondaryDisplayMain") else { return false }
    let vc = FlutterViewController(engine: m, nibName: nil, bundle: nil)
    // Yalnız reklam videosu eklentisi: bildirim vb. eklentiler ikinci kez kaydedilirse
    // (ör. bildirim temsilcisi) ana motordan çalınır.
    VideoPlayerPlugin.register(with: vc.registrar(forPlugin: "VideoPlayerPlugin"))
    let p: NSWindow
    if let ekran = ikinci {
      p = NSWindow(contentRect: ekran.frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: ekran)
      p.contentViewController = vc
      p.setFrame(ekran.frame, display: true)
      p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    } else {
      let alan = (ana ?? NSScreen.screens[0]).visibleFrame
      let boy = NSSize(width: min(1280, alan.width * 0.7), height: min(800, alan.height * 0.7))
      p = NSWindow(contentRect: NSRect(origin: .zero, size: boy), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
      p.contentViewController = vc
      p.setContentSize(boy)
      p.center()
    }
    p.title = "Müşteri ekranı"
    p.isReleasedWhenClosed = false
    p.makeKeyAndOrderFront(nil)
    // Kasa penceresi odakta kalsın.
    NSApplication.shared.mainWindow?.makeKeyAndOrderFront(nil)
    pencere = p
    motor = m
    motorKanal = FlutterMethodChannel(name: "presentation_displays_plugin_engine", binaryMessenger: m.binaryMessenger)
    return true
  }

  static func kapat() {
    motorKanal = nil
    pencere?.orderOut(nil)
    pencere?.contentViewController = nil
    pencere = nil
    motor?.shutDownEngine()
    motor = nil
  }
}
