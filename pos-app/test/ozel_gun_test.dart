// ÖZEL GÜN TEMASI (2026-12-24): alan çözümü + müşteri ekranı 3 durum + alt şerit boşluk kuralı.
//   flutter test test/ozel_gun_test.dart
//   GORUNTU_DIZINI=<dizin> ile görüntüler de yazılır.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/core/ozel_gun_temasi.dart';
import 'package:bambumpos_pos/core/pin_temasi.dart';
import 'package:bambumpos_pos/ekranlar/cerceve.dart';
import 'package:bambumpos_pos/ekranlar/musteri_ekrani_gorunumu.dart';
import 'package:bambumpos_pos/ekranlar/ozel_gun_katmani.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'yazi_tipleri.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];
final _sinir = GlobalKey();

const _acik = {
  'tema': 'yilbasi',
  'ogeler': {'kar': true, 'isik': true, 'kardan': true, 'noel': true, 'sapka': true, 'ortu': true},
  'kar_yogunluk': 'orta',
  'durgun': false,
  'surum': 'test',
  'alanlar': {'pin': true, 'musteri_ekrani': true, 'ust_alt': true},
};

Map<String, dynamic> _veri(String durum, {Object? ozelGun = _acik}) {
  final kalemler = [
    for (final (ad, v, adet, f) in [
      ('Caffè Latte', 'Büyük · Yulaf sütü', 2, 14500),
      ('San Sebastian Cheesecake', null, 1, 21000),
      ('Americano', null, 1, 11000),
      ('Kruvasan (Tereyağlı)', null, 2, 9500),
      ('Limonata', 'Taze', 1, 8500),
    ])
      {'ad': ad, 'varyant': v, 'adet': adet, 'birim_fiyat_minor': f, 'tutar_minor': f * adet},
  ];
  final toplam = kalemler.fold<int>(0, (t, k) => t + (k['tutar_minor'] as int));
  return {
    'durum': durum,
    'kalemler': durum == 'siparis' ? kalemler : <Object>[],
    'ara_toplam_minor': toplam,
    'indirim_minor': 0,
    'toplam_minor': toplam,
    'odenen_minor': durum == 'odendi' ? toplam : 0,
    'kalan_minor': durum == 'odendi' ? 0 : toplam,
    'sadakat': durum == 'bos' ? null : {'uye_adi': 'Ayşe Yılmaz', 'kartlar': [{'ad': 'Kahve kartı', 'damga': 6, 'hedef': 10, 'artis': 2}]},
    'marka': 'BamBumPOS Demo Kafe',
    'ayar': {'karsilama': 'Hoş geldiniz', 'tesekkur': 'Teşekkür ederiz'},
    'kunye': {'sube': 'Merkez Şube', 'kasa': 'Kasa 1', 'kasiyer': 'Demo Yönetici'},
    'ek': {
      'tema': {'sablon': 'pin', 'duzen': 'kavis', 'goster': {'konfeti': false}},
      'gorseller': <String, String>{},
      'ozel_gun': ?ozelGun,
    },
  };
}

