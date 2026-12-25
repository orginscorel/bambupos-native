// PIN EKRANI TEMASI (2026-12-24).
//
// BamBumPOS yönetimi (Yönetim › Ayarlar › PIN ekranı teması) yılbaşı gibi özel
// günlerde PIN ekranına süs katmanı açar. Sunucu oturum yanıtında `pin_temasi`
// nesnesini gönderir; çizim tamamen uygulamada (vektör, resim varlığı yok) —
// açıp kapamak için uygulama güncellemesi gerekmez. Son değer cihazda
// önbelleklenir: çevrimdışıyken ve açılışın ilk karesinde son bilinen tema.
//
//   {"tema":"standart"}  ya da
//   {"tema":"yilbasi","ogeler":{"kar":true,"isik":true,"kardan":true,"noel":true,
//    "sapka":true,"ortu":true},"kar_yogunluk":"az|orta|cok","durgun":false,"surum":"…"}
//
// Bilinmeyen tema adı (yeni sunucu, eski uygulama) = standart. Yeni tema:
// [bilinenTemalar]'a ad + pin_temasi_katmani.dart'ta çizici.
//
// ÖZEL GÜN v3 (2026-12-25, SOZLESME.md): yeni temalar (ramazan, bayramlar, milli günler, anma,
// sevgililer, 8 Mart, kahve, öğretmenler) aynı nesneyle gelir; ek alanlar:
//   "gorunum" çizim takımı (yoksa temadan türetilir; bilinmeyen = standart),
//   "ogeler"  ROL anahtarları zincir/tane/rozet/kose/gezen (yoksa açık; yılbaşında eski anahtarlar da),
//   "metin"   {selam, kisa, serit} (müşteri ekranı karşılama satırı, POS işletme kartı, alt şerit).
// Çizim: ozel_gun_cizim.dart (yılbaşı yolu değişmedi).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:shared_preferences/shared_preferences.dart';

@immutable
class PinTemasi {
  const PinTemasi._(this.tema, this.ogeler, this.karTaban, this.durgun, this.surum, [this.ton, this.gorunum = 'yilbasi', this.metin = const {}]);

  static const standart = PinTemasi._('standart', <String>{}, 0, false, '', null, 'standart');

  /// Bu sürümün çizebildiği temalar.
  static const bilinenTemalar = {
    'yilbasi', 'ramazan', 'ramazan_bayrami', 'kurban', 'nisan23', 'mayis19', 'agustos30', 'ekim29', //
    'kasim10', 'sevgililer', 'kadinlar8', 'kahve1', 'ogretmen24',
  };

  /// Çizim takımları (sunucu `gorunum`). Milli bayramlar (19 Mayıs / 30 Ağustos / 29 Ekim) tek takım.
  static const bilinenGorunumler = {'yilbasi', 'ramazan', 'ramazan_bayrami', 'kurban', 'nisan23', 'milli', 'kasim10', 'sevgililer', 'kadinlar8', 'kahve1', 'ogretmen24'};

  /// `gorunum` gelmezse temadan.
  static String varsayilanGorunum(String tema) => const {'mayis19': 'milli', 'agustos30': 'milli', 'ekim29': 'milli'}[tema] ?? tema;

  /// Rol öğeleri (yeni temalar; yoksa açık).
  static const rolOgeleri = ['zincir', 'tane', 'rozet', 'kose', 'gezen'];

  /// `metin` alanları.
  static const metinAlanlari = ['selam', 'kisa', 'serit'];

  /// Yılbaşı öğeleri (sunucu `ogeler` göndermezse hepsi açık).
  static const yilbasiOgeleri = ['kar', 'isik', 'kardan', 'noel', 'sapka', 'ortu'];

  /// 1366×768 alan için kar tanesi sayısı (önizlemeyle aynı: az 40, orta 90, çok 160).
  static const karYogunluklari = {'az': 40, 'orta': 90, 'cok': 160};

  static const onbellekAnahtari = 'pin_temasi';

  final String tema;
  final Set<String> ogeler;
  final int karTaban;

  /// İşletme "Tüm animasyonlar kapalı" (sunucu); uygulama ayrıca kendi durumuna bakar.
  final bool durgun;
  final String surum;

  /// RENK TONU (2026-12-25): işletmenin seçtiği ton (yalnız tema yayındayken gelir; varsayılanda null).
  /// PIN / kilit ekranının zemin + vurgu rengi ve müşteri ekranının köşesi buna uyar.
  final PinTonu? ton;

  /// Çizim takımı ([bilinenGorunumler]); standartta 'standart'.
  final String gorunum;

  /// Sunucu metinleri (selam / kisa / serit); olmayan alan yok.
  final Map<String, String> metin;

  String? get metinSelam => metin['selam'];
  String? get metinKisa => metin['kisa'];
  String? get metinSerit => metin['serit'];

  bool get etkin => tema != 'standart';
  bool oge(String ad) => ogeler.contains(ad);

