// TEZGÂH SEÇİM PENCERESİ HIZ ÖLÇÜMÜ (2026-12-23, Cofil zayıf Windows, 1366×768):
//  • seçeneğe dokununca seçili görünüm AYNI karede (pointer down) gelir, animasyon karesi yok;
//  • seçenek değişince yalnız ilgili grup + özet/toplam yeniden kurulur (pencere kökü değil);
//  • isim alanına yazarken pencere kökü hiç yeniden kurulmaz;
//  • ekran klavyesi açılınca pencere kayması anında (ara animasyon karesi yok).
// Önce (1.2.183) → sonra: servis dokunuşu basışta seçili değil → seçili; element kurulumu
// 530 → 132, pencere kökü 1 → 0, ek kare 10 → 4 (basılı küçülme); çip 530 → 93, kök 1 → 0,
// ek kare 39 (InkWell dalgası) → 0; klavye kayması 11. karede → 1. karede; 5 harf 425 → 390.
import 'package:bambumpos_pos/core/modeller.dart';
import 'package:bambumpos_pos/ekranlar/ekran_klavyesi.dart';
import 'package:bambumpos_pos/ekranlar/tezgah_secim.dart';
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
        {'id': 9, 'name': 'Servis', 'is_required': true, 'selection_type': 'single', 'options': [{..._sec(91, 'Fincan'), 'ikon': 'burada', 'icon': 'burada', 'is_default': true}, {..._sec(92, 'Take Away'), 'ikon': 'paket', 'icon': 'paket'}, {..._sec(93, 'Paket'), 'ikon': 'kurye', 'icon': 'kurye'}]},
        {'id': 11, 'name': 'Süt seçimi', 'is_required': false, 'selection_type': 'single', 'options': [_sec(111, 'Yulaf sütü', 2500), _sec(112, 'Badem sütü', 2500), _sec(113, 'Laktozsuz', 1500)]},
        {'id': 12, 'name': 'Şurup', 'is_required': false, 'selection_type': 'multiple', 'max_select': 2, 'options': [_sec(121, 'Karamel', 1500), _sec(122, 'Vanilya', 1500)]},
        {'id': 13, 'name': 'Ekstra shot', 'is_required': false, 'selection_type': 'single', 'options': [_sec(131, 'Tek shot', 2000), _sec(132, 'Çift shot', 3500)]},
        {'id': 15, 'name': 'Buz', 'is_required': true, 'selection_type': 'single', 'options': [{..._sec(151, 'Normal buz'), 'is_default': true}, _sec(154, 'Buzsuz')]},
      ],
    });

Future<void> bekle(WidgetTester t) async {
  for (var i = 0; i < 15; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Element yeniden kurulum sayacı (debug: Element.rebuild her çağrısı).
int _kurulum = 0;

void main() {
  const ekran = Size(1366, 768);

  Future<void> ac(WidgetTester t) async {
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
    tezgahSecimiAc(bag, _urun());
    await bekle(t);
    debugOnRebuildDirtyWidget = (_, _) => _kurulum++;
    addTearDown(() => debugOnRebuildDirtyWidget = null);
  }

  /// Dokunuştan sonra kaç kare daha çizilmesi gerekiyor (animasyon karesi).
  Future<int> kareler(WidgetTester t) async {
    var n = 0;
    while (t.binding.hasScheduledFrame && n < 100) {
      await t.pump(const Duration(milliseconds: 16));
      n++;
    }
    return n;
  }

  testWidgets('seçenek dokunuşu: anında, dar yeniden kurulum', (t) async {
    await ac(t);
    final pencereOnce = tezgahSecimBuildSayaci;
    _kurulum = 0;
    // Yalnız basış (bırakmadan): seçili görünüm ilk karede gelmeli.
    final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('tz-sec-92'))));
    await t.pump();
    final secildiBasista = find.descendant(of: find.byKey(const ValueKey('tz-sec-92')), matching: find.byIcon(Icons.check_rounded)).evaluate().isNotEmpty;
    await g.up();
    await t.pump();
    final kurulum = _kurulum;
    final kare = await kareler(t);
    final pencere = tezgahSecimBuildSayaci - pencereOnce;
    // ignore: avoid_print
    print('ÖLÇÜM servis dokunuşu: basışta seçili=$secildiBasista, element kurulumu=$kurulum, pencere kökü=$pencere, ek kare=$kare');

    _kurulum = 0;
    final p2 = tezgahSecimBuildSayaci;
    await t.tap(find.byKey(const ValueKey('tz-sec-111')));
    await t.pump();
    final k2 = _kurulum;
    final kare2 = await kareler(t);
    // ignore: avoid_print
    print('ÖLÇÜM çip dokunuşu: element kurulumu=$k2, pencere kökü=${tezgahSecimBuildSayaci - p2}, ek kare=$kare2');
    expect(find.textContaining('Yulaf sütü'), findsWidgets);
    expect(secildiBasista, isTrue);
    expect(pencere, 0);
    expect(tezgahSecimBuildSayaci - p2, 0);
    expect(kare, lessThanOrEqualTo(4)); // yalnız basılı küçülme (60 ms); zayıf cihazda 0
    expect(kare2, lessThanOrEqualTo(1));
  });

  testWidgets('isim alanına 5 harf + klavye açılışı', (t) async {
    await ac(t);
    final p0 = tezgahSecimBuildSayaci;
    await t.tap(find.descendant(of: find.byKey(const ValueKey('tz-isim')), matching: find.byType(EditableText)));
    // Klavye açılıp pencere kayana kadar kaç kare (imleç yanıp sönmesi hariç ~10 kare sınırı).
    var kayma = 0;
    double? son;
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 16));
      final y = t.getRect(find.byKey(const ValueKey('tz-secim-ekle'))).top;
      if (son != null && (y - son).abs() > .5) kayma = i;
      son = y;
    }
    // ignore: avoid_print
    print('ÖLÇÜM klavye açılışı: son kayma karesi=$kayma, klavye=${EkranKlavyesi.yukseklik.value}');
    _kurulum = 0;
    final p1 = tezgahSecimBuildSayaci;
    for (final h in ['m', 'e', 'h', 'm', 'e']) {
      await t.tap(find.text(h).last);
      await t.pump();
    }
    // ignore: avoid_print
    print('ÖLÇÜM 5 harf: pencere kökü=${tezgahSecimBuildSayaci - p1}, element kurulumu=$_kurulum (açılış dahil kök=${tezgahSecimBuildSayaci - p0})');
    expect(find.textContaining('mehme için'), findsOneWidget);
    expect(tezgahSecimBuildSayaci - p1, 0);
    expect(kayma, lessThanOrEqualTo(3));
  });
}
