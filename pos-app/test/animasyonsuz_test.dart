// TÜM ANİMASYONLAR KAPALI (2026-12-23, Cofil zayıf Windows, 1366×768).
//   flutter test test/animasyonsuz_test.dart
// Ölçüm (kare = 16 ms pump): normal mod ↔ animasyonsuz mod —
//   • "Çay" seçenek penceresi: açılıştan ilk TAM kareye ve yerleşene kadar kare;
//   • isim alanına dokununca klavye + pencere yerine oturana kadar kare;
//   • seçeneğe dokununca ek kare; düğme / Dokun basışında ek kare.
// Müşteri ekranı: animasyonsuz AÇIKKEN bile animasyonları çalışır (kapsam yok).
// Sonuç (2026-12-23):           normal → animasyonsuz
//   seçenek penceresi tam kare    10    → 1  (+1 görünmez rota odağı karesi)
//   klavye + pencere yerleşimi     2    → 1  (ilk açılış ölçüm: 2)
//   seçenek dokunuşu ek kare       8    → 0
//   Dokun (InkWell) basış+bırakış 26    → 0
//   imleç yanıp sönme (1 sn)       var  → yok
import 'package:bambumpos_pos/app/dokun.dart';
import 'package:bambumpos_pos/app/hareket.dart';
import 'package:bambumpos_pos/core/animasyonsuz.dart';
import 'package:bambumpos_pos/core/modeller.dart';
import 'package:bambumpos_pos/ekranlar/ekran_klavyesi.dart';
import 'package:bambumpos_pos/ekranlar/musteri_ekrani_gorunumu.dart';
import 'package:bambumpos_pos/ekranlar/tezgah_secim.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'yazi_tipleri.dart';

Map<String, dynamic> _sec(int id, String ad, [int f = 0]) => {'id': id, 'name': ad, 'price_minor': f, 'is_default': false};

Urun _cay() => Urun({
      'id': 77,
      'name': 'Çay',
      'price_minor': 2500,
      'variants': [
        {'id': 1, 'name': 'Küçük', 'price_minor': 2500, 'is_default': true},
        {'id': 2, 'name': 'Duble', 'price_minor': 4000},
      ],
      'option_groups': [
        {'id': 9, 'name': 'Servis', 'is_required': true, 'selection_type': 'single', 'options': [{..._sec(91, 'Fincan'), 'ikon': 'burada', 'icon': 'burada', 'is_default': true}, {..._sec(92, 'Take Away'), 'ikon': 'paket', 'icon': 'paket'}]},
        {'id': 11, 'name': 'Şeker', 'is_required': false, 'selection_type': 'single', 'options': [_sec(111, 'Şekersiz'), _sec(112, 'Az şekerli'), _sec(113, 'Şekerli')]},
        {'id': 12, 'name': 'Ekstra', 'is_required': false, 'selection_type': 'multiple', 'max_select': 2, 'options': [_sec(121, 'Limon', 500), _sec(122, 'Tarçın', 500)]},
      ],
    });

const _ekran = Size(1366, 768);
const _ekle = ValueKey('tz-secim-ekle');

/// Bekleyen kare kalmayana kadar 16 ms'lik kare say (en çok [enCok]).
Future<int> _kareler(WidgetTester t, {int enCok = 60}) async {
  var n = 0;
  while (t.binding.hasScheduledFrame && n < enCok) {
    await t.pump(const Duration(milliseconds: 16));
    n++;
  }
  return n;
}

