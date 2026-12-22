// Doğum günü kutlaması: savunmalı çözümleme, günde bir kez / hesap başına,
// bildirim yedeği, pencere çizimi + kapanış. Görüntü (elle):
// GORUNTU_DIZINI=/tmp/x flutter test test/dogum_gunu_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_patron/core/api.dart';
import 'package:bambumpos_patron/core/canli.dart';
import 'package:bambumpos_patron/core/demo_veri.dart';
import 'package:bambumpos_patron/core/dogum_gunu.dart';
import 'package:bambumpos_patron/core/durum.dart';
import 'package:bambumpos_patron/core/hesaplar.dart';
import 'package:bambumpos_patron/core/tema.dart';
import 'package:bambumpos_patron/ekranlar/kabuk.dart';
import 'package:bambumpos_patron/main.dart';
import 'package:bambumpos_patron/ortak/dogum_gunu_penceresi.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sahte_api.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];

const _ornek = {
  'kutla': true,
  'ad': 'Ayşe',
  'tam_ad': 'Ayşe Yılmaz',
  'yas': 27,
  'baslik': 'İyi ki doğdun, Ayşe!',
  'mesaj': '27 yaşın kutlu olsun. Nice beraber senelerimize.',
  'imza': 'Lotus Kafe ailesi',
  'ust_yazi': 'Doğum günün kutlu olsun',
  'tarih': '2026-12-22',
};

Future<void> _cek(WidgetTester t, GlobalKey k, String ad) => t.runAsync(() async {
      final b = k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$_dizin/$ad.png').writeAsBytesSync(png!.buffer.asUint8List());
    });

