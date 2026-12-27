package com.bambumpos.personel

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Ana ekran etkinliği. ÖZEL GÜN SİMGESİ (2026-12-25): başlatıcı girişleri
 * AndroidManifest'teki activity-alias'lardır; ".MainActivity" adı varsayılan
 * simgenin alias'ı olarak korunur (ana ekrandaki eski kısayollar bozulmaz).
 */
class PersonelActivity : FlutterActivity() {
    /** Özel gün simgesi (lib/core/uygulama_simgesi.dart). */
    private var simge: SimgeKopru? = null
    /** Uygulama içi güncelleme kurulum izni (lib/core/guncelleme.dart). */
    private var kurulum: KurulumKopru? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        simge = SimgeKopru(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        kurulum = KurulumKopru(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        SimgeIsi.planla(applicationContext) // uygulama kapalıyken de simge takvime uysun
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        simge?.kapat()
        simge = null
        kurulum?.kapat()
        kurulum = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