Future<BuildContext> _uygulama(WidgetTester t, {required bool acik}) async {
  t.view.physicalSize = _ekran;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  Animasyonsuz.testIcin(elle: acik);
  addTearDown(() => Animasyonsuz.testIcin());
  final tema = ThemeData(splashFactory: NoSplash.splashFactory, pageTransitionsTheme: posSayfaGecisleri());
  late BuildContext bag;
  await t.pumpWidget(MaterialApp(
    locale: const Locale('tr', 'TR'),
    supportedLocales: const [Locale('tr', 'TR')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: acik ? Animasyonsuz.temaUyarla(tema).copyWith(pageTransitionsTheme: posSayfaGecisleri(aninda: true)) : tema,
    builder: (c, child) => AnimasyonsuzKapsami.sar(c, acik: acik, child: child!),
    home: Scaffold(body: Builder(builder: (c) {
      bag = c;
      return Column(children: [
        Dokun(key: const ValueKey('dokun'), onTap: () {}, child: const SizedBox(width: 120, height: 48)),
        FilledButton(key: const ValueKey('dugme'), onPressed: () {}, child: const Text('Kaydet')),
      ]);
    })),
  ));
  await t.pump(const Duration(milliseconds: 50));
  return bag;
}

/// Pencerenin açılışı: kaçıncı karede son yerine/rengine ulaştı, kaç kare sürdü.
Future<({int ilkTam, int toplam})> _acilis(WidgetTester t, BuildContext bag) async {
  tezgahSecimiAc(bag, _cay());
  final kareler = <Rect>[];
  final perde = <Color?>[];
  Color? perdeRengi() {
    final b = find.byType(ModalBarrier).evaluate();
    if (b.isEmpty) return null;
    final ab = find.descendant(of: find.byType(ModalBarrier).last, matching: find.byType(ColoredBox)).evaluate();
    return ab.isEmpty ? null : (ab.first.widget as ColoredBox).color;
  }

  await t.pump(); // dokunuşun karesi
  kareler.add(t.getRect(find.byKey(_ekle)));
  perde.add(perdeRengi());
  var n = 0;
  while (t.binding.hasScheduledFrame && n < 60) {
    await t.pump(const Duration(milliseconds: 16));
    kareler.add(t.getRect(find.byKey(_ekle)));
    perde.add(perdeRengi());
    n++;
  }
  final son = kareler.last;
  var ilk = kareler.length;
  for (var i = kareler.length - 1; i >= 0; i--) {
    if (kareler[i] != son || perde[i] != perde.last) break;
    ilk = i + 1;
  }
  return (ilkTam: ilk, toplam: kareler.length);
}

Future<({int ilkTam, int ek})> _klavye(WidgetTester t) async {
  await t.tap(find.descendant(of: find.byKey(const ValueKey('tz-isim')), matching: find.byType(EditableText)));
  final y = <double>[];
  final kl = <double>[];
  await t.pump();
  y.add(t.getRect(find.byKey(_ekle)).top);
  kl.add(EkranKlavyesi.yukseklik.value);
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 16));
    y.add(t.getRect(find.byKey(_ekle)).top);
    kl.add(EkranKlavyesi.yukseklik.value);
  }
  var ilk = y.length;
  for (var i = y.length - 1; i >= 0; i--) {
    if ((y[i] - y.last).abs() > .5 || kl[i] != kl.last) break;
    ilk = i + 1;
  }
  // Yerleştikten sonra hâlâ kare isteniyor mu (imleç yanıp sönmesi dahil, 1 sn).
  var ek = 0;
  for (var i = 0; i < 60; i++) {
    final b = t.binding.hasScheduledFrame;
    await t.pump(const Duration(milliseconds: 16));
    if (b) ek++;
  }
  return (ilkTam: ilk, ek: ek);
}

Future<int> _basis(WidgetTester t, Finder f) async {
  final g = await t.startGesture(t.getCenter(f));
  await t.pump();
  var n = await _kareler(t);
  await g.up();
  await t.pump();
  n += await _kareler(t);
  return n;
}

