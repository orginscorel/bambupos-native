// Tezgâh "Ödeme al" penceresi (web Panel/Tezgah/Index.vue par penceresi birebir):
// saf hesaplar + sahte kaynakla akış (tutar, ürün seç, eşit böl, Diğer, 12 ödeme, geri ver).
import 'dart:async';

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/ekranlar/tezgah/odeme_al_penceresi.dart';
import 'package:bambumpos_pos/ekranlar/ust_bildirim.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'odeme_al_sahte.dart';
import 'yazi_tipleri.dart';

void main() {
  group('OdemeAlHesap', () {
    test('eşit böl kuruş hassas (980 ÷ 3 = 326,67 + 326,67 + 326,66)', () {
      expect([for (var i = 0; i < 3; i++) OdemeAlHesap.kisiPayi(98000, 3, i)], [32667, 32667, 32666]);
      expect(OdemeAlHesap.kisiPayi(100, 3), 34);
      expect([for (var i = 0; i < 7; i++) OdemeAlHesap.kisiPayi(1001, 7, i)].reduce((a, b) => a + b), 1001);
      expect(OdemeAlHesap.kisiPayi(5000, 1), 5000);
      expect(OdemeAlHesap.kisiPayi(-5, 1), 0);
    });

    test('kişi sayısı en çok alınabilecek ödeme kadar', () {
      expect(OdemeAlHesap.kisiMax(0, 0), 12);
      expect(OdemeAlHesap.kisiMax(3, 0), 9);
      expect(OdemeAlHesap.kisiMax(3, 3), 12);
      expect(OdemeAlHesap.kisiMax(11, 0), 2);
    });

    test('kuruş ↔ metin', () {
      expect(OdemeAlHesap.kurusMetin(1250), '12,50');
      expect(OdemeAlHesap.kurusMetin(1200), '12');
      expect(OdemeAlHesap.kurusMetin(5), '0,05');
      expect(OdemeAlHesap.metinKurus('12,5'), 1250);
      expect(OdemeAlHesap.metinKurus(''), 0);
      expect(OdemeAlHesap.metinKurus('0,07'), 7);
    });

    test('tuş takımı', () {
      // Otomatik dolu tutar: ilk rakam yerine yazar.
      expect(OdemeAlHesap.tus('520', true, '4')?.metin, '4');
      expect(OdemeAlHesap.tus('520', true, 'del')?.metin, '52');
      expect(OdemeAlHesap.tus('', false, ',')?.metin, '0,');
      expect(OdemeAlHesap.tus('12,', false, ',')?.metin, '12,');
      expect(OdemeAlHesap.tus('12,34', false, '5'), isNull); // en çok 2 kuruş hanesi
      expect(OdemeAlHesap.tus('123456789', false, '1'), isNull); // en çok 9 hane
      expect(OdemeAlHesap.tus('0', false, '7')?.metin, '7');
      expect(OdemeAlHesap.tus('45', false, 'C')?.metin, '');
      expect(OdemeAlHesap.tus('45', false, 'x'), isNull);
    });

    test('ödeme kuralları', () {
      expect(OdemeAlHesap.dogrula(kalan: 0, tutar: 100, odemeSayisi: 0), contains('Kalan yok'));
      expect(OdemeAlHesap.dogrula(kalan: 500, tutar: 0, odemeSayisi: 0), 'Tutar yazın.');
      expect(OdemeAlHesap.dogrula(kalan: 500, tutar: 0, odemeSayisi: 0, urunModu: true), contains('ürünleri'));
      expect(OdemeAlHesap.dogrula(kalan: 500, tutar: 600, odemeSayisi: 0), contains('aşamaz'));
      // 11 ara ödeme alındıysa 12. ödeme kalanın tamamı olmalı.
      expect(OdemeAlHesap.dogrula(kalan: 500, tutar: 100, odemeSayisi: 11), contains('En çok 12'));
      expect(OdemeAlHesap.dogrula(kalan: 500, tutar: 500, odemeSayisi: 11), isNull);
      expect(OdemeAlHesap.dogrula(kalan: 500, tutar: 100, odemeSayisi: 10), isNull);
    });

    test('yöntem adları', () {
      const y = [(k: 'meal_card', ad: 'Yemek Kartı'), (k: 'iban', ad: 'IBAN')];
      expect(OdemeAlHesap.yontemAdi('cash', y), 'nakit');
      expect(OdemeAlHesap.yontemAdi('credit_card', y), 'kart');
      expect(OdemeAlHesap.yontemAdi('meal_card', y), 'yemek kartı');
      expect(OdemeAlHesap.yontemAdi('iban', y), 'ıban');
      expect(OdemeAlHesap.buyukBas('diğer · nakit'), 'Diğer · Nakit');
      expect(OdemeAlHesap.buyukBas('ikram'), 'İkram');
    });

    test('parça biçimleri', () {
      const p = OdemeAlParca(method: 'cash', tutar: 1000, adet: {'a': 1}, maliYok: true);
      expect(p.gonderim(), {'method': 'cash', 'amount_minor': 1000, 'tendered_minor': null, 'mali_yok': true});
      final g = OdemeAlParca.map(p.sepetMap());
      expect(g.adet, {'a': 1});
      expect(g.maliYok, isTrue);
      expect(OdemeAlParca.map({'method': 'credit_card', 'amount_minor': 5}).maliYok, isFalse);
    });
  });

  group('pencere', () {
    setUpAll(yaziTipleriniYukle);

    Future<void> Function() ac(WidgetTester t, SahteOdemeKaynak k, {bool urunModu = false, Size boyut = const Size(1440, 900)}) {
      t.view.physicalSize = boyut;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      return () async {
        await t.pumpWidget(MaterialApp(
          theme: temaKur(),
          home: Scaffold(
            body: Builder(
              builder: (c) => Center(child: TextButton(onPressed: () => odemeAlAc(c, k, urunModu: urunModu), child: const Text('Aç'))),
            ),
          ),
        ));
        await t.tap(find.text('Aç'));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('odeme-al')), findsOneWidget);
      };
    }

    Future<void> yaz(WidgetTester t, String s) async {
      for (final c in s.split('')) {
        await t.tap(find.byKey(ValueKey('tus-$c')));
        await t.pump();
      }
    }

    String tutar(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('odeme-al-tutar'))).data!;

    testWidgets('tutarla ara ödeme, sonra kalanın tamamı → tek sonuç', (t) async {
      final k = demoKaynak();
      OdemeAlSonuc? sonuc;
      var kapandi = false;
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: temaKur(),
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () async {
                sonuc = await odemeAlAc(c, k);
                kapandi = true;
              },
              child: const Text('Aç'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('Aç'));
      await t.pumpAndSettle();
      // Açılışta tutar = kalan (520), otomatik dolu.
      expect(tutar(t), '520');
      await yaz(t, '200');
      expect(tutar(t), '200');
      expect(find.textContaining('Ara ödeme · sonra kalan ₺320,00'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('odeme-kart')));
      await t.pumpAndSettle();
      expect(k.odemeler.single.tutar, 20000);
      expect(k.odemeler.single.method, 'credit_card');
      expect(k.odemeler.single.adet, isEmpty);
      expect(UstBildirim.deger.value?.baslik, '₺200,00 kart alındı');
      expect(find.text('KISMİ ÖDEME ALINDI'), findsOneWidget);
      expect(find.text('Tutarla ₺200,00 alındı'), findsOneWidget);
      expect(tutar(t), '320');
      // Kalanın tamamı nakit → pencere kapanır, sonuç ekrana döner (sipariş orada gider).
      await t.tap(find.byKey(const ValueKey('odeme-nakit')));
      await t.pump();
      expect(find.text('Ödendi'), findsNWidgets(4)); // bitişte tüm satırlar "Ödendi"
      await t.pump(const Duration(milliseconds: 700));
      await t.pumpAndSettle();
      expect(kapandi, isTrue);
      expect(sonuc?.son?.method, 'cash');
      expect(sonuc?.son?.tutar, 32000);
      expect(k.odemeler.length, 1); // son ödeme sepete yazılmaz, ekran gönderir
    });

    testWidgets('ara parça reddedilirse (mali cihaz) alınmaz, hata gösterilir, kalan değişmez', (t) async {
      final k = demoKaynak()..red = 'Ödeme alınmadı — yeniden deneyin ya da başka yöntem seçin.';
      await ac(t, k)();
      await yaz(t, '200');
      await t.tap(find.byKey(const ValueKey('odeme-kart')));
      await t.pumpAndSettle();
      expect(k.odemeler, isEmpty);
      expect(find.textContaining('Ödeme alınmadı'), findsOneWidget);
      expect(find.byKey(const ValueKey('odeme-al')), findsOneWidget);
      k.red = null;
      await t.tap(find.byKey(const ValueKey('odeme-kart')));
      await t.pumpAndSettle();
      expect(k.odemeler.single.tutar, 20000);
    });

    testWidgets('ağ beklemeden açılır: tazeleme sürerken ödeme yanıtı bekler, yeni tutarla alır', (t) async {
      final k = demoKaynak()
        ..hesaplaniyor = true
        ..tazeleme = Completer<void>();
      OdemeAlSonuc? sonuc;
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: temaKur(),
        home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () async => sonuc = await odemeAlAc(c, k), child: const Text('Aç')))),
      ));
      await t.tap(find.text('Aç'));
      await t.pumpAndSettle();
      expect(tutar(t), '520'); // önbellekteki toplamla anında açıldı
      await t.tap(find.byKey(const ValueKey('odeme-nakit')));
      await t.pump();
      expect(find.text('Tutar hesaplanıyor, bir saniye…'), findsOneWidget);
      expect(k.odemeler, isEmpty);
      // Sunucu yeni toplamı döndü (ör. happy hour başladı): otomatik tutar yeni kalana eşitlenir.
      k
        ..toplam = 50000
        ..hesaplaniyor = false
        ..bildir();
      k.tazeleme!.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      await t.pumpAndSettle();
      expect(sonuc?.son?.method, 'cash');
      expect(sonuc?.son?.tutar, 50000);
    });

    testWidgets('kalanı aşan tutar reddedilir; Temizle / 1/2 / 1/3', (t) async {
      final k = demoKaynak();
      await ac(t, k)();
      await yaz(t, '999');
      await t.tap(find.byKey(const ValueKey('odeme-nakit')));
      await t.pump();
      expect(find.text('Tutar kalanı (₺520,00) aşamaz.'), findsOneWidget);
      expect(k.odemeler, isEmpty);
      await t.tap(find.byKey(const ValueKey('tus-Temizle')));
      await t.pump();
      expect(tutar(t), '0');
      await t.tap(find.byKey(const ValueKey('tus-1/3')));
      await t.pump();
      expect(tutar(t), '173,34'); // yukarı yuvarlanır (web Math.ceil)
      await t.tap(find.byKey(const ValueKey('tus-1/2')));
      await t.pump();
      expect(tutar(t), '260');
      await t.tap(find.byKey(const ValueKey('tus-sil')));
      await t.pump();
      expect(tutar(t), '26');
    });

    testWidgets('ürün seçerek ödeme: seçilenler "ödendi" işaretlenir', (t) async {
      final k = demoKaynak();
      await ac(t, k)();
      // Tutar modunda satıra dokunmak Ürün seç'e geçirir.
      await t.tap(find.byKey(const ValueKey('urun-a')));
      await t.pump();
      expect(k.secim, {'a': 1});
      expect(find.text('Seçilenlerin tutarı'), findsOneWidget);
      expect(tutar(t), '130');
      expect(find.text('Ödeme sonrası kalan ₺390,00'), findsOneWidget);
      // 2 adetli satır: tümü seçilir, adet azaltılabilir.
      await t.tap(find.byKey(const ValueKey('urun-d')));
      await t.pump();
      expect(k.secim, {'a': 1, 'd': 2});
      await t.tap(find.byKey(const ValueKey('adet-azalt-d')));
      await t.pump();
      expect(k.secim['d'], 1);
      expect(tutar(t), '280');
      // İkram satırı 0 ₺, rozet görünür.
      expect(find.text('İkram'), findsOneWidget);
      // Tuş takımı pasif.
      await yaz(t, '5');
      expect(tutar(t), '280');
      await t.tap(find.byKey(const ValueKey('odeme-nakit')));
      await t.pumpAndSettle();
      expect(k.odemeler.single.adet, {'a': 1, 'd': 1});
      expect(k.odemeler.single.tutar, 28000);
      expect(k.secim, isEmpty);
      expect(find.text('Ödendi'), findsOneWidget); // Latte
      expect(find.text('1/2 ödendi'), findsOneWidget); // Cheesecake
      expect(find.text('Ürün seçin'), findsOneWidget);
      // Ödenmiş satır yeniden seçilemez.
      await t.tap(find.byKey(const ValueKey('urun-a')));
      await t.pump();
      expect(k.secim, isEmpty);
    });

    testWidgets('ürün seç: seçim hesaplanırken ödeme alınmaz, tümü seçilirse kalanın tamamı', (t) async {
      final k = demoKaynak()..secimBekle = true;
      await ac(t, k, urunModu: true)();
      await t.tap(find.byKey(const ValueKey('urun-a')));
      await t.pump();
      expect(tutar(t), '…');
      expect(find.text('Hesaplanıyor…'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('odeme-nakit')));
      await t.pump();
      expect(k.odemeler, isEmpty);
      await t.tap(find.byKey(const ValueKey('urun-tumu'))); // "Seçimi temizle"
      await t.pump();
      expect(k.secim, isEmpty);
      await t.tap(find.byKey(const ValueKey('urun-tumu'))); // "Tümünü seç"
      await t.pump();
      expect(k.secim, {'a': 1, 'b': 1, 'c': 1, 'd': 2}); // web parTumunuSec: ikram satırı da
      expect(tutar(t), '520');
    });

    testWidgets('tutarla ödemeden sonra seçilenlerin tutarı kalanı aşamaz', (t) async {
      final k = demoKaynak();
      await ac(t, k)();
      await yaz(t, '450');
      await t.tap(find.byKey(const ValueKey('odeme-nakit')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('mod-urun')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('urun-d')));
      await t.pump();
      expect(tutar(t), '70'); // 300 değil, kalan 70
    });

    testWidgets('eşit böl: kuruş hassas, kişi kartları, en çok 12 ödeme', (t) async {
      final k = demoKaynak()..toplam = 98000;
      await ac(t, k)();
      await t.tap(find.byKey(const ValueKey('mod-kisi')));
      await t.pump();
      expect(find.byKey(const ValueKey('odeme-al-urunler')), findsNothing); // eşit bölde liste gizli
      await t.tap(find.byKey(const ValueKey('kisi-artir')));
      await t.pump();
      expect(tutar(t), '326,67');
      await t.tap(find.byKey(const ValueKey('odeme-nakit')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('odeme-kart')));
      await t.pumpAndSettle();
      expect(k.odemeler.map((o) => o.tutar).toList(), [32667, 32667]);
      expect(tutar(t), '326,66');
      expect(find.text('sıradaki'), findsOneWidget);
      // En fazla kişi: 12 − (2 ödeme − 2 ödeyen) = 12.
      for (var i = 0; i < 15; i++) {
        await t.tap(find.byKey(const ValueKey('kisi-artir')));
        await t.pump();
      }
      expect(find.text('12'), findsWidgets);
      expect(find.text('Bir siparişte en çok 12 ödeme alınabilir.'), findsOneWidget);
    });

    testWidgets('Diğer: mali cihazsız nakit, sonra tüm satış mali dışı', (t) async {
      final k = demoKaynak(maliDisi: true);
      await ac(t, k)();
      await yaz(t, '100');
      await t.tap(find.byKey(const ValueKey('odeme-diger')));
      await t.pump();
      expect(find.byKey(const ValueKey('odeme-diger-panel')), findsOneWidget);
      expect(find.text('Yemek kartı'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('diger-nakit-cihazsiz')));
      await t.pumpAndSettle();
      expect(k.odemeler.single.maliYok, isTrue);
      expect(find.text('Bu satış mali cihaza gönderilmeyecek.'), findsOneWidget);
      expect(find.text('Diğer · Nakit'), findsOneWidget);
      // Sonraki Kart da mali dışı gider; "Diğer" panelinde diğer yöntemler gizli.
      await t.tap(find.byKey(const ValueKey('odeme-diger')));
      await t.pump();
      expect(find.byKey(const ValueKey('diger-meal_card')), findsNothing);
      await t.tap(find.byKey(const ValueKey('odeme-diger')));
      await t.pump();
      await yaz(t, '50');
      await t.tap(find.byKey(const ValueKey('odeme-kart')));
      await t.pumpAndSettle();
      expect(k.odemeler.last.maliYok, isTrue);
    });

    testWidgets('Diğer yalnız diğer yöntem varken / mali dışı açıkken görünür', (t) async {
      final k = demoKaynak(yontemler: const [(k: 'cash', ad: 'Nakit'), (k: 'credit_card', ad: 'Kredi kartı')]);
      await ac(t, k)();
      expect(find.byKey(const ValueKey('odeme-diger')), findsNothing);
      expect(find.byKey(const ValueKey('odeme-nakit')), findsOneWidget);
      expect(find.byKey(const ValueKey('odeme-kart')), findsOneWidget);
    });

    testWidgets('yemek kartı Diğer menüsünden alınır', (t) async {
      final k = demoKaynak();
      await ac(t, k)();
      await yaz(t, '60');
      await t.tap(find.byKey(const ValueKey('odeme-diger')));
      await t.pump();
      expect(find.text('Nakit · cihazsız'), findsNothing); // mali dışı kapalı
      await t.tap(find.byKey(const ValueKey('diger-meal_card')));
      await t.pumpAndSettle();
      expect(k.odemeler.single.method, 'meal_card');
      expect(k.odemeler.single.maliYok, isFalse);
      expect(find.text('Yemek Kartı'), findsOneWidget);
    });

    testWidgets('11 ara ödemeden sonra yalnız kalanın tamamı alınır', (t) async {
      final k = demoKaynak();
      for (var i = 0; i < 11; i++) {
        k.odemeler.add(const OdemeAlParca(method: 'cash', tutar: 1000));
      }
      await ac(t, k)();
      await yaz(t, '10');
      await t.tap(find.byKey(const ValueKey('odeme-nakit')));
      await t.pump();
      expect(find.text('En çok 12 ödeme alınabilir — son ödeme kalanın tamamı olmalı.'), findsOneWidget);
      expect(k.odemeler.length, 11);
    });

    testWidgets('alınan ödeme satır içi onayla geri verilir', (t) async {
      final k = demoKaynak();
      k.odemeler.add(const OdemeAlParca(method: 'cash', tutar: 10000));
      await ac(t, k)();
      expect(tutar(t), '420');
      await t.tap(find.byKey(const ValueKey('odeme-sil-0')));
      await t.pump();
      expect(find.text('Para geri verildi mi?'), findsOneWidget);
      expect(k.odemeler.length, 1);
      await t.tap(find.byKey(const ValueKey('odeme-sil-evet-0')));
      await t.pump();
      expect(k.odemeler, isEmpty);
      expect(tutar(t), '520');
      expect(find.text('Henüz ödeme yok'), findsOneWidget);
    });

    testWidgets('kalan 0 ve ödemeler alınmış → Siparişi gönder', (t) async {
      final k = demoKaynak()..toplam = 30000;
      k.odemeler.add(const OdemeAlParca(method: 'cash', tutar: 30000));
      OdemeAlSonuc? sonuc;
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: temaKur(),
        home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () async => sonuc = await odemeAlAc(c, k), child: const Text('Aç')))),
      ));
      await t.tap(find.text('Aç'));
      await t.pumpAndSettle();
      expect(t.widget<InkWell>(find.byKey(const ValueKey('odeme-nakit'))).onTap, isNull);
      await t.tap(find.byKey(const ValueKey('odeme-gonder')));
      await t.pump(const Duration(milliseconds: 700));
      await t.pumpAndSettle();
      expect(sonuc, isNotNull);
      expect(sonuc!.son, isNull);
    });

    testWidgets('toplam düştüyse fazla uyarısı', (t) async {
      final k = demoKaynak()..toplam = 5000;
      k.odemeler.add(const OdemeAlParca(method: 'cash', tutar: 6000));
      await ac(t, k)();
      expect(find.text('FAZLA'), findsOneWidget);
      expect(find.textContaining('fazla ödemeyi geri verin'), findsOneWidget);
    });

    testWidgets('fiziksel klavye ve Esc', (t) async {
      final k = demoKaynak();
      await ac(t, k)();
      await t.sendKeyEvent(LogicalKeyboardKey.digit7);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyEvent(LogicalKeyboardKey.digit5);
      await t.pump();
      expect(tutar(t), '7,5');
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.pump();
      expect(tutar(t), '7,');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('odeme-al')), findsNothing);
    });

    for (final (ad, boyut) in [('tablet', Size(1024, 768)), ('kisa', Size(1366, 600)), ('telefon', Size(400, 860))]) {
      testWidgets('yerleşim taşmaz: $ad', (t) async {
        final k = demoKaynak(maliDisi: true);
        k.odemeler.add(const OdemeAlParca(method: 'credit_card', tutar: 5000));
        await ac(t, k, boyut: boyut)();
        await t.tap(find.byKey(const ValueKey('odeme-diger')), warnIfMissed: false);
        await t.pump();
        await t.tap(find.byKey(const ValueKey('mod-kisi')), warnIfMissed: false);
        await t.pump();
        await t.tap(find.byKey(const ValueKey('mod-urun')), warnIfMissed: false);
        await t.pump();
        expect(t.takeException(), isNull);
      });
    }
  });
}
