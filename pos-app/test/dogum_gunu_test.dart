import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/core/durum.dart';
import 'package:bambumpos_pos/core/modeller.dart';
import 'package:bambumpos_pos/ekranlar/dogum_gunu.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _ornek = {
  'kutla': true,
  'ad': 'Ayşe',
  'tam_ad': 'Ayşe Yılmaz',
  'yas': 27,
  'baslik': 'İyi ki doğdun, Ayşe!',
  'mesaj': '27 yaşın kutlu olsun. Nice beraber senelerimize.',
  'imza': 'Lotus Kafe ailesi',
  'ust_yazi': 'Doğum günün kutlu olsun',
};

class _Sunucu implements HttpClientAdapter {
  _Sunucu(this.pinYaniti);
  final Map<String, dynamic> pinYaniti;

  static const _oturum = {
    'cihaz': {'id': 58, 'ad': 'KASA', 'istasyon': 'kasa', 'para': true, 'kilitli': false},
    'isletme': {'id': 15, 'ad': 'Test', 'kod': 'ABC123'},
    'operator': {'id': 7, 'name': 'Ayşe Yılmaz'},
    'yetkiler': <String>[],
  };

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async {
    final yol = o.uri.path;
    final govde = yol.endsWith('/terminal/operator/pin')
        ? {'ok': true, 'oturum': _oturum, ...pinYaniti}
        : yol.endsWith('/uygulama/oturum')
            ? _oturum
            : <String, dynamic>{};
    return ResponseBody.fromString(jsonEncode(govde), 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

Future<UygulamaDurumu> _durum(Map<String, dynamic> pinYaniti) async {
  SharedPreferences.setMockInitialValues({});
  return UygulamaDurumu.test(Api.bellekte(_Sunucu(pinYaniti)), await SharedPreferences.getInstance(),
      Directory.systemTemp.createTempSync('bbpos_dogum').path);
}

Widget _sahne(DogumGunu k, VoidCallback kapat, {bool konfeti = true}) => MaterialApp(
      theme: temaKur(),
      home: Scaffold(
        body: Stack(children: [
          const Center(child: Text('arka')),
          Positioned.fill(child: DogumGunuKutlamasi(kutlama: k, kapat: kapat, konfetiCiz: konfeti)),
        ]),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DogumGunu.coz (savunmalı okuma)', () {
    test('tam nesne', () {
      final k = DogumGunu.coz(_ornek)!;
      expect(k.baslik, 'İyi ki doğdun, Ayşe!');
      expect(k.yas, 27);
      expect(k.imza, 'Lotus Kafe ailesi');
      expect(k.ustYazi, 'Doğum günün kutlu olsun');
    });

    test('kutla yok / false / "true" yazı / Map değil → kutlama yok', () {
      expect(DogumGunu.coz(null), isNull);
      expect(DogumGunu.coz('x'), isNull);
      expect(DogumGunu.coz({'kutla': false}), isNull);
      expect(DogumGunu.coz({..._ornek, 'kutla': 'true'}), isNull);
      expect(DogumGunu.coz({..._ornek}..remove('kutla')), isNull);
    });

    test('başlık ve ad yoksa kutlama yok; başlık yoksa addan kurulur', () {
      expect(DogumGunu.coz({'kutla': true}), isNull);
      expect(DogumGunu.coz({'kutla': true, 'baslik': '  '}), isNull);
      expect(DogumGunu.coz({'kutla': true, 'ad': 'Ali'})!.baslik, 'İyi ki doğdun, Ali!');
    });

    test('eksik/yanlış tipli alanlar çökertmez', () {
      final k = DogumGunu.coz({'kutla': true, 'baslik': 'Mutlu yıllar', 'yas': 'otuz', 'mesaj': null, 'imza': 5, 'ust_yazi': ''})!;
      expect(k.yas, isNull);
      expect(k.mesaj, '');
      expect(k.imza, '5');
      expect(k.ustYazi, 'Doğum günün kutlu olsun');
      expect(DogumGunu.coz({'kutla': true, 'baslik': 'x', 'yas': '31'})!.yas, 31);
      expect(DogumGunu.coz({'kutla': true, 'baslik': 'x', 'yas': -3})!.yas, isNull);
    });
  });

  group('PIN girişi', () {
    test('yanıtta dogum_gunu kutla:true → kutlama gösterilir; kilitlenince kalkar', () async {
      final d = await _durum({'dogum_gunu': _ornek});
      await d.pinIleGir('1234');
      expect(d.asama, Asama.calisma);
      expect(d.dogumGunu.value?.baslik, 'İyi ki doğdun, Ayşe!');
      await d.kilitle();
      expect(d.dogumGunu.value, isNull);
    });

    test('oturum paketinin içindeki dogum_gunu da okunur', () async {
      final d = await _durum({
        'oturum': {..._Sunucu._oturum, 'dogum_gunu': _ornek},
      });
      await d.pinIleGir('1234');
      expect(d.dogumGunu.value?.yas, 27);
    });

    test('kutla:false ya da alan yok → kutlama yok', () async {
      final d1 = await _durum({'dogum_gunu': {'kutla': false}});
      await d1.pinIleGir('1234');
      expect(d1.dogumGunu.value, isNull);
      final d2 = await _durum({});
      await d2.pinIleGir('1234');
      expect(d2.dogumGunu.value, isNull);
    });
  });

  group('Kutlama penceresi', () {
    final k = DogumGunu.coz(_ornek)!;

    testWidgets('kart metinleri, konfeti 5 sn, Teşekkürler kapatır', (t) async {
      var kapandi = 0;
      await t.pumpWidget(_sahne(k, () => kapandi++));
      await t.pump(const Duration(milliseconds: 700));
      expect(find.text('DOĞUM GÜNÜN KUTLU OLSUN'), findsOneWidget);
      expect(find.text('İyi ki doğdun, Ayşe!'), findsOneWidget);
      expect(find.text('27'), findsOneWidget);
      expect(find.text('yaşın kutlu olsun'), findsOneWidget);
      expect(find.text('Lotus Kafe ailesi'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is KonfetiBoyaci), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is KonfetiBoyaci), findsNothing);
      // Arkadaki ekrana dokunma geçmez.
      await t.tap(find.text('arka'), warnIfMissed: false);
      expect(kapandi, 0);
      await t.tap(find.byKey(const ValueKey('dogum-gunu-tamam')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(kapandi, 1);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('12 sn sonra kendiliğinden kapanır', (t) async {
      var kapandi = 0;
      await t.pumpWidget(_sahne(k, () => kapandi++));
      await t.pump(const Duration(seconds: 11));
      expect(kapandi, 0);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(kapandi, 1);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('animasyonları azalt: konfeti yok, kart doğrudan', (t) async {
      await t.pumpWidget(MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: _sahne(k, () {}),
      ));
      await t.pump();
      expect(find.text('İyi ki doğdun, Ayşe!'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is KonfetiBoyaci), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('yaş/imza yoksa hap ve imza çizilmez', (t) async {
      await t.pumpWidget(_sahne(DogumGunu.coz({'kutla': true, 'baslik': 'Mutlu yıllar'})!, () {}, konfeti: false));
      await t.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const ValueKey('dogum-gunu-yas')), findsNothing);
      expect(find.text('Mutlu yıllar'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('kök katman: durum.dogumGunu dolunca açılır, Teşekkürler boşaltır', (t) async {
      final d = await t.runAsync(() => _durum({}));
      await t.pumpWidget(MaterialApp(theme: temaKur(), home: Stack(children: [const SizedBox.expand(), DogumGunuKatmani(durum: d!)])));
      expect(find.byType(DogumGunuKutlamasi), findsNothing);
      d.dogumGunu.value = k;
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      expect(find.byType(DogumGunuKutlamasi), findsOneWidget);
      await t.tap(find.text('Teşekkürler'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(d.dogumGunu.value, isNull);
      expect(find.byType(DogumGunuKutlamasi), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  });
}