void main() {
  setUpAll(yaziTipleriniYukle);
  final tablo = <String, List<int>>{};

  for (final acik in [false, true]) {
    final ad = acik ? 'animasyonsuz' : 'normal';
    testWidgets('ölçüm: $ad', (t) async {
      final bag = await _uygulama(t, acik: acik);
      final dokun = await _basis(t, find.byKey(const ValueKey('dokun')));
      final dugme = await _basis(t, find.byKey(const ValueKey('dugme')));

      final a = await _acilis(t, bag);
      await t.pump(const Duration(milliseconds: 300));
      // seçenek dokunuşu
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('tz-sec-92'))));
      await t.pump();
      final secildi = find.descendant(of: find.byKey(const ValueKey('tz-sec-92')), matching: find.byIcon(Icons.check_rounded)).evaluate().isNotEmpty;
      var sec = await _kareler(t);
      await g.up();
      await t.pump();
      sec += await _kareler(t);
      final k = await _klavye(t);
      // İkinci açılış (panel yüksekliği biliniyor).
      await t.tap(find.byTooltip('Klavyeyi kapat'));
      await t.pump();
      await _kareler(t);
      final k2 = await _klavye(t);
      tablo[ad] = [a.ilkTam, a.toplam, k.ilkTam, k2.ilkTam, k.ek, sec, dokun, dugme];
      // ignore: avoid_print
      print('ÖLÇÜM $ad: pencere ilk tam kare=${a.ilkTam} (toplam ${a.toplam}), klavye+yerleşim ilk tam kare=${k.ilkTam} (ikinci açılış ${k2.ilkTam}) '
          '(sonra 1 sn içinde kare isteyen=${k.ek}), seçenek dokunuşu ek kare=$sec (basışta seçili=$secildi), '
          'Dokun basış+bırakış ek kare=$dokun, FilledButton ek kare=$dugme');
      expect(secildi, isTrue);
      if (acik) {
        expect(a.ilkTam, 1, reason: 'pencere dokunuşun karesinde tam açık');
        // +1: rota odağı (FocusScope) bir sonraki mikro görevde uygulanır — görünür değişiklik yok.
        expect(a.toplam, lessThanOrEqualTo(2), reason: 'açılışta animasyon karesi yok');
        expect(k.ilkTam, lessThanOrEqualTo(2), reason: 'ilk açılış: panel ölçüm karesi + yerleşim');
        expect(k2.ilkTam, 1, reason: 'sonraki açılışlar aynı karede');
        expect(k.ek, 0, reason: 'imleç yanıp sönmez');
        expect(sec, 0);
        expect(dokun, 0);
      }
      Navigator.of(bag).pop();
      await t.pump();
      await _kareler(t);
      EkranKlavyesi.kapat();
      await t.pump();
    });
  }

  testWidgets('sayfa geçişi ve alt pencere animasyonsuz modda aynı karede', (t) async {
    final bag = await _uygulama(t, acik: true);
    Navigator.of(bag).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('ikinci'))));
    await t.pump();
    // Flutter 3.19 (Win7 derlemesi) yeni rotayı ilk karede sahne dışı kurar; bir kare daha.
    if (find.text('ikinci').evaluate().isEmpty) await t.pump();
    expect(find.text('ikinci'), findsOneWidget);
    // En çok 1: rota odağı karesi (görünür değişiklik yok).
    expect(await _kareler(t), lessThanOrEqualTo(1));
    Navigator.of(bag).pop();
    await t.pump();
    expect(await _kareler(t), lessThanOrEqualTo(1));
    showModalBottomSheet<void>(context: bag, transitionAnimationController: Hareket.altPencere(bag), builder: (_) => const SizedBox(height: 200, child: Text('alt')));
    await t.pump();
    expect(find.text('alt'), findsOneWidget);
    expect(await _kareler(t), lessThanOrEqualTo(1));
    Navigator.of(bag).pop();
    await t.pump();
    expect(await _kareler(t), lessThanOrEqualTo(1));
    expect(find.text('alt'), findsNothing);
    pencereAc<void>(context: bag, builder: (_) => const AlertDialog(content: Text('pencere')));
    await t.pump();
    expect(find.text('pencere'), findsOneWidget);
    expect(await _kareler(t), lessThanOrEqualTo(1));
    // Alt pencerenin 0 ms denetleyicisi kapanıştan 2 sn sonra bırakılır.
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('çalışırken açılıp kapanınca açık sayfanın durumu korunur', (t) async {
    final bag = await _uygulama(t, acik: false);
    final s = TextEditingController(text: 'masa 4');
    addTearDown(s.dispose);
    Navigator.of(bag).push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: _Sayac(denetim: s))));
    await t.pumpAndSettle();
    await t.tap(find.text('+'));
    await t.pump();
    expect(find.text('1'), findsOneWidget);
    // Kökü animasyonsuz modda yeniden kur (aynı ağaç).
    Animasyonsuz.testIcin(elle: true);
    await t.pumpWidget(MaterialApp(
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: Animasyonsuz.temaUyarla(ThemeData(pageTransitionsTheme: posSayfaGecisleri(aninda: true))),
      builder: (c, child) => AnimasyonsuzKapsami.sar(c, acik: true, child: child!),
      home: Scaffold(body: Builder(builder: (c) => Column(children: [
            Dokun(key: const ValueKey('dokun'), onTap: () {}, child: const SizedBox(width: 120, height: 48)),
            FilledButton(key: const ValueKey('dugme'), onPressed: () {}, child: const Text('Kaydet')),
          ]))),
    ));
    await t.pump();
    expect(find.text('1'), findsOneWidget, reason: 'sayaç sıfırlanmadı: sayfa yeniden kurulmadı');
  });

  testWidgets('MÜŞTERİ EKRANI: animasyonsuz açıkken bile animasyonlar çalışır', (t) async {
    t.view.physicalSize = _ekran;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Animasyonsuz.testIcin(elle: true);
    addTearDown(() => Animasyonsuz.testIcin());
    expect(Animasyonsuz.acik, isTrue);
    await t.pumpWidget(const MusteriEkraniUygulamasi(ilkVeri: {
      'durum': 'bos',
      'marka': 'Coffee Cofil',
      'ayar': {'karsilama': 'Hoş geldiniz'},
      'ek': {'tema': {'sablon': 'pin', 'duzen': 'kavis'}, 'gorseller': <String, String>{}},
    }));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final ctx = t.element(find.byType(Scaffold).first);
    expect(Animasyonsuz.of(ctx), isFalse, reason: 'müşteri ekranı ağacında kapsam yok');
    expect(MediaQuery.of(ctx).disableAnimations, isFalse);
    // Süs döngüleri ve geçişler kare istemeye devam eder (AnimationController'lar dönüyor).
    var kare = 0;
    for (var i = 0; i < 30; i++) {
      if (t.binding.hasScheduledFrame) kare++;
      await t.pump(const Duration(milliseconds: 33));
    }
    // ignore: avoid_print
    print('ÖLÇÜM müşteri ekranı (animasyonsuz açık): 30 adımda kare isteyen=$kare, etkin ticker=${t.binding.transientCallbackCount}');
    expect(kare, greaterThan(20));
    await t.pumpWidget(const SizedBox());
  });
}

class _Sayac extends StatefulWidget {
  const _Sayac({required this.denetim});
  final TextEditingController denetim;
  @override
  State<_Sayac> createState() => _SayacState();
}

class _SayacState extends State<_Sayac> {
  int n = 0;
  @override
  Widget build(BuildContext context) => Column(children: [
        Text('$n'),
        Dokun(onTap: () => setState(() => n++), child: const Text('+')),
        TextField(controller: widget.denetim),
      ]);
}
