package com.bambumpos.pos

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Barkod okuma / ürün ekleme bipi (lib/core/ses.dart → BildirimSesi.okuma).
 * Dart bellekte 22 050 Hz, 16 bit, tek kanal WAV üretir; başlık (44 bayt)
 * atlanıp PCM statik AudioTrack ile çalınır. Eklenti yok.
 */
class SesKopru(messenger: BinaryMessenger) {
    private val kanal = MethodChannel(messenger, "bambumpos/ses")
    private var iz: AudioTrack? = null

    init {
        kanal.setMethodCallHandler { cagri, sonuc ->
            if (cagri.method == "cal") {
                try {
                    cal(cagri.arguments as ByteArray)
                } catch (_: Throwable) {
                }
                sonuc.success(null)
            } else {
                sonuc.notImplemented()
            }
        }
    }

    private fun cal(wav: ByteArray) {
        if (wav.size <= 44) return
        val pcm = wav.copyOfRange(44, wav.size)
        iz?.let { try { it.stop() } catch (_: Throwable) {}; it.release() }
        val t = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(22050)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setBufferSizeInBytes(pcm.size)
            .build()
        t.write(pcm, 0, pcm.size)
        t.play()
        iz = t
    }

    fun kapat() {
        kanal.setMethodCallHandler(null)
        iz?.release()
        iz = null
    }
}
