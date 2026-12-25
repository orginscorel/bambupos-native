import 'dart:convert';

import 'package:bambumpos_pos/core/pin_temasi.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ozel_gun_veri.dart';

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
      expect(PinTemasi.coz(const {'tema': 'cadilar_bayrami', 'ogeler': {'kar': true}}), PinTemasi.standart);
    });

    test('yılbaşı: ogeler eksikse hepsi açık, yoğunluk varsayılan orta', () {
      final t = PinTemasi.coz(const {'tema': 'yilbasi'});
      expect(t.etkin, isTrue);
      expect(t.ogeler, {...PinTemasi.yilbasiOgeleri, ...PinTemasi.rolOgeleri});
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

  group('özel gün v3 (2026-12-25)', () {
    test('yeni temalar çözülür: görünüm, roller (yoksa açık), metin, ton; JSON gidiş-dönüş', () {
      for (final MapEntry(key: ad, value: v) in ozelGunTemalari.entries) {
        final t = PinTemasi.coz(v);
        expect(t.etkin, isTrue, reason: ad);
        expect(t.tema, ad);
        expect(t.gorunum, ad == 'ekim29' ? 'milli' : ad);
        expect(t.ogeler, PinTemasi.rolOgeleri.toSet(), reason: ad);
        expect(t.metinSelam, (v['metin'] as Map)['selam']);
        expect(t.metinKisa, (v['metin'] as Map)['kisa']);
        expect(t.metinSerit, (v['metin'] as Map)['serit']);
        expect(t.ton?.ad, 'tema');
        expect(PinTemasi.coz(t.toJson()), t, reason: ad);
        expect(PinTemasi.coz(jsonEncode(t.toJson())).metin, t.metin);
      }
    });

    test('görünüm yoksa temadan türetilir (milli bayramlar tek takım)', () {
      for (final ad in ['mayis19', 'agustos30', 'ekim29']) {
        expect(PinTemasi.coz({'tema': ad}).gorunum, 'milli');
      }
      expect(PinTemasi.coz(const {'tema': 'ramazan'}).gorunum, 'ramazan');
      expect(PinTemasi.coz(const {'tema': 'yilbasi'}).gorunum, 'yilbasi');
      expect(PinTemasi.coz(const {'tema': 'ekim29', 'gorunum': 'milli'}).gorunum, 'milli');
    });

    test('bilinmeyen görünüm = standart', () {
      expect(PinTemasi.coz(const {'tema': 'ramazan', 'gorunum': 'uzay'}), PinTemasi.standart);
      expect(PinTemasi.coz(const {'tema': 'ekim29', 'gorunum': 42}), PinTemasi.standart);
      expect(PinTemasi.coz(const {'tema': 'yilbasi', 'gorunum': 'yeni_yil_v9'}), PinTemasi.standart);
    });

    test('rol öğeleri: kapalı olanlar, metin boş alanları yok sayılır', () {
      final t = PinTemasi.coz(const {
        'tema': 'sevgililer',
        'ogeler': {'zincir': false, 'tane': true, 'rozet': 0, 'kose': '1'},
        'metin': {'selam': '  ', 'kisa': 'Sevgililer Günü', 'serit': 5},
      });
      expect(t.oge('zincir'), isFalse);
      expect(t.oge('rozet'), isFalse);
      expect(t.oge('tane'), isTrue);
      expect(t.oge('kose'), isTrue);
      expect(t.oge('gezen'), isTrue); // alan yok → açık
      expect(t.metin, {'kisa': 'Sevgililer Günü'});
      expect(t.metinSelam, isNull);
      expect(t.ton, isNull); // ton yok → bugünkü mor
    });

    test('10 Kasım her zaman durgun', () {
      expect(PinTemasi.coz(const {'tema': 'kasim10', 'durgun': false}).durgun, isTrue);
      expect(PinTemasi.coz(const {'tema': 'ramazan'}).durgun, isFalse);
    });

    test('yılbaşı eski anahtarlarla aynen; eşitlik görünüm / metin / ton farkını görür', () {
      final y = PinTemasi.coz(const {'tema': 'yilbasi', 'ogeler': {'kar': true, 'isik': false}});
      expect(y.oge('kar'), isTrue);
      expect(y.oge('isik'), isFalse);
      expect(y.oge('sapka'), isTrue);
      expect(y.metin, isEmpty);
      expect(PinTemasi.coz(y.toJson()), y);
      final a = PinTemasi.coz(ozelGunTemalari['ramazan']);
      expect(a == PinTemasi.coz({...ozelGunTemalari['ramazan']!, 'metin': {'selam': 'Başka'}}), isFalse);
      expect(a == PinTemasi.coz({...ozelGunTemalari['ramazan']!, 'gorunum': 'kurban'}), isFalse);
      expect(a == PinTemasi.coz({...ozelGunTemalari['ramazan']!}..remove('ton')), isFalse);
      expect(a == PinTemasi.coz({...ozelGunTemalari['ramazan']!}), isTrue);
    });
  });
}
