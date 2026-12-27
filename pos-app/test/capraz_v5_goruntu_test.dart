// ÇAPRAZ SATIŞ ÖNERİ KATMANI v5 (2026-12-22): taşma/çizim hatası yok; GORUNTU_DIZINI ile görüntü yazar.
//   GORUNTU_DIZINI=<dizin> flutter test test/capraz_v5_goruntu_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/ekranlar/musteri_ekrani_gorunumu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'yazi_tipleri.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];
final _sinir = GlobalKey();

Map<String, dynamic> _veri(String sablon, int n, {bool secili = false}) => {
      'durum': 'siparis',
      'kalemler': [
        {'ad': 'Caffè Latte', 'adet': 1, 'birim_fiyat_minor': 14500, 'tutar_minor': 14500},
      ],
      'toplam_minor': 14500,
      'marka': 'Coffee Cofil',
      'kunye': {'sube': 'Merkez şube', 'kasa': 'Kasa 1', 'kasiyer': 'Hamza'},
      'oneri_pencere': {
        'tetik': {'ad': 'Caffè Latte', 'fiyat_minor': 14500},
        'oneriler': [
          for (final (i, (ad, f)) in [('San Sebastian Cheesecake', 21000), ('Tereyağlı Kruvasan', 9500), ('Brownie', 12500), ('Çikolatalı Cookie', 6500), ('Iced Latte', 15500), ('Türk Kahvesi', 9000)].indexed.take(n))
            {
              'urun_id': i + 1,
              'ad': ad,
              'fiyat_minor': f,
              'secili': secili && i == 0,
              if (i == 1) 'teklif': {'tur': 'fiyat', 'rozet': 'FIRSAT', 'metin': 'Latte ile', 'eski_fiyat_minor': 9500, 'yeni_fiyat_minor': 7500},
            },
        ],
      },
      'ek': {
        'tema': sablon == 'pin' ? {'sablon': 'pin', 'duzen': 'kavis', 'goster': {'konfeti': false}} : {'sablon': 'acik', 'duzen': 'klasik', 'goster': {'konfeti': false}},
        'gorseller': <String, String>{},
      },
    };

void main() {
  setUpAll(yaziTipleriniYukle);
  for (final (ad, boyut) in [('yatay', const Size(1920, 1080)), ('dikey', const Size(1080, 1920)), ('kucuk', const Size(1024, 768))]) {
    for (final sablon in ['pin', 'acik']) {
      for (final n in [2, 3, 4, 6]) {
        testWidgets('öneri $sablon $ad $n', (t) async {
          t.view.physicalSize = boyut;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          final hatalar = <FlutterErrorDetails>[];
          final eski = FlutterError.onError;
          FlutterError.onError = hatalar.add;
          try {
            await t.pumpWidget(RepaintBoundary(key: _sinir, child: MusteriEkraniUygulamasi(ilkVeri: _veri(sablon, n, secili: n == 3))));
            for (var i = 0; i < 12; i++) {
              await t.pump(const Duration(milliseconds: 200));
            }
            if (_dizin != null) {
              await t.runAsync(() async {
                final b = _sinir.currentContext!.findRenderObject()! as RenderRepaintBoundary;
                final img = await b.toImage(pixelRatio: 1);
                final png = await img.toByteData(format: ui.ImageByteFormat.png);
                File('$_dizin/oneri-$sablon-$ad-$n.png').writeAsBytesSync(png!.buffer.asUint8List());
              });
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
}
