// Market "Tümü" ekranları (SKT yaklaşan, sebze & meyve kodları, stok listesi):
// demo işletmelerinin gerçek yanıtlarıyla çizilir. GORUNTU_DIZINI verilirse PNG yazar.
//   GORUNTU_DIZINI=/yol flutter test test/hs_goruntu_listeler_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/core/durum.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_listeler.dart';
import 'package:bambumpos_pos/ekranlar/ortak.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hs_gorsel_yardim.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];

String _veri(String ad) => File('test/veri/$ad.json').readAsStringSync();

class _Sunucu implements HttpClientAdapter {
  _Sunucu(this.oturum, this.yanitlar);
  final String oturum;
  final Map<String, (int, String)> yanitlar;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async {
    final yol = o.uri.path;
    final (kod, govde) = yol == '/api/v1/uygulama/oturum' ? (200, oturum) : (yanitlar[yol] ?? (200, '{}'));
    return ResponseBody.fromString(govde, kod, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _fontlar() async {
  final poppins = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    poppins.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await poppins.load();
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent.path;
  final kok = Platform.environment['FLUTTER_FONTLARI'] ?? '$artifacts/material_fonts';
  final ikon = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(File('$kok/MaterialIcons-Regular.otf').readAsBytesSync())));
  await ikon.load();
}

final _sinir = GlobalKey();

Future<UygulamaDurumu> _durum(Map<String, (int, String)> yanitlar) async {
  SharedPreferences.setMockInitialValues({});
  final api = Api.bellekte(_Sunucu(_veri('oturum'), yanitlar));
  return UygulamaDurumu.test(api, await SharedPreferences.getInstance(), Directory.systemTemp.createTempSync('bbpos').path);
}

Widget _uygulama(UygulamaDurumu d, Widget ekran) => DurumKapsami(
      durum: d,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: temaKur(),
        locale: const Locale('tr', 'TR'),
        supportedLocales: const [Locale('tr', 'TR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, c) => RepaintBoundary(key: _sinir, child: c),
        home: Scaffold(body: ekran),
      ),
    );

Future<void> _yaz(WidgetTester t, String ad) async {
  if (_dizin == null) return;
  await t.runAsync(() async {
    final b = _sinir.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_dizin/$ad.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _bekle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(_fontlar);

  test('EAN-13 çubukları web etiket.ts ile aynı', () {
    final b = hsEan13Bitler('2700016000008')!;
    expect(b.length, 95);
    expect(b.startsWith('101'), isTrue);
    expect(b.substring(45, 50), '01010');
    // 2 → parite LLGGLG; 7 L kodu: 0111011
    expect(b.substring(3, 10), '0111011');
    expect(hsEan13Bitler('12345'), isNull);
    expect(hsSayi(1234567), '1.234.567');
    expect(hsSayi(1.25), '1,25');
    expect(hsSktMiktar(1250, 'kg'), '1,25 kg');
  });

  for (final (ad, boyut) in [('genis', Size(1366, 800)), ('telefon', Size(400, 860))]) {
    Future<void> ciz(WidgetTester t, Widget ekran, Map<String, (int, String)> y) async {
      t.view.physicalSize = boyut;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await hsGorselleriYukle(t);
      final d = await _durum(y);
      await t.pumpWidget(_uygulama(d, ekran));
      await _bekle(t);
    }

    for (final tur in ['bakkal', 'kuruyemis']) {
      testWidgets('manav $tur $ad', (t) async {
        await ciz(t, const HsManavKodlariEkrani(), {'/api/v1/hizli-satis/manav-barkodlari': (200, _veri('hs_${tur}_manav'))});
        expect(find.text('Sebze & meyve kodları'), ad == 'genis' ? findsOneWidget : findsNothing);
        await _yaz(t, '17-hs-manav-$tur-$ad');
      });
      testWidgets('stok $tur $ad', (t) async {
        await ciz(t, const HsStokListesiEkrani(), {'/api/v1/hizli-satis/stok-listesi': (200, _veri('hs_${tur}_stok'))});
        expect(find.textContaining('Tüm barkodları aç'), findsOneWidget);
        await _yaz(t, '17-hs-stok-$tur-$ad');
        await t.tap(find.textContaining('Tüm barkodları aç'));
        await t.pump();
        await _yaz(t, '17-hs-stok-$tur-$ad-acik');
      });
    }
    testWidgets('skt $ad', (t) async {
      await ciz(t, const HsSktEkrani(), {'/api/v1/hizli-satis/skt': (200, _veri('hs_skt'))});
      expect(find.text('SKT geçti · 3 gün'), findsOneWidget);
      await _yaz(t, '17-hs-skt-$ad');
      await t.tap(find.text('Tarihi geçti'));
      await t.pump();
      expect(find.text('Satıldı ✓'), findsNothing);
      await t.pumpWidget(const SizedBox()); // 60 sn yenileme zamanlayıcısı kapansın
    });
    testWidgets('skt bos $ad', (t) async {
      await ciz(t, const HsSktEkrani(), {'/api/v1/hizli-satis/skt': (200, '{"kalemler":[],"gun":14,"stok_var":true,"saat":"04:01"}')});
      expect(find.textContaining("SKT'si yaklaşan ürün yok", findRichText: true), findsWidgets);
      await _yaz(t, '17-hs-skt-bos-$ad');
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('yetkisiz $ad', (t) async {
      await ciz(t, const HsStokListesiEkrani(), {'/api/v1/hizli-satis/stok-listesi': (403, '{"message":"Bu liste yalnız yöneticiye açıktır."}')});
      expect(find.text('Bu liste yalnız yöneticiye açıktır'), findsOneWidget);
      await _yaz(t, '17-hs-stok-403-$ad');
      await ciz(t, const HsManavKodlariEkrani(), {'/api/v1/hizli-satis/manav-barkodlari': (404, '{"message":"Not Found"}')});
      expect(find.text('Bu ekran bu işletmede kullanılmıyor'), findsOneWidget);
    });
  }
}
