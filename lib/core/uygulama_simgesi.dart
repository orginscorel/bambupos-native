// ÖZEL GÜN SİMGESİ (2026-12-25) — POS lib/core/uygulama_simgesi.dart'ın Personel uyarlaması.
//
// BamBumPOS yönetimi yılbaşı, bayram, milli bayram gibi günlerde uygulama
// simgesini değiştirir. Personel kimliksiz uçtan sorar:
//
//   GET https://bambumpos.com/api/v1/uygulama/simge?uygulama=personel&platform=<ios|android>&surum=<x.y.z>
//   → {"tema":"yilbasi","logo":true,"bitis":"2027-01-02T00:00:00+03:00"|null,"kontrol_sn":1800}
//
//   • Açılışta + ön plana gelişte (son kontrolden ≥ kontrol_sn geçtiyse) sorulur;
//     kısa zaman aşımı, hata sessiz. Son geçerli yanıt tercihlerde saklanır,
//     çevrimdışında o kullanılır; `bitis` geçmişse varsayılan simgeye dönülür.
//   • Bilinmeyen tema → varsayılan. Aynı temaya tekrar geçilmez.
//   • Kullanıcı Profil › Görünüm › "Özel gün simgeleri" anahtarıyla kapatabilir
//     (kapalıyken varsayılan simge + varsayılan logo).
//   • iOS/iPadOS: alternatif simge (setAlternateIconName, AppDelegate.swift
//     BbSimge) — iOS kısa bir sistem uyarısı gösterir (Apple kuralı). Yalnız
//     uygulama öndeyken uygulanır.
//   • Android: activity-alias (SimgeKopru.kt) — uygulama ARKA PLANA geçince
//     uygulanır (ön plandayken başlatıcı yenilemesi titretmesin).
//   • logo=true ise açılış/giriş ekranındaki işaret yerine assets/simge/tema/<t>.png.
//
// Simgeler pakette hazır gelir (pos-app/tool/simge_uret_v2.py personel …);
// yeni tema = yeni sürüm.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sunucunun son geçerli yanıtı (tercihlerde saklanır).
@immutable
class SimgeYaniti {
  const SimgeYaniti({required this.tema, this.logo = false, this.bitis, this.kontrolSn = 1800});
  final String tema;
  final bool logo;
  final DateTime? bitis;
  final int kontrolSn;

  /// Sunucu yanıtını ayrıştırır; biçim bozuksa null (önbellek bozulmasın).
  /// Bilinmeyen tema varsayılana çevrilir.
  static SimgeYaniti? ayristir(Object? ham) {
    if (ham is! Map) return null;
    final t = ham['tema'];
    if (t != null && t is! String) return null;
    final b = ham['bitis'];
    final k = ham['kontrol_sn'];
    return SimgeYaniti(
      tema: UygulamaSimgesi.normal(t as String?),
      logo: ham['logo'] == true,
      bitis: b is String ? DateTime.tryParse(b) : null,
      kontrolSn: (k is num ? k.round() : 1800).clamp(60, 86400),
    );
  }

  Map<String, Object?> json() => {'tema': tema, 'logo': logo, 'bitis': bitis?.toIso8601String(), 'kontrol_sn': kontrolSn};
}

abstract final class UygulamaSimgesi {
  /// Bu sürümde pakette bulunan temalar (sunucu bilinmeyen tema gönderirse
  /// varsayılan). 'bayram' = ramazan_bayrami, 'milli' = ekim29 (eski adlar).
  /// AndroidManifest alias'ları, SimgeKopru.kt, AppDelegate.swift, Info.plist ve
  /// ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES bu kümeyle eşleşir (test denetler).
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

  static const adres = 'https://bambumpos.com/api/v1/uygulama/simge';
  static const _yanitAnahtari = 'ozel_gun_simge_v1';
  static const _ayarAnahtari = 'ozel_gun_simgeleri';
  static const _kanal = MethodChannel('bambumpos/simge');

  /// Kullanıcı ayarı (Profil › Görünüm). Varsayılan açık.
  static final ayarAcik = ValueNotifier<bool>(true);

  /// Açılış/giriş ekranında gösterilecek tema logosu (asset yolu) ya da null.
  static final logo = ValueNotifier<String?>(null);

