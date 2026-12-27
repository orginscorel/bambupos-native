package com.bambumpos.personel

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * UYGULAMA İÇİ GÜNCELLEME İZNİ (lib/core/guncelleme.dart, 2026-12-27).
 * Android 8+ "bilinmeyen uygulamaları yükle" izni verilmemişse APK indikten
 * sonra kurulum ekranı açılmıyor / sistem uyarısına takılıyordu. İndirmeden
 * ÖNCE izin sorulur; yoksa bu uygulamanın izin ayarı doğrudan açılır.
 *   izin     → Boolean (Android 7 ve altı: her zaman true)
 *   izinAc   → ayar ekranı açıldıysa true
 */
class KurulumKopru(private val ctx: Context, messenger: BinaryMessenger) {
    private val kanal = MethodChannel(messenger, "bambumpos/kurulum")

    init {
        kanal.setMethodCallHandler { cagri, sonuc ->
            try {
                when (cagri.method) {
                    "izin" -> sonuc.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || ctx.packageManager.canRequestPackageInstalls()
                    )
                    "izinAc" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                            sonuc.success(false)
                        } else {
                            val i = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + ctx.packageName))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            ctx.startActivity(i)
                            sonuc.success(true)
                        }
                    }
                    else -> sonuc.notImplemented()
                }
            } catch (e: Throwable) {
                sonuc.success(if (cagri.method == "izin") true else false)
            }
        }
    }

    fun kapat() = kanal.setMethodCallHandler(null)
}
