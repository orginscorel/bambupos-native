// 6.x önce/sonra (2026-12-19): GORUNTU_DIZINI=/tmp/x flutter test test/patron_6x_goruntu_test.dart
// TUR=market|restoran : özet/raporlar/daha fazla türe göre. Veri SENTETİK.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_patron/core/api.dart';
import 'package:bambumpos_patron/core/canli.dart';
import 'package:bambumpos_patron/core/demo_veri.dart';
import 'package:bambumpos_patron/core/durum.dart';
import 'package:bambumpos_patron/core/tema.dart';
import 'package:bambumpos_patron/ekranlar/bildirimler.dart';
import 'package:bambumpos_patron/ekranlar/kabuk.dart';
import 'package:bambumpos_patron/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];
final _tur = Platform.environment['TUR'] ?? 'market';

class _TurluSunucu implements HttpClientAdapter {
  _TurluSunucu(this.ic);
  final HttpClientAdapter ic;
  @override
  void close({bool force = false}) => ic.close(force: force);
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    final r = await ic.fetch(o, s, c);
    if (!o.path.contains('/boss/overview')) return r;
    final bytes = <int>[];
    await for (final b in r.stream) {
      bytes.addAll(b);
    }
    final j = jsonDecode(utf8.decode(bytes));
    if (j is Map && j['data'] is Map) {
      final masa = _tur != 'market';
      (j['data'] as Map)['isletme'] = {
        'id': 1, 'ad': 'Demo', 'tur': _tur, 'tezgah': false,
        'yetenekler': {'masa': masa, 'veresiye': true},
        'kapali': <String>[],
      };
    }
    return ResponseBody.fromString(jsonEncode(j), r.statusCode, headers: r.headers);
  }
}

Future<void> _cek(WidgetTester t, GlobalKey k, String ad) => t.runAsync(() async {
      final b = k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 1);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$_dizin/$ad.png').writeAsBytesSync(png!.buffer.asUint8List());
    });

void main() {
  setUpAll(() async {
    await initializeDateFormatting('tr_TR');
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

  Future<void> sahne(WidgetTester t, Size boy) async {
    SharedPreferences.setMockInitialValues({'ad': demoPatronAdi});
    Canli.sifirla();
    await Uyg.kur(p: await SharedPreferences.getInstance(), hazirApi: Api.bellekte(_TurluSunucu(DemoSunucu(gecikme: Duration.zero))));
    temaKipi.value = ThemeMode.light;
    t.view.physicalSize = boy;
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 47, bottom: 34);
  }

  Future<void> bekle(WidgetTester t, [int adim = 30]) async {
    await t.pump();
    for (var i = 0; i < adim; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('6x', (t) async {
    if (_dizin == null) return;
    addTearDown(t.view.reset);
    final k = GlobalKey();
    for (final (ad, boy) in [('ozet', const Size(390, 844)), ('ozet-uzun', const Size(390, 3600))]) {
      await sahne(t, boy);
      await t.pumpWidget(RepaintBoundary(key: k, child: const PatronUygulamasi(ana: Kabuk())));
      await bekle(t, 40);
      await _cek(t, k, '$_tur-$ad');
      if (ad == 'ozet') {
        for (final (i, sekme) in [(1, 'raporlar'), (3, 'dahafazla')]) {
          Kabuk.sekme.value = i;
          await bekle(t, 20);
          await _cek(t, k, '$_tur-$sekme');
        }
        Kabuk.sekme.value = 0;
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 4));
    }
    await sahne(t, const Size(390, 1000));
    await t.pumpWidget(RepaintBoundary(key: k, child: const PatronUygulamasi(ana: BildirimlerEkrani())));
    await bekle(t, 20);
    await _cek(t, k, 'bildirimler');
    final ayar = find.byTooltip('Bildirim tercihleri');
    if (ayar.evaluate().isNotEmpty) {
      await t.tap(ayar);
      await bekle(t, 20);
      await _cek(t, k, 'bildirim-tercihleri');
    }
    await t.pumpWidget(const SizedBox());
  });
}
