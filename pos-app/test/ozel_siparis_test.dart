// ÖZEL SİPARİŞ (pastane) + +18 (tütün/alkol) etiketi: model ayrıştırma, ekran
// görünürlüğü, liste ekranı, form, hızlı satış paneli → sepete ekleme → satış
// tamamlanınca /odeme çağrısı. GORUNTU_DIZINI verilirse PNG yazar.
//   GORUNTU_DIZINI=/yol flutter test test/ozel_siparis_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/core/durum.dart';
import 'package:bambumpos_pos/core/modeller.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_api.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_modeller.dart';
import 'package:bambumpos_pos/ekranlar/cerceve.dart' show webSimge;
import 'package:bambumpos_pos/ekranlar/hizli_satis_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/kabuk.dart';
import 'package:bambumpos_pos/ekranlar/ortak.dart';
import 'package:bambumpos_pos/ekranlar/ozel_siparis/os_api.dart';
import 'package:bambumpos_pos/ekranlar/ozel_siparis/os_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/ozel_siparis/os_form.dart';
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

Map<String, dynamic> _s(int id, {required String musteri, required String yazi, required String urun, int tutar = 120000, int odenen = 0, String durum = 'alindi', bool gecikti = false, String? pasta, String? not, int? kisi, String sekil = 'gel_al', String? adres, String? tel}) => {
      'id': id,
      'no': id,
      'musteri_ad': musteri,
      'telefon': tel,
      'teslim_tarih': '2026-12-06',
      'teslim_saat': '15:00',
      'teslim_gun_fark': 0,
      'teslim_yazi': yazi,
      'kisi_sayisi': kisi,
      'urun': urun,
      'pasta_yazisi': pasta,
      'not': not,
      'teslim_sekli': sekil,
      'adres': adres,
      'tutar_minor': tutar,
      'odenen_minor': odenen,
      'kalan_minor': tutar - odenen,
      'odemeler': [],
      'durum': durum,
      'durum_ad': osDurumAdlari[durum],
      'gecikti': gecikti,
      'kalem_adi': 'Özel sipariş #$id',
      'olusturuldu': '2026-12-04 10:00',
    };

final _siparisler = [
  _s(41, musteri: 'Elif Kaya', tel: '0532 111 22 33', yazi: 'Bugün 11:00', urun: 'Çilekli yaş pasta', gecikti: true, kisi: 8, pasta: 'İyi ki doğdun Elif', odenen: 30000, durum: 'hazir'),
  _s(42, musteri: 'Mehmet Demir', tel: '0555 444 55 66', yazi: 'Bugün 15:00', urun: 'Çikolatalı yaş pasta, 2 kat', kisi: 20, pasta: 'Mutlu yıllar Deniz', not: 'Fındık alerjisi var — üstünde fındık olmasın. Mum: 7 yaş.', tutar: 250000, durum: 'hazirlaniyor'),
  _s(43, musteri: 'Ayşe Yıldız', yazi: 'Yarın 10:30', urun: 'Börek tepsisi (ıspanaklı)', tutar: 90000, odenen: 90000, sekil: 'adres', adres: 'Cumhuriyet Mah. Atatürk Cad. No: 12 D: 4, Erbaa'),
  _s(44, musteri: 'Can Öztürk', yazi: 'Yarın 18:00', urun: 'Profiterol pasta', kisi: 12),
];

const _ozet = {'geciken': 1, 'bugun': 2, 'yarin': 2, 'hazir': 1, 'aktif': 4};

