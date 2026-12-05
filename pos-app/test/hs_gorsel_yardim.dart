// Ekran görüntüsü testleri için: demo işletmesinin ürün görsellerini
// (önceden indirilip PNG'ye çevrilmiş) dosyadan çözüp hsGorselCiz'e bağlar.
// Dizin yoksa görseller yedek (baş harf) olarak çizilir — test yine geçer.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/ekranlar/hizli_satis/hs_gorsel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final _gorseller = <String, ui.Image>{};

Future<void> hsGorselleriYukle(WidgetTester t) async {
  final dizin = Directory(Platform.environment['HS_GORSEL_DIZINI'] ?? '/tmp/claude-0/-root/7bfd34c1-0c29-4860-b2c4-a9313071ca10/scratchpad/gorsel');
  if (_gorseller.isEmpty && dizin.existsSync()) {
    await t.runAsync(() async {
      for (final f in dizin.listSync().whereType<File>().where((f) => f.path.endsWith('.png'))) {
        final kodek = await ui.instantiateImageCodec(f.readAsBytesSync());
        _gorseller[f.uri.pathSegments.last] = (await kodek.getNextFrame()).image;
      }
    });
  }
  hsGorselCiz = (url, {fit = BoxFit.cover, yedek}) {
    final ad = url.split('/').last.replaceAll(RegExp(r'\.(webp|jpe?g)$'), '.png');
    final g = _gorseller[ad];
    return g == null ? (yedek ?? const SizedBox.shrink()) : RawImage(image: g, fit: fit, width: double.infinity, height: double.infinity);
  };
}
