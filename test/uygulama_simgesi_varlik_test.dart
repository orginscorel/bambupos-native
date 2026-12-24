// Özel gün simgesi: Dart tema listesi ↔ Android manifest alias'ları ↔ SimgeKopru.kt
// ↔ iOS AppDelegate + derleme ayarı ↔ macOS ↔ paket varlıkları birebir eşleşmeli.
import 'dart:convert';
import 'dart:io';

import 'package:bambumpos_patron/core/uygulama_simgesi.dart';
import 'package:flutter_test/flutter_test.dart';

String _oku(String yol) => File(yol).readAsStringSync();
String _alias(String t) => '.Simge${t.split('_').map((w) => w[0].toUpperCase() + w.substring(1)).join()}';

void main() {
  final ozel = UygulamaSimgesi.temalar.where((t) => t != 'varsayilan').toList();
  final ozelKume = ozel.toSet();

  test('Dart tema listesi tekrarsız, varsayilan başta, eski adlar var', () {
    expect(UygulamaSimgesi.temalar.first, 'varsayilan');
    expect(UygulamaSimgesi.temalar.toSet().length, UygulamaSimgesi.temalar.length);
    expect(ozelKume, containsAll(['bayram', 'milli', 'yilbasi', 'ramazan_bayrami', 'ekim29']));
    expect(ozel.length, 17);
  });

  test('AndroidManifest: varsayılan alias + her tema alias, LAUNCHER yalnız alias\'larda', () {
    final m = _oku('android/app/src/main/AndroidManifest.xml');
    final aliaslar = RegExp(r'<activity-alias\s+android:name="([^"]+)"[\s\S]*?</activity-alias>').allMatches(m).toList();
    final adlar = aliaslar.map((e) => e.group(1)).toList();
    expect(adlar, ['.MainActivity', ...ozel.map(_alias)]);
    for (final a in aliaslar) {
      final b = a.group(0)!;
      expect(b, contains('android:targetActivity=".PatronActivity"'));
      expect(b, contains('android.intent.category.LAUNCHER'));
      final varsayilan = a.group(1) == '.MainActivity';
      expect(b, contains('android:enabled="${varsayilan ? 'true' : 'false'}"'));
      final t = varsayilan ? null : ozel[adlar.indexOf(a.group(1)) - 1];
      expect(b, contains('android:icon="@mipmap/${t == null ? 'ic_launcher' : 'ic_launcher_$t'}"'));
    }
    // Asıl etkinlik: LAUNCHER yok (yoksa başlatıcıda çift simge olur).
    final asil = RegExp(r'<activity\s+android:name="\.PatronActivity"[\s\S]*?</activity>').firstMatch(m)!.group(0)!;
    expect(asil, isNot(contains('android.intent.category.LAUNCHER')));
    expect(RegExp(r'<activity\s').allMatches(m).length, 1);
  });

  test('SimgeKopru.kt ALIASLAR manifest ile aynı', () {
    final k = _oku('android/app/src/main/kotlin/com/bambumpos/patron/SimgeKopru.kt');
    final ciftler = RegExp(r'"([a-z0-9_]+)" to "(\.[A-Za-z0-9]+)"').allMatches(k).map((e) => (e.group(1), e.group(2))).toList();
    expect(ciftler, [('varsayilan', '.MainActivity'), ...ozel.map((t) => (t, _alias(t)))]);
    expect(k, contains('"bambumpos/simge"'));
    expect(_oku('android/app/src/main/kotlin/com/bambumpos/patron/PatronActivity.kt'), contains('SimgeKopru('));
  });

  test('Android simge kaynakları her tema için var', () {
    const res = 'android/app/src/main/res';
    for (final t in ozel) {
      expect(File('$res/mipmap-anydpi-v26/ic_launcher_$t.xml').existsSync(), isTrue, reason: t);
      for (final d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
        expect(File('$res/mipmap-$d/ic_launcher_$t.png').existsSync(), isTrue, reason: '$t $d');
        expect(File('$res/drawable-$d/ic_launcher_${t}_on.png').existsSync(), isTrue, reason: '$t $d');
        expect(File('$res/drawable-$d/ic_launcher_${t}_zemin.png').existsSync(), isTrue, reason: '$t $d');
      }
    }
  });

  test('iOS: AppDelegate temaları, derleme ayarı (3 yapılandırma), appiconset; Info.plist elle giriş YOK', () {
    final d = _oku('ios/Runner/AppDelegate.swift');
    final swift = RegExp(r'static let temalar: Set<String> = \[([\s\S]*?)\]').firstMatch(d)!.group(1)!;
    expect(RegExp(r'"([a-z0-9_]+)"').allMatches(swift).map((e) => e.group(1)).toSet(), ozelKume);
    expect(d, contains('BbSimge.bagla'));
    final pbx = _oku('ios/Runner.xcodeproj/project.pbxproj');
    final ayarlar = RegExp(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "([^"]+)";').allMatches(pbx).map((e) => e.group(1)!).toList();
    expect(ayarlar.length, 3);
    for (final a in ayarlar) {
      expect(a.split(' ').toSet(), ozel.map((t) => 'Simge-$t').toSet());
    }
    expect(RegExp('ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = NO;').allMatches(pbx).length, 3);
    // Xcode plist girişlerini derlemede kendi üretir (POS ile aynı, App Store onaylı).
    final plist = _oku('ios/Runner/Info.plist');
    expect(plist, isNot(contains('CFBundleAlternateIcons')));
    expect(plist, isNot(contains('CFBundleIcons')));
    for (final t in ozel) {
      final dizin = 'ios/Runner/Assets.xcassets/Simge-$t.appiconset';
      final cj = jsonDecode(_oku('$dizin/Contents.json')) as Map;
      final ad = ((cj['images'] as List).first as Map)['filename'];
      expect(File('$dizin/$ad').existsSync(), isTrue, reason: t);
    }
  });

  test('macOS: kanal kayıtlı, her tema imageset', () {
    final w = _oku('macos/Runner/MainFlutterWindow.swift');
    expect(w, contains('BbSimge.bagla'));
    expect(w, contains('"bambumpos/simge"'));
    for (final t in ozel) {
      expect(File('macos/Runner/Assets.xcassets/Simge-$t.imageset/simge.png').existsSync(), isTrue, reason: t);
    }
  });

  test('Paket varlıkları: giriş logosu görselleri + pubspec', () {
    for (final t in ozel) {
      expect(File('assets/simge/tema/$t.png').existsSync(), isTrue, reason: t);
    }
    // Patron'da Windows yok: .ico pakete girmesin.
    expect(Directory('assets/simge/tema').listSync().where((f) => f.path.endsWith('.ico')), isEmpty);
    final pub = _oku('pubspec.yaml');
    expect(pub, contains('- assets/simge/tema/'));
    expect(pub, contains('adaptive_icon_background: assets/simge/zemin.png'));
    for (final f in ['simge', 'on_plan', 'zemin', 'logo']) {
      expect(File('assets/simge/$f.png').existsSync(), isTrue, reason: f);
    }
  });
}
