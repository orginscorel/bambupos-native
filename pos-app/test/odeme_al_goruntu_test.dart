// Tezgâh "Ödeme al" penceresi — ekran görüntüleri (web Panel/Tezgah/Index.vue par penceresiyle
// yan yana karşılaştırmak için). GORUNTU_DIZINI yoksa yalnız çizer, PNG yazmaz (CI'da da geçer).
//   GORUNTU_DIZINI=/yol flutter test test/odeme_al_goruntu_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/ekranlar/tezgah/odeme_al_penceresi.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'odeme_al_sahte.dart';
import 'yazi_tipleri.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];
final _sinir = GlobalKey();

Future<void> _fontlar() async {
  await yaziTipleriniYukle();
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent.path;
  final kok = Platform.environment['FLUTTER_FONTLARI'] ?? '$artifacts/material_fonts';
  final f = File('$kok/MaterialIcons-Regular.otf');
  if (f.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
  }
}

Future<void> _yaz(WidgetTester t, String ad) async {
  if (_dizin == null) return;
  await t.runAsync(() async {
    final b = _sinir.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_dizin/$ad.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _ac(WidgetTester t, Size boyut, SahteOdemeKaynak k, {bool urunModu = false}) async {
  t.view.physicalSize = boyut;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: temaKur(),
    builder: (_, c) => RepaintBoundary(key: _sinir, child: c),
    home: Scaffold(
      backgroundColor: Renk.zemin,
      body: Builder(builder: (c) => Center(child: TextButton(onPressed: () => odemeAlAc(c, k, urunModu: urunModu), child: const Text('Aç')))),
    ),
  ));
  await t.tap(find.text('Aç'));
  await t.pumpAndSettle();
}

Future<void> _tusla(WidgetTester t, String s) async {
  for (final c in s.split('')) {
    await t.tap(find.byKey(ValueKey('tus-$c')));
    await t.pump();
  }
}

Future<void> _bas(WidgetTester t, String anahtar) async {
  final f = find.byKey(ValueKey(anahtar));
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
}

void main() {
  setUpAll(_fontlar);

  for (final (ad, boyut) in [('masaustu', Size(1440, 900)), ('tablet', Size(1024, 768)), ('kisa', Size(1366, 600)), ('telefon', Size(400, 860))]) {
    testWidgets('odeme al $ad', (t) async {
      final k = demoKaynak(maliDisi: true);
      await _ac(t, boyut, k);
      await _yaz(t, 'odeme-al-$ad-tutar');

      // Kısmi: 200 kart alındı, tutar kalan.
      await _tusla(t, '200');
      await _bas(t, 'odeme-kart');
      await t.pumpAndSettle();
      await _yaz(t, 'odeme-al-$ad-kismi');

      // Ürün seç: Latte + Cheesecake (1/2).
      await _bas(t, 'mod-urun');
      await t.pump();
      await _bas(t, 'urun-a');
      await t.pump();
      await _bas(t, 'urun-b');
      await t.pump();
      await _yaz(t, 'odeme-al-$ad-urun');

      // Eşit böl: 3 kişi.
      await _bas(t, 'mod-kisi');
      await t.pump();
      await _bas(t, 'kisi-artir');
      await t.pump();
      await _yaz(t, 'odeme-al-$ad-esit');

      // Diğer (mali cihazsız + yemek kartı).
      await _bas(t, 'mod-tutar');
      await t.pump();
      await _bas(t, 'odeme-diger');
      await t.pump();
      await _yaz(t, 'odeme-al-$ad-diger');
      expect(t.takeException(), isNull);
    });
  }
}
