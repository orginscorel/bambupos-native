import 'dart:convert';
import 'dart:typed_data';

import 'package:bambumpos_personel/core/api.dart';
import 'package:bambumpos_personel/core/bildirim.dart';
import 'package:bambumpos_personel/core/durum.dart';
import 'package:bambumpos_personel/core/tema.dart';
import 'package:bambumpos_personel/ortak/dogum_gunu.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sahte sunucu: bugun yanıtı değiştirilebilir, gelen istekler kaydedilir.
class _Sunucu implements HttpClientAdapter {
  Map<String, dynamic> bugun = {'kutla': false};
  final istekler = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async {
    istekler.add('${o.method} ${o.uri.path}${o.uri.query.isEmpty ? '' : '?${o.uri.query}'}');
    final govde = o.uri.path == '/api/v1/dogum-gunu/bugun' ? bugun : {'ok': true};
    return ResponseBody.fromString(jsonEncode(govde), 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

const _ornek = {
  'kutla': true, 'ad': 'Ayşe', 'tam_ad': 'Ayşe Yılmaz', 'yas': 27, 'baslik': 'İyi ki doğdun, Ayşe!',
  'mesaj': '27 yaşın kutlu olsun. Nice beraber senelerimize.', 'imza': 'Lotus Kafe ailesi', 'ust_yazi': 'Doğum günün kutlu olsun',
};

Widget _uyg({Widget home = const Scaffold(body: SizedBox())}) => MaterialApp(
      navigatorKey: Uyg.navigator,
      theme: temaKur(Brightness.light),
      home: home,
    );

void main() {
  group('Kutlama.oku (savunmacı ayrıştırma)', () {
    test('tam nesne', () {
      final k = Kutlama.oku(_ornek)!;
      expect(k.ad, 'Ayşe');
      expect(k.yas, 27);
      expect(k.baslik, 'İyi ki doğdun, Ayşe!');
      expect(k.imza, 'Lotus Kafe ailesi');
      expect(k.ustYazi, 'Doğum günün kutlu olsun');
    });
    test('kutla yok / false / bozuk → null', () {
      expect(Kutlama.oku(null), isNull);
      expect(Kutlama.oku('x'), isNull);
      expect(Kutlama.oku(const {'kutla': false, 'goruldu': true}), isNull);
      expect(Kutlama.oku(const {'ad': 'Ayşe'}), isNull);
      expect(Kutlama.oku(const []), isNull);
    });
    test('eksik ve yanlış türde alanlar', () {
      final k = Kutlama.oku(const {'kutla': 1, 'ad': 'Ali', 'yas': '31', 'baslik': null, 'mesaj': 5, 'tarih': 'dün'})!;
      expect(k.yas, 31);
      expect(k.baslik, 'İyi ki doğdun, Ali!');
      expect(k.mesaj, '5');
      expect(k.imza, '');
      expect(k.ustYazi, 'Doğum günün kutlu olsun');
      expect(k.tarih, isNull);
      expect(Kutlama.oku(const {'kutla': 'true', 'yas': -3})!.yas, isNull);
      expect(Kutlama.oku(const {'kutla': true})!.baslik, 'İyi ki doğdun!');
      expect(Kutlama.oku(const {'kutla': true, 'tarih': '2026-12-22'})!.tarih, '2026-12-22');
    });
  });

  test('bildirim tanıma: url ya da data.tur', () {
    expect(dogumGunuBildirimi(const {'url': '/dogum-gunu'}), isTrue);
    expect(dogumGunuBildirimi(const {'data': {'tur': 'dogum_gunu'}}), isTrue);
    expect(dogumGunuBildirimi(const {'data': {'url': 'https://personel.bambumpos.com/dogum-gunu'}}), isTrue);
    expect(dogumGunuBildirimi(const {'url': '/vardiyam'}), isFalse);
    expect(bildirimUrl(const {'data': {'tur': 'dogum_gunu'}}), '/dogum-gunu');
    expect(bildirimUrl(const {'data': {'url': '/gorevlerim'}}), '/gorevlerim');
  });

  testWidgets('kart: metinler, Teşekkürler kapatır', (t) async {
    await t.pumpWidget(_uyg());
    final ctx = t.element(find.byType(Scaffold));
    kutlamaGoster(ctx, Kutlama.oku(_ornek)!);
    await t.pump(const Duration(milliseconds: 800));
    expect(find.text('İyi ki doğdun, Ayşe!'), findsOneWidget);
    expect(find.text('27'), findsOneWidget);
    expect(find.text('yaşın kutlu olsun'), findsOneWidget);
    expect(find.text('DOĞUM GÜNÜN KUTLU OLSUN'), findsOneWidget);
    expect(find.text('Lotus Kafe ailesi'), findsOneWidget);
    await t.tap(find.text('Teşekkürler'));
    await t.pumpAndSettle();
    expect(find.text('İyi ki doğdun, Ayşe!'), findsNothing);
  });

  testWidgets('kart 12 sn sonra kendiliğinden kapanır; az hareket kipinde konfeti yok', (t) async {
    await t.pumpWidget(MaterialApp(
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: w!),
      home: const Scaffold(body: SizedBox()),
    ));
    final ctx = t.element(find.byType(Scaffold));
    kutlamaGoster(ctx, Kutlama.oku(_ornek)!);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Teşekkürler'), findsOneWidget);
    expect(find.byKey(const ValueKey('konfeti')), findsNothing);
    await t.pump(const Duration(seconds: 12));
    await t.pumpAndSettle();
    expect(find.text('Teşekkürler'), findsNothing);
  });

  group('DogumGunu akışı', () {
    late _Sunucu s;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      Uyg.tercih = await SharedPreferences.getInstance();
      s = _Sunucu();
      Uyg.api = Api.bellekte(s, tabanUrl: 'https://personel.bambumpos.com');
    });

    testWidgets('kutla:true → kart + goruldu; aynı gün ikinci kez açılmaz; bildirim saklı nesneyle açar', (t) async {
      s.bugun = {..._ornek, 'tarih': '2026-12-22'};
      await t.pumpWidget(_uyg());
      await t.runAsync(DogumGunu.denetle);
      await t.pump(const Duration(milliseconds: 800));
      expect(find.text('İyi ki doğdun, Ayşe!'), findsOneWidget);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(s.istekler, contains('GET /api/v1/dogum-gunu/bugun?kanal=personel'));
      expect(s.istekler.where((e) => e.startsWith('POST /api/v1/dogum-gunu/goruldu')), hasLength(1));
      await t.tap(find.text('Teşekkürler'));
      await t.pumpAndSettle();

      // Aynı gün: sunucuya bile sorulmaz.
      final once = s.istekler.length;
      await t.runAsync(DogumGunu.denetle);
      await t.pump(const Duration(milliseconds: 800));
      expect(find.text('İyi ki doğdun, Ayşe!'), findsNothing);
      expect(s.istekler.length, once);

      // 12:00 bildirimine dokunuldu; sunucu artık kutla:false → saklı (bugünkü) nesne açılır.
      s.bugun = {'kutla': false, 'goruldu': true};
      await t.runAsync(DogumGunu.bildirimdenAc);
      await t.pump(const Duration(milliseconds: 800));
      // Saklanan tarih sunucu tarihi; test günü farklıysa açılmaz — bugünü saklayıp yeniden dene.
      if (find.text('İyi ki doğdun, Ayşe!').evaluate().isEmpty) {
        final d = DateTime.now().toUtc().add(const Duration(hours: 3));
        final bugun = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        await Uyg.tercih.setString('dogum_gunu_nesne', jsonEncode({..._ornek, 'tarih': bugun}));
        await t.runAsync(DogumGunu.bildirimdenAc);
        await t.pump(const Duration(milliseconds: 800));
      }
      expect(find.text('İyi ki doğdun, Ayşe!'), findsOneWidget);
      await t.tap(find.text('Teşekkürler'));
      await t.pumpAndSettle();
    });

    testWidgets('kutla:false → hiçbir şey açılmaz, goruldu gönderilmez', (t) async {
      await t.pumpWidget(_uyg());
      await t.runAsync(DogumGunu.denetle);
      await t.pump(const Duration(milliseconds: 800));
      expect(find.text('Teşekkürler'), findsNothing);
      expect(s.istekler.any((e) => e.contains('goruldu')), isFalse);
    });
  });
}
