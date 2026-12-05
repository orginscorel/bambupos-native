// Hızlı satış ödeme / tartı / onay / terazi / okuyucu pencereleri — ekran görüntüsü
// (web pencereleriyle yan yana karşılaştırmak için). GORUNTU_DIZINI yoksa yalnız
// pencereleri açıp etkileşir (PNG yazmaz) — CI'da da geçer.
//   GORUNTU_DIZINI=/yol flutter test test/hs_goruntu_odeme_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_api.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_modeller.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_odeme.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_okuyucu.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_onay.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_tarti.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_terazi.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_terazi_penceresi.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'hs_gorsel_yardim.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];
final _sinir = GlobalKey();
final _kok = GlobalKey<NavigatorState>();

Map<String, dynamic> _veri(String ad) => (jsonDecode(File('test/veri/$ad.json').readAsStringSync()) as Map).cast<String, dynamic>();

Future<void> _fontlar() async {
  final poppins = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    poppins.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await poppins.load();
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent.path;
  final kok = Platform.environment['FLUTTER_FONTLARI'] ?? '$artifacts/material_fonts';
  final f = File('$kok/MaterialIcons-Regular.otf');
  if (f.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
  }
}

class _Sunucu implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async =>
      ResponseBody.fromString('{"ad":"Demo Sahip"}', 200, headers: {Headers.contentTypeHeader: ['application/json']});
  @override
  void close({bool force = false}) {}
}

Future<void> _kur(WidgetTester t, Size s) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await hsGorselleriYukle(t);
  await t.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: temaKur(),
    navigatorKey: _kok,
    locale: const Locale('tr', 'TR'),
    supportedLocales: const [Locale('tr', 'TR')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (_, c) => RepaintBoundary(key: _sinir, child: c),
    home: Scaffold(backgroundColor: Renk.zemin, body: const SizedBox.expand()),
  ));
}

