// BamBumPOS Windows Legacy giriş noktası: açılış günlüğü + yakalanmamış
// hataların günlüğe yazılması, ardından ana uygulamanın main()'i AYNEN çalışır.
import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

import 'bb_dokunma.dart';
import 'bb_legacy.dart';
import 'core/baslangic_log.dart';
import 'main.dart' as asil;

Future<void> main(List<String> args) async {
  BaslangicLog.yaz('Dart main (Windows Legacy ${BbLegacy.surum}) başladı');
  final onceki = FlutterError.onError;
  FlutterError.onError = (d) {
    BaslangicLog.hata('flutter', d.exception, d.stack);
    onceki?.call(d);
  };
  PlatformDispatcher.instance.onError = (e, s) {
    BaslangicLog.hata('platform', e, s);
    return false;
  };
  // Windows 7 dokunmatik: parmak fare olarak geliyor → dokunmaya çevir.
  WidgetsFlutterBinding.ensureInitialized();
  BbDokunma.kur();
  await asil.main(args);
  BaslangicLog.yaz('İlk ekran çizildi; uygulama çalışıyor');
}
