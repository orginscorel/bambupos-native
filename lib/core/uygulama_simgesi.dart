// ÖZEL GÜN SİMGESİ (2026-12-25) — POS'taki sistemin Patron uyarlaması.
//
// BamBumPOS yönetimi (Yönetim › Ayarlar › Uygulama simgesi) yılbaşı, bayram,
// milli bayram gibi günlerde uygulama simgesini değiştirir. Patron oturumdan
// BAĞIMSIZ, kimliksiz bir uca sorar (tek global durum; çoklu işletmeden etkilenmez):
//
//   GET https://bambumpos.com/api/v1/uygulama/simge?uygulama=patron&platform=<ios|android|macos>&surum=<sürüm>
//   → {"tema":"yilbasi","logo":true,"bitis":"2027-01-02T00:00:00+03:00"|null,"kontrol_sn":1800}
//
// Açılışta ve öne gelişte (son kontrolden ≥ kontrol_sn geçtiyse) sorulur; kısa
// zaman aşımı, hata sessiz. Son geçerli yanıt yerelde saklanır (çevrimdışında o
// kullanılır); bitis geçmişse / tema bilinmiyorsa / ayar kapalıysa → varsayilan.
//
//   • iOS/iPadOS: alternatif simge (setAlternateIconName) — iOS kısa bir sistem
//     uyarısı gösterir (Apple kuralı). Yalnız uygulama öndeyken uygulanır.
//   • Android: activity-alias (SimgeKopru.kt) — uygulama ARKA PLANA geçince uygulanır.
//   • macOS: Dock simgesi (uygulama açıkken).
//
// Simgeler pakette hazır gelir (bambupos-native/pos-app/tool/simge_uret_v2.py
// patron); yeni tema = yeni sürüm. Platform listeleri test/uygulama_simgesi_varlik_test.dart
// ile birebir denetlenir.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sunucunun son geçerli yanıtı.
@immutable
class SimgeYaniti {
  const SimgeYaniti({required this.tema, this.logo = false, this.bitis, this.kontrolSn = UygulamaSimgesi.varsayilanKontrolSn});

  final String tema;
  final bool logo;
  final DateTime? bitis;
  final int kontrolSn;

  /// Savunmalı çözümleme: biçim bozuksa null (önceki geçerli yanıt korunur).
  static SimgeYaniti? coz(Object? ham) {
    if (ham is! Map) return null;
    final t = ham['tema'];
    if (t is! String) return null;
    final b = ham['bitis'];
    final k = ham['kontrol_sn'];
    final sn = k is num ? k.toInt() : int.tryParse('$k') ?? UygulamaSimgesi.varsayilanKontrolSn;
    return SimgeYaniti(
      tema: t.trim(),
      logo: ham['logo'] == true,
      bitis: b is String && b.isNotEmpty ? DateTime.tryParse(b) : null,
      // Sunucu saçma değer verirse 1 dk – 1 gün arası.
      kontrolSn: sn.clamp(60, 86400),
    );
  }

  Map<String, Object?> json() => {'tema': tema, 'logo': logo, 'bitis': bitis?.toIso8601String(), 'kontrol_sn': kontrolSn};
}

/// Platforma simgeyi uygulayan katman (testte sahtesi verilir).
abstract class SimgeUygulayici {
  Future<String?> mevcut();
  Future<bool> uygula(String tema);
}

class _KanalUygulayici implements SimgeUygulayici {
  static const _kanal = MethodChannel('bambumpos/simge');
  @override
  Future<String?> mevcut() => _kanal.invokeMethod<String>('mevcut');
  @override
  Future<bool> uygula(String tema) async => await _kanal.invokeMethod<bool>('uygula', tema) ?? false;
}

abstract final class UygulamaSimgesi {
  /// Bu sürümde pakette bulunan temalar (sunucu bilinmeyen tema gönderirse varsayılan).
  /// 'bayram' (= ramazan_bayrami) ve 'milli' (= ekim29) eski sürümlerle uyum içindir.
  static const temalar = [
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
  ];

  static const uc = 'https://bambumpos.com/api/v1/uygulama/simge';
  static const varsayilanKontrolSn = 1800;
  static const ayarAnahtari = 'ozel_gun_simgesi';
  static const onbellekAnahtari = 'ozel_gun_simgesi_yanit';
  static const kontrolAnahtari = 'ozel_gun_simgesi_kontrol';

  /// Giriş/açılış ekranı logosu için etkin tema (null = varsayılan logo).
  static final logoTemasi = ValueNotifier<String?>(null);

  /// Ayarlar ekranı anahtarı.
  static final acik = ValueNotifier<bool>(true);

  static SharedPreferences? _p;
  static SimgeUygulayici _uygulayici = _KanalUygulayici();
  static Future<Object?> Function(Uri uri) _getir = _dioGetir;
  static DateTime Function() _saat = DateTime.now;
  static bool _platformVar = !kIsWeb && (Platform.isIOS || Platform.isAndroid || Platform.isMacOS);
  static bool _android = !kIsWeb && Platform.isAndroid;

  static SimgeYaniti? _yanit;
  static String _istenen = 'varsayilan';
  static String? _uygulanan;
  static bool _calisiyor = false;
  static bool _soruluyor = false;
  static AppLifecycleListener? _dinleyici;
  static String _surum = '';

  static String normal(String? t) => t != null && temalar.contains(t) ? t : 'varsayilan';

  /// Saf karar: ayar kapalı / yanıt yok / süresi bitmiş / bilinmeyen → varsayilan.
  static String etkinTema({required bool ayarAcik, SimgeYaniti? yanit, required DateTime simdi}) {
    if (!ayarAcik || yanit == null) return 'varsayilan';
    final b = yanit.bitis;
    if (b != null && !simdi.isBefore(b)) return 'varsayilan';
    return normal(yanit.tema);
  }

