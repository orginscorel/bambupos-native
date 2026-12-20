// Testlerde uygulamanın gömülü yazı tiplerini yükler (pubspec ile aynı):
// gövde Inter, başlık Plus Jakarta Sans, müşteri ekranı/yedek Poppins.
import 'dart:io';

import 'package:flutter/services.dart';

Future<void> yaziTipleriniYukle() async {
  for (final (aile, dosya, agirliklar) in [
    ('Inter', 'Inter', ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']),
    ('Plus Jakarta Sans', 'PlusJakartaSans', ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']),
    ('Poppins', 'Poppins', ['Regular', 'Medium', 'SemiBold', 'Bold']),
  ]) {
    final f = FontLoader(aile);
    for (final w in agirliklar) {
      f.addFont(Future.value(ByteData.sublistView(File('assets/fonts/$dosya-$w.ttf').readAsBytesSync())));
    }
    await f.load();
  }
}