Future<void> _yaz(WidgetTester t, String ad) async {
  await t.pump(const Duration(milliseconds: 300));
  await t.pump(const Duration(milliseconds: 300));
  if (_dizin == null) return;
  await t.runAsync(() async {
    final b = _sinir.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_dizin/$ad.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

BuildContext get _c => _kok.currentContext!;

void main() {
  setUpAll(_fontlar);

  final boyutlar = {'genis': const Size(1366, 800), 'telefon': const Size(400, 860)};
  final bakkal = HsAyarlar(_veri('hs_bakkal_ayarlar'));
  final kuru = HsAyarlar(_veri('hs_kuruyemis_ayarlar'));
  final urunlerB = [for (final u in _veri('hs_bakkal_katalog')['urunler'] as List) HsUrun((u as Map).cast<String, dynamic>())];
  final urunlerK = [for (final u in _veri('hs_kuruyemis_katalog')['urunler'] as List) HsUrun((u as Map).cast<String, dynamic>())];

  for (final MapEntry(key: ad, value: boy) in boyutlar.entries) {
    testWidgets('hs-odeme nakit $ad', (t) async {
      await _kur(t, boy);
      int? sonuc = -1;
      hsNakitPenceresi(_c, 8000).then((v) => sonuc = v);
      await t.pumpAndSettle();
      await _yaz(t, 'b1-$ad-nakit');
      await t.tap(find.text('+200 ₺'));
      await _yaz(t, 'b1-$ad-nakit-200');
      await t.tap(find.text('Üstü ₺120,00 · Bitir (Enter)'));
      await t.pumpAndSettle();
      expect(sonuc, 20000);
    });

    testWidgets('hs-odeme parcali $ad', (t) async {
      await _kur(t, boy);
      List<HsOdeme>? sonuc;
      hsParcaliPenceresi(_c, toplam: 8000, yontemler: bakkal.yontemler).then((v) => sonuc = v);
      await t.pumpAndSettle();
      await _yaz(t, 'b1-$ad-parcali');
      await t.enterText(find.byType(TextField), '50');
      await t.pump();
      await t.tap(find.text('Nakit').first);
      await t.pump();
      await _yaz(t, 'b1-$ad-parcali-2');
      await t.tap(find.text('Kredi kartı'));
      await t.pump();
      await t.tap(find.text('Satışı bitir (Enter)'));
      await t.pumpAndSettle();
      expect(sonuc?.map((o) => o.amount), [5000, 3000]);
    });

    testWidgets('hs-odeme tarti bakkal $ad', (t) async {
      await _kur(t, boy);
      HsTartiSonuc? sonuc;
      final u = urunlerB.firstWhere((u) => u.ad == 'Beyaz Peynir');
      hsTartiPenceresi(_c, urun: u, daralar: bakkal.daralar, terazi: HsElleTerazi(), gramajlar: const [50, 100, 150, 200, 250, 500, 750, 1000], daraDuzenle: () async => null, teraziBagla: () {})
          .then((v) => sonuc = v);
      await t.pumpAndSettle();
      await _yaz(t, 'b1-$ad-tarti');
      for (final k in ['1', ',', '2', '5', '0']) {
        await t.tap(find.text(k).last);
      }
      await t.tap(find.text('Dara (kap / poşet)'));
      await t.pump();
      await t.tap(find.textContaining('Kese kağıdı (küçük)'));
      await t.pump();
      await _yaz(t, 'b1-$ad-tarti-2');
      await t.tap(find.textContaining('Sepete ekle'));
      await t.pumpAndSettle();
      expect(sonuc?.gram, 1245);
    });

    testWidgets('hs-odeme tarti kuruyemis $ad', (t) async {
      await _kur(t, boy);
      HsTartiSonuc? sonuc;
      final u = urunlerK.firstWhere((u) => u.ad.startsWith('Fındık'));
      hsTartiPenceresi(_c, urun: u, daralar: kuru.daralar, terazi: HsElleTerazi(), birim: kuru.tartiBirim, gramajlar: kuru.gramajlar, daraDuzenle: () async => null, baslangicDara: kuru.daralar.first)
          .then((v) => sonuc = v);
      await t.pumpAndSettle();
      await _yaz(t, 'b1-$ad-tarti-kuru');
      await t.tap(find.text('Tutar ₺'));
      await t.pump();
      await t.enterText(find.byType(TextField), '50');
      await t.pump();
      await _yaz(t, 'b1-$ad-tarti-kuru-tl');
      await t.tap(find.textContaining('Sepete ekle'));
      await t.pumpAndSettle();
      expect(sonuc?.tutar, 5000);
    });

    testWidgets('hs-odeme tarti canli $ad', (t) async {
      await _kur(t, boy);
      final tz = HsTeraziOkuyucu()..baglandi(true);
      final u = urunlerB.firstWhere((u) => u.ad == 'Kaşar Peyniri');
      hsTartiPenceresi(_c, urun: u, daralar: bakkal.daralar, terazi: tz, baslangicDara: bakkal.daralar.first);
      await t.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        tz.satir('ST,GS,+  0.742kg');
      }
      await t.pump();
      await _yaz(t, 'b1-$ad-tarti-canli');
    });

    testWidgets('hs-odeme kart $ad', (t) async {
      await _kur(t, boy);
      bool? sonuc;
      hsKartOnayPenceresi(_c, yontemAd: 'Kredi kartı', toplam: 8000, yontem: 'credit_card').then((v) => sonuc = v);
      await t.pumpAndSettle();
      await _yaz(t, 'b1-$ad-kart');
      await t.tap(find.text('Ödeme alındı · Bitir (Enter)'));
      await t.pumpAndSettle();
      expect(sonuc, isTrue);
    });

    testWidgets('hs-odeme onay $ad', (t) async {
      await _kur(t, boy);
      String? pin;
      hsOnayPenceresi(_c, api: HsApi(Api.bellekte(_Sunucu())), mesaj: 'Fiyat değiştirmek için yönetici onayı gerekir.', islem: 'fiyat').then((v) => pin = v);
      await t.pumpAndSettle();
      for (final k in ['1', '4', '5', '3']) {
        await t.tap(find.text(k).last);
      }
      await t.pump();
      await _yaz(t, 'b1-$ad-onay');
      await t.tap(find.text('Onayla'));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pumpAndSettle();
      expect(pin, '1453');
    });

    testWidgets('hs-odeme okuyucu $ad', (t) async {
      await _kur(t, boy);
      String? okunan;
      hsOkuyucuPenceresi(_c, sonOkutma: null, okundu: (k) => okunan = k);
      await t.pumpAndSettle();
      await _yaz(t, 'b1-$ad-okuyucu');
      for (final ch in '8690000020027'.split('')) {
        await t.sendKeyEvent(LogicalKeyboardKey(ch.codeUnitAt(0)), character: ch);
      }
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(okunan, '8690000020027');
      await _yaz(t, 'b1-$ad-okuyucu-ok');
    });

    testWidgets('hs-odeme terazi $ad', (t) async {
      await _kur(t, boy);
      hsTeraziPenceresi(_c, terazi: HsElleTerazi());
      await t.pumpAndSettle();
      await _yaz(t, 'b1-$ad-terazi-yok');
      Navigator.pop(_c);
      await t.pumpAndSettle();
      final tz = HsTeraziOkuyucu()..baglandi(true);
      HsTeraziAyar? kayit;
      hsTeraziPenceresi(_c, terazi: tz, kaydet: (a) => kayit = a);
      tz.satir('ST,GS,+  1.250kg');
      await t.pumpAndSettle();
      await t.tap(find.text('Toledo / NCI — "W" komutu'));
      await t.tap(find.text('Gelişmiş ayarlar'));
      await t.pumpAndSettle();
      await _yaz(t, 'b1-$ad-terazi');
      expect(kayit?.istek, 'W');
      expect(hsTeraziAyarOku(hsTeraziAyarYaz(kayit!)), kayit);
    });
  }
}
