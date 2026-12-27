// MÜŞTERİ EKRANI SIĞDIRMA (2026-12-22, Cofil): her çözünürlükte taşma yok + en-boy telafisi.
//   flutter test test/musteri_ekrani_sigdir_test.dart
//   GORUNTU_DIZINI=<dizin> ile her durumun görüntüsü de yazılır.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/core/ekran_bilgisi.dart';
import 'package:bambumpos_pos/core/monitor_windows.dart';
import 'package:bambumpos_pos/ekranlar/musteri_ekrani_gorunumu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'yazi_tipleri.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];
final _sinir = GlobalKey();

/// 28,7 × 16,5 cm, yerel 1920×1080, adı "BB Musteri" olan örnek EDID.
List<int> _ornekEdid({int mmW = 287, int mmH = 165, int cmW = 29, int cmH = 17}) {
  final b = List<int>.filled(128, 0);
  const bas = [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00];
  for (var i = 0; i < 8; i++) {
    b[i] = bas[i];
  }
  b[21] = cmW;
  b[22] = cmH;
  // İlk ayrıntılı zamanlama: 148.5 MHz, 1920×1080.
  b[54] = 0x02;
  b[55] = 0x3A;
  b[56] = 1920 & 0xFF;
  b[58] = (1920 >> 8) << 4;
  b[59] = 1080 & 0xFF;
  b[61] = (1080 >> 8) << 4;
  b[66] = mmW & 0xFF;
  b[67] = mmH & 0xFF;
  b[68] = ((mmW >> 8) << 4) | (mmH >> 8);
  // Monitör adı tanımlayıcısı.
  b[72 + 3] = 0xFC;
  final ad = 'BB Musteri\n'.codeUnits;
  for (var i = 0; i < ad.length; i++) {
    b[72 + 5 + i] = ad[i];
  }
  return b;
}