Future<void> _yaz(WidgetTester t, String ad) async {
  if (_dizin == null) return;
  await t.runAsync(() async {
    final b = _sinir.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory(_dizin!).createSync(recursive: true);
    File('$_dizin/$ad.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _ikonlar() async {
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent.path;
  final kok = Platform.environment['FLUTTER_FONTLARI'] ?? '$artifacts/material_fonts';
  final f = File('$kok/MaterialIcons-Regular.otf');
  if (!f.existsSync()) return;
  final ikon = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  await ikon.load();
}

void main() {
  group('OzelGunTemasi.coz', () {
    test('alanlar yok (eski sunucu) = standart; PIN pin_temasi ile kalır', () {
      expect(OzelGunTemasi.coz({'tema': 'yilbasi'}), OzelGunTemasi.standart);
      expect(OzelGunTemasi.coz(null).etkin, isFalse);
      expect(OzelGunTemasi.coz('bozuk{').etkin, isFalse);
      expect(OzelGunTemasi.coz({'tema': 'standart', 'alanlar': {'ust_alt': true}}).etkin, isFalse);
    });
    test('alan seçimi', () {
      final t = OzelGunTemasi.coz({..._acik, 'alanlar': {'pin': true, 'musteri_ekrani': false, 'ust_alt': 1}});
      expect(t.etkin, isTrue);
      expect(t.alan('ust_alt').etkin, isTrue);
      expect(t.alan('musteri_ekrani'), PinTemasi.standart);
      expect(t.alan('pin').etkin, isTrue);
      expect(OzelGunTemasi.coz(t.toJson()), t);
      expect(OzelGunTemasi.coz({..._acik, 'alanlar': {'pin': false, 'musteri_ekrani': false, 'ust_alt': false}}), OzelGunTemasi.standart);
    });
    test('sunucudan: ustAlt bildirimi + önbellek; kapanınca standart', () async {
      SharedPreferences.setMockInitialValues({});
      expect(OzelGunTemasi.sunucudan(_acik), isTrue);
      expect(OzelGunTemasi.ustAlt.value.etkin, isTrue);
      expect(OzelGunTemasi.sunucudan(_acik), isFalse); // aynı → değişiklik yok
      await Future<void>.delayed(Duration.zero);
      OzelGunTemasi.ustAlt.value = PinTemasi.standart;
      await OzelGunTemasi.kur();
      expect(OzelGunTemasi.ustAlt.value.etkin, isTrue);
      OzelGunTemasi.sunucudan(const {'tema': 'standart'});
      expect(OzelGunTemasi.ustAlt.value, PinTemasi.standart);
    });
  });

  group('müşteri ekranı', () {
    setUpAll(() async {
      await yaziTipleriniYukle();
      await _ikonlar();
    });
    for (final (ad, boyut) in [('1366x768', const Size(1366, 768)), ('1024x768', const Size(1024, 768)), ('1920x1080', const Size(1920, 1080)), ('390x844', const Size(390, 844))]) {
      for (final (durum, tema) in [('bos', true), ('siparis', true), ('odendi', true), ('odendi', false), ('bos', false)]) {
        testWidgets('$durum ${tema ? 'yilbasi' : 'standart'} $ad', (t) async {
          t.view.physicalSize = boyut;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          final hatalar = <FlutterErrorDetails>[];
          final eski = FlutterError.onError;
          FlutterError.onError = hatalar.add;
          try {
            await t.pumpWidget(RepaintBoundary(key: _sinir, child: MusteriEkraniUygulamasi(ilkVeri: _veri(durum, ozelGun: tema ? _acik : const {'tema': 'standart'}))));
            for (var i = 0; i < 5; i++) {
              await t.pump(const Duration(milliseconds: 400));
            }
            final katman = find.byType(MusteriTemaKatmani);
            expect(katman, tema ? findsNWidgets(2) : findsNothing, reason: 'standartken katman eklenmez');
            await _yaz(t, 'musteri-$ad-$durum-${tema ? 'yilbasi' : 'standart'}');
          } finally {
            FlutterError.onError = eski;
          }
          expect(hatalar.map((e) => e.exceptionAsString()).toList(), isEmpty);
          await t.pumpWidget(const SizedBox());
        });
      }
    }

    testWidgets('alan kapalı (musteri_ekrani=false) → katman yok', (t) async {
      t.view.physicalSize = const Size(1366, 768);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MusteriEkraniUygulamasi(ilkVeri: _veri('bos', ozelGun: {..._acik, 'alanlar': {'pin': true, 'musteri_ekrani': false, 'ust_alt': true}})));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(MusteriTemaKatmani), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('alt şerit / üst çubuk boşluk kuralı', () {
    setUpAll(() async {
      await yaziTipleriniYukle();
      await _ikonlar();
    });
    tearDown(() => OzelGunSerit.testTema = null);

    SeritKisayol ks(String ad, IconData i, {bool secili = false}) => SeritKisayol(ad: ad, kisa: ad, ikon: i, secili: secili, bas: () {});
    final azMenu = [ks('Masalar', Icons.table_restaurant_outlined, secili: true)];
    final cokMenu = [
      ks('Masalar', Icons.table_restaurant_outlined, secili: true),
      ks('Kasa', Icons.point_of_sale_outlined),
      ks('Adisyonlar', Icons.receipt_long_outlined),
      ks('Mutfak', Icons.soup_kitchen_outlined),
      ks('Paket', Icons.delivery_dining_outlined),
      ks('Raporlar', Icons.bar_chart_rounded),
      ks('Giderler', Icons.payments_outlined),
      ks('Gün sonu', Icons.nightlight_outlined),
    ];

    for (final (ad, g) in [('1366', 1366.0), ('1024', 1024.0), ('390', 390.0)]) {
      for (final (menuAd, menu) in [('az', azMenu), ('cok', cokMenu)]) {
        for (final tema in [true, false]) {
          testWidgets('alt şerit $ad $menuAd ${tema ? 'yilbasi' : 'standart'}', (t) async {
            t.view.physicalSize = Size(g, 300);
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.reset);
            OzelGunSerit.testTema = tema ? PinTemasi.coz(_acik) : PinTemasi.standart;
            OzelGunSerit.rapor.clear();
            final hatalar = <FlutterErrorDetails>[];
            final eski = FlutterError.onError;
            FlutterError.onError = hatalar.add;
            try {
              await t.pumpWidget(MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ThemeData(fontFamily: 'Inter', useMaterial3: true),
                home: RepaintBoundary(
                  key: _sinir,
                  child: Scaffold(
                    backgroundColor: const Color(0xFFF1F3F8),
                    body: const SizedBox.expand(),
                    bottomNavigationBar: AltCubuk(isletme: 'BamBumPOS Demo Kafe', cihaz: 'Kasa 1', kisi: 'Demo Yönetici', rol: 'Sahip', kisayollar: menu, tumu: () {}),
                  ),
                ),
              ));
              await t.pump(const Duration(milliseconds: 300));
              await t.pump(const Duration(milliseconds: 300));
              await _yaz(t, 'alt-$ad-$menuAd-${tema ? 'yilbasi' : 'standart'}');
            } finally {
              FlutterError.onError = eski;
            }
            expect(hatalar.map((e) => e.exceptionAsString()).toList(), isEmpty);
            final r = OzelGunSerit.rapor[SeritTuru.alt];
            if (!tema) {
              expect(r, isNull, reason: 'standartken çizim yok');
            } else if (g <= 700) {
              expect(r, isNull, reason: 'telefonda iki satır: kardan adam yok');
            } else {
              expect(r, isNotNull);
              final kutular = (r!['kutular'] as List).cast<Rect>();
              final dolu = (r['dolu'] as List).cast<Rect>();
              for (final k in kutular) {
                for (final d in dolu) {
                  expect(k.overlaps(d.deflate(1)), isFalse, reason: 'süs $k öğeyle çakışıyor $d');
                }
              }
              if (menuAd == 'az') expect(r['kardan'], isTrue, reason: 'tek menüde boş yer var');
            }
            await t.pumpWidget(const SizedBox());
          });
        }
      }
    }
  });
}
