// Hızlı satış pencerelerinin ekran görüntüleri (web Panel/HizliSatis ile
// karşılaştırmak için): barkodsuz, indirim, kupon, fiyat sorgu, veresiye,
// dara listesi, son satışlar, iade, ürün formu — 1366×800 ve 400×860.
//   GORUNTU_DIZINI=/yol flutter test test/hs_goruntu_pencereler_test.dart
// GORUNTU_DIZINI yoksa PNG yazılmaz; pencereler yine açılıp çizilir (test geçer).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_api.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_iade.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_modeller.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_pencereler.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_urun_formu.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'hs_gorsel_yardim.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];

String _veri(String ad) => File('test/veri/$ad.json').readAsStringSync();

class _Sunucu implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async {
    final yol = o.uri.path;
    final govde = switch (yol) {
      '/api/v1/hizli-satis/son' => _veri('hs_son'),
      _ when yol.startsWith('/api/v1/hizli-satis/satis/') => _veri('hs_satis'),
      '/api/v1/receivables' => _veri('hs_cariler'),
      _ => '{}',
    };
    return ResponseBody.fromString(govde, 200, headers: {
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
  final f = File('$kok/MaterialIcons-Regular.otf');
  if (f.existsSync()) {
    final ikon = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    await ikon.load();
  }
}

final _sinir = GlobalKey();
final _ev = GlobalKey();

Future<void> _yaz(WidgetTester t, String ad) async {
  if (_dizin == null) return;
  await t.runAsync(() async {
    final b = _sinir.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_dizin/$ad.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

List<HsUrun> _urunler(String tur) => [for (final u in (jsonDecode(_veri('hs_${tur}_katalog')) as Map)['urunler'] as List) HsUrun((u as Map).cast<String, dynamic>())];

List<({int id, String ad})> _reyonlar(String tur) => [
      for (final r in (jsonDecode(_veri('hs_${tur}_katalog')) as Map)['reyonlar'] as List) (id: (r as Map)['id'] as int, ad: '${r['ad']}'),
    ];

void main() {
  final api = HsApi(Api.bellekte(_Sunucu()));
  final bakkal = _urunler('bakkal');
  final kuru = _urunler('kuruyemis');
  HsUrun bul(List<HsUrun> l, String ad) => l.firstWhere((u) => u.ad == ad);
  final daralar = HsAyarlar((jsonDecode(_veri('hs_bakkal_ayarlar')) as Map).cast<String, dynamic>()).daralar;
  String yontemAdi(String k) => const {'cash': 'Nakit', 'credit_card': 'Kredi kartı'}[k] ?? k;

  setUpAll(() async {
    await _fontlar();
  });

  for (final (ad, boyut) in [('genis', const Size(1366, 800)), ('telefon', const Size(400, 860))]) {
    Future<BuildContext> kur(WidgetTester t) async {
      t.view.physicalSize = boyut;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await hsGorselleriYukle(t);
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: temaKur(),
        locale: const Locale('tr', 'TR'),
        supportedLocales: const [Locale('tr', 'TR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, c) => RepaintBoundary(key: _sinir, child: c),
        home: Scaffold(key: _ev, body: const SizedBox.expand()),
      ));
      return _ev.currentContext!;
    }

    Future<void> bekle(WidgetTester t) async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> kapat(WidgetTester t) async {
      Navigator.of(_ev.currentContext!).popUntil((r) => r.isFirst);
      await t.pumpAndSettle();
    }

    testWidgets('hs pencereler kucuk $ad', (t) async {
      final c = await kur(t);
      // Barkodsuz ürün
      hsCesitliPenceresi(c, sonKdv: '20');
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '45,50');
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-cesitli-$ad');
      expect(find.text('Sepete ekle (Enter)'), findsOneWidget);
      await kapat(t);
      // İndirim
      hsIndirimPenceresi(c, taban: 9500);
      await t.pumpAndSettle();
      await t.tap(find.text('%10'));
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-indirim-$ad');
      expect(find.text('−₺9,50'), findsOneWidget);
      await kapat(t);
      // Kupon
      hsKuponPenceresi(c);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'HOSGELDIN');
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-kupon-$ad');
      await kapat(t);
      // Fiyat sorgu: görselli adet ürünü + görselsiz tartılı (100 g, stok)
      hsFiyatSorPenceresi(c, urun: bul(bakkal, 'Maden Suyu'));
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-fiyat-$ad');
      await kapat(t);
      hsFiyatSorPenceresi(c, urun: bul(kuru, 'Antep Fıstığı'), yuzGram: true);
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-fiyat-kg-$ad');
      expect(find.text('100 g ₺120,00'), findsOneWidget);
      await kapat(t);
      // Dara listesi
      hsDaraPenceresi(c, api: api, mevcut: daralar, ambalajUrunleri: const []);
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-dara-$ad');
      expect(find.text('Dara ekle'), findsOneWidget);
      await kapat(t);
    });

    testWidgets('hs pencereler veresiye $ad', (t) async {
      final c = await kur(t);
      hsVeresiyePenceresi(c, api: api, toplam: 9500, nakitVar: true, listeYetki: true, ekleYetki: true);
      await bekle(t);
      await _yaz(t, '16-hs-veresiye-$ad');
      await t.tap(find.text('Ahmet Yılmaz'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).at(1), '20');
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-veresiye-secili-$ad');
      expect(find.text('₺75,00'), findsOneWidget);
      await t.tap(find.text('Yeni müşteri ekle'));
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-veresiye-yeni-$ad');
      await kapat(t);
      // yetkisiz: liste yok, ekleme yok
      hsVeresiyePenceresi(c, api: api, toplam: 9500, nakitVar: false, listeYetki: false, ekleYetki: false);
      await bekle(t);
      expect(find.text('Yeni müşteri ekle'), findsNothing);
      await kapat(t);
    });

    testWidgets('hs pencereler son satislar iade $ad', (t) async {
      final c = await kur(t);
      hsSonSatislarPenceresi(c, api: api, iadeYetki: true, yontemAdi: yontemAdi);
      await bekle(t);
      await _yaz(t, '16-hs-son-$ad');
      expect(find.text('#48213'), findsOneWidget);
      await t.tap(find.text('İade').first);
      await bekle(t);
      await t.tap(find.byIcon(Icons.add_rounded).first);
      await t.tap(find.text('Seç'));
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-iade-$ad');
      expect(find.text('₺169,40'), findsOneWidget);
      await kapat(t);
    });

    testWidgets('hs pencereler urun formu $ad', (t) async {
      final c = await kur(t);
      hsUrunFormu(c, api: api, reyonlar: _reyonlar('bakkal'), varsayilanKat: 245, fiyatYetki: true);
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-urun-yeni-$ad');
      await kapat(t);
      hsUrunFormu(c, api: api, urun: bul(bakkal, 'Beyaz Peynir'), reyonlar: _reyonlar('bakkal'), fiyatYetki: true);
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-urun-tarti-$ad');
      expect(find.text('Terazi PLU kodu'), findsOneWidget);
      await kapat(t);
      // Fiyat yetkisi yok: fiyat kilitli
      hsUrunFormu(c, api: api, urun: bul(kuru, 'Lokum Kutu 500 g'), reyonlar: _reyonlar('kuruyemis'), fiyatYetki: false);
      await t.pumpAndSettle();
      await t.tap(find.text('Barkod ekle'));
      await t.pumpAndSettle();
      await _yaz(t, '16-hs-urun-adet-$ad');
      expect(find.text('Fiyat değiştirme yetkiniz yok.'), findsOneWidget);
      await kapat(t);
    });
  }
}
