// KARE BÜTÇESİ (2026-12-22, 1.2.185; işletme: "Windows'ta uygulama açıkken CPU %40–50").
//   flutter test test/kare_butcesi_test.dart
//
// Flutter masaüstünde kare istenmezse işlemci boştadır. Bu testler:
//   • süs döngülerinin (OrtamDongusu) TEK paylaşılan saatle, görünür hızla (30 / 20 kare)
//     ilerlediğini — iki döngü kare sayısını ikiye katlamaz;
//   • üstüne tam sayfa ekran açılınca (TickerMode kapalı) ve pencere gizlenince 0 kare;
//   • ana ekranların (PIN, tezgâh, kasa, hızlı satış, masalar, KDS, müşteri ekranı) 20 sn
//     boşta beklendikten sonra kare istemediğini (süs animasyonu olanlarda yalnız süsün
//     kendi hızında) ölçer. Kareler kalıcı kare geri çağrısıyla sayılır (sahte saat).
import 'dart:convert';
import 'dart:io';

import 'package:bambumpos_pos/app/hareket.dart';
import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/core/durum.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/kasa_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/kds_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/masa_panosu.dart';
import 'package:bambumpos_pos/ekranlar/musteri_ekrani_gorunumu.dart';
import 'package:bambumpos_pos/ekranlar/ortak.dart';
import 'package:bambumpos_pos/ekranlar/pin_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/tezgah_ekrani.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _veri(String ad) => File('test/veri/$ad.json').readAsStringSync();

class _SahteSunucu implements HttpClientAdapter {
  _SahteSunucu(this.oturum, [this.ek = const {}]);
  final String oturum;
  final Map<String, String> ek;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async {
    final yol = o.uri.path;
    // KDS değişiklik sorusu: değişiklik yoksa sunucu gövdesiz 204 döner.
    if (yol == '/api/v1/kds/updates') return ResponseBody.fromString('', 204);
    final govde = ek[yol] ??
        switch (yol) {
          '/api/v1/uygulama/oturum' => oturum,
          '/api/v1/orders/board' => _veri('pano'),
          '/api/v1/orders/catalog' => _veri('katalog'),
          _ when yol.startsWith('/api/v1/orders/') => _veri('adisyon'),
          _ => '{}',
        };
    return ResponseBody.fromString(govde, 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

Future<UygulamaDurumu> _durum({Map<String, dynamic>? oturumDegis, Map<String, String> ek = const {}}) async {
  SharedPreferences.setMockInitialValues({});
  final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>()..addAll(oturumDegis ?? {});
  final api = Api.bellekte(_SahteSunucu(jsonEncode(ham), ek));
  return UygulamaDurumu.test(api, await SharedPreferences.getInstance(), Directory.systemTemp.createTempSync('bbkare').path);
}

Widget _uygulama(UygulamaDurumu d, Widget ekran) => DurumKapsami(
      durum: d,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: temaKur(),
        locale: const Locale('tr', 'TR'),
        supportedLocales: const [Locale('tr', 'TR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ekran,
      ),
    );

int _kare = 0;
bool _sayacKurulu = false;

void _sayacKur(WidgetTester t) {
  if (_sayacKurulu) return;
  _sayacKurulu = true;
  t.binding.addPersistentFrameCallback((_) => _kare++);
}

/// [sn] saniye (sahte saat, 60 Hz ekran tazelemesi gibi 16,7 ms adım) boyunca çizilen kare / sn.
Future<double> _kareSn(WidgetTester t, {int sn = 3}) async {
  final bas = _kare;
  for (var i = 0; i < sn * 60; i++) {
    await t.pump(const Duration(microseconds: 16667));
  }
  return (_kare - bas) / sn;
}

Future<void> _yerles(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// 20 sn boşta (sahte saat); arada ağ yanıtları gerçek zamanda tamamlansın.
Future<void> _bosta(WidgetTester t) async {
  for (var i = 0; i < 20; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(seconds: 1));
  }
}

Future<void> _kapat(WidgetTester t, UygulamaDurumu? d) async {
  await t.pumpWidget(const SizedBox());
  d?.ajan?.dispose();
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await t.pump(const Duration(seconds: 30));
}

class _Sus extends StatefulWidget {
  const _Sus();
  @override
  State<_Sus> createState() => _SusState();
}

class _SusState extends State<_Sus> with TickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 2));
  late final AnimationController _b = AnimationController(vsync: this, duration: const Duration(seconds: 3));
  late final _oa = OrtamDongusu(_a, gidisDonus: true);
  late final _ob = OrtamDongusu(_b);

  @override
  void initState() {
    super.initState();
    _oa.baslat();
    _ob.baslat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _oa.baglan(context);
    _ob.baglan(context);
  }

  @override
  void dispose() {
    _oa.durdur();
    _ob.durdur();
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        AnimatedBuilder(animation: _a, builder: (_, _) => Opacity(opacity: .5 + _a.value / 2, child: const SizedBox(width: 20, height: 20, child: ColoredBox(color: Colors.blue)))),
        AnimatedBuilder(animation: _b, builder: (_, _) => Transform.rotate(angle: _b.value, child: const SizedBox(width: 20, height: 20, child: ColoredBox(color: Colors.red)))),
      ]);
}

