// ÖZEL GÜN SİMGESİ (2026-12-14).
//
// BamBumPOS yönetimi (Yönetim › Ayarlar › Uygulama simgesi) yılbaşı, bayram,
// milli bayram gibi günlerde uygulama simgesini değiştirir. Sunucu etkin temayı
// oturum yanıtında `uygulama_simgesi` olarak gönderir; uygulama farklıysa uygular.
//
//   • iOS/iPadOS: alternatif simge (setAlternateIconName) — iOS kısa bir sistem
//     uyarısı gösterir (Apple kuralı). Yalnız uygulama öndeyken uygulanır.
//   • Android: activity-alias (SimgeKopru.kt) — başlatıcı simgesi değişir; uygulama
//     ARKA PLANA geçince uygulanır (ön plandayken başlatıcı yenilemesi titretmesin).
//   • macOS: Dock simgesi (uygulama açıkken).
//   • Windows (Win7 dahil): pencere + görev çubuğu simgesi (WM_SETICON, FFI).
//
// Simgeler pakette hazır gelir (tool/simge_uret.py); yeni tema = yeni sürüm.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

abstract final class UygulamaSimgesi {
  /// Bu sürümde pakette bulunan temalar (sunucu bilinmeyen tema gönderirse varsayılan).
  static const temalar = {'varsayilan', 'yilbasi', 'bayram', 'milli'};

  static const _kanal = MethodChannel('bambumpos/simge');
  static String _istenen = 'varsayilan';
  static String? _uygulanan;
  static bool _calisiyor = false;
  static AppLifecycleListener? _dinleyici;

  static String _normal(String? t) => temalar.contains(t) ? t! : 'varsayilan';

  /// Oturum yanıtından çağrılır. Aynı tema tekrar gelirse hiçbir şey yapılmaz.
  static void iste(String? tema) {
    if (kIsWeb) return;
    _istenen = _normal(tema);
    if (_istenen == _uygulanan) return;
    if (Platform.isAndroid) {
      // Başlatıcı simgesi uygulama arka plana geçince değişir.
      _dinleyici ??= AppLifecycleListener(onPause: () => unawaited(_uygula()), onHide: () => unawaited(_uygula()));
      return;
    }
    unawaited(_uygula());
  }

  static Future<void> _uygula() async {
    if (_calisiyor || _istenen == _uygulanan) return;
    _calisiyor = true;
    final hedef = _istenen;
    try {
      bool tamam;
      if (Platform.isWindows) {
        tamam = _windows(hedef);
      } else if (Platform.isIOS || Platform.isAndroid || Platform.isMacOS) {
        final mevcut = await _kanal.invokeMethod<String>('mevcut');
        tamam = mevcut == hedef || (await _kanal.invokeMethod<bool>('uygula', hedef) ?? false);
      } else {
        tamam = true;
      }
      if (tamam) _uygulanan = hedef;
    } catch (e) {
      debugPrint('uygulama simgesi değiştirilemedi: $e');
    } finally {
      _calisiyor = false;
    }
  }

  /* ── Windows: kendi penceremizi bul, WM_SETICON gönder ── */

  static bool _windows(String tema) {
    final u = DynamicLibrary.open('user32.dll');
    final k = DynamicLibrary.open('kernel32.dll');
    final findWindowEx = u.lookupFunction<IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>), int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)>('FindWindowExW');
    final pidAl = u.lookupFunction<Uint32 Function(IntPtr, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
    final loadImage = u.lookupFunction<IntPtr Function(IntPtr, Pointer<Utf16>, Uint32, Int32, Int32, Uint32), int Function(int, Pointer<Utf16>, int, int, int, int)>('LoadImageW');
    final sendMessage = u.lookupFunction<IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr), int Function(int, int, int, int)>('SendMessageW');
    final metrik = u.lookupFunction<Int32 Function(Int32), int Function(int)>('GetSystemMetrics');
    final modul = k.lookupFunction<IntPtr Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('GetModuleHandleW');
    final bizimPid = k.lookupFunction<Uint32 Function(), int Function()>('GetCurrentProcessId')();

    final sinif = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
    final pid = calloc<Uint32>();
    final yol = tema == 'varsayilan'
        ? null
        : '${File(Platform.resolvedExecutable).parent.path}\\data\\flutter_assets\\assets\\simge\\tema\\$tema.ico'.toNativeUtf16();
    try {
      // Aynı sınıftan pencereler (müşteri ekranı ikinci süreç) arasından bizimkini seç.
      var hwnd = 0, bulunan = 0;
      while (true) {
        hwnd = findWindowEx(0, hwnd, sinif, nullptr);
        if (hwnd == 0) break;
        pidAl(hwnd, pid);
        if (pid.value == bizimPid) {
          bulunan = hwnd;
          break;
        }
      }
      if (bulunan == 0) return false;
      const imageIcon = 1, lrLoadFromFile = 0x10, lrDefaultSize = 0x40, wmSetIcon = 0x80;
      int yukle(int boy) => yol == null
          // Varsayılan: exe içindeki IDI_APP_ICON (101).
          ? loadImage(modul(nullptr), Pointer<Utf16>.fromAddress(101), imageIcon, boy, boy, boy == 0 ? lrDefaultSize : 0)
          : loadImage(0, yol, imageIcon, boy, boy, lrLoadFromFile);
      final buyuk = yukle(metrik(11)); // SM_CXICON
      final kucuk = yukle(metrik(49)); // SM_CXSMICON
      if (buyuk == 0 && kucuk == 0) return false;
      if (buyuk != 0) sendMessage(bulunan, wmSetIcon, 1, buyuk);
      if (kucuk != 0) sendMessage(bulunan, wmSetIcon, 0, kucuk);
      return true;
    } finally {
      calloc.free(sinif);
      calloc.free(pid);
      if (yol != null) calloc.free(yol);
    }
  }
}
