package com.bambumpos.patron

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * ÖZEL GÜN SİMGESİ (2026-12-25, POS'tan uyarlandı) — kanal "bambumpos/simge".
 *
 * Başlatıcı simgesi activity-alias'larla değişir: yalnız seçili tema alias'ı
 * açık, diğerleri kapalı. DONT_KILL_APP ile uygulama kapanmaz; başlatıcı
 * birkaç saniye içinde yeni simgeyi gösterir. Varsayılan alias ".MainActivity".
 */
class SimgeKopru(private val ctx: Context, messenger: BinaryMessenger) {
    private val kanal = MethodChannel(messenger, "bambumpos/simge")

    companion object {
        /** tema anahtarı → alias sınıf adı (AndroidManifest ile aynı). */
        val ALIASLAR = linkedMapOf(
            "varsayilan" to ".MainActivity",
            "yilbasi" to ".SimgeYilbasi",
            "ramazan" to ".SimgeRamazan",
            "ramazan_bayrami" to ".SimgeRamazanBayrami",
            "kurban" to ".SimgeKurban",
            "nisan23" to ".SimgeNisan23",
            "mayis19" to ".SimgeMayis19",
            "agustos30" to ".SimgeAgustos30",
            "ekim29" to ".SimgeEkim29",
            "sevgililer" to ".SimgeSevgililer",
            "kadinlar8" to ".SimgeKadinlar8",
            "kahve1" to ".SimgeKahve1",
            "ogretmen24" to ".SimgeOgretmen24",
            "yaz" to ".SimgeYaz",
            "kurulus" to ".SimgeKurulus",
            "kampanya" to ".SimgeKampanya",
            "bayram" to ".SimgeBayram",
            "milli" to ".SimgeMilli",
        )
    }

    init {
        kanal.setMethodCallHandler { c, r ->
            when (c.method) {
                "mevcut" -> r.success(mevcut())
                "uygula" -> {
                    val tema = (c.arguments as? String) ?: "varsayilan"
                    if (!ALIASLAR.containsKey(tema)) {
                        r.success(false)
                    } else {
                        try {
                            uygula(tema)
                            r.success(true)
                        } catch (e: Exception) {
                            r.error("simge", e.message, null)
                        }
                    }
                }
                else -> r.notImplemented()
            }
        }
    }

    private fun bilesen(ad: String) = ComponentName(ctx.packageName, ctx.packageName + ad)

    private fun acikMi(ad: String): Boolean {
        val d = ctx.packageManager.getComponentEnabledSetting(bilesen(ad))
        if (d == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT) return ad == ".MainActivity"
        return d == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
    }

    private fun mevcut(): String = ALIASLAR.entries.firstOrNull { acikMi(it.value) }?.key ?: "varsayilan"

    private fun uygula(tema: String) {
        val pm = ctx.packageManager
        val hedef = ALIASLAR[tema] ?: return
        if (acikMi(hedef) && ALIASLAR.values.count { acikMi(it) } == 1) return
        // Önce hedefi aç (başlatıcıda simgesiz an olmasın), sonra diğerlerini kapat.
        pm.setComponentEnabledSetting(bilesen(hedef), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
        for (ad in ALIASLAR.values) {
            if (ad == hedef) continue
            pm.setComponentEnabledSetting(bilesen(ad), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
        }
    }

    fun kapat() = kanal.setMethodCallHandler(null)
}
