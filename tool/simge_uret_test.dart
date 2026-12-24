// UYGULAMA SİMGELERİ (2026-12-25, "Taçlı POS"): simgeler artık tek kaynaktan,
// POS deposundaki Python aracıyla üretilir (POS / Patron / Personel ortak):
//
//   cd /root/work/bambupos-native/pos-app
//   python3 tool/simge_uret_v2.py patron /root/work/patron-app --varsayilan
//   # Patron'da Windows yok: rm assets/simge/tema/*.ico; tema/*.png 384 px'e küçültülür
//   cd /root/work/patron-app && dart run flutter_launcher_icons
//
// Bu dosya uygulama içi işaretin (PatronMarkCizer) önizlemesini üretir; simge
// ile yan yana koyup birebir olduğunu gözle denetlemek için (elle):
//   ONIZLEME=/tmp/isaret.png flutter test tool/simge_uret_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_patron/ortak/ortak.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('işaret önizlemesi', () async {
    final yol = Platform.environment['ONIZLEME'];
    if (yol == null) return;
    final kayit = ui.PictureRecorder();
    final c = Canvas(kayit);
    c.scale(1024 / 64);
    PatronMarkCizer.ciz(c, koseli: false);
    final img = await kayit.endRecording().toImage(1024, 1024);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(yol).writeAsBytesSync(png!.buffer.asUint8List());
  });
}