  /// Sunucu nesnesini çözer; geçersiz / bilinmeyen her şey = standart.
  static PinTemasi coz(Object? v) {
    if (v is String) {
      try {
        v = jsonDecode(v);
      } catch (_) {
        return standart;
      }
    }
    if (v is! Map) return standart;
    final tema = v['tema'];
    if (tema is! String || !bilinenTemalar.contains(tema)) return standart;
    final gh = v['gorunum'];
    final String gorunum;
    if (gh == null || gh == '') {
      gorunum = varsayilanGorunum(tema);
    } else if (gh is String && bilinenGorunumler.contains(gh)) {
      gorunum = gh;
    } else {
      return standart; // bu sürümün çizemediği görünüm
    }
    final ham = v['ogeler'];
    final ogeler = <String>{};
    for (final o in [if (gorunum == 'yilbasi') ...yilbasiOgeleri, ...rolOgeleri]) {
      final d = ham is Map ? ham[o] : null;
      // Alan yoksa açık; açıkça false/0 ise kapalı.
      if (d == null || d == true || d == 1 || d == '1' || d == 'true') ogeler.add(o);
    }
    final yog = karYogunluklari[v['kar_yogunluk']] ?? karYogunluklari['orta']!;
    // 10 Kasım anma: hiç hareket yok (sunucu da gönderir; burada güvence).
    final durgun = v['durgun'] == true || v['durgun'] == 1 || gorunum == 'kasim10';
    final mh = v['metin'];
    final metin = <String, String>{
      if (mh is Map)
        for (final k in metinAlanlari)
          if (mh[k] is String && (mh[k] as String).trim().isNotEmpty) k: (mh[k] as String).trim(),
    };
    return PinTemasi._(tema, ogeler, yog, durgun, (v['surum'] ?? '').toString(), PinTonu.coz(v['ton']), gorunum, metin);
  }

  Map<String, Object> toJson() => etkin
      ? {
          'tema': tema,
          'gorunum': gorunum,
          'ogeler': {for (final o in [if (gorunum == 'yilbasi') ...yilbasiOgeleri, ...rolOgeleri]) o: ogeler.contains(o)},
          'kar_yogunluk': karYogunluklari.entries.firstWhere((e) => e.value == karTaban, orElse: () => const MapEntry('orta', 90)).key,
          'durgun': durgun,
          'surum': surum,
          if (metin.isNotEmpty) 'metin': metin,
          if (ton != null) 'ton': ton!.toJson(),
        }
      : {'tema': 'standart'};

  @override
  bool operator ==(Object other) =>
      other is PinTemasi &&
      other.tema == tema &&
      other.gorunum == gorunum &&
      setEquals(other.ogeler, ogeler) &&
      other.karTaban == karTaban &&
      other.durgun == durgun &&
      other.surum == surum &&
      other.ton?.ad == ton?.ad &&
      mapEquals(other.metin, metin);

  @override
  int get hashCode => Object.hash(tema, gorunum, Object.hashAllUnordered(ogeler), karTaban, durgun, surum, ton?.ad, Object.hashAll(metin.values));

  /// PIN ekranı dinler.
  static final guncel = ValueNotifier<PinTemasi>(standart);

  /// Açılışta (runApp'ten önce): son bilinen tema.
  static Future<void> kur() async {
    try {
      final p = await SharedPreferences.getInstance();
      guncel.value = coz(p.getString(onbellekAnahtari));
    } catch (_) {}
  }

  /// Oturum yanıtı `pin_temasi` (alan yoksa — eski sunucu — standart).
  static void sunucudan(Object? v) {
    final t = coz(v);
    if (t == guncel.value) return;
    guncel.value = t;
    SharedPreferences.getInstance().then((p) => p.setString(onbellekAnahtari, jsonEncode(t.toJson()))).ignore();
  }
}

/// RENK TONU (2026-12-25) — sunucu `ton` nesnesi:
/// {ad, z1, z2, z3, parlak, arka1, arka2, arka3, koyu_alt, marka, marka2, koyu, acik, soluk} (#rrggbb).
/// Eksik / bozuk renk varsa ton yok sayılır (ekran bugünkü mor görünümde kalır).
@immutable
class PinTonu {
  const PinTonu._(this.ad, this._r, this._h);

  static const alanlar = ['z1', 'z2', 'z3', 'parlak', 'arka1', 'arka2', 'arka3', 'koyu_alt', 'marka', 'marka2', 'koyu', 'acik', 'soluk'];

  final String ad;
  final Map<String, Color> _r;
  final Map<String, String> _h;

  Color get z1 => _r['z1']!;
  Color get z2 => _r['z2']!;
  Color get z3 => _r['z3']!;
  Color get parlak => _r['parlak']!;
  Color get arka1 => _r['arka1']!;
  Color get arka2 => _r['arka2']!;
  Color get arka3 => _r['arka3']!;
  Color get koyuAlt => _r['koyu_alt']!;
  Color get marka => _r['marka']!;
  Color get marka2 => _r['marka2']!;
  Color get koyu => _r['koyu']!;
  Color get acik => _r['acik']!;
  Color get soluk => _r['soluk']!;

  static final _hex = RegExp(r'^#[0-9a-fA-F]{6}$');

  static PinTonu? coz(Object? v) {
    if (v is! Map) return null;
    final ad = v['ad'];
    if (ad is! String || ad.isEmpty) return null;
    final r = <String, Color>{}, hx = <String, String>{};
    for (final k in alanlar) {
      final h = v[k];
      if (h is! String || !_hex.hasMatch(h)) return null;
      r[k] = Color(int.parse('FF${h.substring(1)}', radix: 16));
      hx[k] = h;
    }
    return PinTonu._(ad, r, hx);
  }

  Map<String, String> toJson() => {'ad': ad, ..._h};
}
