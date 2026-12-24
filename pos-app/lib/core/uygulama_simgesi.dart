// ÖZEL GÜN SİMGESİ (2026-12-14; v2 2026-12-25: 15 tema + açılış logosu + kimliksiz uç).
//
// BamBumPOS yönetimi (Yönetim › Ayarlar › Uygulama simgesi) yılbaşı, bayram,
// milli bayram gibi günlerde uygulama simgesini değiştirir. İki kaynak:
//   • oturum yanıtı: `uygulama_simgesi` (tema) + `uygulama_simgesi_logo` (bool);
//   • kimliksiz GET /api/v1/uygulama/simge?uygulama=pos&platform=…&surum=…
//     → {"tema","logo","bitis":ISO|null,"kontrol_sn":1800} — açılışta ve ön plana
//     gelişte, son denetimden ≥ kontrol_sn geçtiyse (tanımsız cihazda da çalışır).
// Son geçerli yanıt cihazda saklanır (çevrimdışı); `bitis` geçmişse varsayılan.
// Bilinmeyen tema → varsayılan. Cihazdaki "Özel gün simgeleri" kapalıysa varsayılan
// simge + varsayılan açılış logosu.
//
//   • iOS/iPadOS: alternatif simge (setAlternateIconName) — iOS kısa bir sistem
//     uyarısı gösterir (Apple kuralı). Yalnız uygulama öndeyken uygulanır.
//   • Android: activity-alias (SimgeKopru.kt) — başlatıcı simgesi değişir; uygulama
//     ARKA PLANA geçince uygulanır (ön plandayken başlatıcı yenilemesi titretmesin).
//   • macOS: Dock simgesi (uygulama açıkken).
//   • Windows (Win7 dahil): pencere + görev çubuğu simgesi (WM_SETICON, FFI).
//
// Simgeler pakette hazır gelir (tool/simge_uret_v2.py); yeni tema = yeni sürüm.
// Tema kümesi 5 yerde birebir aynı olmalı (test/uygulama_simgesi_test.dart denetler):
// [UygulamaSimgesi.temalar], SimgeKopru.ALIASLAR + AndroidManifest activity-alias,
// iOS AppDelegate BbSimge.temalar + ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kimliksiz uç çağrısı (sorgu → çözülmüş JSON). Durum bağlar; testte sahte.
typedef SimgeGetir = Future<Object?> Function(Map<String, String> sorgu);

abstract final class UygulamaSimgesi {
  /// Bu sürümde pakette bulunan temalar (sunucu bilinmeyen tema gönderirse varsayılan).
  /// 'bayram' (= ramazan_bayrami) ve 'milli' (= ekim29) eski sunucular için.
  static const temalar = {
    'varsayilan',
    'yilbasi',
    'ramazan',
    'ramazan_bayrami',
    'kurban',
    'nisan23',
    'mayis19',
    'agustos30',
    'ekim29',
    'sevgililer',
    'kadinlar8',
    'kahve1',
    'ogretmen24',
    'yaz',
    'kurulus',
    'kampanya',
    'bayram',
    'milli',
  };

  static const onbellekAnahtari = 'uygulama_simgesi_v2';
  static const ayarAnahtari = 'uygulama_simgesi_acik';
  static const ucYolu = '/api/v1/uygulama/simge';
  static const varsayilanKontrol = Duration(seconds: 1800);

  static const _kanal = MethodChannel('bambumpos/simge');

  /* ── Sunucudan gelen (son geçerli) durum ── */
  static String _tema = 'varsayilan';
  static bool _logo = false;
  static DateTime? _bitis;
  static Duration _kontrol = varsayilanKontrol;
  static DateTime? _sonKontrol;
  static bool _ayar = true;

  /* ── Uygulama ── */
  static String _istenen = 'varsayilan';
  static String? _uygulanan;
  static bool _calisiyor = false;
  static AppLifecycleListener? _dinleyici;

  static SimgeGetir? _getir;
  static String _surum = '';

  /// Açılış / giriş ekranı logosu: etkin tema (null = varsayılan BamBumPOS logosu).
  static final logoTemasi = ValueNotifier<String?>(null);

  /// Cihazdaki "Özel gün simgeleri" anahtarı (varsayılan açık).
  static final ayarAcik = ValueNotifier<bool>(true);

  /// Test: saat ve platform uygulayıcısı.
  @visibleForTesting
  static DateTime Function() saat = DateTime.now;
  @visibleForTesting
  static Future<bool> Function(String tema)? platformUygula;

  static String normal(Object? t) => t is String && temalar.contains(t) ? t : 'varsayilan';

  /// Şu an uygulanması gereken simge teması.
  static String get etkinTema {
    if (!_ayar) return 'varsayilan';
    final b = _bitis;
    if (b != null && !saat().isBefore(b)) return 'varsayilan';
    return normal(_tema);
  }

  /// Açılış logosu teması (null = varsayılan).
  static String? get etkinLogo {
    final t = etkinTema;
    return t != 'varsayilan' && _logo ? t : null;
  }

  /// Son istenen (uygulanmayı bekleyen ya da uygulanmış) tema.
  static String get istenen => _istenen;

