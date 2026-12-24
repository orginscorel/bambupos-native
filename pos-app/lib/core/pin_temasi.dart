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
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

@immutable
class PinTemasi {
  const PinTemasi._(this.tema, this.ogeler, this.karTaban, this.durgun, this.surum);

  static const standart = PinTemasi._('standart', <String>{}, 0, false, '');

  /// Bu sürümün çizebildiği temalar.
  static const bilinenTemalar = {'yilbasi'};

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
    final ham = v['ogeler'];
    final ogeler = <String>{};
    for (final o in yilbasiOgeleri) {
      final d = ham is Map ? ham[o] : null;
      // Alan yoksa açık; açıkça false/0 ise kapalı.
      if (d == null || d == true || d == 1 || d == '1' || d == 'true') ogeler.add(o);
    }
    final yog = karYogunluklari[v['kar_yogunluk']] ?? karYogunluklari['orta']!;
    final durgun = v['durgun'] == true || v['durgun'] == 1;
    return PinTemasi._(tema, ogeler, yog, durgun, (v['surum'] ?? '').toString());
  }

  Map<String, Object> toJson() => etkin
      ? {
          'tema': tema,
          'ogeler': {for (final o in yilbasiOgeleri) o: ogeler.contains(o)},
          'kar_yogunluk': karYogunluklari.entries.firstWhere((e) => e.value == karTaban, orElse: () => const MapEntry('orta', 90)).key,
          'durgun': durgun,
          'surum': surum,
        }
      : {'tema': 'standart'};

  @override
  bool operator ==(Object other) =>
      other is PinTemasi && other.tema == tema && setEquals(other.ogeler, ogeler) && other.karTaban == karTaban && other.durgun == durgun && other.surum == surum;

  @override
  int get hashCode => Object.hash(tema, Object.hashAllUnordered(ogeler), karTaban, durgun, surum);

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