void main() {
  setUpAll(() async {
    await initializeDateFormatting('tr_TR');
    if (_dizin == null) return;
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

  group('Kutlama.coz', () {
    test('tam nesne', () {
      final k = Kutlama.coz(_ornek)!;
      expect(k.baslik, 'İyi ki doğdun, Ayşe!');
      expect(k.yas, 27);
      expect(k.imza, 'Lotus Kafe ailesi');
      expect(k.tarih, '2026-12-22');
    });
    test('kutlama yok / bozuk biçim → null', () {
      expect(Kutlama.coz({'kutla': false}), isNull);
      expect(Kutlama.coz({'kutla': false, 'goruldu': true}), isNull);
      expect(Kutlama.coz(null), isNull);
      expect(Kutlama.coz('kutla'), isNull);
      expect(Kutlama.coz([_ornek]), isNull);
      expect(Kutlama.coz({'kutla': 'true'}), isNull);
    });
    test('eksik / yanlış türde alanlar çökmez, yedeğe düşer', () {
      final k = Kutlama.coz({'kutla': 1, 'ad': 'Mehmet', 'yas': '31', 'baslik': null, 'imza': 5})!;
      expect(k.baslik, 'İyi ki doğdun, Mehmet!');
      expect(k.yas, 31);
      expect(k.imza, '5');
      expect(k.ustYazi, Kutlama.varsayilanUstYazi);
      expect(Kutlama.coz({'kutla': true, 'yas': -3})!.yas, 0);
      expect(Kutlama.coz({'kutla': true, 'yas': 'yirmi'})!.yas, 0);
      expect(Kutlama.coz({'kutla': true})!.baslik, 'İyi ki doğdun!');
    });
    test('bildirim yedeği: data alanları, yoksa başlık/gövde', () {
      final a = Kutlama.yedek({'title': 'İyi ki doğdun, Ali!', 'body': 'Nice yıllara.', 'data': {'tur': 'dogum_gunu'}});
      expect(a.baslik, 'İyi ki doğdun, Ali!');
      expect(a.mesaj, 'Nice yıllara.');
      expect(a.yas, 0);
      final b = Kutlama.yedek({'title': 'x', 'data': {'tur': 'dogum_gunu', ..._ornek}});
      expect(b.baslik, 'İyi ki doğdun, Ayşe!');
      expect(b.yas, 27);
      expect(DogumGunu.bildirimMi({'data': {'tur': 'dogum_gunu'}}), isTrue);
      expect(DogumGunu.bildirimMi({'type': 'dogum_gunu'}), isTrue);
      expect(DogumGunu.bildirimMi({'type': 'iptal_yuksek', 'data': 'bozuk'}), isFalse);
    });
  });

  group('DogumGunu.bak', () {
    late SahteSunucu s;
    late List<Kutlama> acilan;

    Future<void> kur(Map<String, (int, Object?)> y, {Map<String, Object> tercih = const {}}) async {
      SharedPreferences.setMockInitialValues(tercih);
      s = SahteSunucu(y);
      await Uyg.kur(p: await SharedPreferences.getInstance(), hazirApi: Api.bellekte(s));
      Hesaplar.aktifId = Hesaplar.ilkId;
      DogumGunu.sifirla();
      acilan = [];
      DogumGunu.acici = (k) async => acilan.add(k);
    }

    tearDown(() {
      DogumGunu.acici = null;
      Hesaplar.aktifId = Hesaplar.ilkId;
    });

    test('kutla:true → pencere + goruldu {kanal: patron}; aynı gün ikinci kez açılmaz', () async {
      final n = DateTime.now();
      final bugun = '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
      await kur({'/api/v1/dogum-gunu/bugun': (200, {..._ornek, 'tarih': bugun}), 'POST /api/v1/dogum-gunu/goruldu': (200, {'ok': true})});
      await DogumGunu.bak();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(acilan, hasLength(1));
      expect(acilan.single.ad, 'Ayşe');
      expect(s.istekler, contains('POST /api/v1/dogum-gunu/goruldu'));
      expect(s.govdeler['POST /api/v1/dogum-gunu/goruldu'], {'kanal': 'patron'});
      expect(DogumGunu.bugunGosterildi, isTrue);
      // Sonra bildirime dokunulur, sunucu artık "gösterildi" der → saklı nesneyle tam kart.
      s.yanitlar['/api/v1/dogum-gunu/bugun'] = (200, {'kutla': false, 'goruldu': true});
      await DogumGunu.bildirimdenAc({'title': 'x', 'body': 'y', 'type': 'dogum_gunu'});
      expect(acilan.last.yas, 27);
      acilan.removeLast();
      final once = s.istekler.length;
      await DogumGunu.bak();
      expect(acilan, hasLength(1));
      expect(s.istekler.length, once, reason: 'bugün gösterildi → sunucuya bile sorulmaz');
    });

    test('hesap başına: başka işletmede ayrıca sorulur', () async {
      await kur({'/api/v1/dogum-gunu/bugun': (200, _ornek), 'POST /api/v1/dogum-gunu/goruldu': (200, {'ok': true})});
      await DogumGunu.bak();
      Hesaplar.aktifId = 'h2';
      expect(DogumGunu.bugunGosterildi, isFalse);
      await DogumGunu.bak();
      expect(acilan, hasLength(2));
    });

    test('kutla:false / goruldu:true / 404 / bozuk yanıt → pencere yok, çökme yok', () async {
      await kur({'/api/v1/dogum-gunu/bugun': (200, {'kutla': false})});
      await DogumGunu.bak();
      expect(acilan, isEmpty);
      expect(DogumGunu.bugunGosterildi, isFalse);

      await kur({'/api/v1/dogum-gunu/bugun': (200, {'kutla': false, 'goruldu': true})});
      await DogumGunu.bak();
      expect(acilan, isEmpty);
      expect(DogumGunu.bugunGosterildi, isTrue);

      await kur({});
      await DogumGunu.bak();
      await kur({'/api/v1/dogum-gunu/bugun': (200, ['bozuk'])});
      await DogumGunu.bak();
      await kur({'/api/v1/dogum-gunu/bugun': (500, {'message': 'x'})});
      await DogumGunu.bak();
      expect(acilan, isEmpty);
    });

    test('bildirime dokunma: sunucu "gösterildi" dese de bildirimden açılır', () async {
      await kur({'/api/v1/dogum-gunu/bugun': (200, {'kutla': false, 'goruldu': true})});
      await DogumGunu.bildirimdenAc({'title': 'İyi ki doğdun, Ayşe!', 'body': '27 yaşın kutlu olsun.', 'data': {'tur': 'dogum_gunu'}});
      expect(acilan.single.baslik, 'İyi ki doğdun, Ayşe!');
      expect(s.istekler, isNot(contains('POST /api/v1/dogum-gunu/goruldu')));
    });
  });

  group('pencere', () {
    Future<void> bekle(WidgetTester t, [int adim = 30]) async {
      await t.pump();
      for (var i = 0; i < adim; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    // Telefon, tablet, Mac penceresi (520×880).
    const boylar = {'telefon': Size(390, 844), 'tablet': Size(1180, 820), 'mac': Size(520, 880)};
    for (final b in boylar.entries) {
      for (final tm in [Brightness.light, Brightness.dark]) {
        if (b.key == 'mac' && tm == Brightness.dark) continue;
        testWidgets('kutlama ${b.key} (${tm.name})', (t) async {
          addTearDown(t.view.reset);
          SharedPreferences.setMockInitialValues({'ad': demoPatronAdi});
          Canli.sifirla();
          DogumGunu.sifirla();
          await Uyg.kur(p: await SharedPreferences.getInstance(), hazirApi: Api.bellekte(DemoSunucu(gecikme: Duration.zero)));
          temaKipi.value = tm == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
          t.view.physicalSize = b.value;
          t.view.devicePixelRatio = 1;
          t.view.padding = b.key == 'telefon' ? const FakeViewPadding(top: 47, bottom: 34) : FakeViewPadding.zero;
          final k = GlobalKey();
          await t.pumpWidget(RepaintBoundary(key: k, child: const PatronUygulamasi(ana: Kabuk())));
          await bekle(t, 25);
          if (_dizin != null) debugDisableShadows = false;
          final ctx = Uyg.navigator.currentState!.overlay!.context;
          Navigator.of(ctx).push(PageRouteBuilder<void>(
            opaque: false,
            pageBuilder: (_, _, _) => DogumGunuSahnesi(kutlama: Kutlama.coz(_ornek)!, tohum: 7),
          ));
          // Konfeti uçuşta (~0,9 sn).
          await t.pump();
          for (var i = 0; i < 9; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          expect(find.text('İyi ki doğdun, Ayşe!'), findsOneWidget);
          expect(find.text('DOĞUM GÜNÜN KUTLU OLSUN'), findsOneWidget);
          expect(find.textContaining('yaşın kutlu olsun', findRichText: true), findsWidgets);
          expect(find.text('Lotus Kafe ailesi'), findsOneWidget);
          if (_dizin != null) {
            // Test ortamı gölgeleri bulanıksız (düz) çizer; görüntüde gerçek gölge.
            await _cek(t, k, 'patron-${b.key}-${tm.name}');
            debugDisableShadows = true;
          }
          await t.tap(find.text('Teşekkürler'));
          for (var i = 0; i < 6; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          expect(find.text('İyi ki doğdun, Ayşe!'), findsNothing);
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 13));
        });
      }
    }

    testWidgets('12 sn sonra kendiliğinden kapanır; azaltılmış harekette konfeti yok', (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(
        navigatorKey: nav,
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
        home: const SizedBox(),
      ));
      kutlamaAc(nav.currentContext!, Kutlama.coz(_ornek)!);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(DogumGunuKarti), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_KonfetiBoyaci'), findsNothing);
      await t.pump(const Duration(seconds: 12));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(DogumGunuKarti), findsNothing);
    });
  });
}
