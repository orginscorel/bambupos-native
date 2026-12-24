import 'package:bambumpos_pos/core/pin_temasi.dart';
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
}
