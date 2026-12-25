import 'package:bambumpos_pos/core/pin_temasi.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('PinTemasi.coz', () {
    test('alan yok / null / bozuk = standart', () {
      expect(PinTemasi.coz(null), PinTemasi.standart);
      expect(PinTemasi.coz('bozuk{'), PinTemasi.standart);
      expect(PinTemasi.coz(42), PinTemasi.standart);
      expect(PinTemasi.coz(const {}), PinTemasi.standart);
      expect(PinTemasi.coz(const {'tema': 'standart'}).etkin, isFalse);
    });

    test('bilinmeyen tema = standart', () {
      expect(PinTemasi.coz(const {'tema': 'ramazan', 'ogeler': {'kar': true}}), PinTemasi.standart);
    });

    test('yılbaşı: ogeler eksikse hepsi açık, yoğunluk varsayılan orta', () {
      final t = PinTemasi.coz(const {'tema': 'yilbasi'});
      expect(t.etkin, isTrue);
      expect(t.ogeler, PinTemasi.yilbasiOgeleri.toSet());
      expect(t.karTaban, 90);
      expect(t.durgun, isFalse);
    });

    test('yılbaşı: kapalı öğeler, yoğunluk, durgun', () {
      final t = PinTemasi.coz(const {
        'tema': 'yilbasi',
        'ogeler': {'kar': true, 'isik': false, 'kardan': 0, 'noel': true, 'sapka': false},
        'kar_yogunluk': 'cok',
        'durgun': true,
        'surum': 'ab12',
      });
      expect(t.oge('kar'), isTrue);
      expect(t.oge('isik'), isFalse);
      expect(t.oge('kardan'), isFalse);
      expect(t.oge('ortu'), isTrue); // alan yok → açık
      expect(t.karTaban, 160);
      expect(t.durgun, isTrue);
      expect(PinTemasi.coz(t.toJson()), t); // önbellek gidiş-dönüş
      expect(PinTemasi.coz(const {'tema': 'yilbasi', 'kar_yogunluk': 'az'}).karTaban, 40);
    });
  });

  test('sunucudan: önbelleğe yazar, kur son bilineni okur', () async {
    SharedPreferences.setMockInitialValues({});
    PinTemasi.sunucudan(const {'tema': 'yilbasi', 'kar_yogunluk': 'az'});
    expect(PinTemasi.guncel.value.etkin, isTrue);
    await Future<void>.delayed(Duration.zero);
    PinTemasi.guncel.value = PinTemasi.standart;
    await PinTemasi.kur();
    expect(PinTemasi.guncel.value.karTaban, 40);
    PinTemasi.sunucudan(null); // eski sunucu / alan yok → standart
    expect(PinTemasi.guncel.value, PinTemasi.standart);
  });

  test('renk tonu (2026-12-25): geçerli ton çözülür, eksik/bozuk renk yok sayılır, JSON gidiş-dönüş', () {
    const k = {'ad': 'kirmizi', 'z1': '#ee163b', 'z2': '#c8042e', 'z3': '#b80129', 'parlak': '#f0143c',
      'arka1': '#6e021b', 'arka2': '#5a0117', 'arka3': '#3f010f', 'koyu_alt': '#2a000a',
      'marka': '#cb3441', 'marka2': '#e4173d', 'koyu': '#a3122a', 'acik': '#fde4e7', 'soluk': '#f2a1ab'};
    final t = PinTemasi.coz(const {'tema': 'yilbasi', 'ton': k});
    expect(t.ton?.ad, 'kirmizi');
    expect(t.ton!.marka, const Color(0xFFCB3441));
    expect(PinTemasi.coz(t.toJson()), t);
    expect(PinTemasi.coz(t.toJson()).ton?.marka, const Color(0xFFCB3441));
    expect(PinTemasi.coz(const {'tema': 'yilbasi'}).ton, isNull);
    expect(PinTemasi.coz({'tema': 'yilbasi', 'ton': {...k, 'marka': 'kirmizi'}}).ton, isNull);
    expect(PinTemasi.coz({'tema': 'yilbasi', 'ton': {...k}..remove('soluk')}).ton, isNull);
    expect(PinTemasi.coz(const {'tema': 'yilbasi', 'ton': k}) == PinTemasi.coz(const {'tema': 'yilbasi'}), isFalse);
  });
}
