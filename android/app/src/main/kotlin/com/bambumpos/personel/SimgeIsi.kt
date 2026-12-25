package com.bambumpos.personel

import android.app.ActivityManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * ÖZEL GÜN SİMGESİ — ARKA PLAN (2026-12-25).
 *
 * Uygulama hiç açılmasa da başlatıcı simgesi takvime uysun: JobScheduler birkaç
 * saatte bir (ağ varken) kimliksiz GET /api/v1/uygulama/simge ucunu sorar ve
 * activity-alias'ı değiştirir. Uygulama ÖNDEYKEN dokunmaz (orada Dart tarafı
 * uygular; ön plandaki değişim bazı başlatıcılarda pencereyi kapatabilir).
 * Kullanıcı ayarı kapalıysa (Flutter shared_preferences: flutter.ozel_gun_simgeleri)
 * varsayılana döner. Hata → sessizce atlanır; bir sonraki çalışmada yeniden dener.
 */
class SimgeIsi : JobService() {
    companion object {
        private const val IS_NO = 7301
        private const val ARALIK_MS = 3L * 60 * 60 * 1000 // 3 saat (Android en az 15 dk)

        /** Uygulama her açıldığında çağrılır; iş zaten planlıysa dokunmaz. */
        fun planla(ctx: Context) {
            try {
                val js = ctx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
                if (js.allPendingJobs.any { it.id == IS_NO }) return
                val is_ = JobInfo.Builder(IS_NO, ComponentName(ctx, SimgeIsi::class.java))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(ARALIK_MS)
                    .setPersisted(true)
                    .build()
                js.schedule(is_)
            } catch (_: Exception) {
            }
        }

        private fun ondeMi(ctx: Context): Boolean = try {
            val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            am.runningAppProcesses?.any {
                it.pid == android.os.Process.myPid() &&
                    it.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
            } == true
        } catch (_: Exception) {
            true // emin değilsek dokunma
        }

        fun calistir(ctx: Context) {
            if (ondeMi(ctx)) return
            val pref = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val acik = try { pref.getBoolean("flutter.ozel_gun_simgeleri", true) } catch (_: Exception) { true }
            var tema = "varsayilan"
            if (acik) {
                val surum = try {
                    @Suppress("DEPRECATION")
                    ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName ?: ""
                } catch (_: Exception) { "" }
                val baglanti = URL("https://bambumpos.com/api/v1/uygulama/simge?uygulama=personel&platform=android&surum=$surum")
                    .openConnection() as HttpURLConnection
                try {
                    baglanti.connectTimeout = 8000
                    baglanti.readTimeout = 8000
                    baglanti.setRequestProperty("Accept", "application/json")
                    if (baglanti.responseCode != 200) return
                    val metin = baglanti.inputStream.bufferedReader().use { it.readText() }
                    tema = JSONObject(metin).optString("tema", "varsayilan")
                } finally {
                    baglanti.disconnect()
                }
            }
            if (!SimgeKopru.ALIASLAR.containsKey(tema)) tema = "varsayilan"
            uygula(ctx, tema)
        }

        private fun bilesen(ctx: Context, ad: String) = ComponentName(ctx.packageName, ctx.packageName + ad)

        private fun acikMi(ctx: Context, ad: String): Boolean {
            val d = ctx.packageManager.getComponentEnabledSetting(bilesen(ctx, ad))
            if (d == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT) return ad == ".MainActivity"
            return d == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        }

        private fun uygula(ctx: Context, tema: String) {
            val pm = ctx.packageManager
            val hedef = SimgeKopru.ALIASLAR[tema] ?: return
            if (acikMi(ctx, hedef) && SimgeKopru.ALIASLAR.values.count { acikMi(ctx, it) } == 1) return
            // Önce hedefi aç (başlatıcıda simgesiz an olmasın), sonra diğerlerini kapat.
            pm.setComponentEnabledSetting(bilesen(ctx, hedef), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
            for (ad in SimgeKopru.ALIASLAR.values) {
                if (ad == hedef) continue
                pm.setComponentEnabledSetting(bilesen(ctx, ad), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
            }
        }
    }

    override fun onStartJob(params: JobParameters?): Boolean {
        thread(name = "simge-isi") {
            try {
                calistir(applicationContext)
            } catch (_: Exception) {
            } finally {
                jobFinished(params, false)
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = true
}
