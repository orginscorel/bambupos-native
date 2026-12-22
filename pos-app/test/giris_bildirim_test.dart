// Giriş ekranı bildirimleri (1.2.181): yanıt çözümü.
import 'package:bambumpos_pos/core/giris_bildirim.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('boş / hatalı yanıt → liste boş, 45 sn', () {
    for (final r in [null, 'x', {'message': 'Unauthenticated.'}, {'toplam': 3, 'bildirimler': []}]) {
      final c = girisBildirimleriniCoz(r);
      expect(c.liste, isEmpty);
      expect(c.toplam, 0);
      expect(c.yoklamaSn, 45);
    }
  });

  test('satırlar, toplam ve yoklama aralığı', () {
    final c = girisBildirimleriniCoz({
      'toplam': 12,
      'bildirimler': [
        {'tur': 'uyari', 'ikon': 'bell', 'baslik': 'Garson çağrısı', 'alt': 'Bahçe 2', 'saat': '13:44', 'zaman': '2026-12-22T13:44:00+03:00'},
        {'tur': 'bilgi', 'ikon': 'qr', 'baslik': '', 'alt': 'başlıksız atlanır'},
        'bozuk',
        {'tur': 'uyari', 'ikon': 'box', 'baslik': 'Stok azaldı', 'alt': '4 stok kartı kritik seviyede', 'saat': '', 'zaman': null},
      ],
      'yoklama_sn': 5,
    });
    expect(c.liste.map((b) => b.baslik), ['Garson çağrısı', 'Stok azaldı']);
    expect(c.liste.first.uyari, isTrue);
    expect(c.liste.last.saat, '');
    expect(c.toplam, 12);
    expect(c.yoklamaSn, 15); // alt sınır
  });

  test('toplam satır sayısından küçükse satır sayısı', () {
    final c = girisBildirimleriniCoz({
      'toplam': 0,
      'bildirimler': [
        {'tur': 'bilgi', 'ikon': 'bike', 'baslik': 'Getir siparişi'},
      ],
    });
    expect(c.toplam, 1);
  });
}