  /// Açılış logosu varlığı yüklenemezse bu çalışmada varsayılana dön.
  static void logoHatasi(String tema) {
    if (logoTemasi.value == tema) {
      Future.microtask(() {
        if (logoTemasi.value == tema) logoTemasi.value = null;
      });
    }
  }

  /// Açılışta (runApp'ten önce): cihaz ayarı + son bilinen yanıt.
  static Future<void> kur() async {
    try {
      final p = await SharedPreferences.getInstance();
      _ayar = p.getBool(ayarAnahtari) ?? true;
      final ham = p.getString(onbellekAnahtari);
      if (ham != null) {
        final m = jsonDecode(ham);
        if (m is Map) {
          _coz(m);
          _sonKontrol = DateTime.tryParse('${m['zaman'] ?? ''}');
        }
      }
    } catch (_) {}
    ayarAcik.value = _ayar;
    _yenile();
  }

  /// Durum kurulunca: kimliksiz uç + uygulama sürümü.
  static void bagla({required SimgeGetir getir, required String surum}) {
    _getir = getir;
    _surum = surum;
  }

  static String? get _platform {
    if (kIsWeb) return null;
    if (Platform.isIOS) return 'ios';
    if (Platform.isAndroid) return 'android';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isWindows) return 'windows';
    return null;
  }

  /// Açılışta ve ön plana gelişte: son denetimden ≥ kontrol_sn geçtiyse uca sorar.
  /// Hata / zaman aşımı sessiz (saklı yanıt geçerli kalır).
  static Future<void> kontrolEt({bool zorla = false, String? platform}) async {
    final g = _getir;
    final pl = platform ?? _platform;
    if (g == null || pl == null) return;
    final simdi = saat();
    final son = _sonKontrol;
    if (!zorla && son != null && simdi.difference(son) < _kontrol && !simdi.isBefore(son)) return;
    _sonKontrol = simdi;
    try {
      final r = await g({'uygulama': 'pos', 'platform': pl, 'surum': _surum}).timeout(const Duration(seconds: 8));
      if (r is! Map) return;
      _coz(r);
      _kaydet();
      _yenile();
    } catch (e) {
      debugPrint('uygulama simgesi denetlenemedi: $e');
    }
  }

  static bool _bool(Object? v) => v == true || v == 1 || v == '1' || v == 'true';

  static void _coz(Map m) {
    _tema = normal(m['tema']);
    _logo = _bool(m['logo']);
    _bitis = m['bitis'] is String ? DateTime.tryParse(m['bitis'] as String) : null;
    final sn = m['kontrol_sn'];
    final s = sn is num ? sn.toInt() : int.tryParse('${sn ?? ''}');
    _kontrol = s == null ? varsayilanKontrol : Duration(seconds: s.clamp(60, 86400));
  }

  static void _kaydet() {
    final veri = jsonEncode({
      'tema': _tema,
      'logo': _logo,
      'bitis': _bitis?.toIso8601String(),
      'kontrol_sn': _kontrol.inSeconds,
      'zaman': _sonKontrol?.toIso8601String(),
    });
    SharedPreferences.getInstance().then((p) => p.setString(onbellekAnahtari, veri)).catchError((_) => false).ignore();
  }

  /// Oturum yanıtından çağrılır (40 sn'de bir). Aynı değer gelirse hiçbir şey yapılmaz.
  static void oturumdan(Map veri) {
    final tema = normal(veri['uygulama_simgesi']);
    final logo = _bool(veri['uygulama_simgesi_logo']);
    if (tema == _tema && logo == _logo) {
      _yenile();
      return;
    }
    // Tema değişti: uçtan gelen bitiş artık geçerli değil.
    if (tema != _tema) _bitis = null;
    _tema = tema;
    _logo = logo;
    _kaydet();
    _yenile();
  }

  /// Cihaz ayarı: "Özel gün simgeleri".
  static Future<void> ayarla(bool acik) async {
    _ayar = acik;
    ayarAcik.value = acik;
    _yenile();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(ayarAnahtari, acik);
    } catch (_) {}
  }

  /// Etkin temayı logo bildirimine ve platform simgesine yansıtır.
  static void _yenile() {
    logoTemasi.value = etkinLogo;
    if (kIsWeb) return;
    _istenen = etkinTema;
    if (_istenen == _uygulanan) return;
    if (platformUygula == null && Platform.isAndroid) {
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
      final test = platformUygula;
      if (test != null) {
        tamam = await test(hedef);
      } else if (Platform.isWindows) {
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
    // Uygulama sırasında yeni tema istendiyse onu da uygula.
    if (_istenen != _uygulanan && _istenen != hedef) unawaited(_uygula());
  }

  @visibleForTesting
  static void sifirla() {
    _tema = 'varsayilan';
    _logo = false;
    _bitis = null;
    _kontrol = varsayilanKontrol;
    _sonKontrol = null;
    _ayar = true;
    _istenen = 'varsayilan';
    _uygulanan = null;
    _calisiyor = false;
    _getir = null;
    _surum = '';
    logoTemasi.value = null;
    ayarAcik.value = true;
    saat = DateTime.now;
    platformUygula = null;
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
