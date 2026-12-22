// MÜŞTERİ EKRANI AÇILIŞI (2026-12-22, 1.2.185; işletme: "önce eski tip açılıyor sonra güncelleniyor").
//   flutter test test/musteri_ekrani_acilis_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:bambumpos_pos/ekranlar/musteri_ekrani_gorunumu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'yazi_tipleri.dart';

bool _kavisMi(WidgetTester t) => find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == '_KavisBoya').evaluate().isNotEmpty;
/// v4 (klasik) düzenin bulut zemini: iki büyük radyal degrade daire.
bool _v4Mu(WidgetTester t) => find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).gradient is RadialGradient).evaluate().isNotEmpty;

void main() {
  setUpAll(yaziTipleriniYukle);

  testWidgets('veri yokken perde: eski (v4) düzen hiç çizilmez; 3 sn sonra varsayılan kavis', (t) async {
    t.view.physicalSize = const Size(1366, 768);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MusteriEkraniUygulamasi());
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
      expect(_v4Mu(t), isFalse);
      expect(find.text('Hoş geldiniz'), findsNothing, reason: 'perde: içerik yok');
    }
    await t.pump(const Duration(seconds: 3));
    expect(_kavisMi(t), isTrue, reason: 'şablon bilinmiyorsa sunucu varsayılanı (pin = kavis)');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('önbellekteki şablon ilk karede çizilir; boş ek paketi şablonu silmez', (t) async {
    t.view.physicalSize = const Size(1366, 768);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dosya = '${Directory.systemTemp.createTempSync('bbme').path}/musteri_ekrani_onbellek.json';
    File(dosya).writeAsStringSync(jsonEncode({
      'marka': 'Coffee Cofil',
      'logo': null,
      'ayar': {'karsilama': 'Hoş geldiniz'},
      'kunye': {'sube': 'Merkez', 'kasa': 'Kasa 1', 'kasiyer': 'Hamza'},
      'ek': {'tema': {'sablon': 'pin', 'duzen': 'kavis', 'goster': {'konfeti': false}}, 'gorseller': <String, String>{}},
    }));
    final ilk = await t.runAsync(() => musteriEkraniOnbellegi(dosya));
    expect(ilk, isNotNull);
    expect(ilk!['durum'], 'bos');
    await t.pumpWidget(MusteriEkraniUygulamasi(ilkVeri: ilk));
    expect(_kavisMi(t), isTrue, reason: 'ilk kare kavis');
    expect(find.text('Coffee Cofil'), findsWidgets);
    await t.pump(const Duration(seconds: 1));
    expect(_kavisMi(t), isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('işletme bilerek klasik şablonu seçtiyse v4 düzeni korunur', (t) async {
    t.view.physicalSize = const Size(1366, 768);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MusteriEkraniUygulamasi(ilkVeri: {
      'durum': 'bos',
      'marka': 'Cofil',
      'ek': {'tema': {'sablon': 'acik', 'duzen': 'klasik', 'goster': {'konfeti': false}}, 'gorseller': <String, String>{}},
    }));
    await t.pump(const Duration(milliseconds: 500));
    expect(_kavisMi(t), isFalse);
    expect(_v4Mu(t), isTrue);
    await t.pumpWidget(const SizedBox());
  });

  test('önbellek dosyası yok / bozuk → null (perde)', () async {
    expect(await musteriEkraniOnbellegi(''), isNull);
    expect(await musteriEkraniOnbellegi('/yok/boyle/bir/dosya.json'), isNull);
    final d = '${Directory.systemTemp.createTempSync('bbme2').path}/x.json';
    File(d).writeAsStringSync('{bozuk');
    expect(await musteriEkraniOnbellegi(d), isNull);
  });
}
