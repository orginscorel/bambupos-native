import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';

import '../ortak/dogum_gunu_penceresi.dart';
import 'api.dart';
import 'bicim.dart';
import 'demo_veri.dart' show demoKipi;
import 'durum.dart';
import 'hesaplar.dart';

/// DOĞUM GÜNÜ KUTLAMASI (2026-12-22, sözleşme /root/work/dogum-gunu/SOZLESME.md).
///
/// Sunucu kutlama nesnesi:
/// {"kutla":true,"ad":"Ayşe","tam_ad":"Ayşe Yılmaz","yas":27,"baslik":"…","mesaj":"…",
///  "imza":"Lotus Kafe ailesi","ust_yazi":"Doğum günün kutlu olsun","tarih":"2026-12-22"}
/// Kutlama yoksa {"kutla":false} (bugün gösterildiyse ayrıca "goruldu":true).
class Kutlama {
  const Kutlama({
    required this.baslik,
    this.mesaj = '',
    this.ad = '',
    this.tamAd = '',
    this.yas = 0,
    this.imza = '',
    this.ustYazi = varsayilanUstYazi,
    this.tarih = '',
  });

  static const varsayilanUstYazi = 'Doğum günün kutlu olsun';

  final String baslik;
  final String mesaj;
  final String ad;
  final String tamAd;

  /// 0 = bilinmiyor (yaş hapı gizlenir).
  final int yas;
  final String imza;
  final String ustYazi;

  /// Sunucunun günü (Europe/Istanbul, YYYY-AA-GG); boş olabilir.
  final String tarih;

  /// Savunmalı çözümleme: biçim bozuksa / kutla:true değilse null.
  static Kutlama? coz(Object? ham) {
    if (ham is! Map) return null;
    if (!ham.b('kutla')) return null;
    return _alanlardan(ham);
  }

  /// Bildirim verisinden (data) ya da başlık/gövdeden yedek kutlama — bildirime
  /// dokunulduğunda sunucu "bugün gösterildi" derse bile pencere açılsın.
  static Kutlama yedek(Map<String, dynamic> bildirim) {
    final d = bildirim.m('data');
    final k = _alanlardan({
      ...d,
      if (d.s('baslik').isEmpty) 'baslik': bildirim.s('title'),
      if (d.s('mesaj').isEmpty) 'mesaj': bildirim.s('body'),
    });
    return k;
  }

  static Kutlama _alanlardan(Map ham) {
    final ad = ham.s('ad').trim();
    final yas = ham.i('yas');
    return Kutlama(
      baslik: ham.s('baslik').trim().ifBosIse(ad.isEmpty ? 'İyi ki doğdun!' : 'İyi ki doğdun, $ad!'),
      mesaj: ham.s('mesaj').trim(),
      ad: ad,
      tamAd: ham.s('tam_ad').trim(),
      yas: yas > 0 && yas < 130 ? yas : 0,
      imza: ham.s('imza').trim(),
      ustYazi: ham.s('ust_yazi').trim().ifBosIse(varsayilanUstYazi),
      tarih: ham.s('tarih').trim(),
    );
  }
}

extension on String {
  String ifBosIse(String yedek) => isEmpty ? yedek : this;
}

/// Açılışta / öne gelişte sorar; kutlama varsa pencereyi açar ve gösterildi bildirir.
/// Hesap (işletme) başına günde bir kez: yerel işaret + sunucu 'patron' kanalı kaydı.
class DogumGunu {
  DogumGunu._();

  static const kanal = 'patron';
  static bool _mesgul = false;

  /// Bu oturumda açılan pencereler ('hesap|gün'): sunucu yanıtı gecikse bile ikinci kez açılmaz.
  static final _acilan = <String>{};

  /// Testlerde pencere yerine sayaç / sahte açıcı.
  @visibleForTesting
  static Future<void> Function(Kutlama k)? acici;

