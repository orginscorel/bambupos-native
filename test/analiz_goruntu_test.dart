// Analiz panosu + işletme seçme ekran görüntüleri (elle):
//   GORUNTU_DIZINI=/tmp/x flutter test test/analiz_goruntu_test.dart --plain-name "isletme"
// GORUNTU_DIZINI yoksa testler hiçbir şey yapmadan geçer. Veri: SENTETİK
// demo sunucusu (lib/core/demo_veri.dart) — gerçek işletme verisi yok.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_patron/core/api.dart';
import 'package:bambumpos_patron/core/canli.dart';
import 'package:bambumpos_patron/core/demo_veri.dart';
import 'package:bambumpos_patron/core/durum.dart';
import 'package:bambumpos_patron/core/hesaplar.dart';
import 'package:bambumpos_patron/core/tema.dart';
import 'package:bambumpos_patron/ekranlar/analiz.dart';
import 'package:bambumpos_patron/ekranlar/isletme_sec.dart';
import 'package:bambumpos_patron/ekranlar/ozet.dart';
import 'package:bambumpos_patron/ekranlar/raporlar.dart';
import 'package:bambumpos_patron/main.dart';
import 'package:dio/dio.dart' show HttpClientAdapter;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sahte_api.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];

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

  Future<void> sahne(WidgetTester t, HttpClientAdapter s, Size boy, {Brightness? tema, Map<String, Object> tercih = const {}}) async {
    SharedPreferences.setMockInitialValues({'ad': demoPatronAdi, ...tercih});
    Canli.sifirla();
    await Uyg.kur(p: await SharedPreferences.getInstance(), hazirApi: Api.bellekte(s));
    Api.hesapOnEki(Hesaplar.ilkId);
    temaKipi.value = tema == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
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

  /* ───────── İşletme seçme ───────── */

  // Son açılan önce; ikinci ve üçüncünün önbellekte özet yanıtı var.
  final simdi = DateTime.now();
  List<Hesap> hesaplar(int n) => [
        Hesap(id: Hesaplar.ilkId, isletme: 'Martı Kahve · Moda', kisi: 'Deniz Akın', tenantId: 10, son: simdi.subtract(const Duration(minutes: 8))),
        Hesap(id: 'hk2', isletme: 'Lodos Bistro Karaköy', kisi: 'Deniz Akın', tenantId: 15, son: simdi.subtract(const Duration(hours: 26))),
        Hesap(id: 'hk3', isletme: 'Poyraz Market', kisi: 'Deniz A.', tenantId: 22, son: simdi.subtract(const Duration(days: 9))),
      ].take(n).toList();

  String ozet(int ciro, int adisyon, double degisim, String tur) => jsonEncode({
        'data': {
          'range': {'from': '${simdi.year}-${simdi.month.toString().padLeft(2, '0')}-${simdi.day.toString().padLeft(2, '0')}'},
          'isletme': {'ad': 'x', 'tur': tur},
          'sales': {
            'revenue_minor': ciro,
            'orders': adisyon,
            'delta_pct': {'revenue': degisim},
          },
        },
      });

  for (final (adet, geri, boy) in [(1, true, const Size(390, 844)), (3, false, const Size(390, 844)), (3, true, const Size(390, 844)), (3, false, const Size(820, 1000))]) {
    testWidgets('isletme sec $adet ${geri ? 'geri' : 'ilk'} ${boy.width.round()}', (t) async {
      if (_dizin == null) return;
      addTearDown(t.view.reset);
      final k = GlobalKey();
      for (final tm in [Brightness.light, Brightness.dark]) {
        await sahne(t, DemoSunucu(gecikme: Duration.zero), boy, tema: tm, tercih: {
          'onb:/api/v1/boss/overview?period=day': ozet(1845000, 142, 8.4, 'kafe'),
          'onb:hk2:/api/v1/boss/overview?period=day': ozet(3260050, 211, -4.2, 'restoran'),
        });
        Hesaplar.liste
          ..clear()
          ..addAll(hesaplar(adet));
        Hesaplar.aktifId = Hesaplar.ilkId;
        await t.pumpWidget(RepaintBoundary(key: k, child: PatronUygulamasi(ana: IsletmeSecEkrani(geri: geri))));
        await bekle(t, 12);
        await _cek(t, k, 'isletme-sec-$adet${geri ? '-geri' : ''}${boy.width > 600 ? '-tablet' : ''}-${tm.name}');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      }
      Hesaplar.liste.clear();
      temaKipi.value = ThemeMode.system;
    });
  }

  /* ───────── Analiz panosu ───────── */

  testWidgets('analiz', (t) async {
    if (_dizin == null) return;
    addTearDown(t.view.reset);
    final k = GlobalKey();
    for (final tm in [Brightness.light, Brightness.dark]) {
      for (final (ad, boy) in [('analiz', const Size(390, 844)), ('analiz-uzun', const Size(390, 6400)), ('analiz-tablet', const Size(820, 4200))]) {
        await sahne(t, DemoSunucu(gecikme: Duration.zero), boy, tema: tm);
        await t.pumpWidget(RepaintBoundary(key: k, child: const PatronUygulamasi(ana: AnalizEkrani())));
        await bekle(t, 25);
        await _cek(t, k, '$ad-${tm.name}');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      }
    }
    temaKipi.value = ThemeMode.system;
  });

  testWidgets('analiz durumlar', (t) async {
    if (_dizin == null) return;
    addTearDown(t.view.reset);
    final k = GlobalKey();
    final bosGun = List.generate(7, (i) => {'tarih': '2026-12-${(12 + i).toString().padLeft(2, '0')}', 'ciro_minor': 0, 'adisyon': 0, 'onceki_minor': 0});
    final bos = {
      'donem': {'from': '2026-12-12', 'to': '2026-12-18', 'gun': 7},
      'tur': {'kod': 'market', 'ad': 'Market & Bakkal'},
      'kpi': {'ciro_minor': 0, 'ciro_onceki_minor': 0, 'adisyon': 0, 'adisyon_onceki': 0, 'sepet_minor': 0, 'sepet_onceki_minor': 0, 'iptal_adet': 0, 'iptal_minor': 0,
        'net_kar_minor': -1250000, 'net_marj': null, 'gider_minor': 1250000, 'en_iyi_gun': null, 'gun_ort_minor': 0},
      'trend': bosGun,
      'saatlik': [for (var h = 0; h < 24; h++) {'saat': h, 'ciro_minor': 0, 'adisyon': 0}],
      'haftanin_gunu': [for (final g in ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz']) {'gun': g, 'ort_ciro_minor': 0, 'ort_adisyon': 0}],
      'kategoriler': [], 'urunler': {'ciro': [], 'adet': [], 'en_az': []}, 'odeme': [], 'kanallar': [],
      'karzarar': {'ciro_minor': 0, 'kdv_minor': 0, 'iade_minor': 0, 'net_satis_minor': 0, 'smm_minor': 0, 'brut_kar_minor': 0, 'brut_marj': null, 'fire_minor': 0,
        'gider_minor': 1250000, 'sabit_gider_minor': 1250000, 'net_kar_minor': -1250000, 'net_marj': null, 'durum': 'zarar', 'indirim_minor': 0, 'ikram_minor': 0,
        'maliyet_kaynagi': 'recete', 'maliyetsiz_urun': 0, 'gider_kalemleri': [{'ad': 'Kira', 'tutar_minor': 1250000, 'pay': 100}], 'gunler': []},
      'personel': [], 'fire': [],
      'ozel': [
        {'anahtar': 'olu-stok', 'baslik': 'Satışsız ürünler', 'aciklama': 'Stok takibinde olup bu dönemde hiç satılmayanlar', 'tip': 'kpi',
          'kpi': [{'ad': 'Satışsız ürün', 'deger': '214'}, {'ad': 'Maliyeti eksik', 'deger': '12'}]},
      ],
    };
    for (final tm in [Brightness.light, Brightness.dark]) {
      // Yükleniyor (sunucu yanıt vermiyor, önbellek yok)
      await sahne(t, BekleyenSunucu(), const Size(390, 844), tema: tm);
      await t.pumpWidget(RepaintBoundary(key: k, child: const PatronUygulamasi(ana: AnalizEkrani())));
      await t.pump(const Duration(milliseconds: 400));
      await _cek(t, k, 'analiz-yukleniyor-${tm.name}');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      // Boş dönem
      await sahne(t, SahteSunucu({'/api/v1/boss/analiz': (200, bos)}), const Size(390, 1500), tema: tm);
      await t.pumpWidget(RepaintBoundary(key: k, child: const PatronUygulamasi(ana: AnalizEkrani(ilkDonem: AnalizDonemi.yedi))));
      await bekle(t, 20);
      await _cek(t, k, 'analiz-bos-${tm.name}');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      // Yetki yok (403)
      await sahne(t, SahteSunucu({'/api/v1/boss/analiz': (403, {'message': ''})}), const Size(390, 844), tema: tm);
      await t.pumpWidget(RepaintBoundary(key: k, child: const PatronUygulamasi(ana: AnalizEkrani())));
      await bekle(t, 10);
      await _cek(t, k, 'analiz-yetki-${tm.name}');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }
    temaKipi.value = ThemeMode.system;
  });

  testWidgets('analiz girisleri', (t) async {
    if (_dizin == null) return;
    addTearDown(t.view.reset);
    final k = GlobalKey();
    for (final tm in [Brightness.light, Brightness.dark]) {
      for (final (ad, ekran, boy) in [('ozet-referans', const OzetEkrani() as Widget, const Size(390, 844)), ('giris-raporlar', const RaporlarEkrani(), const Size(390, 844)), ('giris-ozet', const OzetEkrani(), const Size(390, 1500))]) {
        await sahne(t, DemoSunucu(gecikme: Duration.zero), boy, tema: tm);
        await t.pumpWidget(RepaintBoundary(key: k, child: PatronUygulamasi(ana: ekran)));
        await bekle(t, 25);
        await _cek(t, k, '$ad-${tm.name}');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 4));
      }
    }
    temaKipi.value = ThemeMode.system;
  });
}
