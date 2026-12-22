// Cihaz tanımlama ekranı (1.2.180 yeni görünüm): "Demo anahtarım var" akışı
// uçtan uca AYNEN çalışmalı — kod al → demo anahtarı penceresi → /demo →
// /tamamla → oturum yenilenir (cihaz açılır). Reddedilen anahtarda hata satırı
// çıkar, tamamlama denenmez. Bakım duyurusu ucu 404 iken ekran sessiz kalır.
import 'dart:convert';
import 'dart:io';

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/core/durum.dart';
import 'package:bambumpos_pos/core/musteri_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/aktivasyon_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/ortak.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sunucu implements HttpClientAdapter {
  _Sunucu({this.demoKabul = true});
  final bool demoKabul;
  final istekler = <String>[];
  final govdeler = <String, Object?>{};

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async {
    final yol = o.uri.path;
    istekler.add('${o.method} $yol');
    govdeler[yol] = o.data;
    ResponseBody j(Object v, [int kod = 200]) =>
        ResponseBody.fromString(jsonEncode(v), kod, headers: {Headers.contentTypeHeader: ['application/json']});
    return switch (yol) {
      '/api/v1/cihaz-aktivasyon/baslat' =>
        j({'kod': 'K7M3QP', 'gizli': 'g1', 'bitis': DateTime.now().add(const Duration(minutes: 30)).toUtc().toIso8601String()}),
      '/api/v1/cihaz-aktivasyon/durum' => j({'durum': 'bekliyor'}),
      '/api/v1/cihaz-aktivasyon/demo' => demoKabul ? j({'ok': true}) : j({'message': 'Demo anahtarı geçersiz.'}, 422),
      '/api/v1/cihaz-aktivasyon/tamamla' => j({'ok': true}),
      '/api/v1/uygulama/oturum' => ResponseBody.fromString(File('test/veri/oturum.json').readAsStringSync(), 200,
          headers: {Headers.contentTypeHeader: ['application/json']}),
      // Bakım duyurusu ucu henüz yok: 404 → ekranda hiçbir şey çıkmamalı.
      '/api/v1/sistem-duyuru' => j({'message': 'Not found'}, 404),
      _ => j({}),
    };
  }

  @override
  void close({bool force = false}) {}
}

Future<UygulamaDurumu> _durum(_Sunucu s) async {
  SharedPreferences.setMockInitialValues({});
  return UygulamaDurumu.test(Api.bellekte(s), await SharedPreferences.getInstance(), Directory.systemTemp.createTempSync('bbpos').path);
}

Widget _uygulama(UygulamaDurumu d) => DurumKapsami(
      durum: d,
      child: MaterialApp(
        theme: temaKur(),
        locale: const Locale('tr', 'TR'),
        supportedLocales: const [Locale('tr', 'TR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const AktivasyonEkrani(),
      ),
    );

Future<void> _bekle(WidgetTester t, [int tur = 10]) async {
  for (var i = 0; i < tur; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final gecici = Directory.systemTemp.createTempSync('bbpos-onbellek').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => gecici);
  });

  for (final (ad, boyut) in [('tablet', const Size(1280, 800)), ('telefon', const Size(412, 900))]) {
    testWidgets('Demo anahtarım var → demo + tamamla + oturum ($ad)', (t) async {
      t.view.physicalSize = boyut;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = _Sunucu();
      final d = await _durum(s);
      // Müşteri ekranı nabız zamanlayıcısı (tekil, uygulama ömrü boyunca) gerçek bölgede kurulsun.
      await t.runAsync(() async => MusteriEkrani.ornek.yenidenGonder());
      await t.pumpWidget(_uygulama(d));
      await _bekle(t);

      // Kod 6 ayrı karoda; bakım duyurusu 404 → kart yok.
      for (final h in 'K7M3QP'.split('')) {
        expect(find.text(h), findsOneWidget);
      }
      expect(find.text('Yönetici bekleniyor'), findsOneWidget);
      expect(find.textContaining('sonra yenilenir'), findsOneWidget);
      expect(find.text('Önizleme: panelde tanımlandı say'), findsNothing);
      expect(s.istekler, contains('GET /api/v1/sistem-duyuru'));
      expect(find.byIcon(Icons.construction_rounded), findsNothing);

      final demo = find.text('Demo anahtarım var');
      await t.ensureVisible(demo);
      await t.pump();
      await t.tap(demo);
      await _bekle(t);
      expect(find.text('Demo anahtarı'), findsOneWidget);
      await t.enterText(find.byType(TextField), '  DEMO-2026 ');
      await t.tap(find.text('Bağlan'));
      await _bekle(t, 20);

      final i = s.istekler;
      final demoI = i.indexOf('POST /api/v1/cihaz-aktivasyon/demo');
      final tamI = i.indexOf('POST /api/v1/cihaz-aktivasyon/tamamla');
      final otI = i.lastIndexOf('GET /api/v1/uygulama/oturum');
      expect(demoI, greaterThanOrEqualTo(0));
      expect(tamI, greaterThan(demoI));
      expect(otI, greaterThan(tamI));
      expect(s.govdeler['/api/v1/cihaz-aktivasyon/demo'], {'kod': 'K7M3QP', 'gizli': 'g1', 'anahtar': 'DEMO-2026'});
      expect(s.govdeler['/api/v1/cihaz-aktivasyon/tamamla'], {'kod': 'K7M3QP', 'gizli': 'g1'});
      expect(d.oturum, isNotNull);
      expect(d.asama, isNot(Asama.aktivasyon));
      expect(d.tercihOku('aktivasyon'), isNull);

      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      d.maliDurum?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('Reddedilen demo anahtarı: hata satırı, tamamlama yok', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = _Sunucu(demoKabul: false);
    final d = await _durum(s);
    await t.pumpWidget(_uygulama(d));
    await _bekle(t);
    await t.tap(find.text('Demo anahtarım var'));
    await _bekle(t);
    await t.enterText(find.byType(TextField), 'YANLIS');
    await t.tap(find.text('Bağlan'));
    await _bekle(t);
    expect(s.istekler, contains('POST /api/v1/cihaz-aktivasyon/demo'));
    expect(s.istekler, isNot(contains('POST /api/v1/cihaz-aktivasyon/tamamla')));
    expect(find.text('Demo anahtarı geçersiz.'), findsOneWidget);
    // Vazgeç: boş anahtar istek göndermez.
    final once = s.istekler.where((x) => x.endsWith('/demo')).length;
    await t.tap(find.text('Demo anahtarım var'));
    await _bekle(t);
    await t.tap(find.text('Vazgeç'));
    await _bekle(t);
    expect(s.istekler.where((x) => x.endsWith('/demo')).length, once);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
