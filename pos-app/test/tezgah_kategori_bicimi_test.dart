// TEZGÂH KATEGORİ BİÇİMİ (2026-12-23): oturum yanıtı ayarlar.tezgah_kategori_bicimi
//   "sol" (varsayılan) | "ust" (masa sipariş ekranının ortak şeritleri + ızgarası) | "yok" (tek ızgara,
//   sik_sira'ya göre). Değer cihazda saklanır; kategori seçimi sepet panelini yeniden kurmaz.
//   flutter test test/tezgah_kategori_bicimi_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/core/durum.dart';
import 'package:bambumpos_pos/ekranlar/ortak.dart';
import 'package:bambumpos_pos/ekranlar/tezgah_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/urun_izgarasi.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SahteSunucu implements HttpClientAdapter {
  _SahteSunucu(this.ek);
  final Map<String, String> ek;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async =>
      ResponseBody.fromString(ek[o.uri.path] ?? '{}', 200, headers: {
        Headers.contentTypeHeader: ['application/json'],
      });

  @override
  void close({bool force = false}) {}
}

/// İki ana (biri alt kategorili) + sık satılan sırası (null'lar ada göre sonda).
String _katalog({bool sikSira = true}) {
  Map<String, dynamic> u(int id, String ad, int kat, int? sira, [int adet = 0]) => {
        'id': id, 'name': ad, 'category_id': kat, 'price_minor': 10000, 'is_available': true,
        'eklenme_adedi': adet, if (sikSira) 'sik_sira': sira,
      };
  return jsonEncode({
    'categories': [
      {'id': 1, 'name': 'Kahveler', 'parent_id': null, 'sort_order': 1},
      {'id': 2, 'name': 'Tatlılar', 'parent_id': null, 'sort_order': 2},
      {'id': 3, 'name': 'Sıcak', 'parent_id': 1, 'sort_order': 1},
      {'id': 4, 'name': 'Soğuk', 'parent_id': 1, 'sort_order': 2},
    ],
    'products': [
      // Sunucu "sık kullanılan" sırasıyla gönderir (eklenme_adedi).
      u(13, 'Sufle', 2, 1, 9),
      u(10, 'Latte', 3, 2, 5),
      u(11, 'Ice Latte', 4, null),
      u(12, 'Americano', 3, 3),
      u(14, 'Brownie', 2, null),
    ],
  });
}

Future<UygulamaDurumu> _durum(String? bicim, {Map<String, Object> onceki = const {}, bool sikSira = true}) async {
  SharedPreferences.setMockInitialValues(onceki);
  final oturum = (jsonDecode(File('test/veri/oturum.json').readAsStringSync()) as Map).cast<String, dynamic>()
    ..['isletme_turu'] = {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true}
    ..['ayarlar'] = bicim == null ? <String, dynamic>{} : {'tezgah_kategori_bicimi': bicim};
  final api = Api.bellekte(_SahteSunucu({
    '/api/v1/uygulama/oturum': jsonEncode(oturum),
    '/api/v1/orders/catalog': _katalog(sikSira: sikSira),
    '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 1}),
    '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 1, 'siparisler': []}),
    '/api/v1/tezgah/sepetler': jsonEncode({'surum': 0, 'max': 3, 'sepetler': []}),
    '/api/v1/tezgah/hesapla': jsonEncode({'kalemler': [], 'toplam_minor': 0}),
  }));
  return UygulamaDurumu.test(api, await SharedPreferences.getInstance(), Directory.systemTemp.createTempSync('bbkb').path);
}

