// ÖZEL GÜN TEMASI — ALANLAR (2026-12-24).
//
// PIN ekranı temasıyla (pin_temasi.dart) aynı ayar, alanlara bölünmüş: sunucu oturum
// yanıtında `ozel_gun_temasi`, müşteri ekranı ucunda `ozel_gun` gönderir:
//
//   {"tema":"yilbasi","ogeler":{…},"kar_yogunluk":"orta","durgun":false,"surum":"…",
//    "alanlar":{"pin":true,"musteri_ekrani":true,"ust_alt":true}}   ya da {"tema":"standart"}
//
// `alanlar` yoksa (eski sunucu) müşteri ekranı ve üst/alt bölüm KAPALI sayılır
// (PIN yalnız `pin_temasi`'nden çizilir — geriye uyum). İşletme kapatması, yönetimden
// kapatma ya da tarih bitişi sunucuda standart döndürür → her yer kendiliğinden standart.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pin_temasi.dart';

@immutable
class OzelGunTemasi {
  const OzelGunTemasi._(this.tema, this.alanlar);

  static const standart = OzelGunTemasi._(PinTemasi.standart, <String>{});

  static const alanAdlari = ['pin', 'musteri_ekrani', 'ust_alt'];
  static const onbellekAnahtari = 'ozel_gun_temasi';

  /// Süsleme ayarı (öğeler, yoğunluk, durgun) — PIN temasıyla aynı nesne.
  final PinTemasi tema;
  final Set<String> alanlar;

  bool get etkin => tema.etkin && alanlar.isNotEmpty;

  /// [alan] açıksa tema, değilse standart.
  PinTemasi alan(String alan) => tema.etkin && alanlar.contains(alan) ? tema : PinTemasi.standart;

  static OzelGunTemasi coz(Object? v) {
    if (v is String) {
      try {
        v = jsonDecode(v);
      } catch (_) {
        return standart;
      }
    }
    if (v is! Map) return standart;
    final t = PinTemasi.coz(v);
    if (!t.etkin) return standart;
    final ham = v['alanlar'];
    if (ham is! Map) return standart; // eski sunucu: yalnız PIN (pin_temasi)
    final a = <String>{};
    for (final k in alanAdlari) {
      final d = ham[k];
      if (d == true || d == 1 || d == '1' || d == 'true') a.add(k);
    }
    return a.isEmpty ? standart : OzelGunTemasi._(t, a);
  }

  Map<String, Object> toJson() => etkin ? {...tema.toJson(), 'alanlar': {for (final k in alanAdlari) k: alanlar.contains(k)}} : {'tema': 'standart'};

  @override
  bool operator ==(Object other) => other is OzelGunTemasi && other.tema == tema && setEquals(other.alanlar, alanlar);

  @override
  int get hashCode => Object.hash(tema, Object.hashAllUnordered(alanlar));

  /// Ana ekran: oturumdan gelen son değer.
  static final guncel = ValueNotifier<OzelGunTemasi>(standart);

  /// POS üst bölüm / alt şerit süsü (alan `ust_alt`).
  static final ustAlt = ValueNotifier<PinTemasi>(PinTemasi.standart);

  static void _yay(OzelGunTemasi t) {
    guncel.value = t;
    ustAlt.value = t.alan('ust_alt');
  }

  /// Açılışta (runApp'ten önce): son bilinen değer (çevrimdışı / ilk kare).
  static Future<void> kur() async {
    try {
      final p = await SharedPreferences.getInstance();
      _yay(coz(p.getString(onbellekAnahtari)));
    } catch (_) {}
  }

  /// Oturum yanıtı `ozel_gun_temasi` (alan yoksa — eski sunucu — standart). Değiştiyse true.
  static bool sunucudan(Object? v) {
    final t = coz(v);
    if (t == guncel.value) return false;
    _yay(t);
    SharedPreferences.getInstance().then((p) => p.setString(onbellekAnahtari, jsonEncode(t.toJson()))).ignore();
    return true;
  }
}
