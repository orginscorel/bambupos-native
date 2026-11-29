// Cihaz ayarları (PIN / boşta kilit) ve ekran yönetimi — sunucu paketinin
// okunması. Ayar yoksa null: uygulama bugünkü kurallarla çalışır.
import 'package:bambumpos_pos/core/modeller.dart';
import 'package:flutter_test/flutter_test.dart';

Oturum _o(String istasyon, [Map<String, dynamic>? ayarlar]) => Oturum({
      'cihaz': {'istasyon': istasyon},
      if (ayarlar != null) 'ayarlar': ayarlar,
    });

void main() {
  group('cihazKilit', () {
    test('ayar yoksa null (bugünkü davranış)', () {
      expect(_o('kasa').cihazKilit, isNull);
      expect(_o('order_entry', {'masa_sekme_sirasi': 'durum_once'}).cihazKilit, isNull);
      expect(_o('kitchen', {'cihaz_kilit': null}).cihazKilit, isNull);
    });

    test('yalnız kendi grubunun ayarını okur', () {
      final a = {
        'cihaz_kilit': {
          'kasa': {'mod': 'kilitle', 'dakika': 5},
          'hazirlik': {'mod': 'kapali'},
        },
      };
      final k = _o('kasa', a).cihazKilit!;
      expect(k.mod, 'kilitle');
      expect(k.dakika, 5);
      expect(_o('order_entry', a).cihazKilit, isNull);
      final h = _o('barista', a).cihazKilit!;
      expect(h.mod, 'kapali');
      expect(h.dakika, isNull);
    });

    test('tanınmayan mod yok sayılır, istasyonsuz cihaz etkilenmez', () {
      expect(_o('order_entry', {'cihaz_kilit': {'siparis': {'mod': 'bilinmez', 'dakika': 10}}}).cihazKilit!.mod, isNull);
      expect(_o('', {'cihaz_kilit': {'hazirlik': {'mod': 'kapali'}}}).cihazKilit, isNull);
    });
  });

  group('ekranTuru', () {
    final a = {
      'ekran_duzeni': {
        'turler': {
          'kucuk': {'sutun': 5, 'boyut': 'komp', 'gorsel': 'oto'},
          'genis': {'sutun': 0, 'boyut': 'oto', 'gorsel': 'oto'},
        },
        'sinirlar': {
          'telefon': {'min': 0, 'max': 639},
          'kucuk': {'min': 640, 'max': 1279},
          'genis': {'min': 1536, 'max': null},
        },
      },
    };
    test('ayar yoksa null', () => expect(_o('kasa').ekranTuru(1024), isNull));
    test('genişliğe göre tür', () {
      final t = _o('order_entry', a).ekranTuru(1024)!;
      expect(t.sutun, 5);
      expect(t.boyut, 'komp');
      expect(_o('order_entry', a).ekranTuru(1279.5)!.sutun, 5);
      expect(_o('order_entry', a).ekranTuru(1600)!.sutun, 0);
      expect(_o('order_entry', a).ekranTuru(400), isNull);
    });
  });
}