class _Sunucu implements HttpClientAdapter {
  _Sunucu(this.oturum, this.yanitlar);
  final String oturum;
  final Map<String, String> yanitlar;
  final istekler = <(String, String, Object?)>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async {
    final yol = o.uri.path;
    istekler.add((o.method, yol, o.data));
    String govde;
    if (yol == '/api/v1/uygulama/oturum') {
      govde = oturum;
    } else if (yanitlar.containsKey(yol)) {
      govde = yanitlar[yol]!;
    } else if (RegExp(r'^/api/v1/ozel-siparisler/(\d+)/(odeme|durum)$').hasMatch(yol)) {
      final id = int.parse(RegExp(r'\d+').firstMatch(yol)!.group(0)!);
      final s = Map<String, dynamic>.from(_siparisler.firstWhere((x) => x['id'] == id, orElse: () => _siparisler.first));
      if (yol.endsWith('durum')) s['durum'] = (o.data as Map)['durum'];
      govde = jsonEncode({'siparis': s});
    } else {
      govde = '{}';
    }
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
    'tur': 'pastane',
    'akis': 'hizli_satis',
    'yetenekler': {'ozel_siparis': true, 'terazi': true},
  };

Future<(UygulamaDurumu, _Sunucu)> _durum(Map<String, String> yanitlar) async {
  SharedPreferences.setMockInitialValues({});
  final sunucu = _Sunucu(jsonEncode(_oturumHam()), yanitlar);
  final api = Api.bellekte(sunucu);
  return (UygulamaDurumu.test(api, await SharedPreferences.getInstance(), Directory.systemTemp.createTempSync('bbpos').path), sunucu);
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

Future<void> _dokun(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await t.pump();
}

Future<void> _yazGir(WidgetTester t, Finder f, String metin) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.enterText(f, metin);
  await t.pump();
}

void main() {
  setUpAll(_fontlar);

  group('model', () {
    test('OzelSiparis ayrıştırma', () {
      final s = OzelSiparis(_s(42, musteri: 'Mehmet', yazi: 'Bugün 15:00', urun: 'Pasta', tutar: 250000, odenen: 50000, durum: 'hazirlaniyor', kisi: 20, pasta: 'Mutlu yıllar'));
      expect(s.no, 42);
      expect(s.kalan, 200000);
      expect(s.kisiSayisi, 20);
      expect(s.pastaYazisi, 'Mutlu yıllar');
      expect(s.not, '');
      expect(s.sonrakiDurum, 'hazir');
      expect(s.kapali, isFalse);
      expect(s.kalemAdi, 'Özel sipariş #42');
      // Eksik alanlar: güvenli varsayılanlar.
      final b = OzelSiparis({'id': 7, 'tutar_minor': 1000, 'odenen_minor': 300, 'durum': 'bilinmeyen'});
      expect(b.no, 7);
      expect(b.kalan, 700);
      expect(b.durum, 'alindi');
      expect(b.durumAd, 'Alındı');
      expect(b.kalemAdi, 'Özel sipariş #7');
      expect(b.teslimSekli, 'gel_al');
      expect(b.kisiSayisi, isNull);
      expect(OzelSiparis({'id': 1, 'durum': 'hazir'}).sonrakiDurum, 'teslim');
      expect(OzelSiparis({'id': 1, 'durum': 'teslim'}).sonrakiDurum, isNull);
      expect(OzelSiparis({'id': 1, 'durum': 'iptal'}).kapali, isTrue);
    });

    test('liste + özet + form gövdesi', () {
      final l = OsListe({'siparisler': _siparisler, 'ozet': _ozet, 'yazabilir': true, 'durumlar': {'teslim': 'Teslim'}});
      expect(l.siparisler.length, 4);
      expect(l.ozet.geciken, 1);
      expect(l.ozet.yarin, 2);
      expect(l.durumlar['teslim'], 'Teslim');
      expect(l.durumlar['hazir'], 'Hazır');
      expect(OsListe(const {}).yazabilir, isTrue);
      final f = OsForm(musteriAd: 'A', teslimTarih: '2026-12-07', teslimSaat: '15:00', urun: 'Pasta', tutar: 120000, adres: 'x', kisiSayisi: 8);
      expect(f.json()['adres'], '');
      expect(f.json()['teslim_sekli'], 'gel_al');
      expect(f.json()['tutar_minor'], 120000);
      expect(OsForm(musteriAd: 'A', teslimTarih: 'x', teslimSaat: 'y', urun: 'u', tutar: 1, teslimSekli: 'adres', adres: 'Ev').json()['adres'], 'Ev');
      expect(osTarihYaz(DateTime(2026, 1, 5)), '2026-01-05');
      expect(osTarihGoster('2026-12-06'), '6 Aralık Pazar');
      expect(osTarihOku('bozuk'), isNull);
    });

    test('+18: HsUrun / HsAyarlar / form alanları', () {
      expect(HsUrun({'id': 1}).yas18, isFalse);
      final t = HsUrun({'id': 1, 'tutun': true});
      expect(t.tutun, isTrue);
      expect(t.yas18, isTrue);
      expect(t.yas18Ipucu, 'Tütün ürünü');
      expect(HsUrun({'id': 1, 'alkol': true}).yas18Ipucu, 'Alkollü içecek');
      expect(HsAyarlar(const {}).urunIsaretleri, isEmpty);
      expect(HsAyarlar({'urun_isaretleri': ['tutun', 'alkol', 'bilinmez']}).urunIsaretleri, ['tutun', 'alkol']);
      final f = HsUrunFormu(ad: 'Sigara', fiyat: 10000, isaretler: {'tutun': true});
      expect(f.alanlar()['tutun'], '1');
      expect(f.alanlar().containsKey('alkol'), isFalse);
      expect(HsUrunFormu(ad: 'x', fiyat: 1).alanlar().containsKey('tutun'), isFalse);
    });

    test('özel sipariş satırı: sakla/geri yükle + tamamla gövdesi', () {
      final x = HsSatir(
        uid: 'a',
        urun: HsUrun.cesitli(ad: 'Özel sipariş #42 · kapora', fiyat: 50000, kdv: '10'),
        birimMinor: 50000,
        cesitli: (ad: 'Özel sipariş #42 · kapora', kdv: '10'),
        ozel: (id: 42, tur: 'kapora'),
      );
      expect(x.tamamlaJson(), {'product_id': null, 'cesitli': {'ad': 'Özel sipariş #42 · kapora', 'kdv': '10'}, 'qty': 1, 'birim_minor': 50000});
      final y = HsSatir.jsondan(jsonDecode(jsonEncode(x.json())) as Map<String, dynamic>);
      expect(y.ozel, (id: 42, tur: 'kapora'));
      expect(y.tutar, 50000);
      expect(HsSatir.jsondan({'uid': 'b', 'urun': {'id': 1}}).ozel, isNull);
    });

    test('ekran görünürlüğü: yalnız yetenek açıkken', () {
      final ac = Oturum(_oturumHam());
      expect(ekranGorunur(ac, PosEkrani.ozelSiparis), isTrue);
      final l = ekranlariHesapla(ac);
      expect(l.indexOf(PosEkrani.ozelSiparis), l.indexOf(PosEkrani.hizliSatis) + 1);
      final kapali = Oturum(_oturumHam()..['isletme_turu'] = {'tur': 'market', 'akis': 'hizli_satis', 'yetenekler': {'terazi': true}});
      expect(ekranGorunur(kapali, PosEkrani.ozelSiparis), isFalse);
      final yetkisiz = Oturum(_oturumHam()..['yetkiler'] = ['catalog.view']);
      expect(ekranGorunur(yetkisiz, PosEkrani.ozelSiparis), isFalse);
      // Sunucu menü satırı: panel yolu yerel ekranı açar, 'cake' simgesi tanınır.
      expect(PosEkrani.yoldan('/panel/ozel-siparisler'), PosEkrani.ozelSiparis);
      expect(webSimge('cake'), Icons.cake_outlined);
    });
  });

  for (final (ad, boyut) in [('genis', Size(1366, 800)), ('telefon', Size(400, 860))]) {
    testWidgets('özel siparişler ekranı $ad', (t) async {
      t.view.physicalSize = boyut;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final (d, sunucu) = await _durum({
        '/api/v1/ozel-siparisler': jsonEncode({'siparisler': _siparisler, 'ozet': _ozet, 'yazabilir': true, 'durumlar': osDurumAdlari}),
      });
      await t.pumpWidget(_uygulama(d, const OzelSiparisEkrani()));
      await _bekle(t);
      expect(find.text('“İyi ki doğdun Elif”'), findsOneWidget);
      expect(find.text('Gecikti'), findsOneWidget);
      expect(t.takeException(), isNull);
      await _yaz(t, '20-ozel-liste-$ad');

      // Durum ilerletme: Hazırlanıyor → Hazır.
      await t.tap(find.widgetWithText(FilledButton, 'Hazır').first);
      await _bekle(t);
      expect(sunucu.istekler.any((i) => i.$2 == '/api/v1/ozel-siparisler/42/durum' && (i.$3 as Map)['durum'] == 'hazir'), isTrue);

      // Sekme: Geçmiş → kapsam=gecmis isteği.
      await t.tap(find.text('Geçmiş'));
      await _bekle(t);
      expect(sunucu.istekler.last.$2, '/api/v1/ozel-siparisler');

      // Yeni sipariş formu: boş kaydet → doğrulama hataları.
      await t.tap(find.textContaining('Yeni').first);
      await _bekle(t);
      await _yaz(t, '21-ozel-form-$ad');
      await t.ensureVisible(find.text('Siparişi al'));
      await t.tap(find.text('Siparişi al'));
      await _bekle(t);
      expect(find.text('Müşteri adını yazın.'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  // FORM v2: geniş pencerede iki sütun ve KAYDIRMASIZ (dikey Scrollable maxScrollExtent == 0).
  Finder dikeyKaydirma() => find.descendant(of: find.byKey(const ValueKey('os-form-kaydir')), matching: find.byType(Scrollable)).first;
  for (final (ad, boyut, sigmali) in [('1366x768', Size(1366, 768), true), ('1280x720', Size(1280, 720), true), ('telefon', Size(400, 860), false)]) {
    testWidgets('özel sipariş formu v2 $ad', (t) async {
      t.view.physicalSize = boyut;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final (d, sunucu) = await _durum({
        '/api/v1/ozel-siparisler': jsonEncode({'siparis': _siparisler[1]}),
      });
      OsFormSonuc? sonuc;
      await t.pumpWidget(_uygulama(
        d,
        Builder(
          builder: (c) => Center(
            child: FilledButton(
              onPressed: () async => sonuc = await osFormPenceresi(c, api: OsApi(d.api), kaporaAlani: true),
              child: const Text('Aç'),
            ),
          ),
        ),
      ));
      await _dokun(t, find.text('Aç'));
      await _bekle(t);
      // Varsayılan: yarın 16:00, özet alt çubukta.
      expect(find.textContaining('Yarın, '), findsOneWidget);
      expect(find.textContaining('· 16:00'), findsOneWidget);
      expect(find.text('Başka gün'), findsOneWidget);
      expect(find.text('Siparişi al'), findsOneWidget);

      // Saat 14 → 14:00 (dakika korunur), sonra :30 → 14:30.
      await _dokun(t, find.byKey(const ValueKey('os-saat-14')));
      await t.pump();
      expect(find.textContaining('· 14:00'), findsOneWidget);
      await _dokun(t, find.text(':30'));
      await t.pump();
      expect(find.textContaining('· 14:30'), findsOneWidget);
      await _dokun(t, find.byKey(const ValueKey('os-saat-11')));
      await t.pump();
      expect(find.textContaining('· 11:30'), findsOneWidget);
      // Bugün seçimi.
      await _dokun(t, find.text('Bugün'));
      await t.pump();
      expect(find.textContaining('Bugün, '), findsOneWidget);

      // Alanlar: ad, hazır ürün çipi, kişi, tutar, kapora; adrese teslim.
      await _yazGir(t, find.widgetWithText(TextField, 'Ad soyad'), 'Elif Kaya');
      await _dokun(t, find.text('Çikolatalı yaş pasta'));
      await _dokun(t, find.byKey(const ValueKey('os-kisi-12')));
      await _yazGir(t, find.widgetWithText(TextField, '0,00'), '1.200');
      await _yazGir(t, find.widgetWithText(TextField, 'alınmadı'), '300');
      await _dokun(t, find.text('Adrese teslim'));
      await t.pump();
      await _yazGir(t, find.widgetWithText(TextField, 'Teslim adresi (mahalle, sokak, no, daire)'), 'Cumhuriyet Mah. No 4');
      await t.pump();
      expect(find.textContaining('kapora sepete eklenir'), findsOneWidget);
      expect(t.takeException(), isNull);

      final kaydir = t.state<ScrollableState>(dikeyKaydirma()).position;
      if (sigmali) {
        // İki sütun: telefon alanı ile ürün alanı aynı satır hizasında değil, yan yana sütunlarda.
        expect(t.getTopLeft(find.textContaining('Ne hazırlanacak', findRichText: true)).dx, greaterThan(t.getTopLeft(find.textContaining('Teslim günü', findRichText: true)).dx + 300));
        expect(kaydir.maxScrollExtent, 0, reason: '$ad: form kaydırmasız sığmalı');
      }
      await _bekle(t);
      await _yaz(t, '30-ozel-form-v2-$ad');

      final dugme = find.text('Siparişi al');
      await t.ensureVisible(dugme);
      await t.tap(dugme);
      await _bekle(t);
      final istek = sunucu.istekler.lastWhere((i) => i.$2 == '/api/v1/ozel-siparisler');
      final g = istek.$3 as Map;
      expect(g['musteri_ad'], 'Elif Kaya');
      expect(g['urun'], 'Çikolatalı yaş pasta');
      expect(g['kisi_sayisi'], 12);
      expect(g['teslim_saat'], '11:30');
      expect(g['teslim_tarih'], osTarihYaz(DateTime.now()));
      expect(g['teslim_sekli'], 'adres');
      expect(g['adres'], 'Cumhuriyet Mah. No 4');
      expect(g['tutar_minor'], 120000);
      expect(sonuc?.kapora, 30000);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('özel sipariş formu v2: düzenleme + ileri gün 1366x768', (t) async {
    t.view.physicalSize = const Size(1366, 768);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (d, _) = await _durum({});
    final ileri = DateTime.now().add(const Duration(days: 20));
    final s = OzelSiparis({
      ..._siparisler[1],
      'teslim_tarih': osTarihYaz(ileri),
      'teslim_saat': '10:15',
      'odenen_minor': 50000,
      'teslim_sekli': 'adres',
      'adres': 'Atatürk Cad. 12',
    });
    await t.pumpWidget(_uygulama(
      d,
      Builder(builder: (c) => Center(child: FilledButton(onPressed: () => osFormPenceresi(c, api: OsApi(d.api), siparis: s), child: const Text('Aç')))),
    ));
    await t.tap(find.text('Aç'));
    await _bekle(t);
    final dd = '${ileri.day.toString().padLeft(2, '0')}.${ileri.month.toString().padLeft(2, '0')}';
    expect(find.text(dd), findsOneWidget); // "Başka gün" hücresi seçili, tarih yazar
    expect(find.text('Başka gün'), findsNothing);
    expect(find.text('Alınan ödeme'), findsOneWidget);
    expect(find.text('Kaydet'), findsOneWidget);
    expect(find.textContaining('· 10:15'), findsOneWidget);
    expect(t.state<ScrollableState>(dikeyKaydirma()).position.maxScrollExtent, 0);
    expect(t.takeException(), isNull);
    await _yaz(t, '31-ozel-form-v2-duzenle');
  });

  for (final (ad, boyut) in [('genis', Size(1366, 800)), ('telefon', Size(400, 860))]) {
    testWidgets('hızlı satış: özel sipariş paneli + +18 rozeti $ad', (t) async {
      t.view.physicalSize = boyut;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final katalog = jsonDecode(_veri('hs_bakkal_katalog')) as Map<String, dynamic>;
      final urunler = (katalog['urunler'] as List).cast<Map<String, dynamic>>();
      urunler.insertAll(0, [
        {...urunler.first, 'id': 9901, 'ad': 'Sigara Mavi', 'fiyat_minor': 9500, 'barkod': '8690000099010', 'gorsel': null, 'tutun': true, 'stok_takip': false},
        {...urunler.first, 'id': 9902, 'ad': 'Bira 50 cl', 'fiyat_minor': 8500, 'barkod': '8690000099020', 'gorsel': null, 'alkol': true, 'stok_takip': false},
      ]);
      katalog['hizli'] = [9901, 9902, ...(katalog['hizli'] as List)];
      final ayar = jsonDecode(_veri('hs_bakkal_ayarlar')) as Map<String, dynamic>..['urun_isaretleri'] = ['tutun', 'alkol'];
      final (d, sunucu) = await _durum({
        '/api/v1/hizli-satis/ayarlar': jsonEncode(ayar),
        '/api/v1/hizli-satis/katalog': jsonEncode(katalog),
        '/api/v1/ozel-siparisler/ozet': jsonEncode({'ozet': _ozet, 'yakin': _siparisler}),
        '/api/v1/hizli-satis/tamamla': jsonEncode({'id': 9001, 'toplam_minor': 0, 'odenen_minor': 0, 'veresiye_minor': 0, 'para_ustu_minor': 0, 'mali_bekleyen': []}),
      });
      await t.runAsync(d.oturumuYenile);
      await hsGorselleriYukle(t);
      await t.pumpWidget(_uygulama(d, const HizliSatisEkrani()));
      await _bekle(t);
      expect(find.byIcon(Icons.cake_outlined), findsOneWidget);
      expect(find.text('3'), findsWidgets); // geciken 1 + bugün 2

      // +18 ürünleri sepete.
      if (ad == 'telefon') {
        await t.tap(find.text('Hızlı').first);
        await _bekle(t);
      }
      await t.tap(find.text('Sigara Mavi').first);
      await _bekle(t);
      await t.tap(find.text('Bira 50 cl').first);
      await _bekle(t);
      expect(find.text('+18'), findsWidgets);

      // Panel → Mehmet'in siparişi teslim (kalan sepete).
      await t.tap(find.byIcon(Icons.cake_outlined));
      await _bekle(t);
      await _yaz(t, '22-hizli-ozel-panel-$ad');
      final teslim = find.textContaining('Teslim et · ');
      await t.ensureVisible(teslim.at(1));
      await t.tap(teslim.at(1));
      await _bekle(t);
      if (ad == 'genis') {
        expect(find.text('Özel sipariş #42 · Mehmet Demir'), findsOneWidget);
        await _yaz(t, '23-hizli-ozel-sepet-$ad');
        // Nakit → bitir → tamamla, ardından /odeme.
        await t.tap(find.text('NAKİT'));
        await _bekle(t);
        await t.tap(find.textContaining('Satışı bitir'));
        await _bekle(t);
        await t.pump(const Duration(seconds: 3));
        await _bekle(t);
        final odeme = sunucu.istekler.where((i) => i.$2 == '/api/v1/ozel-siparisler/42/odeme').toList();
        expect(odeme.length, 1);
        expect(odeme.first.$3, {'order_id': 9001, 'tutar_minor': 250000, 'tur': 'kalan'});
        final tamamla = sunucu.istekler.firstWhere((i) => i.$2 == '/api/v1/hizli-satis/tamamla').$3 as Map;
        final kalemler = (tamamla['kalemler'] as List).cast<Map>();
        expect(kalemler.any((k) => k['cesitli'] is Map && (k['cesitli'] as Map)['kdv'] == '10' && k['birim_minor'] == 250000), isTrue);
      } else {
        await t.tap(find.textContaining('Sepet · '));
        await _bekle(t);
        await _yaz(t, '23-hizli-ozel-sepet-$ad');
      }
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
    });
  }
}
