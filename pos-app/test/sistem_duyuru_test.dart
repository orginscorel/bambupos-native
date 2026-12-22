// Bakım duyurusu (1.2.180): yanıt çözümü, etkinlik ve çip metni.
import 'package:bambumpos_pos/core/sistem_duyuru.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final an = DateTime.parse('2026-12-22T21:00:00+03:00');
  Map<String, dynamic> d(int id, {String seviye = 'bakim', String? bas, String? bit}) =>
      {'id': id, 'seviye': seviye, 'baslik': 'B$id', 'mesaj': 'M$id', 'baslangic': bas, 'bitis': bit};

  test('boş / hatalı yanıt → yok', () {
    expect(ilkEtkinDuyuru(null, an), isNull);
    expect(ilkEtkinDuyuru({'message': 'not found'}, an), isNull);
    expect(ilkEtkinDuyuru({'duyurular': []}, an), isNull);
    expect(ilkEtkinDuyuru({'duyurular': ['x', 3]}, an), isNull);
  });

  test('bitişi geçmiş atlanır, ilk etkin gelir', () {
    final r = {
      'sunucu_zamani': '2026-12-22T21:00:00+03:00',
      'duyurular': [
        d(1, bit: '2026-12-22T20:00:00+03:00'),
        d(2, bas: '2026-12-23T02:00:00+03:00', bit: '2026-12-23T02:30:00+03:00'),
        d(3),
      ],
    };
    final x = ilkEtkinDuyuru(r, an)!;
    expect(x.id, 2);
    expect(x.cip(an), '5 saat sonra');
    expect(x.kritik, isFalse);
  });

  test('çip: şimdi / dk / saat / gün', () {
    SistemDuyurusu c(String? bas) => SistemDuyurusu.coz(d(1, bas: bas))!;
    expect(c(null).cip(an), 'Şimdi');
    expect(c('2026-12-22T20:59:00+03:00').cip(an), 'Şimdi');
    expect(c('2026-12-22T21:12:00+03:00').cip(an), '12 dk sonra');
    expect(c('2026-12-22T21:00:20+03:00').cip(an), '1 dk sonra');
    expect(c('2026-12-22T22:40:00+03:00').cip(an), '2 saat sonra');
    expect(c('2026-12-25T21:00:00+03:00').cip(an), '3 gün sonra');
  });

  test('kritik seviye', () {
    expect(SistemDuyurusu.coz(d(9, seviye: 'kritik'))!.kritik, isTrue);
    expect(SistemDuyurusu.coz({'id': 1, 'baslik': '', 'mesaj': ''}), isNull);
  });
}