Map<String, dynamic> _veri(String durum, {String sablon = 'pin', double? oran, bool bolunmus = false}) {
  final kalemler = [
    for (final (ad, v, adet, f) in [
      ('Caffè Latte', 'Büyük · Yulaf sütü', 2, 14500),
      ('San Sebastian Cheesecake', null, 1, 21000),
      ('Americano', null, 1, 11000),
      ('Kruvasan (Tereyağlı)', null, 2, 9500),
      ('Limonata', 'Taze', 1, 8500),
      ('Su', null, 3, 2500),
      ('Türk Kahvesi', 'Az şekerli', 1, 9000),
      ('Brownie', null, 1, 12500),
      ('Ice Mocha Karamel Ekstra Uzun Ürün Adı Denemesi Çok Uzun', 'Orta · Ekstra shot · Karamel sos', 1, 16500),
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
    'sadakat': {'uye_adi': 'Ayşe Yılmaz', 'kartlar': [{'ad': 'Kahve kartı', 'damga': 7, 'hedef': 10, 'artis': 1}]},
    'marka': 'Coffee Cofil',
    'ayar': {'karsilama': 'Hoş geldiniz', 'tesekkur': 'Teşekkür ederiz'},
    'kunye': {'sube': 'Merkez şube', 'kasa': 'Kasa 1', 'kasiyer': 'Hamza'},
    'ekran': {'oran': oran},
    'ek': {
      'tema': sablon == 'pin' ? {'sablon': 'pin', 'duzen': 'kavis', 'goster': {'konfeti': false}, 'yazi': {'kampanya': '10 kahveye 1 kahve bizden'}} : {'sablon': sablon, 'goster': {'konfeti': false}},
      'gorseller': <String, String>{},
      if (bolunmus) 'reklam': {'acik': true, 'gecikme_sn': 0, 'yerlesim': 'tam', 'siparis': 'bolunmus', 'medya': [{'tur': 'gorsel', 'url': 'https://ornek.invalid/a.png', 'sure_ms': 8000}]},
    },
  };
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

void main() {
  group('EDID / oran / telafi hesabı', () {
    test('EDID: fiziksel boyut, yerel çözünürlük, ad', () {
      final e = edidCoz(_ornekEdid())!;
      expect((e.mmW, e.mmH), (287, 165));
      expect((e.yerelW, e.yerelH), (1920, 1080));
      expect(e.ad, 'BB Musteri');
    });
    test('EDID: zamanlamadaki mm yalnız oran taşıyorsa cm kullanılır', () {
      final e = edidCoz(_ornekEdid(mmW: 16, mmH: 9))!;
      expect((e.mmW, e.mmH), (290, 170));
    });
    test('EDID: geçersiz başlık', () {
      expect(edidCoz(List<int>.filled(128, 0)), isNull);
      expect(edidCoz(const [1, 2, 3]), isNull);
    });

    test('Cofil: 1024×768 sürülen 28,7×16,5 cm monitör → telafi + yerel 1920×1080', () {
      const m = EkranBilgisi(pxW: 1024, pxH: 768, mmW: 287, mmH: 165, yerelW: 1920, yerelH: 1080);
      expect(m.fizikselOran, closeTo(1.739, .001));
      expect(m.oranBozuk, isTrue);
      expect(m.yerelFarkli, isTrue);
      expect(m.boyutMetni, '28,7 × 16,5 cm');
      final t = enBoyTuvali(const Size(1024, 768), m.fizikselOran)!;
      expect(t.height, 768);
      expect(t.width, closeTo(1335.9, .2));
      // x ölçeği: 1024 / 1335.9 ≈ 0.7665 → panel 1.305× gerince yuvarlak yine yuvarlak.
      expect(1024 / t.width * (1.739 / (1024 / 768)), closeTo(1, .002));
    });
    test('oran %3 içinde → telafi yok', () {
      expect(enBoyTuvali(const Size(1920, 1080), 16 / 9), isNull);
      expect(enBoyTuvali(const Size(1366, 768), 287 / 165), isNull); // 1.779 / 1.739 = %2.3
      expect(enBoyTuvali(const Size(1024, 768), null), isNull);
      expect(enBoyTuvali(const Size(1920, 1200), 16 / 9), isNotNull); // 16:10 → 16:9 (%10)
    });
    test('ayar oranı: elle/sabit algılanandan önce gelir', () {
      const m = EkranBilgisi(pxW: 1024, pxH: 768, mmW: 287, mmH: 165);
      expect(ayardanOran(null, m), closeTo(1.739, .001));
      expect(ayardanOran({'en_boy': 'otomatik'}, null), isNull);
      expect(ayardanOran({'en_boy': '4:3'}, m), closeTo(1.3333, .001));
      expect(ayardanOran({'en_boy': '16:10'}, m), 1.6);
      expect(ayardanOran({'en_boy': 'elle', 'en_boy_cm': {'w': 40, 'h': 30}}, m), closeTo(1.3333, .001));
      expect(ayardanOran({'en_boy': 'elle', 'en_boy_cm': null}, m), closeTo(1.739, .001));
    });
    test('yerel mod seçimi', () {
      final modlar = [(800, 600), (1024, 768), (1280, 720), (1366, 768), (1920, 1080)];
      expect(MonitorWindows.yerelSec(1920, 1080, modlar, 1.74), (1920, 1080));
      expect(MonitorWindows.yerelSec(2560, 1440, modlar, 1.74), (1920, 1080)); // EDID modu listede yok → orana uyan en büyük
      expect(MonitorWindows.yerelSec(0, 0, modlar, null), isNull);
      expect(MonitorWindows.yerelSec(0, 0, const [(1024, 768)], 1.74), isNull);
    });
  });

  group('her çözünürlükte taşma yok', () {
    setUpAll(yaziTipleriniYukle);
    final boyutlar = <(String, Size, double?)>[
      ('1024x768', const Size(1024, 768), null),
      ('1280x800', const Size(1280, 800), null),
      ('1366x768', const Size(1366, 768), null),
      ('1920x1080', const Size(1920, 1080), null),
      ('2560x1440', const Size(2560, 1440), null),
      ('3840x2160', const Size(3840, 2160), null),
      ('1024x768-telafi', const Size(1024, 768), 287 / 165),
    ];
    for (final (ad, boyut, oran) in boyutlar) {
      for (final sablon in ['pin', 'acik']) {
        for (final durum in ['bos', 'siparis', 'odendi']) {
          testWidgets('$sablon $durum $ad', (t) async {
            t.view.physicalSize = boyut;
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.reset);
            final hatalar = <FlutterErrorDetails>[];
            final eski = FlutterError.onError;
            FlutterError.onError = hatalar.add;
            try {
              await t.pumpWidget(RepaintBoundary(key: _sinir, child: MusteriEkraniUygulamasi(ilkVeri: _veri(durum, sablon: sablon, oran: oran))));
              for (var i = 0; i < 4; i++) {
                await t.pump(const Duration(milliseconds: 400));
              }
              await _yaz(t, 'app-$sablon-$ad-$durum');
            } finally {
              FlutterError.onError = eski;
            }
            expect(hatalar.map((e) => e.exceptionAsString()).toList(), isEmpty, reason: 'taşma/çizim hatası');
            if (oran != null) {
              // Telafi: içerik 1336×768 mantıksal tuvalde, pencereye x'te 0.77 ölçekle yayılmış.
              final fb = find.byType(FittedBox).first;
              expect(t.getSize(fb), boyut);
            }
            await t.pumpWidget(const SizedBox());
          });
        }
      }
    }
  });

  // 1.2.207: bölünmüş sipariş — solda reklam, sağda mevcut sipariş ekranı (yarım genişlikte taşmasız).
  group('bölünmüş sipariş', () {
    setUpAll(yaziTipleriniYukle);
    for (final (ad, boyut) in [('1024x768', const Size(1024, 768)), ('1366x768', const Size(1366, 768)), ('1920x1080', const Size(1920, 1080)), ('3840x2160', const Size(3840, 2160))]) {
      for (final sablon in ['pin', 'acik']) {
        for (final durum in ['bos', 'siparis', 'odendi']) {
          testWidgets('$sablon $durum $ad', (t) async {
            t.view.physicalSize = boyut;
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.reset);
            final hatalar = <FlutterErrorDetails>[];
            final eski = FlutterError.onError;
            FlutterError.onError = (e) {
              if (!e.exceptionAsString().contains('ornek.invalid') && e.library != 'image resource service') hatalar.add(e);
            };
            try {
              await t.pumpWidget(RepaintBoundary(key: _sinir, child: MusteriEkraniUygulamasi(ilkVeri: _veri(durum, sablon: sablon, bolunmus: true))));
              for (var i = 0; i < 4; i++) {
                await t.pump(const Duration(milliseconds: 400));
              }
              await _yaz(t, 'bol-$sablon-$ad-$durum');
              final sol = find.byKey(const ValueKey('me-bol-reklam'));
              if (durum == 'siparis') {
                expect(sol, findsOneWidget);
                expect(t.getSize(sol).width, boyut.width / 2);
              } else {
                expect(sol, findsNothing, reason: 'boşta/ödendi tam ekran kalır');
              }
            } finally {
              FlutterError.onError = eski;
            }
            expect(hatalar.map((e) => e.exceptionAsString()).toList(), isEmpty, reason: 'taşma/çizim hatası');
            await t.pumpWidget(const SizedBox());
          });
        }
      }
    }
  });
  // 2026-12-27: bölünmüşte sadakat QR sağda; "Yanında bu da gider" önerisi varken tam ekran.
  group('bölünmüş: sadakat + öneri', () {
    setUpAll(yaziTipleriniYukle);
    Future<void> kur(WidgetTester t, Map<String, dynamic> v) async {
      t.view.physicalSize = const Size(1920, 1080);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final eski = FlutterError.onError;
      FlutterError.onError = (e) {
        if (!e.exceptionAsString().contains('ornek.invalid') && e.library != 'image resource service') eski?.call(e);
      };
      addTearDown(() => FlutterError.onError = eski);
      await t.pumpWidget(MusteriEkraniUygulamasi(ilkVeri: v));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 400));
      }
    }

    testWidgets('sadakat QR sağ tarafta görünür', (t) async {
      final v = _veri('siparis', sablon: 'pin', bolunmus: true);
      v.remove('sadakat'); // üye yokken QR
      v['sadakat_qr'] = {'url': 'https://ornek.invalid/s/abc', 'program': 'Cofil Kart', 'bitis': 0};
      await kur(t, v);
      expect(find.byKey(const ValueKey('me-bol-reklam')), findsOneWidget);
      expect(find.text('Sadakat kartınıza ekleyin'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('sadakat üyesi sağ tarafta görünür', (t) async {
      await kur(t, _veri('siparis', sablon: 'pin', bolunmus: true));
      expect(find.byKey(const ValueKey('me-bol-reklam')), findsOneWidget);
      expect(find.textContaining('damga'), findsWidgets);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('öneri varken bölünmez (tam ekran)', (t) async {
      final v = _veri('siparis', sablon: 'pin', bolunmus: true);
      v['oneri'] = {'urun_id': 1, 'ad': 'Brownie', 'fiyat_minor': 9000};
      await kur(t, v);
      expect(find.byKey(const ValueKey('me-bol-reklam')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('yalnız boştayken yayınlanan medya siparişte bölmez', (t) async {
      final v = _veri('siparis', sablon: 'pin', bolunmus: true);
      (((v['ek'] as Map)['reklam'] as Map)['medya'] as List)[0] = {'tur': 'gorsel', 'url': 'https://ornek.invalid/a.png', 'sure_ms': 8000, 'yer': 'bos'};
      await kur(t, v);
      expect(find.byKey(const ValueKey('me-bol-reklam')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('yalnız siparişte yayınlanan medya bölünmüş ekranda döner', (t) async {
      final v = _veri('siparis', sablon: 'pin', bolunmus: true);
      (((v['ek'] as Map)['reklam'] as Map)['medya'] as List)[0] = {'tur': 'gorsel', 'url': 'https://ornek.invalid/a.png', 'sure_ms': 8000, 'yer': 'siparis'};
      await kur(t, v);
      expect(find.byKey(const ValueKey('me-bol-reklam')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });
}
