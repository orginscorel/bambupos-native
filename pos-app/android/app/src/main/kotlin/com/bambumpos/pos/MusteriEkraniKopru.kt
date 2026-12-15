package com.bambumpos.pos

import android.app.Activity
import android.app.Presentation
import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Bundle
import android.view.Display
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * BAMBUM CUSTOMER DISPLAY — Android çift ekranlı POS (Sunmi D2/T2, iMin vb.).
 *
 * İkinci (presentation) ekranda ayrı bir Flutter motoru `secondaryDisplayMain`
 * girişini çalıştırır (lib/main.dart → MusteriEkraniUygulamasi). Ana ekran
 * sepet görüntüsünü "bambumpos/musteri_ekrani" kanalından `gonder` ile yollar;
 * köprü bunu ikinci motorun "presentation_displays_plugin_engine" kanalına
 * "DataTransfer" olarak iletir.
 */
class MusteriEkraniKopru(private val activity: Activity, messenger: BinaryMessenger) {
    private val kanal = MethodChannel(messenger, "bambumpos/musteri_ekrani")
    private val dm = activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private var motor: FlutterEngine? = null
    private var motorKanal: MethodChannel? = null
    private var sunum: MusteriSunumu? = null

    init {
        kanal.setMethodCallHandler { c, r ->
            try {
                when (c.method) {
                    "ekranSayisi" -> r.success(dm.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION).size)
                    "ac" -> r.success(ac())
                    // İkinci ekran çıkarılınca sistem sunumu kendisi kapatır: Dart izleyicisi bunu sorar.
                    "acikMi" -> r.success(sunum?.isShowing == true)
                    "gonder" -> {
                        motorKanal?.invokeMethod("DataTransfer", c.arguments)
                        r.success(true)
                    }
                    "kapat" -> {
                        kapat()
                        r.success(true)
                    }
                    else -> r.notImplemented()
                }
            } catch (e: Exception) {
                r.error("musteri_ekrani", e.message, null)
            }
        }
    }

    private fun ac(): Boolean {
        if (sunum?.isShowing == true) return true
        if (sunum != null) kapat() // ekran gidip gelmiş: eski motoru bırak
        val ekran: Display = dm.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION).firstOrNull() ?: return false
        val yukleyici = FlutterInjector.instance().flutterLoader()
        yukleyici.startInitialization(activity.applicationContext)
        yukleyici.ensureInitializationComplete(activity.applicationContext, null)
        val m = FlutterEngine(activity.applicationContext)
        m.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(yukleyici.findAppBundlePath(), "secondaryDisplayMain"))
        m.lifecycleChannel.appIsResumed()
        motor = m
        motorKanal = MethodChannel(m.dartExecutor.binaryMessenger, "presentation_displays_plugin_engine")
        val s = MusteriSunumu(activity, ekran, m)
        s.show()
        sunum = s
        return true
    }

    fun kapat() {
        try {
            sunum?.dismiss()
        } catch (_: Exception) {
        }
        sunum = null
        motorKanal = null
        motor?.destroy()
        motor = null
    }
}

private class MusteriSunumu(ctx: Context, ekran: Display, private val motor: FlutterEngine) : Presentation(ctx, ekran) {
    private var gorunum: FlutterView? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val v = FlutterView(context)
        v.attachToFlutterEngine(motor)
        setContentView(v)
        gorunum = v
    }

    override fun onStop() {
        gorunum?.detachFromFlutterEngine()
        gorunum = null
        super.onStop()
    }
}