void main() {
  setUp(() => OrtamDongusu.testWindows = true);
  tearDown(() {
    OrtamDongusu.testWindows = null;
    OrtamDongusu.musteriEkrani = false;
    OrtamDongusu.pencereGizli(false);
    CanliLogoKarti.testteCanli = false;
  });

  group('paylaşılan saat', () {
    testWidgets('iki süs döngüsü tek saatte: ~30 kare/sn (60 değil)', (t) async {
      _sayacKur(t);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: _Sus())));
      final k = await _kareSn(t);
      expect(k, inInclusiveRange(25, 31));
      expect(OrtamDongusu.etkinSayisi.value, 2);
      await t.pumpWidget(const SizedBox());
      await t.pump();
      expect(OrtamDongusu.saatCalisiyor, isFalse);
      expect(OrtamDongusu.kayitliSayisi, 0);
    });

    testWidgets('müşteri ekranı süreci 20 kare/sn', (t) async {
      _sayacKur(t);
      OrtamDongusu.musteriEkrani = true;
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: _Sus())));
      expect(await _kareSn(t), inInclusiveRange(17, 21));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('üstte tam sayfa ekran (TickerMode kapalı) → 0 kare; dönünce sürer', (t) async {
      _sayacKur(t);
      final gezgin = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(navigatorKey: gezgin, home: const Scaffold(body: _Sus())));
      expect(await _kareSn(t, sn: 1), greaterThan(20));
      gezgin.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Ödeme'))));
      await t.pump(const Duration(seconds: 1)); // geçiş biter
      await t.pump(const Duration(seconds: 1));
      expect(OrtamDongusu.saatCalisiyor, isFalse);
      expect(await _kareSn(t), 0);
      gezgin.currentState!.pop();
      await t.pump(const Duration(seconds: 1));
      expect(await _kareSn(t, sn: 1), greaterThan(20));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('pencere küçültülünce 0 kare; açılınca kaldığı yerden', (t) async {
      _sayacKur(t);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: _Sus())));
      await _kareSn(t, sn: 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(await _kareSn(t, sn: 1), greaterThan(20), reason: 'odak kaybı (görünür pencere) animasyonu durdurmaz');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(await _kareSn(t), 0);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(await _kareSn(t, sn: 1), greaterThan(20));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('tezgâh canlı logo kartı: 30 kare/sn, üstüne ekran açılınca 0', (t) async {
      _sayacKur(t);
      CanliLogoKarti.testteCanli = true;
      final gezgin = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(navigatorKey: gezgin, home: const Scaffold(body: Center(child: CanliLogoKarti(isim: 'Cofil', kare: 120, logo: SizedBox(width: 60, height: 60))))));
      await _bosta(t);
      // 6 sn'lik karşılama yazısı geçişi (450 ms, Ticker) ölçüme biraz ekler.
      expect(await _kareSn(t, sn: 6), inInclusiveRange(25, 40));
      gezgin.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Adisyon'))));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(await _kareSn(t, sn: 7), 0);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('ana ekranlar 20 sn boşta', () {
    // .75: dakika saati değişince kısa geçiş animasyonu birkaç kare çizer (20 sn penceresi duvar saatine göre 0–1 dakika dönümü yakalar); sürekli döngü 20+ kare/sn olurdu.
    Future<void> olc(WidgetTester t, String ad, Widget ekran, {Map<String, dynamic>? oturumDegis, Map<String, String> ek = const {}, double enCok = .75}) async {
      _sayacKur(t);
      t.view.physicalSize = const Size(1366, 768);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      // Test yazı tipinde (Ahem) taşma uyarıları ölçümün konusu değil.
      final onceki = FlutterError.onError;
      FlutterError.onError = (e) {
        if (!e.exceptionAsString().contains('overflowed')) onceki?.call(e);
      };
      addTearDown(() => FlutterError.onError = onceki);
      final gecici = Directory.systemTemp.createTempSync('bbkare_pp').path;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => gecici);
      final d = await _durum(oturumDegis: oturumDegis, ek: ek);
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, ekran));
      await _yerles(t);
      await _bosta(t);
      if (Platform.environment['KARE_IZ'] == ad) debugPrintScheduleFrameStacks = true;
      final k = await _kareSn(t, sn: 5);
      debugPrintScheduleFrameStacks = false;
      // ignore: avoid_print
      print('KARE $ad: ${k.toStringAsFixed(1)} kare/sn (boşta), ticker=${t.binding.transientCallbackCount}, süs=${OrtamDongusu.etkinSayisi.value}');
      // .4: dakikada bir değişen saat yazısı (ölçüm bir dakika sınırına denk gelebilir).
      expect(k, lessThanOrEqualTo(enCok), reason: '$ad boşta kare istememeli');
      expect(t.binding.transientCallbackCount, lessThanOrEqualTo(enCok < 1 ? 0 : 1), reason: '$ad: çalışan Ticker kalmamalı');
      await _kapat(t, d);
    }

    testWidgets('PIN', (t) => olc(t, 'pin', const PinEkrani()));
    testWidgets('masalar', (t) => olc(t, 'masalar', const Scaffold(body: MasaPanosu())));
    testWidgets('kasa', (t) => olc(t, 'kasa', const Scaffold(body: SafeArea(child: KasaEkrani()))));
    // Hızlı satış: odaktaki barkod alanında yanıp sönen imleç (500 ms'de bir aç/kapa) = 2 kare/sn.
    testWidgets('hızlı satış', (t) => olc(t, 'hizli', const Scaffold(body: HizliSatisEkrani()), enCok: 2, ek: {
          '/api/v1/hizli-satis/ayarlar': _veri('hs_bakkal_ayarlar'),
          '/api/v1/hizli-satis/katalog': _veri('hs_bakkal_katalog'),
        }));
    testWidgets('tezgâh', (t) => olc(t, 'tezgah', const Scaffold(body: TezgahEkrani()), oturumDegis: {
          'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
        }, ek: {
          '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 1}),
          '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 1, 'siparisler': []}),
          '/api/v1/tezgah/sepetler': jsonEncode({'surum': 0, 'max': 3, 'sepetler': []}),
          '/api/v1/tezgah/hesapla': jsonEncode({'kalemler': [], 'toplam_minor': 0}),
        }));
    // KDS: üst şeritteki canlı nabız noktası (süs) görünür → yalnız kendi hızında (30).
    testWidgets('KDS', (t) => olc(t, 'kds', const Scaffold(body: KdsEkrani(kip: 'kitchen')), enCok: 31, ek: {
          '/api/v1/kds/queue': '{"tickets":[]}',
          '/api/v1/print/targets': '{"printers":[],"agent_online":false,"defaults":{}}',
        }));
  });

  group('müşteri ekranı süreci', () {
    Map<String, dynamic> veri(String durum, {Map<String, dynamic>? ek}) => {
          'durum': durum,
          'kalemler': durum == 'siparis'
              ? [
                  {'ad': 'Latte', 'adet': 1, 'birim_fiyat_minor': 9000, 'tutar_minor': 9000},
                ]
              : <Object>[],
          'toplam_minor': durum == 'siparis' ? 9000 : 0,
          'marka': 'Cofil',
          'ek': ek ?? {'tema': {'goster': {'konfeti': false}}, 'gorseller': <String, String>{}},
        };

    Future<double> olc(WidgetTester t, Map<String, dynamic> v) async {
      _sayacKur(t);
      OrtamDongusu.musteriEkrani = true;
      t.view.physicalSize = const Size(1366, 768);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MusteriEkraniUygulamasi(ilkVeri: v));
      await _bosta(t);
      return _kareSn(t, sn: 9); // 4,5 sn'lik karşılama yazısı dönüşü dahil
    }

    testWidgets('karşılama sahnesi: 3 süs döngüsü tek saatte (~20 kare/sn, 60 değil)', (t) async {
      final k = await olc(t, veri('bos'));
      // ignore: avoid_print
      print('KARE müşteri karşılama: ${k.toStringAsFixed(1)}');
      expect(k, inInclusiveRange(15, 30));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('sipariş ekranı (bulut zemin): ≤ 20 kare/sn', (t) async {
      final k = await olc(t, veri('siparis'));
      // ignore: avoid_print
      print('KARE müşteri sipariş: ${k.toStringAsFixed(1)}');
      expect(k, lessThanOrEqualTo(21));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('kavis (Kurumsal) sipariş ekranı: süs yok → 0 kare', (t) async {
      final k = await olc(t, veri('siparis', ek: {'tema': {'duzen': 'kavis', 'goster': {'konfeti': false}}, 'gorseller': <String, String>{}}));
      // ignore: avoid_print
      print('KARE müşteri kavis sipariş: ${k.toStringAsFixed(1)}');
      expect(k, 0);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('reklam tam ekranı örterken arkadaki sahne durur', (t) async {
      final k = await olc(t, veri('bos', ek: {
        'tema': {'goster': {'konfeti': false}},
        'gorseller': <String, String>{},
        // Görsel reklam, 2 dk süre: ilerleme çubuğu (görünür) dışında arkadaki sahne kare istemez.
        'reklam': {'acik': true, 'gecikme_sn': 0, 'yerlesim': 'tam', 'medya': [{'tur': 'gorsel', 'url': 'http://127.0.0.1:9/yok.png', 'sure_ms': 120000}]},
      }));
      // ignore: avoid_print
      print('KARE müşteri reklam: ${k.toStringAsFixed(1)} süs=${OrtamDongusu.etkinSayisi.value}');
      expect(OrtamDongusu.etkinSayisi.value, 0, reason: 'reklam altındaki karşılama döngüleri bekler');
      await t.pumpWidget(const SizedBox());
    });
  });
}