  static SimgeYaniti? get sonYanit => _yanit;
  static String get istenen => _istenen;
  static String? get uygulanan => _uygulanan;

  /// main() içinden, Uyg.kur sonrasında. Önbellekteki durumu hemen uygular,
  /// sonra sunucuya sorar; öne gelişlerde süresi dolduysa yeniden sorar.
  static Future<void> baslat(SharedPreferences p) async {
    _p = p;
    acik.value = p.getBool(ayarAnahtari) ?? true;
    final h = p.getString(onbellekAnahtari);
    if (h != null) {
      try {
        _yanit = SimgeYaniti.coz(jsonDecode(h));
      } catch (_) {}
    }
    _karar();
    if (!_platformVar) return;
    _dinleyici ??= AppLifecycleListener(
      onResume: () {
        _karar();
        unawaited(kontrol());
      },
      // Android: başlatıcı simgesi uygulama arka plana geçince değişir.
      onPause: () {
        if (_android) unawaited(_uygula());
      },
      onHide: () {
        if (_android) unawaited(_uygula());
      },
    );
    try {
      _surum = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    unawaited(kontrol());
  }

  /// Sunucuya sor (son kontrolden kontrol_sn geçtiyse ya da [zorla]).
  static Future<void> kontrol({bool zorla = false}) async {
    final p = _p;
    if (p == null || _soruluyor) return;
    final simdi = _saat();
    final son = p.getInt(kontrolAnahtari);
    final aralik = (_yanit?.kontrolSn ?? varsayilanKontrolSn) * 1000;
    if (!zorla && son != null && simdi.millisecondsSinceEpoch - son < aralik && simdi.millisecondsSinceEpoch >= son) return;
    _soruluyor = true;
    try {
      final platform = kIsWeb ? 'web' : Platform.isIOS ? 'ios' : Platform.isAndroid ? 'android' : Platform.isMacOS ? 'macos' : 'diger';
      final uri = Uri.parse(uc).replace(queryParameters: {'uygulama': 'patron', 'platform': platform, 'surum': _surum});
      final y = SimgeYaniti.coz(await _getir(uri));
      if (y == null) return;
      _yanit = y;
      await p.setString(onbellekAnahtari, jsonEncode(y.json()));
      await p.setInt(kontrolAnahtari, simdi.millisecondsSinceEpoch);
      _karar();
    } catch (e) {
      // Sessiz: çevrimdışında önbellekteki yanıt geçerli kalır.
      debugPrint('özel gün simgesi sorulamadı: $e');
    } finally {
      _soruluyor = false;
    }
  }

  /// Ayarlar › "Özel gün simgeleri".
  static Future<void> ayarDegistir(bool deger) async {
    acik.value = deger;
    await _p?.setBool(ayarAnahtari, deger);
    _karar();
  }

  static void _karar() {
    final t = etkinTema(ayarAcik: acik.value, yanit: _yanit, simdi: _saat());
    logoTemasi.value = t != 'varsayilan' && _yanit?.logo == true ? t : null;
    // Hiç yanıt yoksa (ilk açılış, önbellek yok) sunucuyu bekle: cihazdaki
    // simgeye dokunma (gereksiz geçiş / iOS uyarısı olmasın).
    if (_yanit == null && acik.value) return;
    _iste(t);
  }

  /// Aynı tema tekrar istenirse hiçbir şey yapılmaz.
  static void _iste(String tema) {
    _istenen = normal(tema);
    if (!_platformVar || _istenen == _uygulanan) return;
    // Android: arka plana geçişi bekle (ön plandayken başlatıcı yenilemesi titretmesin).
    if (_android) return;
    unawaited(_uygula());
  }

  static Future<void> _uygula() async {
    if (_calisiyor || _istenen == _uygulanan) return;
    _calisiyor = true;
    final hedef = _istenen;
    try {
      final mevcut = await _uygulayici.mevcut();
      final tamam = mevcut == hedef || await _uygulayici.uygula(hedef);
      if (tamam) _uygulanan = hedef;
    } catch (e) {
      debugPrint('uygulama simgesi değiştirilemedi: $e');
    } finally {
      _calisiyor = false;
    }
    // Uygularken istek değiştiyse bir kez daha.
    if (_istenen != _uygulanan && _istenen != hedef && !_android) unawaited(_uygula());
  }

  static Future<Object?> _dioGetir(Uri uri) async {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
      sendTimeout: const Duration(seconds: 5),
      responseType: ResponseType.json,
      headers: {'Accept': 'application/json', 'User-Agent': 'BamBumPOS-Patron/1.0 (Flutter)'},
    ));
    try {
      final r = await dio.getUri<Object?>(uri);
      final v = r.data;
      return v is String ? jsonDecode(v) : v;
    } finally {
      dio.close(force: true);
    }
  }

  /// Uygula ve bekle (testler için: Android arka plan beklemesi dahil).
  @visibleForTesting
  static Future<void> simdiUygula() => _uygula();

  @visibleForTesting
  static void testKur({
    SimgeUygulayici? uygulayici,
    Future<Object?> Function(Uri uri)? getir,
    DateTime Function()? saat,
    bool platformVar = true,
    bool android = false,
  }) {
    _uygulayici = uygulayici ?? _KanalUygulayici();
    _getir = getir ?? _dioGetir;
    _saat = saat ?? DateTime.now;
    _platformVar = platformVar;
    _android = android;
    _yanit = null;
    _istenen = 'varsayilan';
    _uygulanan = null;
    _calisiyor = false;
    _soruluyor = false;
    _p = null;
    acik.value = true;
    logoTemasi.value = null;
  }
}
