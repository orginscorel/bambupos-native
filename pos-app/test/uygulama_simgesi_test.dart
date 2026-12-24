// ÖZEL GÜN SİMGESİ v2 (1.2.195): tema seçimi, kimliksiz uç, önbellek, cihaz ayarı
// ve platform kayıtlarının (Dart / Android / iOS / varlıklar) birebir aynı olması.
import 'dart:convert';
import 'dart:io';

import 'package:bambumpos_pos/core/uygulama_simgesi.dart';
import 'package:bambumpos_pos/ekranlar/acilis.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _bekle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> uygulanan;
  final simdi = DateTime.utc(2026, 12, 25, 12);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    UygulamaSimgesi.sifirla();
    uygulanan = [];
    UygulamaSimgesi.saat = () => simdi;
    UygulamaSimgesi.platformUygula = (t) async {
      uygulanan.add(t);
      return true;
    };
  });

  tearDown(UygulamaSimgesi.sifirla);

  group('tema seçimi', () {
    test('bilinmeyen tema → varsayilan', () async {
      UygulamaSimgesi.oturumdan({'uygulama_simgesi': 'uzayli', 'uygulama_simgesi_logo': true});
      await _bekle();
      expect(UygulamaSimgesi.etkinTema, 'varsayilan');
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
      expect(uygulanan, ['varsayilan']);
    });

    test('oturum: tema + logo', () async {
      UygulamaSimgesi.oturumdan({'uygulama_simgesi': 'ramazan_bayrami', 'uygulama_simgesi_logo': true});
      await _bekle();
      expect(UygulamaSimgesi.etkinTema, 'ramazan_bayrami');
      expect(UygulamaSimgesi.logoTemasi.value, 'ramazan_bayrami');
      expect(uygulanan, ['ramazan_bayrami']);
    });

    test('logo alanı yoksa (eski sunucu) açılış logosu varsayılan, simge değişir', () async {
      UygulamaSimgesi.oturumdan({'uygulama_simgesi': 'yilbasi'});
      await _bekle();
      expect(UygulamaSimgesi.etkinTema, 'yilbasi');
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
    });

    test('aynı tema tekrar uygulanmaz', () async {
      for (var i = 0; i < 4; i++) {
        UygulamaSimgesi.oturumdan({'uygulama_simgesi': 'yilbasi', 'uygulama_simgesi_logo': true});
        await _bekle();
      }
      expect(uygulanan, ['yilbasi']);
      UygulamaSimgesi.oturumdan({'uygulama_simgesi': 'varsayilan'});
      await _bekle();
      expect(uygulanan, ['yilbasi', 'varsayilan']);
    });

    test('ayar kapalı → varsayilan (simge + logo); açınca tema geri gelir', () async {
      UygulamaSimgesi.oturumdan({'uygulama_simgesi': 'kurban', 'uygulama_simgesi_logo': true});
      await _bekle();
      await UygulamaSimgesi.ayarla(false);
      await _bekle();
      expect(UygulamaSimgesi.etkinTema, 'varsayilan');
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
      expect(uygulanan.last, 'varsayilan');
      final p = await SharedPreferences.getInstance();
      expect(p.getBool(UygulamaSimgesi.ayarAnahtari), isFalse);
      await UygulamaSimgesi.ayarla(true);
      await _bekle();
      expect(uygulanan.last, 'kurban');
      expect(UygulamaSimgesi.logoTemasi.value, 'kurban');
    });
  });

  group('kimliksiz uç', () {
    test('sorgu, yanıt, bitis geçmiş → varsayilan', () async {
      Map<String, String>? sorgu;
      var bitis = simdi.add(const Duration(hours: 2));
      UygulamaSimgesi.bagla(
        surum: '1.2.195',
        getir: (q) async {
          sorgu = q;
          return {'tema': 'nisan23', 'logo': true, 'bitis': bitis.toIso8601String(), 'kontrol_sn': 1800};
        },
      );
      await UygulamaSimgesi.kontrolEt(platform: 'android');
      await _bekle();
      expect(sorgu, {'uygulama': 'pos', 'platform': 'android', 'surum': '1.2.195'});
      expect(UygulamaSimgesi.etkinTema, 'nisan23');
      expect(UygulamaSimgesi.logoTemasi.value, 'nisan23');

      // Bitiş geçti: saklı yanıt artık geçersiz.
      bitis = simdi.subtract(const Duration(minutes: 1));
      await UygulamaSimgesi.kontrolEt(platform: 'android', zorla: true);
      await _bekle();
      expect(UygulamaSimgesi.etkinTema, 'varsayilan');
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
      expect(uygulanan, ['nisan23', 'varsayilan']);
    });

    test('kontrol_sn dolmadan tekrar sormaz; dolunca sorar; hata sessiz', () async {
      var sayac = 0;
      var hata = false;
      var saat = simdi;
      UygulamaSimgesi.saat = () => saat;
      UygulamaSimgesi.bagla(
        surum: '1.2.195',
        getir: (q) async {
          sayac++;
          if (hata) throw const SocketException('çevrimdışı');
          return {'tema': 'yaz', 'logo': false, 'bitis': null, 'kontrol_sn': 600};
        },
      );
      await UygulamaSimgesi.kontrolEt(platform: 'ios');
      saat = simdi.add(const Duration(minutes: 5));
      await UygulamaSimgesi.kontrolEt(platform: 'ios');
      expect(sayac, 1);
      saat = simdi.add(const Duration(minutes: 11));
      hata = true;
      await UygulamaSimgesi.kontrolEt(platform: 'ios');
      await _bekle();
      expect(sayac, 2);
      expect(UygulamaSimgesi.etkinTema, 'yaz', reason: 'hata: saklı yanıt geçerli kalır');
    });

    test('platform yoksa (web / linux) hiç sormaz', () async {
      var sayac = 0;
      UygulamaSimgesi.bagla(surum: '1', getir: (q) async => {'tema': 'yaz', 'k': sayac++});
      await UygulamaSimgesi.kontrolEt(); // test makinesi linux
      expect(sayac, 0);
    });
  });

  group('önbellek', () {
    test('çevrimdışı açılış: saklı yanıttan okur', () async {
      SharedPreferences.setMockInitialValues({
        UygulamaSimgesi.onbellekAnahtari: jsonEncode({
          'tema': 'kahve1',
          'logo': true,
          'bitis': simdi.add(const Duration(days: 1)).toIso8601String(),
          'kontrol_sn': 1800,
          'zaman': simdi.subtract(const Duration(minutes: 10)).toIso8601String(),
        }),
      });
      await UygulamaSimgesi.kur();
      await _bekle();
      expect(UygulamaSimgesi.etkinTema, 'kahve1');
      expect(UygulamaSimgesi.logoTemasi.value, 'kahve1');
      expect(uygulanan, ['kahve1']);

      // Son denetim 10 dk önce: 30 dk dolmadan açılışta uca sorulmaz.
      var sayac = 0;
      UygulamaSimgesi.bagla(surum: '1', getir: (q) async => {'tema': 'yaz', 's': sayac++});
      await UygulamaSimgesi.kontrolEt(platform: 'windows');
      expect(sayac, 0);
    });

    test('saklı yanıtın bitişi geçmiş → varsayilan; cihaz ayarı kapalı okunur', () async {
      SharedPreferences.setMockInitialValues({
        UygulamaSimgesi.onbellekAnahtari: jsonEncode({'tema': 'kahve1', 'logo': true, 'bitis': simdi.subtract(const Duration(hours: 1)).toIso8601String()}),
      });
      await UygulamaSimgesi.kur();
      expect(UygulamaSimgesi.etkinTema, 'varsayilan');

      SharedPreferences.setMockInitialValues({
        UygulamaSimgesi.onbellekAnahtari: jsonEncode({'tema': 'kahve1', 'logo': true}),
        UygulamaSimgesi.ayarAnahtari: false,
      });
      await UygulamaSimgesi.kur();
      expect(UygulamaSimgesi.ayarAcik.value, isFalse);
      expect(UygulamaSimgesi.etkinTema, 'varsayilan');
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
    });

    test('uç yanıtı saklanır', () async {
      UygulamaSimgesi.bagla(surum: '1', getir: (q) async => {'tema': 'sevgililer', 'logo': true, 'bitis': null, 'kontrol_sn': 900});
      await UygulamaSimgesi.kontrolEt(platform: 'macos');
      await _bekle();
      final p = await SharedPreferences.getInstance();
      final m = jsonDecode(p.getString(UygulamaSimgesi.onbellekAnahtari)!) as Map;
      expect(m['tema'], 'sevgililer');
      expect(m['logo'], true);
      expect(m['kontrol_sn'], 900);
    });
  });

  group('platform kayıtları birebir aynı', () {
    // Windows Legacy yapısında (windows_legacy/yapi) android/ios/macos klasörü yok.
    final platformYok = !Directory('android').existsSync() ? 'platform klasörleri yok (Windows Legacy)' : null;
    final temalar = UygulamaSimgesi.temalar.where((t) => t != 'varsayilan').toSet();

    test('17 tema (15 + bayram, milli)', () {
      expect(temalar.length, 17);
      expect(temalar, containsAll(['bayram', 'milli', 'ramazan_bayrami', 'ekim29', 'kampanya']));
    });

    test('Android: manifest alias ↔ SimgeKopru.ALIASLAR ↔ Dart', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final kotlin = File('android/app/src/main/kotlin/com/bambumpos/pos/SimgeKopru.kt').readAsStringSync();
      final aliasEsle = RegExp(r'<activity-alias\s+android:name="(\.[A-Za-z0-9]+)"([^>]*)>', multiLine: true);
      final manifestAlias = <String, String>{};
      for (final m in aliasEsle.allMatches(manifest)) {
        final ozellik = m.group(2)!;
        final simge = RegExp(r'android:icon="@mipmap/ic_launcher(?:_([a-z0-9_]+))?"').firstMatch(ozellik)!.group(1) ?? 'varsayilan';
        final yuvarlak = RegExp(r'android:roundIcon="@mipmap/ic_launcher(?:_([a-z0-9_]+))?"').firstMatch(ozellik)!.group(1) ?? 'varsayilan';
        expect(yuvarlak, simge);
        expect(ozellik, contains('android:enabled="${simge == 'varsayilan'}"'));
        expect(ozellik, contains('android:targetActivity=".PosActivity"'));
        manifestAlias[simge] = m.group(1)!;
      }
      final kotlinAlias = {for (final m in RegExp(r'"([a-z0-9_]+)" to "(\.[A-Za-z0-9]+)"').allMatches(kotlin)) m.group(1)!: m.group(2)!};
      expect(kotlinAlias, manifestAlias);
      expect(kotlinAlias.keys.toSet(), UygulamaSimgesi.temalar);
      // Her alias bir LAUNCHER girişi.
      expect(RegExp('android.intent.category.LAUNCHER').allMatches(manifest).length, manifestAlias.length);
    }, skip: platformYok);

    test('iOS: AppDelegate temalar ↔ ALTERNATE_APPICON_NAMES ↔ appiconset', () {
      final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
      final blok = RegExp(r'static let temalar: Set<String> = \[([^\]]*)\]').firstMatch(swift)!.group(1)!;
      final swiftTema = RegExp(r'"([a-z0-9_]+)"').allMatches(blok).map((m) => m.group(1)!).toSet();
      expect(swiftTema, temalar);
      final pbx = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      final ayarlar = RegExp(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "([^"]*)";').allMatches(pbx).toList();
      expect(ayarlar.length, 3, reason: 'Debug / Release / Profile');
      for (final a in ayarlar) {
        expect(a.group(1)!.split(' ').map((s) => s.replaceFirst('Simge-', '')).toSet(), temalar);
      }
      final klasor = Directory('ios/Runner/Assets.xcassets').listSync().map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last);
      expect(klasor.where((k) => k.startsWith('Simge-') && k.endsWith('.appiconset')).map((k) => k.substring(6, k.length - 11)).toSet(), temalar);
    }, skip: platformYok);

    test('varlık dosyaları: tema png/ico, Android mipmap/drawable/xml, iOS, macOS', () {
      final eksik = <String>[];
      void var_(String yol) {
        if (!File(yol).existsSync()) eksik.add(yol);
      }

      for (final t in temalar) {
        var_('assets/simge/tema/$t.png');
        var_('assets/simge/tema/$t.ico');
        var_('ios/Runner/Assets.xcassets/Simge-$t.appiconset/Contents.json');
        var_('ios/Runner/Assets.xcassets/Simge-$t.appiconset/simge.png');
        var_('macos/Runner/Assets.xcassets/Simge-$t.imageset/Contents.json');
        var_('macos/Runner/Assets.xcassets/Simge-$t.imageset/simge.png');
        var_('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_$t.xml');
        for (final y in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
          var_('android/app/src/main/res/mipmap-$y/ic_launcher_$t.png');
          var_('android/app/src/main/res/drawable-$y/ic_launcher_${t}_on.png');
          var_('android/app/src/main/res/drawable-$y/ic_launcher_${t}_zemin.png');
        }
      }
      expect(eksik, isEmpty);
      // Pakette fazladan tema varlığı yok (Dart kümesiyle aynı).
      final pngler = Directory('assets/simge/tema').listSync().map((e) => e.uri.pathSegments.last).where((a) => a.endsWith('.png')).map((a) => a.substring(0, a.length - 4)).toSet();
      expect(pngler, temalar);
      // Windows .ico ve logo .png pubspec varlıklarında.
      expect(File('pubspec.yaml').readAsStringSync(), contains('- assets/simge/tema/'));
    }, skip: platformYok);
  });

  group('açılış / giriş logosu', () {
    Widget sar(Widget w) => MaterialApp(home: Center(child: w));
    const varsayilan = SizedBox(key: ValueKey('varsayilan-logo'), width: 56, height: 56);

    testWidgets('logo kapalı: varsayılan; açık: tema resmi; ayar kapalı: varsayılan', (t) async {
      await t.pumpWidget(sar(const OzelGunLogosu(boyut: 56, varsayilan: varsayilan)));
      expect(find.byKey(const ValueKey('varsayilan-logo')), findsOneWidget);
      UygulamaSimgesi.oturumdan({'uygulama_simgesi': 'yilbasi', 'uygulama_simgesi_logo': true});
      await t.pump();
      final resim = t.widget<Image>(find.byType(Image));
      expect((resim.image as ResizeImage).imageProvider, isA<AssetImage>().having((a) => a.assetName, 'ad', 'assets/simge/tema/yilbasi.png'));
      expect(find.byType(ClipRRect), findsOneWidget);
      await t.runAsync(() => UygulamaSimgesi.ayarla(false));
      await t.pump();
      expect(find.byType(Image), findsNothing);
      expect(find.byKey(const ValueKey('varsayilan-logo')), findsOneWidget);
    });

    testWidgets('varlık yüklenemezse varsayılan logoya döner', (t) async {
      UygulamaSimgesi.oturumdan({'uygulama_simgesi': 'yilbasi', 'uygulama_simgesi_logo': true});
      await t.pumpWidget(sar(const OzelGunLogosu(boyut: 56, varsayilan: varsayilan)));
      UygulamaSimgesi.logoHatasi('yilbasi');
      await t.pump();
      await t.pump();
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
      expect(find.byKey(const ValueKey('varsayilan-logo')), findsOneWidget);
    });
  });
  testWidgets('açılış perdesi tema logosuyla çizilir, sonra kalkar', (t) async {
    UygulamaSimgesi.oturumdan({'uygulama_simgesi': 'ekim29', 'uygulama_simgesi_logo': true});
    await t.pumpWidget(MaterialApp(home: AcilisKatmani(hazir: true, surum: '1.2.195', child: const Scaffold(body: Text('ALTTAKI')))));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(OzelGunLogosu), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1600));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(OzelGunLogosu), findsNothing);
    expect(find.text('ALTTAKI'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
