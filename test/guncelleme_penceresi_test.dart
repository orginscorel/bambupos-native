// Güncelleme penceresi: çizim + "Sonra" kapatır. Görüntü (elle):
// GORUNTU_DIZINI=/tmp/x flutter test test/guncelleme_penceresi_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_patron/app/hareket.dart';
import 'package:bambumpos_patron/core/api.dart';
import 'package:bambumpos_patron/core/canli.dart';
import 'package:bambumpos_patron/core/demo_veri.dart';
import 'package:bambumpos_patron/core/durum.dart';
import 'package:bambumpos_patron/core/guncelleme.dart';
import 'package:bambumpos_patron/core/tema.dart';
import 'package:bambumpos_patron/ekranlar/kabuk.dart';
import 'package:bambumpos_patron/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];

Future<void> _cek(WidgetTester t, GlobalKey k, String ad) => t.runAsync(() async {
      final b = k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$_dizin/$ad.png').writeAsBytesSync(png!.buffer.asUint8List());
    });

void main() {
  setUpAll(() async {
    await initializeDateFormatting('tr_TR');
    if (_dizin == null) return;
    final poppins = FontLoader('Poppins');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      poppins.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
    }
    await poppins.load();
    await (FontLoader('Jakarta')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/PlusJakartaSans.ttf').readAsBytesSync())))).load();
    final simge = File('/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (simge.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(simge.readAsBytesSync())))).load();
    }
  });

  Future<void> bekle(WidgetTester t, [int adim = 30]) async {
    await t.pump();
    for (var i = 0; i < adim; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  const bilgi = GuncellemeBilgi(
    '1.1.15',
    'https://apps.apple.com/tr/app/id6827567967',
    'Güncelleme bildirimi artık açılışta pencereyle görünür; Google Play\'de uygulama içinden güncelleme.',
  );

  for (final tm in [Brightness.light, Brightness.dark]) {
    testWidgets('güncelleme penceresi (${tm.name})', (t) async {
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({'ad': demoPatronAdi});
      Canli.sifirla();
      await Uyg.kur(p: await SharedPreferences.getInstance(), hazirApi: Api.bellekte(DemoSunucu(gecikme: Duration.zero)));
      temaKipi.value = tm == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      t.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      final k = GlobalKey();
      await t.pumpWidget(RepaintBoundary(key: k, child: const PatronUygulamasi(ana: Kabuk())));
      await bekle(t, 30);
      // Kabuk ekranHazir'i çağırdı: sürüm bulununca pencere KENDİLİĞİNDEN açılır
      // (oturumda sürüm başına bir kez → ikinci temada elle açılır).
      Guncelleme.bulunan.value = bilgi;
      await bekle(t, 10);
      if (tm == Brightness.light) {
        expect(find.text('Yeni sürüm hazır'), findsOneWidget);
      } else {
        expect(find.text('Yeni sürüm hazır'), findsNothing);
        pencereAc<void>(context: Uyg.navigator.currentState!.overlay!.context, builder: (_) => const GuncellemePenceresi(b: bilgi));
        await bekle(t, 10);
      }
      expect(find.text('Yeni sürüm hazır'), findsOneWidget);
      expect(find.text('Şimdi güncelle'), findsOneWidget);
      expect(find.textContaining('1.1.15'), findsWidgets);
      if (_dizin != null) await _cek(t, k, 'modal-${tm.name}');
      await t.tap(find.text('Sonra'));
      await bekle(t, 5);
      expect(find.text('Yeni sürüm hazır'), findsNothing);
      // Kart yerinde kalır.
      expect(find.text('Yeni sürüm: 1.1.15'), findsOneWidget);
      if (_dizin != null) await _cek(t, k, 'kart-${tm.name}');
      Guncelleme.bulunan.value = null;
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 4));
    });
  }
}
