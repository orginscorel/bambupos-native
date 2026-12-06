// BÖREKÇİ — porsiyon satışı (hızlı satış): model ayrıştırma, sepet saklama,
// tamamla gövdesi (`porsiyon`), ürün formu alanları, ızgara kartı + "Kilo /
// Porsiyon" seçimi + sepet (geniş ve telefon). GORUNTU_DIZINI verilirse PNG yazar.
//   GORUNTU_DIZINI=/yol flutter test test/borekci_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/core/durum.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_api.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_modeller.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_porsiyon.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_urun_formu.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/ortak.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];

String _veri(String ad) => File('test/veri/$ad.json').readAsStringSync();

/// Sunucu urunSatiri biçiminde ürün (TurKatalog::borekci ile aynı fiyatlar).
Map<String, dynamic> _u(int id, String ad, int fiyat, {int kat = 1, bool tartili = false, int? porsiyon, int? gram, int? maliyet}) => {
      'id': id,
      'ad': ad,
      'kategori_id': kat,
      'fiyat_minor': fiyat,
      'barkod': null,
      'kod': tartili ? '${100 + id}' : null,
      'birim': tartili ? 'kg' : null,
      'tartili': tartili,
      'kdv': 1,
      'gorsel': null,
      'stok_takip': false,
      'stok': null,
      'satista': true,
      'alis_minor': null,
      'maliyet_minor': maliyet,
      'ek_barkodlar': [],
      'hizli': true,
      'porsiyon_minor': porsiyon,
      'porsiyon_gram': porsiyon == null ? null : (gram ?? 250),
    };

final _urunler = [
  _u(1, 'Su Böreği', 40000, tartili: true, porsiyon: 11000),
  _u(2, 'Kıymalı Börek', 42000, tartili: true, porsiyon: 12000),
  _u(3, 'Peynirli Börek', 36000, tartili: true, porsiyon: 10000),
  _u(4, 'Ispanaklı Börek', 34000, tartili: true, porsiyon: 9500),
  _u(5, 'Tepsi Böreği (karışık)', 36000, tartili: true, porsiyon: 10000, gram: 300),
  _u(6, 'Patatesli Börek', 30000, tartili: true),
  _u(7, 'Peynirli Poğaça', 2000, kat: 2),
  _u(8, 'Simit', 1500, kat: 2),
  _u(9, 'Çay', 1500, kat: 3),
  _u(10, 'Ayran', 2500, kat: 3),
];

final _katalog = {
  'kategoriler': [
    {'id': 1, 'ad': 'Börekler', 'adet': 6},
    {'id': 2, 'ad': 'Poğaça & Simit', 'adet': 2},
    {'id': 3, 'ad': 'İçecek', 'adet': 2},
  ],
  'reyonlar': [
    {'id': 1, 'ad': 'Börekler'},
    {'id': 2, 'ad': 'Poğaça & Simit'},
    {'id': 3, 'ad': 'İçecek'},
  ],
  'urunler': _urunler,
  'hizli': [for (final u in _urunler) u['id']],
  'skt': [],
};

Map<String, dynamic> _ayarHam() => (jsonDecode(_veri('hs_bakkal_ayarlar')) as Map<String, dynamic>)
  ..['isletme_turu'] = 'borekci'
  ..['porsiyon'] = true
  ..['tarti_birim'] = 'g'
  ..['gramajlar'] = [250, 500, 750, 1000, 1500, 2000];

class _Sunucu implements HttpClientAdapter {
  _Sunucu(this.oturum, this.yanitlar);
  final String oturum;
  final Map<String, String> yanitlar;
  final istekler = <(String, String, Object?)>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async {
    final yol = o.uri.path;
    istekler.add((o.method, yol, o.data));
    final govde = yol == '/api/v1/uygulama/oturum' ? oturum : (yanitlar[yol] ?? '{}');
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
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
  }
}

final _sinir = GlobalKey();

