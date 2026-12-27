package com.bambumpos.pos

import android.content.Intent
import android.hardware.usb.UsbManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Ana ekran etkinliği. ÖZEL GÜN SİMGESİ (2026-12-14): başlatıcı girişleri
 * AndroidManifest'teki activity-alias'lardır; ".MainActivity" adı varsayılan
 * simgenin alias'ı olarak korunur (ana ekrandaki eski kısayollar bozulmaz).
 */
class PosActivity : FlutterActivity() {
    /** USB yazıcı / kart POS köprüsü (lib/core/usb_android.dart). */
    private var usb: UsbKopru? = null
    /** Çift ekranlı POS: müşteri ekranı (lib/core/musteri_ekrani.dart). */
    private var musteri: MusteriEkraniKopru? = null
    /** Barkod okuma bipi (lib/core/ses.dart). */
    private var ses: SesKopru? = null
    /** Özel gün simgesi (lib/core/uygulama_simgesi.dart). */
    private var simge: SimgeKopru? = null
    /** Uygulama içi güncelleme kurulum izni (lib/ekranlar/guncelleme.dart). */
    private var kurulum: KurulumKopru? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        usb = UsbKopru(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        musteri = MusteriEkraniKopru(this, flutterEngine.dartExecutor.binaryMessenger)
        ses = SesKopru(flutterEngine.dartExecutor.binaryMessenger)
        simge = SimgeKopru(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        kurulum = KurulumKopru(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        SimgeIsi.planla(applicationContext) // uygulama kapalıyken de simge takvime uysun
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        usb?.kapat()
        usb = null
        musteri?.kapat()
        musteri = null
        ses?.kapat()
        ses = null
        simge?.kapat()
        simge = null
        kurulum?.kapat()
        kurulum = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // Yazıcı takılınca sistem uygulamayı öne getirir (singleTop): listeyi tazele.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == UsbManager.ACTION_USB_DEVICE_ATTACHED) usb?.degisti()
    }
}