  @visibleForTesting
  static void sifirla() {
    _acilan.clear();
    _mesgul = false;
  }

  static String _bugun() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  static String get _anahtar => 'dogum_gunu_goruldu:${Hesaplar.aktifId}';
  static String get _nesneAnahtar => 'dogum_gunu_nesne:${Hesaplar.aktifId}';

  /// Bugün gösterilen kutlama nesnesi (yoksa / eskiyse null).
  static Kutlama? _sakli() {
    try {
      final k = Kutlama.coz(jsonDecode(Uyg.tercih.getString(_nesneAnahtar) ?? ''));
      return k != null && k.tarih == _bugun() ? k : null;
    } catch (_) {
      return null;
    }
  }

  static bool get bugunGosterildi => Uyg.tercih.getString(_anahtar) == _bugun() || _acilan.contains('${Hesaplar.aktifId}|${_bugun()}');

  static bool bildirimMi(Map<String, dynamic> n) =>
      n.s('type') == 'dogum_gunu' || n.m('data').s('tur') == 'dogum_gunu' || n.s('tur') == 'dogum_gunu';

  /// Açılış / öne geliş / yeni doğum günü bildirimi: gerekiyorsa pencere.
  static Future<void> bak() async {
    if (demoKipi || _mesgul || bugunGosterildi) return;
    _mesgul = true;
    final hesap = Hesaplar.aktifId;
    try {
      final r = await Uyg.api.get('/api/v1/dogum-gunu/bugun', sorgu: const {'kanal': kanal});
      if (hesap != Hesaplar.aktifId) return; // bu arada işletme değişti
      final k = Kutlama.coz(r);
      if (k == null) {
        if (r is Map && r.b('goruldu')) await Uyg.tercih.setString(_anahtar, _bugun());
        return;
      }
      _acilan.add('$hesap|${_bugun()}');
      // Bildirime sonradan dokunulursa (sunucu artık kutla:false der) aynı kart açılsın.
      if (r is Map) unawaited(Uyg.tercih.setString(_nesneAnahtar, jsonEncode({...r, 'tarih': k.tarih.isEmpty ? _bugun() : k.tarih})));
      await _goster(k);
      unawaited(_goruldu(hesap));
    } on ApiHata {
      // Uç yoksa (eski sunucu) / ağ yoksa sessiz; sonraki açılışta.
    } catch (_) {
      // Biçim hatası pencereyi değil, yalnız kutlamayı atlar.
    } finally {
      _mesgul = false;
    }
  }

  /// Bildirime dokunuldu (Bildirimler listesi): sunucu nesnesi, yoksa bugün saklanan, yoksa bildirimin kendisi.
  static Future<void> bildirimdenAc(Map<String, dynamic> n) async {
    Kutlama? k;
    final hesap = Hesaplar.aktifId;
    try {
      k = Kutlama.coz(await Uyg.api.get('/api/v1/dogum-gunu/bugun', sorgu: const {'kanal': kanal}));
    } catch (_) {
      k = null;
    }
    final sunucudan = k != null;
    k ??= _sakli() ?? Kutlama.yedek(n);
    _acilan.add('$hesap|${_bugun()}');
    await _goster(k);
    if (sunucudan) unawaited(_goruldu(hesap));
  }

  static Future<void> _goster(Kutlama k) async {
    final a = acici;
    if (a != null) return a(k);
    final ctx = Uyg.navigator.currentState?.overlay?.context;
    if (ctx == null || !ctx.mounted) return;
    unawaited(kutlamaAc(ctx, k));
  }

  static Future<void> _goruldu(String hesap) async {
    try {
      await Uyg.api.post('/api/v1/dogum-gunu/goruldu', const {'kanal': kanal});
      if (hesap == Hesaplar.aktifId) await Uyg.tercih.setString(_anahtar, _bugun());
    } catch (_) {
      // Sunucu kaydı düşmezse: bu oturumda _acilan zaten tekrarı önler.
    }
  }
}
