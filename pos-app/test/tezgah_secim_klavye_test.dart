// TEZGÂH SEÇİM PENCERESİ + EKRAN KLAVYESİ (2026-12-22, 1.2.183, Cofil):
//  • klavye açılınca pencere boyu küçülmez; odaktaki alan ve "Sepete ekle" görünür kalır;
//  • ekran klavyesi tuşu tüm pencereyi yeniden kurmaz (yalnız alan + bağlı küçük parçalar).
import 'package:bambumpos_pos/core/modeller.dart';
import 'package:bambumpos_pos/ekranlar/ekran_klavyesi.dart';
import 'package:bambumpos_pos/ekranlar/tezgah_secim.dart';
import 'package:bambumpos_pos/ekranlar/urun_secimi.dart' show UrunSecimi;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _sec(int id, String ad, [int f = 0]) => {'id': id, 'name': ad, 'price_minor': f, 'is_default': false};

Urun _urun() => Urun({
      'id': 501,
      'name': 'Mocha Frappe',
      'price_minor': 18000,
      'variants': [
        {'id': 1, 'name': 'Küçük', 'price_minor': 17000},
        {'id': 2, 'name': 'Orta', 'price_minor': 19000, 'is_default': true},
      ],
      'option_groups': [
        {'id': 10, 'name': 'Servis · soğuk', 'is_required': true, 'selection_type': 'single', 'options': [{..._sec(101, 'Bardakta'), 'is_default': true}, _sec(102, 'Pipetli bardakta')]},
        {'id': 11, 'name': 'Süt seçimi', 'is_required': false, 'selection_type': 'single', 'options': [_sec(111, 'Yulaf sütü', 2500), _sec(112, 'Badem sütü', 2500), _sec(113, 'Laktozsuz', 1500)]},
        {'id': 12, 'name': 'Şurup', 'is_required': false, 'selection_type': 'multiple', 'max_select': 2, 'options': [_sec(121, 'Karamel', 1500), _sec(122, 'Vanilya', 1500)]},
        {'id': 13, 'name': 'Ekstra shot', 'is_required': false, 'selection_type': 'single', 'options': [_sec(131, 'Tek shot', 2000), _sec(132, 'Çift shot', 3500)]},
        {'id': 15, 'name': 'Buz', 'is_required': true, 'selection_type': 'single', 'options': [{..._sec(151, 'Normal buz'), 'is_default': true}, _sec(154, 'Buzsuz')]},
      ],
    });

/// Sabit kare sayısı (imleç yanıp sönmesi pumpAndSettle'ı bitirmez).
Future<void> bekle(WidgetTester t) async {
  for (var i = 0; i < 15; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  const ekran = Size(1366, 768);

  Future<({Future<UrunSecimi?> f})> ac(WidgetTester t) async {
    t.view.physicalSize = ekran;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late BuildContext bag;
    await t.pumpWidget(MaterialApp(
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: Builder(builder: (c) {
        bag = c;
        return const SizedBox.expand();
      })),
    ));
    final f = tezgahSecimiAc(bag, _urun());
    await bekle(t);
    return (f: f);
  }

  Finder pencere() => find.ancestor(of: find.byKey(const ValueKey('tz-secim-ekle')), matching: find.byType(Material)).last;
  Finder alan(String k) => find.descendant(of: find.byKey(ValueKey(k)), matching: find.byType(EditableText));
  Rect ekle(WidgetTester t) => t.getRect(find.byKey(const ValueKey('tz-secim-ekle')));
  double klavyeUst() => ekran.height - EkranKlavyesi.yukseklik.value;

  testWidgets('klavye açılınca pencere küçülmez, isim alanı ve Sepete ekle görünür', (t) async {
    final sonuc = await ac(t);
    final pencereOnce = t.getRect(pencere());
    expect(ekle(t).bottom, greaterThan(500)); // klavyesiz: şerit pencerenin altında

    await t.tap(alan('tz-isim'));
    await bekle(t);
    expect(EkranKlavyesi.yukseklik.value, greaterThan(200));
    final pencereSonra = t.getRect(pencere());
    // Boy aynı (eskiden ~420 px'e sıkışıyordu).
    expect(pencereSonra.height, pencereOnce.height);
    // İsim alanı ekranda, klavyenin ve şeridin üstünde.
    final isim = t.getRect(alan('tz-isim'));
    expect(isim.top, greaterThanOrEqualTo(0));
    expect(isim.bottom, lessThanOrEqualTo(ekle(t).top));
    // "Sepete ekle" klavyenin hemen üstünde ve dokunulabilir.
    expect(ekle(t).bottom, lessThanOrEqualTo(klavyeUst() + .5));
    expect(ekle(t).top, greaterThan(0));

    // Klavye tuşları (tuş basışında pencere build sayısı artmaz).
    final once = tezgahSecimBuildSayaci;
    for (final h in ['a', 'l', 'i']) {
      await t.tap(find.text(h).last);
      await t.pump();
    }
    expect(find.text('ali'), findsWidgets);
    expect(tezgahSecimBuildSayaci, once, reason: 'tuş basışı tüm pencereyi yeniden kurmamalı');
    // Başlık özeti yine güncel.
    expect(find.textContaining('ali için'), findsOneWidget);

    // Klavye açıkken Sepete ekle çalışır.
    await t.tap(find.byKey(const ValueKey('tz-secim-ekle')));
    await bekle(t);
    final s = await sonuc.f;
    expect(s, isNotNull);
    expect(s!.kisi, 'ali');
    expect(EkranKlavyesi.yukseklik.value, 0);
  });

  testWidgets('Not alanı: pencere yukarı kayar, alan şeridin üstünde; klavye kapanınca eski yer', (t) async {
    final sonuc = await ac(t);
    final pencereOnce = t.getRect(pencere());
    await t.tap(alan('tz-not'));
    await bekle(t);
    expect(EkranKlavyesi.yukseklik.value, greaterThan(200));
    final not = t.getRect(alan('tz-not'));
    expect(not.top, greaterThanOrEqualTo(0));
    expect(not.bottom, lessThanOrEqualTo(ekle(t).top + .5));
    expect(ekle(t).bottom, lessThanOrEqualTo(klavyeUst() + .5));
    expect(t.getRect(pencere()).height, pencereOnce.height);

    final once = tezgahSecimBuildSayaci;
    await t.tap(find.text('b').last);
    await t.pump();
    await t.tap(find.text('boşluk'));
    await t.pump();
    expect(tezgahSecimBuildSayaci, once);
    expect(find.text('b '), findsOneWidget);

    // Klavyeyi kapat → pencere eski yerine.
    await t.tap(find.byTooltip('Klavyeyi kapat'));
    await bekle(t);
    expect(EkranKlavyesi.yukseklik.value, 0);
    expect(t.getRect(pencere()), pencereOnce);
    await t.tap(find.byKey(const ValueKey('tz-secim-ekle')));
    await bekle(t);
    expect((await sonuc.f)!.not, 'b');
  });

  testWidgets('çip dokunuşu akış ölçümünü yinelemez ama seçimi günceller', (t) async {
    final sonuc = await ac(t);
    await t.tap(find.byKey(const ValueKey('tz-sec-111')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('tz-sec-121')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('tz-secim-ekle')));
    await bekle(t);
    final s = await sonuc.f;
    expect(s!.secenekler, containsAll([111, 121]));
  });
}
