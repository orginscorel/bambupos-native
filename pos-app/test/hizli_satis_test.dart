// Hızlı satış saf hesapları — web (Index.vue, indirim.ts, etiket.ts, useTerazi.ts)
// ve sunucu (HizliSatisController::barkod) ile aynı sonuçları verdiği denetlenir.
import 'dart:convert';

import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_modeller.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_terazi.dart';
import 'package:flutter_test/flutter_test.dart';

HsUrun _u(int id, String ad, int fiyat, {String? barkod, String? kod, bool tartili = false, List<Map<String, dynamic>> ek = const [], int? alis, int? maliyet}) =>
    HsUrun({
      'id': id, 'ad': ad, 'kategori_id': 1, 'fiyat_minor': fiyat, 'barkod': barkod, 'kod': kod, 'birim': tartili ? 'kg' : 'adet',
      'tartili': tartili, 'kdv': 1, 'stok_takip': false, 'satista': true, 'ek_barkodlar': ek, 'alis_minor': alis, 'maliyet_minor': maliyet,
    });

void main() {
  group('indirimTutari (indirim.ts)', () {
    test('yüzde yarım yukarı yuvarlanır', () {
      expect(indirimTutari(1005, const HsIndirim(tip: 'percent', deger: 10)), 101); // 100,5 → 101
      expect(indirimTutari(1004, const HsIndirim(tip: 'percent', deger: 10)), 100); // 100,4 → 100
      expect(indirimTutari(9999, const HsIndirim(tip: 'percent', deger: 12.5)), 1250);
    });
    test('tutar ve tavan', () {
      expect(indirimTutari(5000, const HsIndirim(tip: 'amount', deger: 1500)), 1500);
      expect(indirimTutari(5000, const HsIndirim(tip: 'amount', deger: 9000)), 5000);
      expect(indirimTutari(5000, const HsIndirim(tip: 'percent', deger: 150)), 5000);
    });
    test('boş / sıfır taban', () {
      expect(indirimTutari(5000, null), 0);
      expect(indirimTutari(0, const HsIndirim(tip: 'amount', deger: 100)), 0);
      expect(indirimTutari(-10, const HsIndirim(tip: 'percent', deger: 10)), 0);
    });
  });

  group('hsKurus', () {
    test('Türkçe ve noktalı biçimler', () {
      expect(hsKurus('12,5'), 1250);
      expect(hsKurus('1.250,50'), 125050);
      expect(hsKurus('12.5'), 1250);
      expect(hsKurus('1.250'), 125000);
      expect(hsKurus('₺ 40'), 4000);
      expect(hsKurus('0,01'), 1);
      expect(hsKurus('300'), 30000);
    });
    test('geçersiz → 0 / null', () {
      expect(hsKurus(''), 0);
      expect(hsKurus('abc'), 0);
      expect(hsKurusOku(''), isNull);
      expect(hsKurusOku('-5'), isNull);
      expect(hsKurusOku('0'), 0);
    });
    test('hsTutarYaz', () {
      expect(hsTutarYaz(12550), '125,50');
      expect(hsTutarYaz(5), '0,05');
    });
  });

  group('tartı', () {
    test('tutar → gram (web hedefGram)', () {
      expect(hsTutardanGram(5000, 45000), 111); // 50 ₺ / 450 ₺/kg = 111,1 g
      expect(hsTutardanGram(5000, 0), 0);
      expect(hsTutardanGram(0, 45000), 0);
      expect(hsTutardanGram(10000000, 100), 99999); // tavan
    });
    test('gram tutarı ve 100 g fiyatı', () {
      expect(hsGramTutar(3490, 1250), 4363); // 43,625 → 43,63
      expect(hsYuzGramFiyat(45000), 4500);
      expect(hsYuzGramFiyat(34995), 3500); // 3499,5 → 3500
    });
    test('ağırlık metni', () {
      expect(hsGramOku('1,250'), 1250);
      expect(hsGramOku('750', birim: 'g'), 750);
      expect(hsGramOku('0,1'), 100);
      expect(hsGramOku(''), 0);
      expect(hsKg(1250), '1,250 kg');
      expect(hsGramKisa(250), '250 g');
      expect(hsGramKisa(1500), '1,5 kg');
      expect(hsGramKisa(1000), '1 kg');
    });
  });

  group('teraziSatirCoz (useTerazi.ts)', () {
    test('birimli ve sabitlik', () {
      expect(teraziSatirCoz('ST,GS,+  1.250kg'), (gram: 1250, sabit: true, net: false));
      expect(teraziSatirCoz('US,GS,+  0.845 kg'), (gram: 845, sabit: false, net: false));
      expect(teraziSatirCoz('ST,NT,+  0.742kg'), (gram: 742, sabit: true, net: true));
      expect(teraziSatirCoz('MOTION 1,5 kg'), (gram: 1500, sabit: false, net: null));
      expect(teraziSatirCoz('STABLE 750 g'), (gram: 750, sabit: true, net: null));
    });
    test('birimsiz sayı: ondalık noktasızsa /10^ondalık', () {
      expect(teraziSatirCoz('01250'), (gram: 1250, sabit: null, net: null));
      expect(teraziSatirCoz('01250', 2), (gram: 12500, sabit: null, net: null));
      expect(teraziSatirCoz('W 0.500'), (gram: 500, sabit: null, net: null));
    });
    test('birimli sayı öncelikli, yoksa son sayı', () {
      expect(teraziSatirCoz('N 12 1.100kg 99'), (gram: 1100, sabit: null, net: null));
      expect(teraziSatirCoz('12 0.300'), (gram: 300, sabit: null, net: null));
    });
    test('eksi, lb, hata, boş', () {
      expect(teraziSatirCoz('-0.020kg'), (gram: 0, sabit: null, net: null));
      expect(teraziSatirCoz('1.5 lb'), isNull);
      expect(teraziSatirCoz('OL'), isNull);
      expect(teraziSatirCoz('ERR 1.2kg'), isNull);
      expect(teraziSatirCoz('\x02 \x03'), isNull);
      expect(teraziSatirCoz('ABC'), isNull);
    });
    test('kontrol karakterleri boşluk sayılır', () {
      expect(teraziSatirCoz('\x02ST\x0001.234kg\x03'), (gram: 1234, sabit: true, net: null));
    });
    test('okuyucu: art arda 3 aynı okuma = sabit', () {
      final t = HsTeraziOkuyucu();
      t.satir('1.200');
      expect(t.sabit, isFalse);
      t.satir('1.200');
      t.satir('1.200');
      expect(t.sabit, isTrue);
      expect(t.gram, 1200);
      t.satir('1.210');
      expect(t.sabit, isFalse);
      t.satir('US 1.210kg');
      expect(t.sabit, isFalse);
      t.satir('ST 1.210kg');
      expect(t.sabit, isTrue);
    });
  });

  group('terazi barkodu', () {
    test('etiket üretimi (etiket.ts) ve EAN-13 kontrol', () {
      expect(ean13Kontrol('869000000001'), 2);
      final b = teraziBarkodu('123', 1250)!;
      expect(b.substring(0, 12), '270012301250');
      expect(b.length, 13);
      expect(int.parse(b[12]), ean13Kontrol(b.substring(0, 12)));
      expect(teraziBarkodu(null, 100), isNull);
      expect(teraziBarkodu('123456', 100), isNull);
      expect(teraziBarkodu('12', 0), isNull);
      expect(teraziBarkodu('12', 100000), isNull);
    });
    test('ayrıştırma (sunucu deseni)', () {
      expect(hsTeraziBarkoduAyir('2800123012505'), (onek: '28', plu: '00123', gram: 1250));
      expect(hsTeraziBarkoduAyir('2600123012505'), isNull);
      expect(hsTeraziBarkoduAyir('280012301250'), isNull);
    });
    test('yerel çözüm: tam barkod → ek barkod → PLU', () {
      final l = [
        _u(1, 'Süt', 4250, barkod: '8690000000011', ek: [{'barkod': '8690000000999', 'carpan': 12}]),
        _u(2, 'Domates', 3490, kod: '123', tartili: true),
        _u(3, 'Muz', 6990, barkod: '2700045', tartili: true),
        _u(4, 'Elma', 5990, barkod: '00077', tartili: true),
      ];
      expect(hsYerelBarkod(l, '8690000000011', 2)!.adet, 2);
      final koli = hsYerelBarkod(l, '8690000000999', 2)!;
      expect((koli.urun.id, koli.adet, koli.carpan), (1, 24, 12));
      final d = hsYerelBarkod(l, '2700123012505', 3)!;
      expect((d.urun.id, d.gram, d.adet), (2, 1250, 1));
      // Sabit manav barkodu (gram 00000) → tartı penceresi açılır (gram yok).
      final s = hsYerelBarkod(l, '2700123000003', 1)!;
      expect((s.urun.id, s.gram), (2, null));
      // önek + PLU barkodu
      expect(hsYerelBarkod(l, '2700045005001', 1)!.urun.id, 3);
      // PLU sıfırlı barkod
      expect(hsYerelBarkod(l, '2900077010009', 1)!.urun.id, 4);
      expect(hsYerelBarkod(l, '2799999012505', 1), isNull);
      expect(hsYerelBarkod(l, '1234', 1), isNull);
    });
  });

  group('çarpan', () {
    test('5* / 3x / 2× önekleri', () {
      expect(hsCarpanAyir('5*8690000000011'), (n: 5, q: '8690000000011'));
      expect(hsCarpanAyir('3 x süt'), (n: 3, q: 'süt'));
      expect(hsCarpanAyir('2×869'), (n: 2, q: '869'));
      expect(hsCarpanAyir('0*869'), (n: 1, q: '869'));
      expect(hsCarpanAyir('8690000000011'), (n: 1, q: '8690000000011'));
    });
  });

  group('sepet satırı', () {
    test('tutar, zararına, istek gövdeleri', () {
      final t = HsSatir(uid: 'a', urun: _u(2, 'Fındık', 45000, tartili: true, alis: 30000), gram: 111, tutarMinor: 5000);
      expect(t.tutar, 5000);
      expect(t.zararina, isFalse);
      expect(t.tamamlaJson(), {'product_id': 2, 'qty': 1, 'gram': 111, 'birim_minor': null, 'tutar_minor': 5000});
      t.tutarMinor = null;
      expect(t.tutar, 4995);
      t.dara = const HsDara(ad: 'Kese', gram: 5);
      expect(t.tamamlaJson()['dara'], 5);
      expect(t.hesaplaJson(), {'product_id': 2, 'qty': 1, 'gram': 111, 'birim_minor': 4995});

      final a = HsSatir(uid: 'b', urun: _u(1, 'Süt', 4250, maliyet: 4300), qty: 3);
      expect(a.tutar, 12750);
      expect(a.zararina, isTrue);
      a.birimMinor = 5000;
      expect(a.zararina, isFalse);
      expect(a.tutar, 15000);
      expect(a.tamamlaJson(), {'product_id': 1, 'qty': 3, 'gram': null, 'birim_minor': 5000});

      final c = HsSatir(uid: 'c', urun: HsUrun.cesitli(ad: 'Kalem', fiyat: 750, kdv: '20'), qty: 2, birimMinor: 750, cesitli: (ad: 'Kalem', kdv: '20'));
      expect(c.tamamlaJson(), {'product_id': null, 'cesitli': {'ad': 'Kalem', 'kdv': '20'}, 'qty': 2, 'birim_minor': 750});
      expect(c.zararina, isFalse);
    });
    test('sepet: adet, imza, kalıcılık', () {
      final s = HsSepet(1)
        ..satirlar.add(HsSatir(uid: 'a', urun: _u(1, 'Süt', 4250), qty: 2))
        ..satirlar.add(HsSatir(uid: 'b', urun: _u(2, 'Domates', 3490, tartili: true), gram: 1250))
        ..indirim = const HsIndirim(tip: 'percent', deger: 10, sebep: 'x')
        ..kupon = 'YAZ';
      expect(s.adet, 3);
      expect(s.araToplam, 8500 + 4363);
      final g = HsSepet.jsondan(jsonDecode(jsonEncode(s.json())) as Map<String, dynamic>);
      expect(g.imza, s.imza);
      expect(g.indirim!.deger, 10);
      expect(g.kupon, 'YAZ');
      final l = [HsSepet(1), HsSepet(4)];
      hsSepetleriNumarala(l);
      expect(l.map((e) => e.ad), ['Sepet 1', 'Sepet 2']);
      l.removeLast();
      hsSepetleriNumarala(l);
      expect(l.single.ad, 'Sepet');
    });
  });

  group('ödeme yardımcıları', () {
    test('para üstü dökümü', () {
      expect(hsParaUstuDokum(38875), [(kupur: 20000, adet: 1), (kupur: 10000, adet: 1), (kupur: 5000, adet: 1), (kupur: 2000, adet: 1), (kupur: 1000, adet: 1), (kupur: 500, adet: 1), (kupur: 100, adet: 3), (kupur: 50, adet: 1), (kupur: 25, adet: 1)]);
      expect(hsParaUstuDokum(0), isEmpty);
    });
    test('banknot önerileri', () {
      expect(hsBanknotOnerileri(12750), [130, 140, 150, 200]);
      expect(hsBanknotOnerileri(10000), [200, 500, 1000]);
    });
    test('parçalı: 300 nakit, kalan kart; birleşme; 6 sınırı; nakit fazlası para üstü', () {
      var l = <HsOdeme>[];
      l = hsParcaEkle(l, toplam: 74500, yontem: 'cash', girilen: 30000);
      l = hsParcaEkle(l, toplam: 74500, yontem: 'credit_card', girilen: 99999999);
      expect(l, [(method: 'cash', amount: 30000, tendered: null), (method: 'credit_card', amount: 44500, tendered: null)]);
      expect(hsParcaEkle(l, toplam: 74500, yontem: 'cash', girilen: 100), same(l)); // kalan 0

      var m = hsParcaEkle(<HsOdeme>[], toplam: 10000, yontem: 'cash', girilen: 2000);
      m = hsParcaEkle(m, toplam: 10000, yontem: 'cash', girilen: 1000);
      expect(m, [(method: 'cash', amount: 3000, tendered: null)]);
      m = hsParcaEkle(m, toplam: 10000, yontem: 'cash', girilen: 10000);
      expect(m.last, (method: 'cash', amount: 7000, tendered: 10000));

      var n = <HsOdeme>[];
      for (final y in ['cash', 'credit_card', 'meal_card', 'qr', 'transfer', 'gift_card', 'debit_card']) {
        n = hsParcaEkle(n, toplam: 100000, yontem: y, girilen: 100);
      }
      expect(n.length, hsEnCokOdeme);
    });
  });

  group('görünen ürünler', () {
    final l = [_u(1, 'Süt', 4250, barkod: '8690000000011'), _u(2, 'Şeker', 3000, kod: 'SK1'), _u(3, 'Çay', 9000)];
    test('arama (çarpan öneki atılır), hızlı sırası, Tümü', () {
      expect(hsGorunen(l, 'seker', null).map((u) => u.id), [2]);
      expect(hsGorunen(l, '3*869000', null).map((u) => u.id), [1]);
      expect(hsGorunen(l, '', 'hizli', hizli: [3, 1, 99]).map((u) => u.id), [3, 1]);
      expect(hsGorunen(l, '', null).length, 3);
    });
  });
}