  /* ── Test kancaları ── */
  @visibleForTesting
  static Future<Object?> Function(Uri adres)? getirTest;
  @visibleForTesting
  static Future<String> Function()? mevcutTest;
  @visibleForTesting
  static Future<bool> Function(String tema)? uygulaTest;
  @visibleForTesting
  static DateTime Function() saat = DateTime.now;
  /// Testte platform kapısı (Android'deki "arka planda uygula" beklemesi olmadan).
  @visibleForTesting
  static bool hemenUygula = false;

  static SharedPreferences? _p;
  static SimgeYaniti? _yanit;
  static DateTime? _sonKontrol;
  static String _istenen = 'varsayilan';
  static String? _uygulanan;
  static bool _calisiyor = false;
  static bool _soruluyor = false;
  static AppLifecycleListener? _dinleyici;
  static String? _surum;

  static String normal(String? t) => temalar.contains(t) ? t! : 'varsayilan';

  /// Saf karar: yanıt + ayar + an → etkin tema.
  static String etkinTema(SimgeYaniti? y, {required bool ayar, required DateTime simdi}) {
    if (!ayar || y == null) return 'varsayilan';
    if (y.bitis != null && !simdi.isBefore(y.bitis!)) return 'varsayilan';
    return normal(y.tema);
  }

  /// Saf karar: açılış/giriş logosu (asset yolu) ya da null.
  static String? etkinLogo(SimgeYaniti? y, {required bool ayar, required DateTime simdi}) {
    final t = etkinTema(y, ayar: ayar, simdi: simdi);
    if (t == 'varsayilan' || y?.logo != true) return null;
    return 'assets/simge/tema/$t.png';
  }

