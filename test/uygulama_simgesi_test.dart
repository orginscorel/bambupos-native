import 'dart:convert';
import 'dart:io';

import 'package:bambumpos_personel/core/uygulama_simgesi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ÖZEL GÜN SİMGESİ: karar mantığı + yerli dosyaların tema kümesiyle eşleşmesi.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final simdi = DateTime.utc(2026, 12, 31, 12);
  late List<String> uygulananlar;
  late int istek;
  Object? sunucu;

  Future<SharedPreferences> kur({Map<String, Object> ilk = const {}, bool sor = true}) async {
    SharedPreferences.setMockInitialValues(ilk);
    final p = await SharedPreferences.getInstance();
    UygulamaSimgesi.sifirla();
    UygulamaSimgesi.hemenUygula = true;
    UygulamaSimgesi.saat = () => simdi;
    var mevcut = 'varsayilan';
    UygulamaSimgesi.mevcutTest = () async => mevcut;
    UygulamaSimgesi.uygulaTest = (t) async {
      uygulananlar.add(t);
      mevcut = t;
      return true;
    };
    UygulamaSimgesi.getirTest = (uri) async {
      istek++;
      expect(uri.queryParameters['uygulama'], 'personel');
      if (sunucu is Exception) throw sunucu as Exception;
      return sunucu;
    };
    UygulamaSimgesi.kur(p, sor: sor);
    await pumpEventQueue();
    return p;
  }

  setUp(() {
    uygulananlar = [];
    istek = 0;
    sunucu = null;
  });
  tearDown(UygulamaSimgesi.sifirla);

  group('karar', () {
    test('bilinmeyen tema → varsayılan', () {
      final y = SimgeYaniti.ayristir({'tema': 'cadilar_bayrami', 'logo': true})!;
      expect(y.tema, 'varsayilan');
      expect(UygulamaSimgesi.etkinTema(y, ayar: true, simdi: simdi), 'varsayilan');
      expect(UygulamaSimgesi.etkinLogo(y, ayar: true, simdi: simdi), isNull);
      expect(SimgeYaniti.ayristir('bozuk'), isNull);
      expect(SimgeYaniti.ayristir({'tema': 5}), isNull);
    });

    test('bitis geçmiş → varsayılan; gelecekte → tema', () {
      final gecmis = SimgeYaniti.ayristir({'tema': 'yilbasi', 'logo': true, 'bitis': '2026-12-30T00:00:00+03:00'});
      final gelecek = SimgeYaniti.ayristir({'tema': 'yilbasi', 'logo': true, 'bitis': '2027-01-02T00:00:00+03:00'});
      expect(UygulamaSimgesi.etkinTema(gecmis, ayar: true, simdi: simdi), 'varsayilan');
      expect(UygulamaSimgesi.etkinTema(gelecek, ayar: true, simdi: simdi), 'yilbasi');
      expect(UygulamaSimgesi.etkinLogo(gelecek, ayar: true, simdi: simdi), 'assets/simge/tema/yilbasi.png');
    });

    test('ayar kapalı → varsayılan simge, logo yok', () {
      final y = SimgeYaniti.ayristir({'tema': 'ekim29', 'logo': true});
      expect(UygulamaSimgesi.etkinTema(y, ayar: false, simdi: simdi), 'varsayilan');
      expect(UygulamaSimgesi.etkinLogo(y, ayar: false, simdi: simdi), isNull);
    });

    test('logo=false → simge değişir, logo değişmez', () {
      final y = SimgeYaniti.ayristir({'tema': 'kurban', 'logo': false});
      expect(UygulamaSimgesi.etkinTema(y, ayar: true, simdi: simdi), 'kurban');
      expect(UygulamaSimgesi.etkinLogo(y, ayar: true, simdi: simdi), isNull);
    });

    test('kontrol_sn sınırlanır', () {
      expect(SimgeYaniti.ayristir({'tema': 'yaz', 'kontrol_sn': 1})!.kontrolSn, 60);
      expect(SimgeYaniti.ayristir({'tema': 'yaz'})!.kontrolSn, 1800);
    });
  });

  group('akış', () {
    test('sunucu yanıtı uygulanır ve saklanır', () async {
      sunucu = {'tema': 'yilbasi', 'logo': true, 'bitis': null, 'kontrol_sn': 1800};
      final p = await kur();
      expect(istek, 1);
      expect(uygulananlar, ['yilbasi']);
      expect(UygulamaSimgesi.logo.value, 'assets/simge/tema/yilbasi.png');
      final sakli = jsonDecode(p.getString('ozel_gun_simge_v1')!) as Map;
      expect(sakli['tema'], 'yilbasi');
    });

    test('önbellek: çevrimdışında saklı yanıt kullanılır', () async {
      sunucu = Exception('ağ yok');
      await kur(ilk: {
        'ozel_gun_simge_v1': jsonEncode({'tema': 'nisan23', 'logo': true, 'bitis': null, 'kontrol_sn': 1800, 't': simdi.millisecondsSinceEpoch}),
      });
      expect(istek, 1); // denendi, sessizce düştü
      expect(uygulananlar, ['nisan23']);
      expect(UygulamaSimgesi.logo.value, 'assets/simge/tema/nisan23.png');
    });

    test('önbellekte bitis geçmiş → varsayılan', () async {
      sunucu = Exception('ağ yok');
      await kur(ilk: {
        'ozel_gun_simge_v1': jsonEncode({'tema': 'nisan23', 'logo': true, 'bitis': '2026-04-24T00:00:00Z', 'kontrol_sn': 1800}),
      });
      expect(uygulananlar, isEmpty); // zaten varsayılan
      expect(UygulamaSimgesi.uygulanan, 'varsayilan');
      expect(UygulamaSimgesi.logo.value, isNull);
    });

    test('geçersiz yanıt saklı olanı bozmaz', () async {
      sunucu = '<html>';
      await kur(ilk: {'ozel_gun_simge_v1': jsonEncode({'tema': 'yaz', 'logo': false, 'kontrol_sn': 1800})});
      expect(uygulananlar, ['yaz']);
    });

    test('aynı tema tekrar uygulanmaz; kontrol_sn dolmadan sorulmaz', () async {
      sunucu = {'tema': 'kahve1', 'logo': false, 'kontrol_sn': 1800};
      await kur();
      await UygulamaSimgesi.denetle(); // aralık dolmadı
      expect(istek, 1);
      await UygulamaSimgesi.denetle(zorla: true);
      await UygulamaSimgesi.uygulaSimdi();
      expect(istek, 2);
      expect(uygulananlar, ['kahve1']);
    });

    test('ayar kapatılınca varsayılana döner, açılınca tema gelir', () async {
      sunucu = {'tema': 'sevgililer', 'logo': true, 'kontrol_sn': 1800};
      final p = await kur();
      await UygulamaSimgesi.ayarla(false);
      await pumpEventQueue();
      expect(p.getBool('ozel_gun_simgeleri'), false);
      expect(UygulamaSimgesi.logo.value, isNull);
      expect(uygulananlar, ['sevgililer', 'varsayilan']);
      await UygulamaSimgesi.ayarla(true);
      await pumpEventQueue();
      expect(uygulananlar, ['sevgililer', 'varsayilan', 'sevgililer']);
    });

    test('ayar kapalıyken açılış → varsayılan', () async {
      sunucu = {'tema': 'milli', 'logo': true};
      await kur(ilk: {'ozel_gun_simgeleri': false});
      expect(UygulamaSimgesi.ayarAcik.value, false);
      expect(uygulananlar, isEmpty);
      expect(UygulamaSimgesi.logo.value, isNull);
    });
  });

  group('eşleşme (Dart ↔ Android ↔ iOS ↔ varlıklar)', () {
    final temalar = UygulamaSimgesi.temalar;
    final ozel = temalar.difference({'varsayilan'});
    String oku(String yol) => File(yol).readAsStringSync();

    test('Android manifest alias\'ları + SimgeKopru', () {
      final manifest = oku('android/app/src/main/AndroidManifest.xml');
      final kopru = oku('android/app/src/main/kotlin/com/bambumpos/personel/SimgeKopru.kt');
      final eslesme = {for (final m in RegExp(r'"(\w+)" to "(\.\w+)"').allMatches(kopru)) m[1]!: m[2]!};
      expect(eslesme.keys.toSet(), temalar);
      final aliaslar = RegExp(r'<activity-alias\s+android:name="(\.\w+)"').allMatches(manifest).map((m) => m[1]).toSet();
      expect(aliaslar, eslesme.values.toSet());
      expect(eslesme['varsayilan'], '.MainActivity');
      // Hepsi asıl etkinliğe gider; yalnız varsayılan açık; her biri başlatıcı.
      expect(RegExp(r'android:targetActivity="\.PersonelActivity"').allMatches(manifest).length, temalar.length);
      expect(RegExp(r'android:enabled="true"').allMatches(manifest).length, 1);
      expect(RegExp(r'android.intent.category.LAUNCHER').allMatches(manifest).length, temalar.length);
      for (final t in ozel) {
        expect(manifest, contains('@mipmap/ic_launcher_$t"'), reason: t);
        expect(File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_$t.xml').existsSync(), isTrue, reason: t);
        for (final y in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
          expect(File('android/app/src/main/res/mipmap-$y/ic_launcher_$t.png').existsSync(), isTrue, reason: '$t $y');
          expect(File('android/app/src/main/res/drawable-$y/ic_launcher_${t}_on.png').existsSync(), isTrue, reason: '$t $y');
          expect(File('android/app/src/main/res/drawable-$y/ic_launcher_${t}_zemin.png').existsSync(), isTrue, reason: '$t $y');
        }
      }
    });

    test('iOS AppDelegate + Info.plist + derleme ayarı + appiconset', () {
      final swift = oku('ios/Runner/AppDelegate.swift');
      final kume = RegExp(r'static let temalar: Set<String> = \[([^\]]*)\]').firstMatch(swift)![1]!;
      expect(RegExp(r'"(\w+)"').allMatches(kume).map((m) => m[1]).toSet(), ozel);

      final plist = oku('ios/Runner/Info.plist');
      for (final anahtar in ['CFBundleIcons', 'CFBundleIcons~ipad']) {
        final i = plist.indexOf('<key>$anahtar</key>');
        expect(i, greaterThan(-1), reason: anahtar);
        final blok = plist.substring(i, plist.indexOf('</dict>\n\t</dict>', i));
        final adlar = RegExp(r'<key>Simge-(\w+)</key>').allMatches(blok).map((m) => m[1]).toSet();
        expect(adlar, ozel, reason: anahtar);
      }

      final pbx = oku('ios/Runner.xcodeproj/project.pbxproj');
      final ayarlar = RegExp(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "([^"]*)"').allMatches(pbx).toList();
      expect(ayarlar.length, 3); // Debug / Release / Profile
      for (final a in ayarlar) {
        expect(a[1]!.split(' ').map((e) => e.replaceFirst('Simge-', '')).toSet(), ozel);
      }
      for (final t in ozel) {
        expect(File('ios/Runner/Assets.xcassets/Simge-$t.appiconset/Contents.json').existsSync(), isTrue, reason: t);
        expect(File('ios/Runner/Assets.xcassets/Simge-$t.appiconset/simge.png').existsSync(), isTrue, reason: t);
      }
    });

    test('logo varlıkları pakette (.ico yok)', () {
      final pubspec = oku('pubspec.yaml');
      expect(pubspec, contains('- assets/simge/tema/'));
      for (final t in ozel) {
        expect(File('assets/simge/tema/$t.png').existsSync(), isTrue, reason: t);
      }
      final ico = Directory('assets/simge/tema').listSync().where((f) => f.path.endsWith('.ico'));
      expect(ico, isEmpty);
    });
  });
}