Future<void> _ac(WidgetTester t, UygulamaDurumu d) async {
  t.view.physicalSize = const Size(1366, 768);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.runAsync(d.oturumuYenile);
  await t.pumpWidget(DurumKapsami(
    durum: d,
    child: MaterialApp(
      theme: temaKur(),
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const Scaffold(body: TezgahEkrani()),
    ),
  ));
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _kapat(WidgetTester t, UygulamaDurumu d) async {
  await t.pumpWidget(const SizedBox());
  d.ajan?.dispose();
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await t.pump(const Duration(seconds: 30));
}

/// Ekrandaki ürün adlarının yukarıdan aşağı, soldan sağa sırası.
List<String> _sira(WidgetTester t, List<String> adlar) {
  final l = [for (final a in adlar) if (find.text(a).evaluate().isNotEmpty) (a, t.getTopLeft(find.text(a).first))];
  l.sort((x, y) => (x.$2.dy - y.$2.dy).abs() > 40 ? x.$2.dy.compareTo(y.$2.dy) : x.$2.dx.compareTo(y.$2.dx));
  return [for (final x in l) x.$1];
}

const _hepsi = ['Sufle', 'Latte', 'Ice Latte', 'Americano', 'Brownie'];

void main() {
  test('biçim çözümü: bilinmeyen / eksik → sol', () {
    expect(UygulamaDurumu.tezgahBicimiCoz('ust'), 'ust');
    expect(UygulamaDurumu.tezgahBicimiCoz('yok'), 'yok');
    expect(UygulamaDurumu.tezgahBicimiCoz(null), 'sol');
    expect(UygulamaDurumu.tezgahBicimiCoz('yan'), 'sol');
    expect(UygulamaDurumu.tezgahBicimiCoz(1), 'sol');
  });

  test('oturum yanıtı okunur ve cihazda saklanır; açılışta önbellekten', () async {
    final d = await _durum('yok');
    expect(d.tezgahKategoriBicimi.value, 'sol');
    await d.oturumuYenile();
    expect(d.tezgahKategoriBicimi.value, 'yok');
    final p = await SharedPreferences.getInstance();
    expect(p.getString(UygulamaDurumu.tezgahBicimiAnahtari), 'yok');
    d.ajan?.dispose();
    // Yeni açılış: sunucu yanıtı gelmeden önbellekteki değer.
    final d2 = await _durum('ust', onceki: {UygulamaDurumu.tezgahBicimiAnahtari: 'ust'});
    expect(d2.tezgahKategoriBicimi.value, 'ust');
    // Eski sunucu (anahtar yok) → sol.
    final d3 = await _durum(null, onceki: {UygulamaDurumu.tezgahBicimiAnahtari: 'yok'});
    expect(d3.tezgahKategoriBicimi.value, 'yok');
    await d3.oturumuYenile();
    expect(d3.tezgahKategoriBicimi.value, 'sol');
    d3.ajan?.dispose();
  });

  testWidgets('sol: sol kenar kategori menüsü (varsayılan)', (t) async {
    final d = await _durum(null);
    await _ac(t, d);
    expect(find.text('Sık satılan'), findsOneWidget);
    expect(find.byType(KategoriSeritleri), findsNothing);
    expect(find.byType(UrunKarti), findsNothing);
    await _kapat(t, d);
  });

  testWidgets('ust: ortak şeritler + ızgara; alt kategori; seçim sepeti kurmaz', (t) async {
    final d = await _durum('ust');
    await _ac(t, d);
    expect(find.text('Sık satılan'), findsNothing);
    expect(find.byType(KategoriSeritleri), findsOneWidget);
    expect(find.byType(UrunKarti), findsNWidgets(5));
    // Tümü = sik_sira (null'lar ada göre sonda).
    expect(_sira(t, _hepsi), ['Sufle', 'Latte', 'Americano', 'Brownie', 'Ice Latte']);

    TezgahEkrani.sepetKurulum = 0;
    await t.tap(find.text('Kahveler'));
    await t.pump();
    expect(TezgahEkrani.sepetKurulum, 0, reason: 'kategori değişimi sepet panelini yeniden kurmamalı');
    expect(find.text('Sıcak'), findsOneWidget);
    expect(find.text('Soğuk'), findsOneWidget);
    expect(find.text('Sufle'), findsNothing);
    expect(find.byType(UrunKarti), findsNWidgets(3));

    await t.tap(find.text('Soğuk'));
    await t.pump();
    expect(find.byType(UrunKarti), findsOneWidget);
    expect(find.text('Ice Latte'), findsOneWidget);

    await t.tap(find.text('Tatlılar'));
    await t.pump();
    expect(find.text('Sıcak'), findsNothing);
    expect(_sira(t, _hepsi), ['Sufle', 'Brownie']);

    // Arama tüm menüde.
    await t.enterText(find.byType(TextField).first, 'latte');
    await t.pump();
    expect(_sira(t, _hepsi).toSet(), {'Latte', 'Ice Latte'});
    await _kapat(t, d);
  });

  testWidgets('yok: kategori sütunu yok, tüm ürünler sik_sira ile; arama', (t) async {
    final d = await _durum('yok');
    await _ac(t, d);
    expect(find.text('Sık satılan'), findsNothing);
    expect(find.text('Kahveler'), findsNothing);
    expect(find.byType(KategoriSeritleri), findsNothing);
    expect(_sira(t, _hepsi), ['Sufle', 'Latte', 'Americano', 'Brownie', 'Ice Latte']);
    await t.enterText(find.byType(TextField).first, 'brow');
    await t.pump();
    expect(_sira(t, _hepsi), ['Brownie']);
    await _kapat(t, d);
  });

  testWidgets('yok: sik_sira yoksa yerel Sık satılan, sonra ada göre', (t) async {
    final d = await _durum('yok', sikSira: false);
    await _ac(t, d);
    // eklenme_adedi > 0: Sufle, Latte (sunucu sırası); kalanlar ada göre.
    expect(_sira(t, _hepsi), ['Sufle', 'Latte', 'Americano', 'Brownie', 'Ice Latte']);
    await _kapat(t, d);
  });

  testWidgets('biçim canlı değişir (oturum yenilemesi)', (t) async {
    final d = await _durum(null);
    await _ac(t, d);
    expect(find.text('Sık satılan'), findsOneWidget);
    d.tezgahKategoriBicimi.value = 'yok';
    await t.pump();
    expect(find.text('Sık satılan'), findsNothing);
    await _kapat(t, d);
  });
}