  static bool get _platformVar => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Açılışta (Uyg.kur) bir kez: saklı yanıtı uygula, arkadan sunucuya sor.
  static void kur(SharedPreferences p, {bool sor = true}) {
    _p = p;
    ayarAcik.value = p.getBool(_ayarAnahtari) ?? true;
    _yanit = null;
    _sonKontrol = null;
    try {
      final ham = p.getString(_yanitAnahtari);
      if (ham != null) {
        final m = jsonDecode(ham);
        _yanit = SimgeYaniti.ayristir(m);
        final t = (m is Map ? m['t'] : null) as num?;
        if (t != null) _sonKontrol = DateTime.fromMillisecondsSinceEpoch(t.toInt());
      }
    } catch (_) {
      _yanit = null; // bozuk önbellek sessizce atılır
    }
    _hesapla();
    if (_platformVar || hemenUygula) {
      _dinleyici ??= AppLifecycleListener(
        onResume: () {
          unawaited(denetle());
          // iOS: açılışta etkin değilken reddedilmiş olabilir → öne gelince yeniden dene.
          if (!_androidBekle) unawaited(_uygula());
        },
        onPause: () => unawaited(_uygula()),
        onHide: () => unawaited(_uygula()),
      );
    }
    if (_platformVar && !_androidBekle) {
      // iOS: açılışta uygulama henüz "etkin" değilse iOS reddeder → ilk kareden sonra yeniden dene.
      WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(seconds: 1), _uygula));
    }
    if (sor) unawaited(denetle(zorla: true));
  }

  static bool get _androidBekle => !hemenUygula && !kIsWeb && Platform.isAndroid;

  /// Sunucuya sorar (son kontrolden ≥ kontrol_sn geçtiyse ya da [zorla]). Hata sessiz.
  static Future<void> denetle({bool zorla = false}) async {
    if (_p == null || _soruluyor) return;
    final simdi = saat();
    final aralik = Duration(seconds: _yanit?.kontrolSn ?? 1800);
    if (!zorla && _sonKontrol != null && simdi.difference(_sonKontrol!) < aralik) return;
    _soruluyor = true;
    try {
      final platform = kIsWeb ? 'web' : (Platform.isIOS ? 'ios' : 'android');
      _surum ??= getirTest != null ? 'test' : (await PackageInfo.fromPlatform()).version;
      final uri = Uri.parse(adres).replace(queryParameters: {'uygulama': 'personel', 'platform': platform, 'surum': _surum!});
      final ham = await (getirTest ?? _getir)(uri);
      final y = SimgeYaniti.ayristir(ham);
      if (y == null) return; // geçersiz yanıt: saklı olan kalır
      _yanit = y;
      _sonKontrol = saat();
      await _p?.setString(_yanitAnahtari, jsonEncode({...y.json(), 't': _sonKontrol!.millisecondsSinceEpoch}));
      _hesapla();
    } catch (e) {
      debugPrint('özel gün simgesi sorulamadı: $e');
    } finally {
      _soruluyor = false;
    }
  }

  static Future<Object?> _getir(Uri uri) async {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 4),
      sendTimeout: const Duration(seconds: 4),
      responseType: ResponseType.json,
      headers: {'Accept': 'application/json'},
    ));
    try {
      final r = await dio.getUri<Object?>(uri);
      final v = r.data;
      return v is String ? jsonDecode(v) : v;
    } finally {
      dio.close();
    }
  }

  /// Profil › Görünüm anahtarı.
  static Future<void> ayarla(bool acik) async {
    ayarAcik.value = acik;
    await _p?.setBool(_ayarAnahtari, acik);
    _hesapla();
    if (acik) unawaited(denetle(zorla: true));
  }

  /// Şu anki karar: logo bildirimi + simge isteği.
  static void _hesapla() {
    final simdi = saat();
    logo.value = etkinLogo(_yanit, ayar: ayarAcik.value, simdi: simdi);
    _iste(etkinTema(_yanit, ayar: ayarAcik.value, simdi: simdi));
  }

  /// Aynı tema tekrar gelirse hiçbir şey yapılmaz.
  static void _iste(String tema) {
    _istenen = normal(tema);
    if (_istenen == _uygulanan) return;
    if (!_platformVar && !hemenUygula) return;
    // Android: başlatıcı simgesi uygulama arka plana geçince değişir.
    if (_androidBekle) return;
    unawaited(_uygula());
  }

  static Future<void> _uygula() async {
    if (_calisiyor || _istenen == _uygulanan) return;
    _calisiyor = true;
    final hedef = _istenen;
    try {
      final mevcut = await (mevcutTest ?? () async => await _kanal.invokeMethod<String>('mevcut') ?? 'varsayilan')();
      final tamam = mevcut == hedef || await (uygulaTest ?? (t) async => await _kanal.invokeMethod<bool>('uygula', t) ?? false)(hedef);
      if (tamam) _uygulanan = hedef;
    } catch (e) {
      debugPrint('uygulama simgesi değiştirilemedi: $e');
    } finally {
      _calisiyor = false;
    }
    // Uygulama sürerken istek değiştiyse (ör. ayar kapatıldı) yeniden dene.
    if (_istenen != hedef && !_androidBekle) unawaited(_uygula());
  }

  /// Arka plana geçmeden bekleyen işi uygular (test).
  @visibleForTesting
  static Future<void> uygulaSimdi() => _uygula();

  @visibleForTesting
  static String? get uygulanan => _uygulanan;

  @visibleForTesting
  static void sifirla() {
    _p = null;
    _yanit = null;
    _sonKontrol = null;
    _istenen = 'varsayilan';
    _uygulanan = null;
    _calisiyor = false;
    _soruluyor = false;
    _dinleyici?.dispose();
    _dinleyici = null;
    _surum = null;
    ayarAcik.value = true;
    logo.value = null;
    getirTest = null;
    mevcutTest = null;
    uygulaTest = null;
    saat = DateTime.now;
    hemenUygula = false;
  }
}

/// Açılış/giriş ekranı işareti: özel gün logosu varsa o, yoksa [yedek].
/// Görsel yüklenemezse sessizce [yedek] gösterilir.
class OzelGunLogo extends StatelessWidget {
  const OzelGunLogo({super.key, required this.boyut, required this.yedek, this.yaricap, this.sarici});
  final double boyut;
  final Widget yedek;
  final double? yaricap;
  /// Görseli saran yerleşim/animasyon (açılış ekranı); yedek sarılmaz.
  final Widget Function(Widget gorsel)? sarici;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable: UygulamaSimgesi.logo,
        builder: (_, yol, _) {
          if (yol == null) return yedek;
          final b = sarici == null ? boyut : null;
          Widget gorsel = ClipRRect(
            borderRadius: BorderRadius.circular(yaricap ?? (sarici == null ? boyut * .25 : 40)),
            child: Image.asset(yol, width: b, height: b, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) {
              // Görsel yok/bozuk: bu oturumda varsayılan işarete dön (sarıcısız, tam boy).
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (UygulamaSimgesi.logo.value == yol) UygulamaSimgesi.logo.value = null;
              });
              return yedek;
            }),
          );
          return sarici == null ? gorsel : sarici!(gorsel);
        },
      );
}