Map<String, dynamic> _oturumHam() => (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>()
  ..['yetkiler'] = ['orders.create', 'orders.view', 'payments.take', 'catalog.view']
  ..['isletme_turu'] = {
    'tur': 'borekci',
    'akis': 'hizli_satis',
    'yetenekler': {'terazi': true},
  };

Future<(UygulamaDurumu, _Sunucu)> _durum(Map<String, String> yanitlar) async {
  SharedPreferences.setMockInitialValues({});
  final sunucu = _Sunucu(jsonEncode(_oturumHam()), yanitlar);
  final api = Api.bellekte(sunucu);
  return (UygulamaDurumu.test(api, await SharedPreferences.getInstance(), Directory.systemTemp.createTempSync('bbpos').path), sunucu);
}

Widget _uygulama(UygulamaDurumu? d, Widget ekran) {
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: temaKur(),
    locale: const Locale('tr', 'TR'),
    supportedLocales: const [Locale('tr', 'TR')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (_, c) => RepaintBoundary(key: _sinir, child: c),
    home: Scaffold(body: ekran),
  );
  return d == null ? app : DurumKapsami(durum: d, child: app);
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

Future<void> _bekle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _dokun(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _bekle(t);
}

void main() {
  setUpAll(_fontlar);

  group('model', () {
    test('HsUrun / HsAyarlar porsiyon alanları', () {
      final su = HsUrun(_urunler[0]);
      expect(su.porsiyonMinor, 11000);
      expect(su.porsiyonGram, 250);
      expect(su.porsiyonVar, isTrue);
      // Alan yoksa / 0 ise null.
      final eski = HsUrun({'id': 1, 'tartili': true, 'fiyat_minor': 100});
      expect(eski.porsiyonMinor, isNull);
      expect(eski.porsiyonGram, isNull);
      expect(eski.porsiyonVar, isFalse);
      expect(HsUrun({'id': 1, 'tartili': true, 'porsiyon_minor': 0}).porsiyonVar, isFalse);
      // Tartılı değilse porsiyon yok sayılır.
      expect(HsUrun({'id': 1, 'tartili': false, 'porsiyon_minor': 500}).porsiyonVar, isFalse);

      final a = HsAyarlar(_ayarHam());
      expect(a.porsiyon, isTrue);
      expect(a.porsiyonlu(su), isTrue);
      expect(a.porsiyonlu(HsUrun(_urunler[5])), isFalse); // Patatesli: porsiyon fiyatı yok
      expect(a.tartiBirim, 'g');
      expect(a.yuzGramGoster, isTrue);
      expect(a.gramajlar, [250, 500, 750, 1000, 1500, 2000]);
      expect(HsAyarlar.bos.porsiyon, isFalse);
      expect(HsAyarlar.bos.porsiyonlu(su), isFalse); // tür kapalı → seçim sorulmaz
    });

    test('porsiyon satırı: tutar, ad, tamamla / hesapla gövdesi, zararına', () {
      final s = HsSatir(uid: 'p', urun: HsUrun(_urunler[0]), qty: 2, porsiyon: true);
      expect(s.porsiyonAdedi, 2);
      expect(s.tartili, isFalse);
      expect(s.birimFiyat, 11000);
      expect(s.tutar, 22000);
      expect(s.porsiyonToplamGram, 500);
      expect(s.porsiyonYazi, '2 porsiyon (500 g)');
      expect(s.gorunenAd, 'Su Böreği · 2 porsiyon (500 g)');
      expect(s.tamamlaJson(), {'product_id': 1, 'qty': 1, 'porsiyon': 2, 'birim_minor': null});
      expect(s.tamamlaJson().containsKey('gram'), isFalse);
      expect(s.hesaplaJson(), {'product_id': 1, 'qty': 2, 'gram': null, 'birim_minor': 11000});
      // Kasada fiyat değişti: birim_minor = porsiyon başı fiyat.
      s.birimMinor = 10000;
      expect(s.tutar, 20000);
      expect(s.ozelFiyat, isTrue);
      expect(s.tamamlaJson()['birim_minor'], 10000);
      // 300 g porsiyon, 4 adet → 1,2 kg.
      expect(HsSatir(uid: 'q', urun: HsUrun(_urunler[4]), qty: 4, porsiyon: true).porsiyonYazi, '4 porsiyon (1,2 kg)');
      // Maliyet kilo başına: 250 g porsiyonun maliyeti 400/4 = ₺100.
      expect(HsSatir(uid: 'z', urun: HsUrun(_u(1, 'x', 40000, tartili: true, porsiyon: 11000, maliyet: 40000)), porsiyon: true).zararina, isFalse);
      expect(HsSatir(uid: 'z', urun: HsUrun(_u(1, 'x', 40000, tartili: true, porsiyon: 9000, maliyet: 40000)), porsiyon: true).zararina, isTrue);
      // Normal satır etkilenmez.
      final n = HsSatir(uid: 'n', urun: HsUrun(_urunler[6]), qty: 3);
      expect(n.porsiyonAdedi, isNull);
      expect(n.gorunenAd, 'Peynirli Poğaça');
      expect(n.tamamlaJson().containsKey('porsiyon'), isFalse);
    });

    test('sepet saklama: porsiyon geri yüklenir, eski kayıt uyumlu', () {
      final sp = HsSepet(1)
        ..satirlar.addAll([
          HsSatir(uid: 'a', urun: HsUrun(_urunler[0]), qty: 3, porsiyon: true),
          HsSatir(uid: 'b', urun: HsUrun(_urunler[0]), gram: 750),
          HsSatir(uid: 'c', urun: HsUrun(_urunler[7]), qty: 2),
        ]);
      final y = HsSepet.jsondan(jsonDecode(jsonEncode(sp.json())) as Map<String, dynamic>);
      expect(y.satirlar[0].porsiyon, isTrue);
      expect(y.satirlar[0].porsiyonAdedi, 3);
      expect(y.satirlar[0].tutar, 33000);
      expect(y.satirlar[1].porsiyon, isFalse);
      expect(y.satirlar[1].tutar, 30000);
      expect(y.satirlar[2].porsiyon, isFalse);
      expect(y.araToplam, 33000 + 30000 + 3000);
      // Eski kayıt (alan yok) → porsiyonsuz; tartılı satırda bayrak yok sayılır.
      expect(HsSatir.jsondan({'uid': 'x', 'urun': _urunler[0], 'qty': 2}).porsiyon, isFalse);
      expect(HsSatir.jsondan({'uid': 'x', 'urun': _urunler[0], 'gram': 500, 'porsiyon': true}).porsiyon, isFalse);
      expect(sp.json()['satirlar'][2].containsKey('porsiyon'), isFalse);
    });

    test('ürün formu gövdesi: porsiyon_minor / porsiyon_gram', () {
      final f = HsUrunFormu(ad: 'Su Böreği', fiyat: 40000, tartili: true, porsiyonMinor: 11000, porsiyonGram: 250);
      expect(f.alanlar()['porsiyon_minor'], '11000');
      expect(f.alanlar()['porsiyon_gram'], '250');
      final kapat = HsUrunFormu(ad: 'Su Böreği', fiyat: 40000, tartili: true, porsiyonMinor: 0);
      expect(kapat.alanlar()['porsiyon_minor'], '0');
      expect(kapat.alanlar().containsKey('porsiyon_gram'), isFalse);
      final yok = HsUrunFormu(ad: 'Simit', fiyat: 1500);
      expect(yok.alanlar().containsKey('porsiyon_minor'), isFalse);
      expect(yok.alanlar().containsKey('porsiyon_gram'), isFalse);
    });
  });

  testWidgets('ürün formu: porsiyon alanları yalnız tartılıda', (t) async {
    t.view.physicalSize = const Size(1366, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final sunucu = _Sunucu('{}', {
      '/api/v1/hizli-satis/urun/1': jsonEncode({'urun': _urunler[0]}),
    });
    final api = HsApi(Api.bellekte(sunucu));
    await t.pumpWidget(_uygulama(
      null,
      Builder(
        builder: (c) => Center(
          child: FilledButton(
            onPressed: () => hsUrunFormu(c, api: api, urun: HsUrun(_urunler[0]), reyonlar: const [(id: 1, ad: 'Börekler')], fiyatYetki: true, porsiyon: true),
            child: const Text('Aç'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('Aç'));
    await _bekle(t);
    expect(find.textContaining('Porsiyon fiyatı', findRichText: true), findsOneWidget);
    expect(find.textContaining('Porsiyon gramı', findRichText: true), findsOneWidget);
    expect(find.text('110,00'), findsOneWidget);
    await _yaz(t, '45-borek-urun-formu');
    // Adet'e geçince alanlar gizlenir.
    await _dokun(t, find.text('Adet').first);
    expect(find.textContaining('Porsiyon fiyatı', findRichText: true), findsNothing);
    // Tartılıya dön, porsiyon fiyatını değiştir → gövdede gider.
    await _dokun(t, find.text('Tartılı (kg)').first);
    await t.enterText(find.widgetWithText(TextField, '110,00'), '120');
    await _dokun(t, find.text('Kaydet'));
    final g = sunucu.istekler.lastWhere((i) => i.$2 == '/api/v1/hizli-satis/urun/1').$3;
    final alanlar = g is FormData ? {for (final e in g.fields) e.key: e.value} : (g as Map).cast<String, dynamic>();
    expect(alanlar['porsiyon_minor'], '12000');
    expect(alanlar['porsiyon_gram'], '250');
    expect(t.takeException(), isNull);
  });

  for (final (ad, boyut) in [('genis', Size(1366, 800)), ('telefon', Size(400, 860))]) {
    testWidgets('börekçi hızlı satış: kart + porsiyon seçimi + sepet $ad', (t) async {
      t.view.physicalSize = boyut;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final (d, sunucu) = await _durum({
        '/api/v1/hizli-satis/ayarlar': jsonEncode(_ayarHam()),
        '/api/v1/hizli-satis/katalog': jsonEncode(_katalog),
        '/api/v1/hizli-satis/tamamla': jsonEncode({'id': 9001, 'toplam_minor': 0, 'odenen_minor': 0, 'veresiye_minor': 0, 'para_ustu_minor': 0, 'mali_bekleyen': []}),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const HizliSatisEkrani()));
      await _bekle(t);
      if (ad == 'telefon') {
        await _dokun(t, find.text('Hızlı').first);
      }
      // Kart: kg fiyatı + "Porsiyon ₺110,00"; porsiyonsuz börekte "100 g" satırı.
      expect(find.textContaining('Porsiyon ', findRichText: true), findsWidgets);
      expect(find.text('100 g ₺30,00'), findsOneWidget);
      expect(t.takeException(), isNull);
      await _yaz(t, '40-borek-izgara-$ad');

      // Su Böreği → seçim penceresi → 2 (hızlı) + 1 = 3 porsiyon.
      await _dokun(t, find.text('Su Böreği').first);
      expect(find.text('Kilo ile (tart)'), findsOneWidget);
      expect(find.text('Porsiyon / tabak'), findsOneWidget);
      await _dokun(t, find.byKey(const ValueKey('porsiyon-hizli-2')));
      await _dokun(t, find.byTooltip('Artır').last);
      expect(find.text('3 porsiyon · 750 g'), findsOneWidget);
      expect(find.text('₺330,00'), findsWidgets);
      expect(t.takeException(), isNull);
      await _yaz(t, '41-borek-porsiyon-secim-$ad');
      await _dokun(t, find.text('Sepete ekle'));
      expect(find.text('Kilo ile (tart)'), findsNothing);

      // Aynı ürün yine porsiyon → satır birleşir (3 + 1 = 4).
      await _dokun(t, find.text('Su Böreği').first);
      await _dokun(t, find.text('Sepete ekle'));
      // "Kilo ile" → tartı penceresi açılır (kapatılır).
      await _dokun(t, find.text('Kıymalı Börek').first);
      await _dokun(t, find.byKey(const ValueKey('porsiyon-kilo')));
      expect(find.text('Porsiyon / tabak'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await _bekle(t);
      if (find.byTooltip('Kapat').evaluate().isNotEmpty) await _dokun(t, find.byTooltip('Kapat').last);

      // Adetli ürün doğrudan eklenir (seçim yok).
      await _dokun(t, find.text('Peynirli Poğaça').first);
      expect(find.text('Kilo ile (tart)'), findsNothing);

      if (ad == 'telefon') {
        await _dokun(t, find.textContaining('Sepet · ').first);
      }
      expect(find.text('Su Böreği · 4 porsiyon (1 kg)'), findsOneWidget);
      expect(find.text('₺440,00'), findsWidgets);
      await _yaz(t, '42-borek-sepet-$ad');
      // − ile porsiyon azalır.
      await _dokun(t, find.byTooltip('Azalt').first);
      expect(find.text('Su Böreği · 3 porsiyon (750 g)'), findsOneWidget);
      expect(t.takeException(), isNull);

      if (ad == 'genis') {
        await _dokun(t, find.text('NAKİT'));
        await _dokun(t, find.textContaining('Satışı bitir'));
        await t.pump(const Duration(seconds: 3));
        await _bekle(t);
        final tamamla = sunucu.istekler.firstWhere((i) => i.$2 == '/api/v1/hizli-satis/tamamla').$3 as Map;
        final kalemler = (tamamla['kalemler'] as List).cast<Map>();
        expect(kalemler.first, {'product_id': 1, 'qty': 1, 'porsiyon': 3, 'birim_minor': null});
        expect(kalemler.first.containsKey('gram'), isFalse);
        expect(kalemler.any((k) => k['product_id'] == 7 && k['qty'] == 1 && k['porsiyon'] == null), isTrue);
      }
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('kategoriler solda kalıcı (geniş): seçim paneli kapatmaz', (t) async {
    t.view.physicalSize = const Size(1366, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (d, _) = await _durum({
      '/api/v1/hizli-satis/ayarlar': jsonEncode(_ayarHam()),
      '/api/v1/hizli-satis/katalog': jsonEncode(_katalog),
    });
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const HizliSatisEkrani()));
    await _bekle(t);
    expect(find.text('Tümü'), findsWidgets);
    await _dokun(t, find.text('Börekler').first);
    // Panel açık kalır: "Tümü" satırı ve "Gizle" düğmesi hâlâ görünür.
    expect(find.text('Tümü'), findsWidgets);
    expect(find.text('Gizle'), findsOneWidget);
    expect(t.takeException(), isNull);
    await _yaz(t, '44-kategoriler-solda-genis');
  });

  testWidgets('porsiyon penceresi: klavye ve sınırlar (telefon)', (t) async {
    t.view.physicalSize = const Size(400, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    HsPorsiyonSonuc? r;
    await t.pumpWidget(_uygulama(
      null,
      Builder(
        builder: (c) => Center(
          child: FilledButton(onPressed: () async => r = await hsPorsiyonPenceresi(c, urun: HsUrun(_urunler[4])), child: const Text('Aç')),
        ),
      ),
    ));
    await t.tap(find.text('Aç'));
    await _bekle(t);
    expect(find.text('1 porsiyon · 300 g'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.digit5);
    await t.pump();
    expect(find.text('5 porsiyon · 1,5 kg'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.numpadSubtract);
    await t.pump();
    expect(find.text('₺400,00'), findsOneWidget);
    await _yaz(t, '43-borek-porsiyon-telefon-penceresi');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _bekle(t);
    expect(r, (kilo: false, adet: 4));
    expect(t.takeException(), isNull);
  });
}
