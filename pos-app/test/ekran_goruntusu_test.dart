// Ekran görüntüsü üretici (CI'da çalışmaz): demo işletmesinden alınmış
// gerçek yanıtlarla ekranları çizip PNG yazar.
//   GORUNTU_DIZINI=/yol flutter test test/ekran_goruntusu_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bambumpos_pos/ekranlar/ekran_klavyesi.dart' show EkranKlavyesi;
import 'package:bambumpos_pos/app/tema.dart';
import 'package:bambumpos_pos/core/api.dart';
import 'package:bambumpos_pos/core/durum.dart';
import 'package:bambumpos_pos/core/musteri_ekrani.dart';
import 'package:bambumpos_pos/core/pin_temasi.dart';
import 'package:bambumpos_pos/ekranlar/musteri_ekrani_gorunumu.dart';
import 'package:bambumpos_pos/core/modeller.dart';
import 'package:bambumpos_pos/ekranlar/tezgah_secim.dart';
import 'package:bambumpos_pos/ekranlar/cerceve.dart' show BildirimZili, UstCubuk;
import 'package:bambumpos_pos/ekranlar/adisyon_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/mali_bekleme.dart';
import 'package:bambumpos_pos/ekranlar/aktivasyon_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/gecmis_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/guncelleme.dart';
import 'package:bambumpos_pos/ekranlar/dogum_gunu.dart';
import 'package:bambumpos_pos/ekranlar/giderler_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/hizli_satis_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/kabuk.dart';
import 'package:bambumpos_pos/ekranlar/online_siparis.dart';
import 'package:bambumpos_pos/ekranlar/ozel_gun_katmani.dart' show OzelGunSerit;
import 'package:bambumpos_pos/ekranlar/kasa_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/kds_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/masa_panosu.dart';
import 'package:bambumpos_pos/ekranlar/ortak.dart';
import 'package:bambumpos_pos/ekranlar/pin_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/muhasebe_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/raporlar_ekrani.dart';
import 'package:bambumpos_pos/app/hareket.dart';
import 'package:bambumpos_pos/ekranlar/tezgah_ekrani.dart';
import 'package:bambumpos_pos/ekranlar/urun_gorseli.dart' show UrunGorseli;
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hs_gorsel_yardim.dart';
import 'ozel_gun_veri.dart';

import 'yazi_tipleri.dart';

final _dizin = Platform.environment['GORUNTU_DIZINI'];

String _veri(String ad) => File('test/veri/$ad.json').readAsStringSync();

class _SahteSunucu implements HttpClientAdapter {
  _SahteSunucu(this.oturum, [this.ek = const {}]);
  final String oturum;

  /// Ekrana özel yanıtlar (yol → gövde); varsa önce bunlar kullanılır.
  final Map<String, String> ek;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? _, Future<void>? _) async {
    final yol = o.uri.path;
    // Giriş ekranı görüntüleri: örnek işletme logosu (yuvarlak logo).
    if (yol == '/storage/test/ornek_logo.png') {
      return ResponseBody.fromBytes(File('test/veri/ornek_logo.png').readAsBytesSync(), 200, headers: {
        Headers.contentTypeHeader: ['image/png'],
      });
    }
    final govde = ek[yol] ?? switch (yol) {
      '/api/v1/uygulama/oturum' => oturum,
      '/api/v1/orders/board' => _veri('pano'),
      '/api/v1/orders/catalog' => _veri('katalog'),
      '/api/v1/cihaz-aktivasyon/baslat' => '{"kod":"K7M3QP","gizli":"x","bitis":"${DateTime.now().add(const Duration(minutes: 29, seconds: 41)).toUtc().toIso8601String()}"}',
      '/api/v1/cihaz-aktivasyon/durum' => '{"durum":"bekliyor"}',
      '/api/v1/notifications' => jsonEncode({
          'unread_count': 2,
          'items': [
            {'id': 5, 'type': 'service_call', 'title': 'Masa 12 garson çağırıyor', 'body': 'Bahçe · 2 dk önce çağrı', 'read': false, 'created_at': DateTime.now().subtract(const Duration(minutes: 2)).toIso8601String()},
            {'id': 4, 'type': 'item_ready', 'title': 'Masa 4 siparişi hazır', 'body': '2 × Türk kahvesi, 1 × Sufle — bar ekranından teslim alınabilir. Lütfen sıcak servis edin.', 'read': false, 'created_at': DateTime.now().subtract(const Duration(minutes: 9)).toIso8601String()},
            {'id': 3, 'type': 'awaiting_payment', 'title': 'Masa 7 hesap istiyor', 'body': null, 'read': true, 'created_at': DateTime.now().subtract(const Duration(hours: 2)).toIso8601String()},
            {'id': 2, 'type': 'delivery_sla_breach', 'title': 'Paket sipariş gecikti', 'body': 'Yemeksepeti #48213 — hazırlık süresi 25 dk aşıldı', 'read': true, 'created_at': DateTime.now().subtract(const Duration(days: 1)).toIso8601String()},
            {'id': 1, 'type': 'order_needs_approval', 'title': 'Onay bekleyen sipariş', 'body': 'QR menüden gelen sipariş onayınızı bekliyor', 'read': true, 'created_at': DateTime.now().subtract(const Duration(days: 3)).toIso8601String()},
          ],
        }),
      _ when yol.startsWith('/api/v1/orders/') => _veri('adisyon'),
      // Raporlar: gerçek uç şekilleriyle (ReportRegistry → {report, data}).
      _ when yol.startsWith('/api/v1/reports/') => () {
          final r = (jsonDecode(_veri('raporlar')) as Map)[yol.substring('/api/v1/reports/'.length)];
          return r == null ? '{"data":{}}' : jsonEncode(r);
        }(),
      _ => '{}',
    };
    return ResponseBody.fromString(govde, 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _fontlar() async {
  await yaziTipleriniYukle();
  // Material simgeleri Flutter SDK'nın kendi kopyasından.
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent.path; // .../artifacts/engine/<platform>/flutter_tester
  final kok = Platform.environment['FLUTTER_FONTLARI'] ?? '$artifacts/material_fonts';
  final ikon = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(File('$kok/MaterialIcons-Regular.otf').readAsBytesSync())));
  await ikon.load();
}

Future<UygulamaDurumu> _durum({Map<String, dynamic>? oturumDegis, Map<String, String> ek = const {}}) async {
  SharedPreferences.setMockInitialValues({});
  final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>()..addAll(oturumDegis ?? {});
  final api = Api.bellekte(_SahteSunucu(jsonEncode(ham), ek));
  final d = UygulamaDurumu.test(api, await SharedPreferences.getInstance(), Directory.systemTemp.createTempSync('bbpos').path);
  return d;
}

Widget _uygulama(UygulamaDurumu d, Widget ekran) => DurumKapsami(
      durum: d,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: temaKur(),
        locale: const Locale('tr', 'TR'),
        supportedLocales: const [Locale('tr', 'TR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, c) => RepaintBoundary(key: _sinir, child: c),
        home: ekran,
      ),
    );

final _sinir = GlobalKey();

Future<void> _yaz(WidgetTester t, String ad) async {
  await t.runAsync(() async {
    final b = _sinir.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_dizin/$ad.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _boyut(WidgetTester t, Size s) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> _bekle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Kasa örnek adisyonu: 4× çay, 2× tost, tek kahve, ödenmiş su, ikram.
Map<String, String> _kasaVerisi({bool posCihazlari = false, bool indirimli = false, bool cokKalem = false, bool ethernetPos = false, bool notlu = false, int serbest = 0}) {
  final o = ((jsonDecode(_veri('adisyon')) as Map)['order'] as Map).cast<String, dynamic>();
  final kalemler = (o['items'] as List).cast<Map>().map((e) => e.cast<String, dynamic>()).toList();
  Map<String, dynamic> kalem(int id, String ad, int adet, int birim, {bool odendi = false, List<Map<String, dynamic>> dokum = const []}) => {
        ...kalemler.firstWhere((k) => k['id'] == 815),
        'id': id,
        'name': ad,
        'qty': adet,
        'pending_qty': 0,
        'unit_price_minor': birim,
        'options_price_minor': 0,
        'line_total_minor': adet * birim,
        'is_settled': odendi,
        'note': null,
        'options': const [],
        'variant_name': null,
        'dokum': dokum,
      };
  final simdi = DateTime.now().toUtc();
  o['items'] = [
    kalem(901, 'Çay', 4, 2500, dokum: [
      {'saat': simdi.subtract(const Duration(minutes: 40)).toIso8601String(), 'kisi': 'Muhammet Ali Yeni', 'adet': 2, 'devir': false},
      {'saat': simdi.subtract(const Duration(minutes: 12)).toIso8601String(), 'kisi': 'Ayşe Yıldız', 'adet': 2, 'devir': false},
    ]),
    kalem(902, 'Kaşarlı Tost', 2, 9000),
    kalemler.firstWhere((k) => k['id'] == 815),
    kalemler.firstWhere((k) => k['id'] == 814),
    kalem(903, 'Su', 1, 2000, odendi: true),
    if (cokKalem) ...[
      kalem(904, 'Mercimek Çorbası', 2, 8500),
      kalem(905, 'Izgara Köfte', 1, 32000),
      kalem(906, 'Ayran', 3, 3500),
      kalem(907, 'Künefe', 1, 16000),
      kalem(908, 'Türk Kahvesi', 2, 6000),
      kalem(909, 'Limonata', 1, 7000),
    ],
  ];
  o
    ..['items_total_minor'] = 41000
    ..['total_minor'] = 41000
    ..['paid_minor'] = 2000
    ..['remaining_minor'] = 39000
    ..['serbest_odeme_minor'] = serbest
    ..['payment_state'] = 'partial'
    ..['items_count'] = 5
    ..['vat_total_minor'] = 3727
    ..['created_at'] = DateTime.now().subtract(const Duration(minutes: 47)).toUtc().toIso8601String();
  if (notlu) {
    // 1.2.23 kalem notu: Çay 4'ün 2'si gönderilmedi; Tost tamamen gönderilmedi
    // ve notlu; Kahve gönderildi, notlu (salt okunur).
    final ks = (o['items'] as List).cast<Map<String, dynamic>>();
    ks[0]
      ..['pending_qty'] = 2
      ..['status'] = 'placed';
    ks[1]
      ..['pending_qty'] = 2
      ..['status'] = 'placed'
      ..['note'] = 'Az pişmiş, domatessiz';
    ks[2] = {...ks[2], 'note': 'Laktosuz süt'};
    o['is_open'] = true;
  }
  if (indirimli) {
    o
      ..['discount_minor'] = 4100
      ..['discount_reason'] = 'Öğrenci'
      ..['discount_percent'] = 10;
  }
  final ozet = Map<String, dynamic>.from(o)..remove('items')..remove('events');
  final diger = Map<String, dynamic>.from(ozet)
    ..['id'] = 301
    ..['table_name'] = 'Salon 4'
    ..['paid_minor'] = 0
    ..['remaining_minor'] = 18500
    ..['total_minor'] = 18500;
  return {
    '/api/v1/payments/pending-orders': jsonEncode({'orders': [ozet, diger]}),
    '/api/v1/orders/300': jsonEncode({'order': o}),
    '/api/v1/orders/300/payments': jsonEncode({
      'order': ozet,
      'payments': [
        {'id': 71, 'kind': 'payment', 'status': 'succeeded', 'status_label': 'Başarılı', 'status_variant': 'success', 'method': 'cash', 'method_label': 'Nakit', 'method_icon': 'cart', 'amount_minor': 2000, 'tip_minor': 0, 'refunded_total_minor': 0, 'provider': 'cash', 'cashier': 'Ayşe Yıldız', 'created_at': DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String()},
      ],
    }),
    '/api/v1/payments/terminal-status': jsonEncode({
      'simulated': true,
      'online': false,
      'provider_label': 'Simülasyon',
      if (ethernetPos)
        'manuel_cihazlar': [
          {'id': 11, 'ad': null, 'marka': 'inPos', 'model': 'M530', 'banka': 'Garanti BBVA', 'baglanti': 'ethernet', 'ip': '192.0.2.7', 'port': 59000, 'zaman_asimi_ms': 10000, 'seri_no': 'SD0024139263'},
        ]
      else if (posCihazlari)
        'manuel_cihazlar': [
          {'id': 7, 'ad': 'Garanti POS', 'banka': 'Garanti BBVA', 'terminal_no': '10293847'},
          {'id': 9, 'ad': 'Ziraat POS', 'banka': 'Ziraat Bankası', 'terminal_no': '5521'},
        ],
    }),
    // Borçlar sekmesi (1.2.34 görünüm denetimi).
    '/api/v1/receivables': jsonEncode({
      'receivables': [
        {'id': 41, 'name': 'Mehmet Kaya', 'phone': '05321234567', 'balance_minor': 1245000, 'open_debt_orders_count': 3, 'last_payment_at': DateTime.now().subtract(const Duration(days: 2)).toIso8601String()},
        {'id': 42, 'name': 'İbrahim Öz', 'phone': null, 'balance_minor': 1050000, 'open_debt_orders_count': 1, 'last_payment_at': null},
        {'id': 43, 'name': 'Ayşe Demir', 'phone': '05559876543', 'balance_minor': 32000, 'open_debt_orders_count': 0, 'last_payment_at': DateTime.now().subtract(const Duration(hours: 5)).toIso8601String()},
        {'id': 44, 'name': 'Serkan Yılmaz', 'phone': '05301112233', 'balance_minor': 185000, 'open_debt_orders_count': 2, 'last_payment_at': null},
      ],
    }),
    '/api/v1/discount-presets': jsonEncode({
      'presets': [
        {'id': 1, 'name': 'Öğrenci', 'value_label': '%10', 'note': 'Öğrenci kartı ile'},
        {'id': 2, 'name': 'Personel', 'value_label': '%20'},
        {'id': 3, 'name': 'Şehit/Gazi yakını', 'value_label': '%15'},
        {'id': 4, 'name': 'Esnaf indirimi', 'value_label': '25,00 ₺'},
      ],
    }),
  };
}

/// 1.2.180 giriş ekranı görüntüleri: logo + tanımlı servisler (yazıcı, mutfak,
/// online 2 bekleyen) + bakım duyurusu; PIN (+kritik) ve tanımlama kodu ekranı.
void _girisV2(String ad, Size boyut, {bool kritik = false}) {
    for (final (tur, seviye) in [('duyurulu', 'bakim'), if (kritik) ('kritik', 'kritik')]) {
      testWidgets('pin $tur $ad', (t) async {
        await _boyut(t, boyut);
        final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
        final serit = Map<String, dynamic>.from(ham['serit'] as Map);
        serit['cihaz'] = [
          {'ad': 'Yazıcı', 'ikon': 'yazici', 'panelIkon': 'printer', 'iyi': true, 'balon': '2 yazıcı çalışıyor'},
          ...(serit['cihaz'] as List),
        ];
        final d = await _durum(oturumDegis: {
          'isletme': {...(ham['isletme'] as Map), 'ad': 'Örnek Kafe', 'logo': '/storage/test/ornek_logo.png'},
          'sube': {'id': 4, 'ad': 'Merkez şube'},
          'cihaz': {...(ham['cihaz'] as Map), 'ad': 'Kasa 1'},
          'serit': serit,
          'eklentiler': {...(ham['eklentiler'] as Map), 'online_siparis': true},
        }, ek: {
          '/api/v1/auth/qr-giris': jsonEncode({'adres': 'https://bambumpos.com/g/qr/7f3a9c2e41b8d05e6a1f', 'omur': 120}),
          '/api/v1/sistem-duyuru': jsonEncode({
            'sunucu_zamani': DateTime.now().toIso8601String(),
            'duyurular': [
              {
                'id': 7,
                'seviye': seviye,
                'baslik': seviye == 'kritik' ? 'Ödeme altyapısında kesinti' : 'Planlı bakım · bu gece 02:00–02:30',
                'mesaj': seviye == 'kritik'
                    ? 'Kartlı ödemeler geçici olarak alınamıyor. Nakit ödeme alabilirsiniz; ekibimiz çalışıyor.'
                    : 'Kısa süreli kesinti olabilir. Satışlarınız cihazda kaydedilir, bağlantı gelince eşitlenir.',
                'baslangic': seviye == 'kritik' ? null : DateTime.now().add(const Duration(hours: 5, minutes: 10)).toIso8601String(),
                'bitis': DateTime.now().add(const Duration(hours: 6)).toIso8601String(),
              },
            ],
          }),
        });
        await t.runAsync(d.oturumuYenile);
        d.online.veri = {
          'ozellik': {'online': true},
          'siparisler': [
            {'id': 1, 'durum': 'yeni'},
            {'id': 2, 'durum': 'yeni'},
          ],
        };
        await t.pumpWidget(_uygulama(d, const PinEkrani()));
        await _bekle(t);
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await _bekle(t);
        expect(find.text(seviye == 'kritik' ? 'Şimdi' : '5 saat sonra'), findsOneWidget);
        for (final h in ['1', '2', '3']) {
          await t.tap(find.text(h).last);
        }
        await _bekle(t);
        await _yaz(t, '2-pin-$tur-$ad');
        await t.pumpWidget(const SizedBox());
      }, skip: _dizin == null);
    }

    testWidgets('aktivasyon duyurulu $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum(ek: {
        '/api/v1/sistem-duyuru': jsonEncode({
          'sunucu_zamani': DateTime.now().toIso8601String(),
          'duyurular': [
            {
              'id': 7,
              'seviye': 'bakim',
              'baslik': 'Planlı bakım · bu gece 02:00–02:30',
              'mesaj': 'Kısa süreli kesinti olabilir. Satışlarınız cihazda kaydedilir, bağlantı gelince eşitlenir.',
              'baslangic': DateTime.now().add(const Duration(hours: 5, minutes: 10)).toIso8601String(),
              'bitis': DateTime.now().add(const Duration(hours: 6)).toIso8601String(),
            },
          ],
        }),
      });
      await t.pumpWidget(_uygulama(d, const AktivasyonEkrani()));
      await _bekle(t);
      await _yaz(t, '1-aktivasyon-duyurulu-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
}

/// 1.2.181: giriş ekranında gerçek bildirimler (GET /api/v1/pos/giris-bildirimleri) +
/// sunucunun giriş servis listesi (girisServis: fiş, ETİKET, mutfak). [bildirimli] false → boş liste.
void _giris181(String ad, Size boyut, {required bool bildirimli, bool tumu = false}) {
  testWidgets('giris181 ${bildirimli ? 'bildirimli' : 'bos'} $ad', (t) async {
    await _boyut(t, boyut);
    final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
    final serit = Map<String, dynamic>.from(ham['serit'] as Map);
    serit['girisServis'] = [
      {'k': 'internet', 'ad': 'İnternet', 'ikon': 'wifi', 'durum': 'iyi'},
      {'k': 'sunucu', 'ad': 'Sunucu', 'ikon': 'cloud', 'durum': 'iyi'},
      {'k': 'yazici', 'ad': 'Fiş', 'ikon': 'printer', 'durum': 'iyi', 'balon': '2 yazıcı çalışıyor'},
      {'k': 'etiket', 'ad': 'Etiket', 'ikon': 'label', 'durum': 'uyari', 'balon': '1 / 1 etiket yazıcısı yanıt vermiyor'},
      {'k': 'mutfak', 'ad': 'Mutfak', 'ikon': 'chef', 'durum': 'iyi', 'balon': '2 mutfak / hazırlık istasyonu tanımlı'},
    ];
    final simdi = DateTime.now();
    String hm(Duration f) {
      final z = simdi.subtract(f);
      return '${z.hour.toString().padLeft(2, '0')}:${z.minute.toString().padLeft(2, '0')}';
    }

    final d = await _durum(oturumDegis: {
      'isletme': {...(ham['isletme'] as Map), 'ad': 'Örnek Kafe', 'logo': '/storage/test/ornek_logo.png'},
      'sube': {'id': 4, 'ad': 'Merkez şube'},
      'cihaz': {...(ham['cihaz'] as Map), 'ad': 'Kasa 1'},
      'serit': serit,
      'eklentiler': {...(ham['eklentiler'] as Map), 'online_siparis': true},
    }, ek: {
      '/api/v1/auth/qr-giris': jsonEncode({'adres': 'https://bambumpos.com/g/qr/7f3a9c2e41b8d05e6a1f', 'omur': 120}),
      '/api/v1/pos/giris-bildirimleri': jsonEncode({
        'toplam': bildirimli ? 5 : 0,
        'bildirimler': bildirimli
            ? [
                {'tur': 'bilgi', 'ikon': 'bike', 'baslik': 'Getir siparişi', 'alt': '#A12 · Paket · kapıda kart', 'saat': hm(const Duration(minutes: 1))},
                {'tur': 'uyari', 'ikon': 'bell', 'baslik': 'Garson çağrısı', 'alt': 'Bahçe 2', 'saat': hm(const Duration(minutes: 3))},
                {'tur': 'bilgi', 'ikon': 'qr', 'baslik': 'QR menüden sipariş', 'alt': 'Masa 7 · 3 ürün · onay bekliyor', 'saat': hm(const Duration(minutes: 6))},
                {'tur': 'uyari', 'ikon': 'bell', 'baslik': 'Hesap istendi', 'alt': 'Salon 4', 'saat': hm(const Duration(minutes: 9))},
                {'tur': 'uyari', 'ikon': 'box', 'baslik': 'Stok azaldı', 'alt': '4 stok kartı kritik seviyede', 'saat': ''},
              ]
            : [],
        'sunucu_zamani': simdi.toIso8601String(),
        'yoklama_sn': 45,
      }),
    });
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const PinEkrani()));
    await _bekle(t);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await _bekle(t);
    expect(find.text('Etiket'), findsOneWidget);
    expect(find.text('BİLDİRİMLER'), bildirimli ? findsOneWidget : findsNothing);
    if (bildirimli) {
      expect(find.text('Getir siparişi'), findsOneWidget);
      expect(find.text('Hesap istendi'), findsNothing); // ilk 3 satır
      expect(find.text('Tüm bildirimleri göster'), findsOneWidget);
    }
    await _yaz(t, '2-pin-${bildirimli ? 'bildirimli' : 'bos'}-$ad');
    if (tumu) {
      await t.tap(find.text('Tüm bildirimleri göster'));
      await _bekle(t);
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Hesap istendi'), findsOneWidget);
      expect(find.text('Stok azaldı'), findsOneWidget);
      await _yaz(t, '2-pin-bildirimli-tumu-$ad');
    }
    await t.pumpWidget(const SizedBox());
  }, skip: _dizin == null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // KOYU=1 → koyu tema görüntüleri.
  koyuTema.value = Platform.environment['KOYU'] == '1';
  if (_dizin != null) {
    setUpAll(_fontlar);
    // Ürün görselleri gerçek adreslerinden insin (yalnız görüntü üretiminde).
    setUpAll(() => HttpOverrides.global = null);
  }
  // Görsel önbelleği (cached_network_image) geçici klasör ister.
  setUp(() {
    final gecici = Directory.systemTemp.createTempSync('bbpos-onbellek').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => gecici);
  });

  const tablet = Size(1280, 800);
  const telefon = Size(412, 900);

  const dikey = Size(800, 1280);
  // Bildirim paneli (zil → açılır panel)
  for (final (ad, boyut) in [('tablet', tablet), ('telefon', telefon)]) {
    testWidgets('bildirim paneli $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum();
      await t.runAsync(d.bildirim.yenile);
      await t.pumpWidget(_uygulama(d, Scaffold(appBar: AppBar(actions: const [BildirimZili(), SizedBox(width: 12)]), body: const SizedBox())));
      await _bekle(t);
      await t.tap(find.byType(BildirimZili));
      await _bekle(t);
      await t.pump(const Duration(seconds: 2));
      await _bekle(t);
      await _yaz(t, '9-bildirim-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }
  // Raporlar: referans düzeni (Özet + açık iş günü); Rapor ▾ listesinden Ciro.
  for (final (ad, boyut, koyu) in [
    ('tablet', tablet, false),
    ('telefon', telefon, false),
    ('tablet-koyu', tablet, true),
    ('telefon-koyu', telefon, true),
    ('telefon-tam', const Size(412, 1900), false),
  ]) {
    testWidgets('raporlar $ad', (t) async {
      await _boyut(t, boyut);
      koyuTema.value = koyu;
      addTearDown(() => koyuTema.value = false);
      final d = await _durum();
      await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: RaporlarEkrani()))));
      await _bekle(t);
      await t.pump(const Duration(seconds: 1));
      await _yaz(t, '10-raporlar-$ad');
      if (koyu) {
        await t.pumpWidget(const SizedBox());
        return;
      }
      await t.tap(find.byIcon(Icons.calendar_today_outlined).first);
      await _bekle(t);
      await _yaz(t, '10-raporlar-tarih-$ad');
      await t.tap(find.text('Kapat'));
      await _bekle(t);
      await t.tap(find.text('Özet').first);
      await _bekle(t);
      await _yaz(t, '10-raporlar-liste-$ad');
      await t.tap(find.text('Ciro').last);
      await _bekle(t);
      await t.pump(const Duration(seconds: 1));
      await _yaz(t, '10-raporlar-ciro-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

  // SEÇİM PENCERESİ v5 (2026-12-17): zengin soğuk ürün — Boy + Bardak tipi solda, isim + özellikler sağda.
  testWidgets('tezgah secim v5 zengin', (t) async {
    await _boyut(t, const Size(1366, 768));
    final d = await _durum();
    Map<String, dynamic> sec(int id, String ad, [int f = 0]) => {'id': id, 'name': ad, 'price_minor': f, 'is_default': false};
    final urun = Urun({
      'id': 501, 'name': 'Mocha Frappe', 'price_minor': 18000,
      'variants': [
        {'id': 1, 'name': 'Küçük', 'price_minor': 17000},
        {'id': 2, 'name': 'Orta', 'price_minor': 19000, 'is_default': true},
        {'id': 3, 'name': 'Büyük', 'price_minor': 21000},
      ],
      'option_groups': [
        {'id': 10, 'name': 'Servis · soğuk', 'is_required': true, 'selection_type': 'single', 'options': [sec(101, 'Bardakta'), sec(102, 'Pipetli bardakta'), sec(103, 'Plastik bardakta')]},
        {'id': 11, 'name': 'Süt seçimi', 'is_required': false, 'selection_type': 'single', 'options': [sec(111, 'Yulaf sütü', 2500), sec(112, 'Badem sütü', 2500), sec(113, 'Laktozsuz', 1500), sec(114, 'Hindistan cevizi', 2500)]},
        {'id': 12, 'name': 'Şurup', 'is_required': false, 'selection_type': 'multiple', 'max_select': 2, 'options': [sec(121, 'Karamel', 1500), sec(122, 'Vanilya', 1500), sec(123, 'Fındık', 1500)]},
        {'id': 13, 'name': 'Ekstra shot', 'is_required': false, 'selection_type': 'single', 'options': [sec(131, 'Tek shot', 2000), sec(132, 'Çift shot', 3500)]},
        {'id': 14, 'name': 'Sos / krema', 'is_required': false, 'selection_type': 'multiple', 'options': [sec(141, 'Krema', 1000), sec(142, 'Çikolata sos', 1000)]},
        {'id': 15, 'name': 'Buz', 'is_required': true, 'selection_type': 'single', 'options': [{...sec(151, 'Normal buz'), 'is_default': true}, sec(153, 'Ekstra buz'), sec(154, 'Buzsuz')]},
        {'id': 16, 'name': 'Tatlandırıcı', 'is_required': false, 'selection_type': 'multiple', 'max_select': 2, 'options': [sec(161, 'Beyaz şeker'), sec(162, 'Esmer şeker'), sec(163, 'Bal', 1000), sec(164, 'Stevia')]},
      ],
    });
    await t.pumpWidget(_uygulama(d, Scaffold(body: Builder(builder: (c) => Center(child: TextButton(onPressed: () => tezgahSecimiAc(c, urun), child: const Text('Aç')))))));
    await t.tap(find.text('Aç'));
    await _bekle(t);
    await _yaz(t, '14-secim-v5-soguk');
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('tz-isim')), matching: find.byType(TextField)), 'Mehmet');
    await t.tap(find.byKey(const ValueKey('tz-sec-102')));
    await t.tap(find.byKey(const ValueKey('tz-sec-111')));
    await t.tap(find.byKey(const ValueKey('tz-sec-121')));
    await t.tap(find.byTooltip('Artır'));
    await _bekle(t);
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('tz-not')), matching: find.byType(TextField)), 'Fındık alerjisi var');
    await _bekle(t);
    await _yaz(t, '14-secim-v5-soguk-dolu');
    await t.tap(find.byTooltip('Artır'));
    await _bekle(t);
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('tz-isim-2')), matching: find.byType(TextField)), 'Ayşe');
    await _bekle(t);
    await t.tap(find.byTooltip('Artır'));
    await _bekle(t);
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('tz-isim-3')), matching: find.byType(TextField)), 'Can');
    await _bekle(t);
    await _yaz(t, '14-secim-v5-uc-bardak');
    // Ekran klavyesi (gerçek panel): pencere boyu korunur, odaktaki alan + Sepete ekle görünür (1.2.183).
    await t.tap(find.descendant(of: find.byKey(const ValueKey('tz-isim-3')), matching: find.byType(EditableText)));
    await _bekle(t);
    await _yaz(t, '14-secim-v5-klavye');
    EkranKlavyesi.kapat();
    await _bekle(t);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('tz-not')), matching: find.byType(EditableText)));
    await _bekle(t);
    await _yaz(t, '14-secim-v5-klavye-not');
    EkranKlavyesi.kapat();
    await _bekle(t);
    await t.pumpWidget(const SizedBox());
  }, skip: _dizin == null);

  // 2026-12-19: tek boy + Bardak tipi (Cofil Iced Americano) — web seçenek penceresi v6 karşılığı.
  testWidgets('tezgah secim v6 tek boy', (t) async {
    await _boyut(t, const Size(1366, 768));
    final d = await _durum();
    Map<String, dynamic> sec(int id, String ad, [int f = 0]) => {'id': id, 'name': ad, 'price_minor': f, 'is_default': false};
    final urun = Urun({
      'id': 502, 'name': 'Iced Americano', 'price_minor': 15000, 'variants': [],
      'option_groups': [
        {'id': 10, 'name': 'Servis · sıcak', 'is_required': true, 'selection_type': 'single', 'options': [sec(101, 'Fincanda'), sec(102, 'Karton bardakta')]},
        {'id': 15, 'name': 'Buz', 'is_required': true, 'selection_type': 'single', 'options': [{...sec(151, 'Normal buz'), 'is_default': true}, sec(153, 'Ekstra buz'), sec(154, 'Buzsuz')]},
        {'id': 13, 'name': 'Ekstra shot', 'is_required': false, 'selection_type': 'single', 'options': [sec(131, '+1 shot espresso', 3000), sec(132, '+2 shot espresso', 5500)]},
        {'id': 12, 'name': 'Şurup', 'is_required': false, 'selection_type': 'multiple', 'max_select': 3, 'options': [sec(121, 'Vanilya', 2000), sec(122, 'Karamel', 2000), sec(123, 'Fındık', 2000), sec(124, 'Beyaz çikolata', 2000)]},
        {'id': 16, 'name': 'Tatlandırıcı', 'is_required': false, 'selection_type': 'multiple', 'max_select': 2, 'options': [sec(161, 'Beyaz şeker'), sec(162, 'Esmer şeker'), sec(163, 'Bal', 1000), sec(164, 'Tatlandırıcı')]},
      ],
    });
    await t.pumpWidget(_uygulama(d, Scaffold(body: Builder(builder: (c) => Center(child: TextButton(onPressed: () => tezgahSecimiAc(c, urun), child: const Text('Aç')))))));
    await t.tap(find.text('Aç'));
    await _bekle(t);
    await _yaz(t, '14-secim-v6-tek-boy');
    await t.pumpWidget(const SizedBox());
  }, skip: _dizin == null);

  // 2026-12-19: Servis kartı v9 (web 0.38.2): ikonla tanınan servis grubu (burada/paket/kurye),
  // alt yazısız büyük karolar; eksikte kırmızı yok, ana düğmeye basınca nabız; Not yalnız alan.
  for (final (ad, boyut) in [('1366', const Size(1366, 768)), ('820', const Size(820, 1180)), ('390', const Size(390, 844))]) {
    testWidgets('tezgah secim v9 servis $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum();
      Map<String, dynamic> sec(int id, String ad, [int f = 0, String? ikon]) => {'id': id, 'name': ad, 'price_minor': f, 'is_default': false, 'ikon': ?ikon};
      Future<void> ac(Urun urun) async {
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(_uygulama(d, Scaffold(body: Builder(builder: (c) => Center(child: TextButton(onPressed: () => tezgahSecimiAc(c, urun), child: const Text('Aç')))))));
        await t.tap(find.text('Aç'));
        await _bekle(t);
      }
      Future<void> dokun(String k) async {
        final f = find.byKey(ValueKey(k));
        if (f.evaluate().isEmpty) return;
        await t.ensureVisible(f);
        await t.tap(f, warnIfMissed: false);
        await _bekle(t);
      }

      await ac(Urun({
        'id': 701, 'name': 'Iced Latte', 'price_minor': 19000, 'variants': [],
        'option_groups': [
          {'id': 30, 'name': 'Servis · soğuk', 'is_required': true, 'selection_type': 'single', 'options': [sec(301, 'Bardak', 0, 'burada'), sec(302, 'Take Away', 0, 'paket'), sec(303, 'Paket', 0, 'kurye')]},
          {'id': 31, 'name': 'Süt seçimi', 'is_required': true, 'selection_type': 'single', 'options': [{...sec(311, 'Tam yağlı süt'), 'is_default': true}, sec(312, 'Yarım yağlı süt'), sec(313, 'Laktozsuz süt', 1500), sec(314, 'Yulaf sütü', 2500)]},
          {'id': 32, 'name': 'Buz', 'is_required': true, 'selection_type': 'single', 'options': [{...sec(321, 'Normal buz'), 'is_default': true}, sec(322, 'Ekstra buz'), sec(323, 'Buzsuz')]},
          {'id': 33, 'name': 'Ekstra shot', 'is_required': false, 'selection_type': 'single', 'options': [sec(331, '+1 shot espresso', 3000), sec(332, '+2 shot espresso', 5500)]},
          {'id': 34, 'name': 'Şurup', 'is_required': false, 'selection_type': 'multiple', 'max_select': 3, 'options': [sec(341, 'Vanilya', 2000), sec(342, 'Karamel', 2000), sec(343, 'Fındık', 2000)]},
        ],
      }));
      await _yaz(t, '16-servis-v9-iced-latte-$ad');
      // Eksikken ana düğme: kırmızı yok, servis kartı nabız atar.
      await t.tap(find.byKey(const ValueKey('tz-secim-ekle')), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 220));
      await _yaz(t, '16-servis-v9-iced-latte-nabiz-$ad');
      await _bekle(t);
      await _bekle(t);
      await dokun('tz-sec-303');
      await _yaz(t, '16-servis-v9-iced-latte-paket-$ad');

      await ac(Urun({
        'id': 702, 'name': 'Caffè Latte', 'price_minor': 18500, 'variants': [],
        'option_groups': [
          {'id': 40, 'name': 'Servis · sıcak', 'is_required': true, 'selection_type': 'single', 'options': [sec(401, 'Fincan', 0, 'burada'), sec(402, 'Take Away', 0, 'paket'), sec(403, 'Paket', 0, 'kurye')]},
          {'id': 41, 'name': 'Süt seçimi', 'is_required': true, 'selection_type': 'single', 'options': [{...sec(411, 'Tam yağlı süt'), 'is_default': true}, sec(412, 'Yulaf sütü', 2500), sec(413, 'Badem sütü', 2500)]},
          {'id': 42, 'name': 'Sıcaklık', 'is_required': true, 'selection_type': 'single', 'options': [{...sec(421, 'Normal'), 'is_default': true}, sec(422, 'Ekstra sıcak'), sec(423, 'Ilık')]},
          {'id': 43, 'name': 'Şurup', 'is_required': false, 'selection_type': 'multiple', 'max_select': 3, 'options': [sec(431, 'Vanilya', 2000), sec(432, 'Karamel', 2000)]},
        ],
      }));
      await _yaz(t, '16-servis-v9-caffe-latte-$ad');
      await dokun('tz-sec-402');
      await _yaz(t, '16-servis-v9-caffe-latte-takeaway-$ad');

      // İki seçenekli (Burada / Take Away) ve ikonsuz eski grup (Bardak tipi aynen kalır).
      await ac(Urun({
        'id': 703, 'name': 'Türk Kahvesi', 'price_minor': 9000, 'variants': [],
        'option_groups': [
          {'id': 50, 'name': 'Servis · sıcak', 'is_required': true, 'selection_type': 'single', 'options': [sec(501, 'Burada', 0, 'burada'), sec(502, 'Take Away', 0, 'paket')]},
          {'id': 51, 'name': 'Şeker', 'is_required': true, 'selection_type': 'single', 'options': [sec(511, 'Sade'), sec(512, 'Az şekerli'), sec(513, 'Orta'), sec(514, 'Şekerli')]},
        ],
      }));
      await _yaz(t, '16-servis-v9-iki-$ad');
      await ac(Urun({
        'id': 704, 'name': 'Americano', 'price_minor': 14000, 'variants': [],
        'option_groups': [
          {'id': 60, 'name': 'Servis · sıcak', 'is_required': true, 'selection_type': 'single', 'options': [sec(601, 'Burada'), sec(602, 'Take Away')]},
        ],
      }));
      await _yaz(t, '16-servis-v9-ikonsuz-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

  // K/O/B'siz ürün (tatlı): Boy "Standart" sol sütunda (2026-12-17).
  testWidgets('tezgah secim v5 tatli', (t) async {
    await _boyut(t, const Size(1366, 768));
    final d = await _durum();
    Map<String, dynamic> sec(int id, String ad, [int f = 0]) => {'id': id, 'name': ad, 'price_minor': f, 'is_default': false};
    final urun = Urun({
      'id': 601, 'name': 'New York Cheesecake', 'price_minor': 24000, 'variants': [],
      'option_groups': [
        {'id': 20, 'name': 'Yanında', 'is_required': false, 'selection_type': 'multiple', 'max_select': 2, 'options': [sec(201, 'Top vanilyalı dondurma', 4500), sec(202, 'Krem şanti', 2000)]},
      ],
    });
    await t.pumpWidget(_uygulama(d, Scaffold(body: Builder(builder: (c) => Center(child: TextButton(onPressed: () => tezgahSecimiAc(c, urun), child: const Text('Aç')))))));
    await t.tap(find.text('Aç'));
    await _bekle(t);
    expect(find.text('Standart'), findsOneWidget);
    await _yaz(t, '14-secim-v5-tatli');
    await t.pumpWidget(const SizedBox());
  }, skip: _dizin == null);

  // TEZGÂH İPTALLERİ (2026-12-16): self kafede Rapor ▾ › Siparişler › Tezgâh iptalleri (web TezgahIptalTab).
  for (final (ad, boyut) in [('tablet', tablet), ('telefon', telefon)]) {
    testWidgets('raporlar tezgah-iptal $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum(oturumDegis: {
        'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
      }, ek: {
        '/api/v1/reports/ops-tezgah-iptal': jsonEncode({
          'summary': {'items': 4, 'qty': 5, 'value_minor': 61000, 'carts': 1, 'staff': 2},
          'by_reason': [
            {'label': 'Müşteri vazgeçti', 'count': 2, 'qty': 3, 'value_minor': 39000, 'share': 64},
            {'label': 'Yanlış ürün', 'count': 2, 'qty': 2, 'value_minor': 22000, 'share': 36},
          ],
          'by_product': [
            {'label': 'Latte', 'count': 2, 'qty': 3, 'value_minor': 40500, 'share': 66},
            {'label': 'Americano', 'count': 2, 'qty': 2, 'value_minor': 20500, 'share': 34},
          ],
          'by_staff': [
            {'label': 'Ayşe K.', 'count': 3, 'qty': 4, 'value_minor': 48000, 'share': 79},
            {'label': 'Mert D.', 'count': 1, 'qty': 1, 'value_minor': 13000, 'share': 21},
          ],
          'rows': [
            {'at': '2026-12-16 09:12:00', 'name': 'Latte', 'detail': 'Büyük · Yulaf sütü', 'customer': 'Elif', 'qty': 2, 'amount_minor': 27000, 'by': 'Ayşe K.', 'reason': 'Müşteri vazgeçti', 'kind': 'Ürün'},
            {'at': '2026-12-16 10:40:00', 'name': 'Americano', 'detail': '', 'customer': '', 'qty': 1, 'amount_minor': 9500, 'by': 'Mert D.', 'reason': 'Yanlış ürün', 'kind': 'Ürün'},
            {'at': '2026-12-16 11:05:00', 'name': 'Latte', 'detail': 'Orta', 'customer': '', 'qty': 1, 'amount_minor': 13500, 'by': 'Ayşe K.', 'reason': 'Müşteri vazgeçti', 'kind': 'Sepetin tamamı'},
            {'at': '2026-12-16 12:30:00', 'name': 'Americano', 'detail': 'Büyük', 'customer': 'Can', 'qty': 1, 'amount_minor': 11000, 'by': 'Ayşe K.', 'reason': 'Yanlış ürün', 'kind': 'Ürün'},
          ],
          'truncated': false,
        }),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: RaporlarEkrani()))));
      await _bekle(t);
      await t.pump(const Duration(seconds: 1));
      await _yaz(t, '10-raporlar-tezgah-ozet-$ad');
      await t.tap(find.text('Özet').first);
      await _bekle(t);
      await _yaz(t, '10-raporlar-tezgah-liste-$ad');
      await t.tap(find.text('Tezgâh iptalleri').last);
      await _bekle(t);
      await t.pump(const Duration(seconds: 1));
      await _yaz(t, '10-raporlar-tezgah-iptal-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

  // MUHASEBELEŞTİRME (2026-12-09): Tümü › Muhasebeleştirme sayfası (yalnız nakit fişsiz satışlar).
  for (final (ad, boyut, koyu) in [
    ('tablet', tablet, false),
    ('telefon', telefon, false),
    ('tablet-koyu', tablet, true),
  ]) {
    testWidgets('muhasebe $ad', (t) async {
      await _boyut(t, boyut);
      koyuTema.value = koyu;
      addTearDown(() => koyuTema.value = false);
      final simdi = DateTime.now();
      String once(int dk) => simdi.subtract(Duration(minutes: dk)).toIso8601String();
      final d = await _durum(ek: {
        '/api/v1/fiscal/fissiz': jsonEncode({
          'adisyonlar': [
            {'order_id': 15412, 'baslik': 'Masa 7 #15412', 'kapanis': once(14), 'tutar_minor': 64500, 'basilabilir': true, 'neden': null},
            {'order_id': 15398, 'baslik': 'Semih Bey #15398', 'kapanis': once(52), 'tutar_minor': 23000, 'basilabilir': true, 'neden': null},
            {'order_id': 15377, 'baslik': 'Bahçe 3 #15377', 'kapanis': once(95), 'tutar_minor': 41250, 'basilabilir': false, 'neden': 'Servis ücreti / yuvarlama farkı var: cihaz bu tutarı otomatik kabul etmez.'},
          ],
          'kesilenler': [
            {'order_id': 15360, 'baslik': 'Masa 2 #15360', 'tutar_minor': 18000, 'fis': 'Z14-F31', 'yol': 'otomatik', 'zaman': once(120)},
            {'order_id': 15342, 'baslik': 'Paket #15342', 'tutar_minor': 52500, 'fis': 'Z14-F27', 'yol': 'elle', 'zaman': once(180)},
          ],
          'ozet': {'bekleyen_adet': 3, 'bekleyen_tutar_minor': 128750, 'kesilen_adet': 2, 'kesilen_tutar_minor': 70500},
          'is_gunu_basi': simdi.subtract(const Duration(hours: 9)).toIso8601String(),
        }),
        '/api/v1/fiscal/durum': jsonEncode({'aktif': true, 'hazir': true, 'bugun': {'fis': 42, 'tutar_minor': 1873500}}),
      });
      await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: MuhasebeEkrani()))));
      await _bekle(t);
      await _yaz(t, '12-muhasebe-$ad');
      if (!koyu) {
        await t.tap(find.text('Elle kestim').last);
        await _bekle(t);
        await _yaz(t, '12-muhasebe-elle-$ad');
      }
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

  // GİDER v2 (2026-12-11): kalem (Maaş/SGK/Kira…), geçmiş tarih, KDV.
  for (final (ad, boyut) in [('tablet', tablet), ('telefon', telefon)]) {
    testWidgets('gider-v2 $ad', (t) async {
      await _boyut(t, boyut);
      final kat = [
        for (final (i, a, tr) in [(1, 'Personel maaşı', 'personel'), (2, 'SGK primi', 'vergi'), (3, 'Kira', 'kira'), (4, 'Elektrik', 'fatura'), (5, 'Su', 'fatura'),
          (6, 'İnternet / telefon', 'fatura'), (7, 'Temizlik / sarf', 'alisveris'), (8, 'Hammadde / market alışverişi', 'alisveris'), (9, 'Tedarikçi ödemesi', 'borc_odeme'), (10, 'Diğer', 'diger')])
          {'id': i, 'ad': a, 'tur': tr, 'kar_zarar': 'gider', 'personel': tr == 'personel'},
      ];
      final d = await _durum(ek: {
        '/api/v1/giderler': jsonEncode({
          'gelir': {'toplam_minor': 1873500, 'nakit_minor': 900000, 'kart_minor': 973500, 'eft_minor': 0, 'diger_minor': 0, 'kasa_pos_minor': 1873500},
          'gider_toplam_minor': 32000, 'gider_adet': 1, 'kalan_minor': 1841500,
          'turler': [{'label': 'Elektrik', 'amount_minor': 32000, 'count': 1}],
          'satirlar': [{'id': 1, 'kaynak': 'gider', 'tur': 'fatura', 'tur_label': 'Elektrik', 'aciklama': 'Kasım elektrik', 'tutar_minor': 32000, 'odeme_sekli': 'transfer', 'odeme_label': 'Havale/EFT', 'olusturan': 'Semih', 'tarih_at': DateTime.now().toIso8601String(), 'iptal_edilebilir': true}],
          'range': {'from': '2026-12-11', 'to': '2026-12-11', 'acik_gun': '2026-12-11'},
          'turler_secenek': [{'value': 'diger', 'label': 'Diğer', 'personel': false, 'oneriler': []}],
          'kategoriler': kat,
          'odeme_sekilleri': [{'value': 'cash', 'label': 'Nakit (kasadan)'}, {'value': 'credit_card', 'label': 'Kart'}, {'value': 'transfer', 'label': 'Havale/EFT'}, {'value': 'other', 'label': 'Diğer'}],
          'yazabilir': true,
        }),
      });
      await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: GiderlerEkrani()))));
      await _bekle(t);
      await t.tap(find.textContaining('Gider ekle').first);
      await _bekle(t);
      await t.tap(find.text('Kira').last);
      await _bekle(t);
      await t.tap(find.text('%20').last);
      await _bekle(t);
      await _yaz(t, '13-gider-v2-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

  // Üst çubuk tarih/saat (2026-12-08): bildirimlerin solunda, dar ekranda taşmaz.
  for (final (ad, boyut) in [('genis', const Size(1366, 300)), ('telefon', const Size(390, 300)), ('dar', const Size(360, 300))]) {
    testWidgets('ust-saat $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum();
      await t.pumpWidget(_uygulama(d, const Scaffold(appBar: UstCubuk(baslik: 'Çamlık Restoran Bahçe Şubesi Uzun Ad', altSatir: 'Kasa', zil: true), body: SizedBox())));
      await _bekle(t);
      await _yaz(t, '12-ust-saat-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

  // Mali karar (2026-12-09): cihazın sonucu alınamadı → "Fiş çıktı / Fiş çıkmadı".
  for (final (ad, boyut, tahmin) in [('tablet', tablet, true), ('telefon', telefon, true), ('telefon-fissiz', telefon, false)]) {
    testWidgets('mali karar $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum(ek: {
        '/api/v1/payments/77/query': jsonEncode({
          'payment': {'id': 77, 'status': 'pending', 'method_label': 'Kredi kartı'},
          'mali': {'asama': 'cihazda', 'talimat': 'Satış sonu cihaza ulaşılamadı. Fiş basılmış olabilir.', 'fis': null, 'tutar_minor': 33000,
                   'cihaz_bagli': true, 'karar_gerekli': true, 'fis_tahmini': tahmin ? 'Z627-F18' : null},
        }),
      });
      await t.pumpWidget(_uygulama(d, Scaffold(body: Builder(builder: (c) => Center(
          child: FilledButton(onPressed: () => maliBeklemeAc(c, odemeIdleri: const [77], tutarMinor: 33000, yontem: 'Kredi kartı'), child: const Text('aç')))))));
      await t.tap(find.text('aç'));
      for (var i = 0; i < 12; i++) { await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100))); await t.pump(const Duration(milliseconds: 100)); }
      expect(find.text('Cihazın sonucu alınamadı'), findsOneWidget);
      await _yaz(t, '13-mali-karar-$ad');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }, skip: _dizin == null);
  }

  // ÖDEME PENCERESİ v2 (2026-12-24): mali bekleme penceresi durumları, 1366×768 + 1024×600, açık + koyu.
  // Taşma olursa test düşer; pencere kaydırmasız sığmalı (düğmeler hep görünür).
  //   GORUNTU_DIZINI=… flutter test test/ekran_goruntusu_test.dart --plain-name "mali-v2"
  {
    Map<String, dynamic> mali([Map<String, dynamic> ek = const {}]) => {
          'asama': 'cihazda', 'talimat': 'Kartı POS cihazına okutun', 'fis': null, 'tutar_minor': 18500,
          'cihaz_bagli': true, 'karar_gerekli': false, 'fis_tahmini': null, ...ek,
        };
    final bekleyen = jsonEncode({'payment': {'id': 77, 'status': 'pending', 'method_label': 'Kredi kartı'}, 'mali': mali()});
    final durumlar = <(String, String, String)>[
      ('bekliyor', bekleyen, 'Kartı POS cihazına okutun'),
      ('iptal-onay', bekleyen, 'İşlemi iptal et:'),
      ('karar-fisno', jsonEncode({'payment': {'id': 77, 'status': 'pending', 'method_label': 'Kredi kartı'},
          'mali': mali({'asama': 'dogrulaniyor', 'talimat': null, 'karar_gerekli': true})}), 'Cihazın sonucu alınamadı'),
      ('gecikti', bekleyen, 'Mali cihaz yanıtı gecikti'),
      ('basarili', jsonEncode({'payment': {'id': 77, 'status': 'succeeded', 'method_label': 'Kredi kartı'},
          'mali': mali({'asama': 'tamam', 'talimat': null, 'fis': 'Fiş 18'})}), 'Ödeme başarılı'),
      ('red', jsonEncode({'payment': {'id': 77, 'status': 'failed', 'method_label': 'Kredi kartı'},
          'provider_result': {'message': 'Mali cihaz işlemi reddetti; ödeme alınmadı.'}, 'mali': mali({'talimat': null})}), 'Ödeme alınamadı'),
    ];
    for (final (boyutAd, boyut) in [('1366x768', const Size(1366, 768)), ('1024x600', const Size(1024, 600))]) {
      for (final koyu in [false, true]) {
        for (final (durum, yanit, beklenen) in durumlar) {
          testWidgets('mali-v2 $durum $boyutAd ${koyu ? 'koyu' : 'acik'}', (t) async {
            await _boyut(t, boyut);
            koyuTema.value = koyu;
            addTearDown(() => koyuTema.value = false);
            final d = await _durum(ek: {'/api/v1/payments/77/query': yanit});
            await t.pumpWidget(_uygulama(d, Scaffold(backgroundColor: Renk.zemin, body: Builder(builder: (c) => Center(
                child: FilledButton(onPressed: () => maliBeklemeAc(c, odemeIdleri: const [77], tutarMinor: 18500, yontem: 'Kredi kartı'), child: const Text('aç')))))));
            await t.tap(find.text('aç'));
            Future<void> adim() async {
              await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
              await t.pump(const Duration(milliseconds: 100));
            }
            if (durum == 'gecikti') {
              // Süre gerçek saatle ölçülür (DateTime.now) → 20 sn gerçekten beklenir.
              for (var i = 0; i < 240 && find.text(beklenen).evaluate().isEmpty; i++) { await adim(); }
            } else {
              for (var i = 0; i < 40 && find.textContaining(beklenen).evaluate().isEmpty; i++) { await adim(); }
            }
            if (durum == 'bekliyor' || durum == 'iptal-onay') { for (var i = 0; i < 8; i++) { await adim(); } }
            if (durum == 'iptal-onay') {
              await t.tap(find.text('İşlemi iptal et'));
              await t.pump(const Duration(milliseconds: 50));
            }
            if (durum == 'karar-fisno') {
              await t.enterText(find.byType(TextField), '18');
              await t.pump(const Duration(milliseconds: 50));
            }
            expect(find.textContaining(beklenen), findsWidgets);
            await _yaz(t, '15-mali-v2-$durum-$boyutAd-${koyu ? 'koyu' : 'acik'}');
            await t.pumpWidget(const SizedBox());
            await t.pump(const Duration(seconds: 5));
          }, skip: _dizin == null);
        }
      }
    }
  }

  // Önceki adisyonlar (2026-12-08): ödeme yöntemi + GMP3 mali fiş / elle fiş rozeti, taşma yok.
  for (final (ad, boyut) in [('genis', const Size(1366, 800)), ('tablet', tablet), ('telefon', telefon)]) {
    testWidgets('gecmis $ad', (t) async {
      await _boyut(t, boyut);
      Map<String, dynamic> sat(int id, String masa, int tutar, List<String> y, List<String> g, bool elle) => {
            'id': id, 'no': id, 'masa': masa, 'tur': 'masa', 'kisi': null,
            'urunler': ['2x Türk Kahvesi', '1x Serpme Kahvaltı (2 Kişilik)', '1x Ayran'], 'urun_fazla': 2, 'urun_adedi': 6,
            'tutar_minor': tutar, 'tahsil_minor': tutar, 'kapanma': '2026-12-08T13:05:00+03:00',
            'odeme': {'yontemler': [for (final x in y) {'ad': x, 'tutar_minor': tutar ~/ y.length}], 'gmp3': g, 'elle_fis': elle},
          };
      final d = await _durum(ek: {
        '/api/v1/orders/gecmis': jsonEncode({
          'satirlar': [
            sat(15252, 'Masa 31', 34000, ['Nakit'], ['Z1027-F73'], false),
            sat(15251, 'Bahçe Masa 12 Uzun Ad', 128450, ['Nakit', 'Kredi kartı'], ['Z1027-F71', 'Z1027-F72'], false),
            sat(15250, 'Paket', 61200, ['Kredi kartı'], [], true),
            sat(15249, 'Masa 4', 9000, ['Nakit'], [], false),
          ],
          'sayfalama': {'sayfa': 1, 'son_sayfa': 1},
        }),
      });
      await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: GecmisEkrani()))));
      await _bekle(t);
      expect(find.textContaining('GMP3 · F73'), findsWidgets);
      expect(find.textContaining('Elle fiş'), findsWidgets);
      await _yaz(t, '11-gecmis-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

  // Kasa: indirim uygulanmış adisyon (düğmede tutar + kaldırılabilir satır).
  for (final (ad, boyut) in [('tablet', tablet), ('telefon', telefon)]) {
    testWidgets('kasa indirimli $ad', (t) async {
      await _boyut(t, boyut);
      final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
      final d = await _durum(oturumDegis: {
        'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'orders.discount', 'orders.update', 'orders.comp', 'orders.view'],
      }, ek: _kasaVerisi(indirimli: true));
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: KasaEkrani()))));
      await _bekle(t);
      await t.tap(find.text('Bahçe 2').first);
      await _bekle(t);
      await _yaz(t, 'kasa-$ad-7-indirimli');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // Kasa "Diğer" (2026-12-09): mali cihaz kurulu işletmede yöntemlerin sonunda; basınca Nakit/Kart penceresi.
  for (final (ad, boyut) in [('tablet', tablet), ('telefon', telefon)]) {
    testWidgets('kasa diger $ad', (t) async {
      await _boyut(t, boyut);
      final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
      final ekl = {...((ham['eklentiler'] as Map?) ?? const {}).cast<String, dynamic>(), 'muhasebelestirme': true};
      final d = await _durum(oturumDegis: {
        'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'orders.view'],
        'eklentiler': ekl,
      }, ek: _kasaVerisi(indirimli: false));
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: KasaEkrani()))));
      await _bekle(t);
      await t.tap(find.text('Bahçe 2').first);
      await _bekle(t);
      await t.ensureVisible(find.text('Diğer').last);
      await _bekle(t);
      await t.tap(find.text('Diğer').last);
      await _bekle(t);
      await _yaz(t, 'kasa-$ad-8-diger-pencere');
      await t.tap(find.byKey(const ValueKey('diger-cash')));
      await _bekle(t);
      await _yaz(t, 'kasa-$ad-9-diger-nakit');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // Kasa: tahsilat ekranı, 4× çay açılıp 2'si seçili, indirim penceresi
  // (Hazır sekmesi; manuel iskonto eklentisi açık / kapalı).
  for (final (ad, boyut, koyu) in [
    ('tablet', tablet, false),
    ('telefon', telefon, false),
    ('tablet-koyu', tablet, true),
    ('telefon-koyu', telefon, true),
  ]) {
    for (final manuel in [true, false]) {
      testWidgets('kasa $ad manuel=$manuel', (t) async {
        await _boyut(t, boyut);
        koyuTema.value = koyu;
        addTearDown(() => koyuTema.value = false);
        final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
        final d = await _durum(oturumDegis: {
          'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'payments.refund', 'orders.discount', 'orders.update', 'orders.comp', 'orders.view'],
          'eklentiler': {...(ham['eklentiler'] as Map), 'manuel_iskonto': manuel},
        }, ek: _kasaVerisi(posCihazlari: manuel));
        await t.runAsync(d.oturumuYenile);
        await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: KasaEkrani()))));
        await _bekle(t);
        final on = 'kasa-$ad${manuel ? '' : '-manuelsiz'}';
        if (manuel) await _yaz(t, '$on-0-liste');
        await t.tap(find.text('Bahçe 2').first);
        await _bekle(t);
        if (manuel) await _yaz(t, '$on-1-tahsilat');
        // 4× çay: dokununca açılır, iki adet seçilir.
        final cay = find.text('Çay');
        if (cay.evaluate().isNotEmpty) {
          await t.ensureVisible(cay.first);
          await t.tap(cay.first);
          await _bekle(t);
          final birim = find.byKey(const ValueKey('kasa-birim-901-0'));
          if (birim.evaluate().isNotEmpty) {
            await t.tap(birim);
            await t.pump();
            await t.tap(find.byKey(const ValueKey('kasa-birim-901-1')));
            await _bekle(t);
          }
          if (manuel) await _yaz(t, '$on-2-cay-iki');
        }
        // Ürün ekle penceresi (görselli liste).
        final ekle = find.byKey(const ValueKey('kasa-urun-ekle'));
        if (manuel && ekle.evaluate().isNotEmpty) {
          await t.ensureVisible(ekle);
          await _bekle(t);
          await t.tap(ekle);
          for (var i = 0; i < 30 && find.byKey(const ValueKey('urun-ara')).evaluate().isEmpty; i++) {
            await _bekle(t);
          }
          await t.tap(find.text('Tümü').last);
          for (var i = 0; i < 6; i++) {
            await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
            await t.pump(const Duration(milliseconds: 200));
          }
          await _yaz(t, '$on-5-urun-ekle');
          await t.tap(find.byTooltip('Kapat').last);
          await _bekle(t);
        }
        // Kart: manuel POS cihazı (konsoldan) ya da eski simülasyon kutusu.
        final kart = find.text('Kredi kartı');
        if (!koyu && kart.evaluate().isNotEmpty) {
          await t.ensureVisible(kart.last);
          await _bekle(t);
          await t.tap(kart.last, warnIfMissed: false);
          await _bekle(t);
          final kutu = find.byKey(const ValueKey('kasa-manuel-pos'));
          final hedefKutu = kutu.evaluate().isNotEmpty ? kutu : find.textContaining('Kart POS:');
          if (hedefKutu.evaluate().isNotEmpty) {
            await t.ensureVisible(hedefKutu.first);
            await _bekle(t);
          }
          await _yaz(t, '$on-6-kart');
        }
        // İndirim penceresi.
        final iskonto = find.byKey(const ValueKey('kasa-iskonto'));
        final eski = find.text('İndirim / İskonto uygula');
        final hedef = iskonto.evaluate().isNotEmpty ? iskonto : eski;
        if (hedef.evaluate().isNotEmpty) {
          await t.ensureVisible(hedef.first);
          await _bekle(t);
          await t.tap(hedef.first);
          await _bekle(t);
          await t.pump(const Duration(seconds: 1));
          await _yaz(t, '$on-3-indirim');
          final man = find.byKey(const ValueKey('indirim-sekme-1'));
          if (manuel && man.evaluate().isNotEmpty) {
            await t.tap(man.first);
            await _bekle(t);
            await _yaz(t, '$on-4-manuel');
          }
        }
        await t.pumpWidget(const SizedBox());
        d.ajan?.dispose();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await t.pump(const Duration(seconds: 30));
      }, skip: _dizin == null);
    }
  }
  // Kasa masaüstü (1.2.20): Windows kasa bilgisayarı; pencere ölçüsü görev
  // çubuğu ve başlık çubuğu düşülmüş. Üst / alt şerit yerine aynı yükseklikte boşluk.
  // 1.2.22: GERÇEK kabukta (üst çubuk + alt şerit dahil) masaüstü pencere
  // ölçüleri (Windows görev çubuğu / başlık düşülmüş; macOS Retina mantıksal).
  for (final (ad, boyut) in [
    ('1093x614', const Size(1093, 614)), // 1366×768 ekran, Windows %125 ölçek
    ('1280x680', const Size(1280, 680)),
    ('1366x728', const Size(1366, 728)),
    ('1440x860', const Size(1440, 860)),
    ('1600x860', const Size(1600, 860)),
    ('1680x1000', const Size(1680, 1000)),
    ('1920x1040', const Size(1920, 1040)),
    ('2000x1140', const Size(2000, 1140)),
  ]) {
    for (final yontem in ['Nakit', 'Kredi kartı']) {
      testWidgets('kasa masaüstü kabuk $ad $yontem', (t) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await _boyut(t, boyut);
        final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
        final cihaz = Map<String, dynamic>.from(ham['cihaz'] as Map)..['istasyon'] = 'kasa';
        final d = await _durum(oturumDegis: {
          'cihaz': cihaz,
          'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'payments.refund', 'orders.discount', 'orders.update', 'orders.comp', 'orders.view'],
        }, ek: _kasaVerisi(cokKalem: true, ethernetPos: true));
        await t.runAsync(d.oturumuYenile);
        await t.pumpWidget(_uygulama(d, const Kabuk()));
        await _bekle(t);
        if (yontem == 'Nakit') {
          await t.tap(find.text('Borçlar').first);
          await _bekle(t);
          await _yaz(t, 'kasa-kabuk-$ad-borclar');
          await t.tap(find.text('Adisyonlar').first);
          await _bekle(t);
        }
        await t.tap(find.text('Bahçe 2').first);
        await _bekle(t);
        final kisa = yontem == 'Nakit' ? 'nakit' : 'kart';
        await _yaz(t, 'kasa-kabuk-$ad-0-secimsiz');
        await t.tap(find.byKey(ValueKey(yontem == 'Nakit' ? 'kasa-yontem-cash' : 'kasa-yontem-credit_card')).first, warnIfMissed: false);
        await _bekle(t);
        await _yaz(t, 'kasa-kabuk-$ad-$kisa');
        if (yontem == 'Nakit') {
          await t.tap(find.text('Çay').first);
          await _bekle(t);
          await t.tap(find.byKey(const ValueKey('kasa-birim-901-0')));
          await t.pump();
          await t.tap(find.byKey(const ValueKey('kasa-birim-901-2')));
          await _bekle(t);
          await _yaz(t, 'kasa-kabuk-$ad-cay-iki');
        }
        await t.pumpWidget(const SizedBox());
        d.ajan?.dispose();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await t.pump(const Duration(seconds: 30));
        debugDefaultTargetPlatformOverride = null;
      }, skip: _dizin == null);
    }
  }

  // 1.2.217 TELEFON KASA: "Adisyon | Ödeme al" sekmesi + tuş takımı (elle tutar).
  testWidgets('telefon kasa', (t) async {
    await _boyut(t, const Size(390, 844));
    final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
    final d = await _durum(oturumDegis: {
      'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'orders.discount', 'orders.update', 'orders.comp', 'orders.view'],
    }, ek: _kasaVerisi(indirimli: true));
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: KasaEkrani()))));
    await _bekle(t);
    await t.tap(find.text('Bahçe 2').first);
    await _bekle(t);
    await _yaz(t, 'telefon-kasa-odeme');
    await t.tap(find.text('Adisyon').first);
    await _bekle(t);
    await _yaz(t, 'telefon-kasa-adisyon');
    await t.pumpWidget(const SizedBox());
    d.ajan?.dispose();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(seconds: 30));
  }, skip: _dizin == null);

  // 1.2.217 SERBEST ÖDEME: tutarla alınmış para seçimden düşülür. 110 ₺ Filtre Kahve:
  // 100 ₺ önceden alınmışsa 10 ₺ tahsil; 120 ₺ alınmışsa "Önceki ödemeden kapat".
  for (final (serbest, ad) in [(10000, 'fark'), (12000, 'kapat')]) {
    testWidgets('telefon kasa serbest $ad', (t) async {
      await _boyut(t, const Size(390, 844));
      final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
      final d = await _durum(oturumDegis: {
        'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'orders.discount', 'orders.update', 'orders.comp', 'orders.view'],
      }, ek: _kasaVerisi(indirimli: true, serbest: serbest));
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: KasaEkrani()))));
      await _bekle(t);
      await t.tap(find.text('Bahçe 2').first);
      await _bekle(t);
      await t.tap(find.text('Adisyon').first);
      await _bekle(t);
      await t.tap(find.textContaining('Filtre Kahve').first);
      await _bekle(t);
      await t.tap(find.textContaining('Ödeme al').first);
      await _bekle(t);
      if (ad == 'fark') {
        expect(find.textContaining('önceden alınan ₺100,00 düşüldü'), findsOneWidget);
        expect(find.text('10,00'), findsWidgets);
      } else {
        expect(find.textContaining('Önceki ödemeden kapat'), findsOneWidget);
      }
      await _yaz(t, 'telefon-kasa-serbest-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // 1.2.216 TELEFON GÖRÜNÜMÜ (web 0.40.33 ile birebir): 390×844 adisyon — Adisyon
  // sekmesi, Ürün ekle sekmesi, kategori penceresi.
  testWidgets('telefon adisyon', (t) async {
    await _boyut(t, const Size(390, 844));
    final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
    final d = await _durum(oturumDegis: {
      'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'orders.update', 'orders.view'],
    }, ek: _kasaVerisi(notlu: true));
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const AdisyonEkrani(adisyonId: 300)));
    await _bekle(t);
    await _yaz(t, 'telefon-adisyon-0');
    final urun = find.text('Ürün ekle');
    if (urun.evaluate().isNotEmpty) {
      await t.tap(urun.first);
      await _bekle(t);
      await _yaz(t, 'telefon-adisyon-urun');
      final kat = find.textContaining('kategori');
      if (kat.evaluate().isNotEmpty) {
        await t.tap(kat.first);
        await _bekle(t);
        await _yaz(t, 'telefon-adisyon-kategori');
        await t.tap(find.text('Tümü').last);
        await _bekle(t);
      }
    }
    final tumu = find.text('Tümü');
    if (tumu.evaluate().isNotEmpty) {
      await t.tap(tumu.last);
      await _bekle(t);
      await _yaz(t, 'telefon-cekmece');
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }, skip: _dizin == null);

  // 1.2.23 kalem notu: Adisyon (Not ekle / Notu düzenle, pencere) + Kasa.
  for (final (ad, boyut) in [('tablet', const Size(1280, 800)), ('1366x728', const Size(1366, 728))]) {
    testWidgets('kalem notu $ad', (t) async {
      if (ad != 'tablet') debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await _boyut(t, boyut);
      final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
      final d = await _durum(oturumDegis: {
        'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'orders.update', 'orders.view'],
      }, ek: {
        ..._kasaVerisi(notlu: true),
        // Hazır notlar (2026-12-20): not penceresinde çip olarak çıkar.
        '/api/v1/hazir-notlar': jsonEncode({
          'hazir_notlar': [
            {'id': 1, 'metin': 'Az pişmiş', 'kapsam': 'urun', 'sort_order': 1},
            {'id': 2, 'metin': 'Soğansız', 'kapsam': 'urun', 'sort_order': 2},
            {'id': 3, 'metin': 'Acele', 'kapsam': 'adisyon', 'sort_order': 1},
            {'id': 4, 'metin': 'Paket servis', 'kapsam': 'genel', 'sort_order': 1},
          ],
        }),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const AdisyonEkrani(adisyonId: 300)));
      await _bekle(t);
      await _yaz(t, 'not-adisyon-$ad');
      final cay = find.text('4× Çay', findRichText: true).first;
      await t.ensureVisible(cay);
      await t.tap(cay);
      await _bekle(t);
      await _yaz(t, 'not-adisyon-adetler-$ad');
      await t.ensureVisible(find.byKey(const ValueKey('kalem-not-901')));
      await _bekle(t);
      await t.tap(find.byKey(const ValueKey('kalem-not-901')));
      await _bekle(t);
      await t.enterText(find.byKey(const ValueKey('kalem-notu-alan')), 'Şekersiz, ince belli bardak');
      await _bekle(t);
      await _yaz(t, 'not-pencere-kismi-$ad');
      // Ekran klavyesi açıkken (alt 340 px): pencere yukarı kayar, Kaydet görünür.
      // (Arkadaki adisyon paneli 728 px'te klavye altında sıkışır — 1.2.22'den
      // beri aynı, Ürün ara kutusunda da; bu çekimin konusu pencere.)
      final onceki = FlutterError.onError;
      FlutterError.onError = (e) {
        if (!e.exceptionAsString().contains('overflowed')) onceki?.call(e);
      };
      t.view.viewInsets = const FakeViewPadding(bottom: 340);
      await _bekle(t);
      await _yaz(t, 'not-pencere-klavye-$ad');
      expect(t.getRect(find.text('Kaydet')).bottom, lessThan(boyut.height - 340));
      t.view.resetViewInsets();
      await _bekle(t);
      FlutterError.onError = onceki;
      await t.tap(find.text('Vazgeç'));
      await _bekle(t);
      await t.ensureVisible(find.byKey(const ValueKey('kalem-not-902')));
      await _bekle(t);
      await t.tap(find.byKey(const ValueKey('kalem-not-902')));
      await _bekle(t);
      await _yaz(t, 'not-pencere-duzenle-$ad');
      await t.tap(find.text('Vazgeç'));
      await _bekle(t);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: SafeArea(child: KasaEkrani()))));
      await _bekle(t);
      await t.tap(find.text('Bahçe 2').first);
      await _bekle(t);
      await t.tap(find.text('Çay').first);
      await _bekle(t);
      await _yaz(t, 'not-kasa-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(seconds: 30));
      debugDefaultTargetPlatformOverride = null;
    }, skip: _dizin == null);
  }

  // Adisyon: çok adetli satıra dokununca adet kartları (web gibi), iki adet seçili.
  for (final (ad, boyut) in [('tablet', tablet), ('telefon', telefon)]) {
    testWidgets('adisyon adet kartları $ad', (t) async {
      await _boyut(t, boyut);
      final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
      final d = await _durum(oturumDegis: {
        'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'orders.update'],
      }, ek: _kasaVerisi());
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const AdisyonEkrani(adisyonId: 300)));
      await _bekle(t);
      final hedef = find.text('4× Çay', findRichText: true).first;
      await t.ensureVisible(hedef);
      await t.drag(hedef, const Offset(0, 120), warnIfMissed: false);
      await _bekle(t);
      await t.tap(hedef);
      await _bekle(t);
      final b0 = find.byKey(const ValueKey('adisyon-birim-901-0'));
      if (b0.evaluate().isNotEmpty) {
        await t.ensureVisible(b0);
        await t.tap(b0);
        await t.pump();
        await t.tap(find.byKey(const ValueKey('adisyon-birim-901-2')));
        await _bekle(t);
      }
      await _yaz(t, '4-adisyon-adetler-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // DOĞUM GÜNÜ (1.2.178): PIN kabul edilince karartma + kart + konfeti.
  //   GORUNTU_DIZINI=/home/bambumpos/kgoc/r/dogum-gunu/pos … --plain-name dogum-gunu
  for (final (ad, boyut, koyu) in [('tablet', tablet, false), ('telefon', telefon, false), ('dikey', dikey, false), ('koyu', tablet, true)]) {
    testWidgets('dogum-gunu $ad', (t) async {
      await _boyut(t, boyut);
      koyuTema.value = koyu;
      addTearDown(() => koyuTema.value = false);
      final d = await _durum();
      await t.runAsync(d.oturumuYenile);
      final k = DogumGunu.coz({
        'kutla': true, 'ad': 'Ayşe', 'tam_ad': 'Ayşe Yılmaz', 'yas': 27, 'baslik': 'İyi ki doğdun, Ayşe!',
        'mesaj': '27 yaşın kutlu olsun. Nice beraber senelerimize.', 'imza': 'Lotus Kafe ailesi', 'ust_yazi': 'Doğum günün kutlu olsun',
      })!;
      await t.pumpWidget(_uygulama(d, Stack(children: [
        Positioned.fill(child: ColoredBox(color: Renk.zemin, child: const PinEkrani())),
        Positioned.fill(child: DogumGunuKutlamasi(kutlama: k, kapat: () {})),
      ])));
      await _bekle(t);
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Teşekkürler'), findsOneWidget);
      await _yaz(t, '30-dogum-gunu-$ad');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 13));
    }, skip: _dizin == null);
  }

  // 1.2.181 gerçek bildirimler + etiket servisi.
  for (final (ad, boyut) in [('tablet', tablet), ('telefon', telefon), ('dikey', dikey), ('kucuk', const Size(1024, 600))]) {
    _giris181(ad, boyut, bildirimli: true, tumu: ad == 'tablet' || ad == 'telefon');
    _giris181(ad, boyut, bildirimli: false);
  }

  // Lisans ibaresi (2026-12-24): PIN ekranı 1366×768 ve 1920×1080.
  for (final (ad, boyut) in [('1366', const Size(1366, 768)), ('1920', const Size(1920, 1080)), ('1024', const Size(1024, 600)), ('390', const Size(390, 844))]) {
    testWidgets('pin lisans $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum();
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const PinEkrani()));
      await _bekle(t);
      await _yaz(t, 'pin-lisans-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

  // PIN EKRANI TEMASI (2026-12-24): sunucudan `pin_temasi` = yılbaşı; 1366/1024/390 + durağan + standart.
  //   GORUNTU_DIZINI=… flutter test test/ekran_goruntusu_test.dart --plain-name "pin-tema"
  {
    const yilbasi = {
      'tema': 'yilbasi',
      'ogeler': {'kar': true, 'isik': true, 'kardan': true, 'noel': true, 'sapka': true, 'ortu': true},
      'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't1',
    };
    Future<void> ciz(WidgetTester t, Size boyut, Map<String, dynamic>? tema, String ad) async {
      await _boyut(t, boyut);
      PinTemasi.guncel.value = PinTemasi.standart;
      addTearDown(() => PinTemasi.guncel.value = PinTemasi.standart);
      final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
      final d = await _durum(oturumDegis: {
        'isletme': {...(ham['isletme'] as Map), 'ad': 'BamBumPOS Demo Kafe'},
        'sube': {'id': 4, 'ad': 'Merkez Şube'},
        'pin_temasi': ?tema,
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const PinEkrani()));
      await _bekle(t);
      // Kızak gökyüzünün ortasında (18 sn döngünün ~%19'u).
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(PinTemasi.guncel.value.etkin, tema != null && PinTemasi.bilinenTemalar.contains(tema['tema']));
      await _yaz(t, ad);
      await t.pumpWidget(const SizedBox());
    }

    for (final (ad, boyut) in [('1366', const Size(1366, 768)), ('1024', const Size(1024, 768)), ('390', const Size(390, 844))]) {
      testWidgets('pin-tema yilbasi $ad', (t) => ciz(t, boyut, yilbasi, 'app-$ad'), skip: _dizin == null);
    }
    testWidgets('pin-tema durgun 1366', (t) => ciz(t, const Size(1366, 768), {...yilbasi, 'durgun': true}, 'app-durgun-1366'), skip: _dizin == null);
    // RENK TONU (2026-12-25): Noel kırmızısı (Cofil örneğinden ölçülen renkler; sunucu TONLAR ile aynı).
    const kirmizi = {'ad': 'kirmizi', 'z1': '#ee163b', 'z2': '#c8042e', 'z3': '#b80129', 'parlak': '#f0143c',
      'arka1': '#6e021b', 'arka2': '#5a0117', 'arka3': '#3f010f', 'koyu_alt': '#2a000a',
      'marka': '#cb3441', 'marka2': '#e4173d', 'koyu': '#a3122a', 'acik': '#fde4e7', 'soluk': '#f2a1ab'};
    for (final (ad, boyut) in [('1366', const Size(1366, 768)), ('1024', const Size(1024, 768)), ('390', const Size(390, 844))]) {
      testWidgets('pin-tema kirmizi $ad', (t) => ciz(t, boyut, {...yilbasi, 'ton': kirmizi}, 'app-kirmizi-$ad'), skip: _dizin == null);
    }
    testWidgets('pin-tema standart 1366 (alan yok ve standart birebir)', (t) async {
      await ciz(t, const Size(1366, 768), null, 'app-standart-1366');
      await ciz(t, const Size(1366, 768), {'tema': 'standart'}, 'app-standart2-1366');
      await ciz(t, const Size(1366, 768), {'tema': 'bilinmeyen-tema'}, 'app-standart3-1366');
      final a = File('$_dizin/app-standart-1366.png').readAsBytesSync();
      expect(File('$_dizin/app-standart2-1366.png').readAsBytesSync(), a);
      expect(File('$_dizin/app-standart3-1366.png').readAsBytesSync(), a);
    }, skip: _dizin == null);

    // ÖZEL GÜN v3 (2026-12-25): her görünüm için 1366 PIN + 1024 örnekleri; durgun (animasyonsuz) kare.
    for (final MapEntry(key: ad, value: v) in ozelGunTemalari.entries) {
      testWidgets('pin-tema v3 $ad 1366', (t) => ciz(t, const Size(1366, 768), v, 'v3-pin-$ad-1366'), skip: _dizin == null);
    }
    for (final ad in ['ramazan', 'ekim29', 'nisan23']) {
      testWidgets('pin-tema v3 $ad 1024', (t) => ciz(t, const Size(1024, 768), ozelGunTemalari[ad], 'v3-pin-$ad-1024'), skip: _dizin == null);
      testWidgets('pin-tema v3 $ad 390', (t) => ciz(t, const Size(390, 844), ozelGunTemalari[ad], 'v3-pin-$ad-390'), skip: _dizin == null);
    }
    testWidgets('pin-tema v3 mayis19 (görünüm sunucudan yok → milli) 1366',
        (t) => ciz(t, const Size(1366, 768), {...ozelGunTemalari['ekim29']!, 'tema': 'mayis19', 'gorunum': null, 'metin': {'selam': '19 Mayıs kutlu olsun'}}, 'v3-pin-mayis19-1366'),
        skip: _dizin == null);

    // Müşteri ekranı (v5 kavis) — sunucu şablon renkleri tona göre (web tonMe eşlemesi).
    Map<String, String> meRenk(Map ton) => {
          'marka': ton['marka'], 'toplam_zemin': ton['marka'], 'toplam_2': ton['marka2'], 'harf_1': ton['marka2'], 'harf_2': ton['marka'],
          'panel_1': ton['arka1'], 'panel_2': ton['arka2'], 'panel_3': ton['arka3'], 'kavis_1': ton['z1'], 'kavis_2': ton['z2'], 'kavis_3': ton['z3'],
          'parilti': ton['parlak'], 'kavis_cizgi': ton['soluk'], 'kose': ton['koyu_alt'], 'marka_acik': ton['acik'],
        }.cast<String, String>();
    for (final ad in ['ramazan', 'ekim29', 'sevgililer', 'kahve1', 'kasim10', 'nisan23', 'kadinlar8', 'ogretmen24', 'ramazan_bayrami', 'kurban']) {
      for (final durum in ['bos', 'siparis']) {
        testWidgets('pin-tema v3 musteri $ad $durum', (t) async {
          await _boyut(t, const Size(1366, 768));
          final v = ozelGunTemalari[ad]!;
          await t.pumpWidget(RepaintBoundary(
              key: _sinir,
              child: MusteriEkraniUygulamasi(ilkVeri: {
                'durum': durum,
                'kalemler': durum == 'siparis'
                    ? [
                        {'ad': 'Caffè Latte', 'varyant': 'Büyük', 'adet': 2, 'birim_fiyat_minor': 14500, 'tutar_minor': 29000},
                        {'ad': 'San Sebastian Cheesecake', 'adet': 1, 'birim_fiyat_minor': 21000, 'tutar_minor': 21000},
                      ]
                    : <Object>[],
                'ara_toplam_minor': 50000, 'indirim_minor': 0, 'toplam_minor': 50000, 'odenen_minor': 0, 'kalan_minor': 50000,
                'marka': 'BamBum Kafe',
                'ayar': {'karsilama': 'Hoş geldiniz'},
                'kunye': {'sube': 'Merkez Şube', 'kasa': 'Kasa 1', 'kasiyer': 'Ayşe Kaya'},
                'ek': {
                  'tema': {'sablon': 'pin', 'duzen': 'kavis', 'goster': {'konfeti': false}, 'renk': meRenk(v['ton'] as Map)},
                  'gorseller': <String, String>{},
                  'ozel_gun': {...v, 'alanlar': {'pin': true, 'musteri_ekrani': true, 'ust_alt': true}},
                },
              })));
          for (var i = 0; i < 12; i++) {
            await t.pump(const Duration(milliseconds: 250));
          }
          expect(t.takeException(), isNull);
          await _yaz(t, 'v3-me-$ad-$durum');
          await t.pumpWidget(const SizedBox());
        }, skip: _dizin == null);
      }
    }

    // POS üst bölüm + alt şerit (tezgâh ve kasa kabuğu).
    for (final ad in ['ramazan', 'ekim29', 'sevgililer', 'kahve1', 'kasim10', 'nisan23', 'kadinlar8', 'ogretmen24']) {
      for (final (bAd, boyut) in [('1366', const Size(1366, 768)), if (ad == 'ramazan' || ad == 'ekim29') ('1024', const Size(1024, 768))]) {
        testWidgets('pin-tema v3 pos-tezgah $ad $bAd', (t) async {
          await _boyut(t, boyut);
          OzelGunSerit.testTema = PinTemasi.coz(ozelGunTemalari[ad]);
          addTearDown(() => OzelGunSerit.testTema = null);
          final d = await _durum(oturumDegis: {
            'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
          }, ek: {
            '/api/v1/orders/catalog': _servisliKatalog(),
            '/api/v1/tezgah/ayarlar': jsonEncode({
              'yontemler': [{'k': 'cash', 'ad': 'Nakit'}, {'k': 'credit_card', 'ad': 'Kredi kartı'}],
              'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 42,
            }),
            '/api/v1/tezgah/yazici': jsonEncode({'yazicilar': [], 'ayarYetkisi': true, 'etiketDestekli': true, 'isletme': 'Demo Kafe'}),
            '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 42, 'siparisler': []}),
          });
          await t.runAsync(d.oturumuYenile);
          await t.pumpWidget(_uygulama(d, Scaffold(
            body: const SafeArea(child: TezgahEkrani()),
            bottomNavigationBar: Builder(builder: (c) => posAltSerit(c, secili: PosEkrani.tezgah, git: (_) {})),
          )));
          await _bekle(t);
          await _yaz(t, 'v3-pos-tezgah-$ad-$bAd');
          await t.pumpWidget(const SizedBox());
          d.ajan?.dispose();
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
          await t.pump(const Duration(seconds: 30));
        }, skip: _dizin == null);
      }
      testWidgets('pin-tema v3 pos-kasa $ad 1366', (t) async {
        await _boyut(t, const Size(1366, 768));
        OzelGunSerit.testTema = PinTemasi.coz(ozelGunTemalari[ad]);
        addTearDown(() => OzelGunSerit.testTema = null);
        final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
        final cihaz = Map<String, dynamic>.from(ham['cihaz'] as Map)..['istasyon'] = 'kasa';
        final d = await _durum(oturumDegis: {
          'cihaz': cihaz,
          'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'orders.view'],
        }, ek: _kasaVerisi());
        await t.runAsync(d.oturumuYenile);
        await t.pumpWidget(_uygulama(d, Scaffold(
          appBar: UstCubuk(baslik: d.oturum!.isletme, altSatir: 'MERKEZ', rozet: 'Kasa', zil: true),
          body: const KasaEkrani(),
          bottomNavigationBar: Builder(builder: (c) => posAltSerit(c, secili: PosEkrani.kasa, git: (_) {})),
        )));
        await _bekle(t);
        await _yaz(t, 'v3-pos-kasa-$ad-1366');
        await t.pumpWidget(const SizedBox());
        d.ajan?.dispose();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await t.pump(const Duration(seconds: 30));
      }, skip: _dizin == null);
    }
  }

  // Windows küçük / orta ekran (1.2.180 giriş sahnesi orantılı küçülür).
  for (final (ad, boyut) in [('kucuk', const Size(1024, 600)), ('genis', const Size(1366, 768))]) {
    _girisV2(ad, boyut);
  }

  for (final (ad, boyut) in [('tablet', tablet), ('telefon', telefon), ('dikey', dikey)]) {
    testWidgets('aktivasyon $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum();
      await t.pumpWidget(_uygulama(d, const AktivasyonEkrani()));
      await _bekle(t);
      await _yaz(t, '1-aktivasyon-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);

    // 1.2.205: "Şimdi güncelle" şerit durumundan bağımsız işi başlatır; iş
    // başarısız olursa şeritte "Tekrar dene" (takılı kalmaz).
    testWidgets('guncelleme-baslat $ad', (t) async {
      await _boyut(t, boyut);
      GuncellemeSeridi.testSifirla();
      addTearDown(GuncellemeSeridi.testSifirla);
      final d = await _durum(ek: {
        '/indir/pos/surum.json': jsonEncode({
          'surum': '1.2.176',
          'indir': {'android': 'https://bambumpos.com/indir/pos/BamBumPOS-1.2.176.apk'},
        }),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const PinEkrani()));
      await _bekle(t);
      await t.pump(const Duration(seconds: 1));
      await _bekle(t);
      await t.tap(find.text('Şimdi güncelle'));
      await _bekle(t);
      expect(find.text('Yeni sürüm hazır'), findsNothing);
      expect(find.text('Tekrar dene'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 21));
    }, skip: _dizin == null);

    // Yeni sürüm penceresi: PIN ekranı açıldıktan sonra ortada (bir kez).
    testWidgets('guncelleme-modal $ad', (t) async {
      await _boyut(t, boyut);
      GuncellemeSeridi.testSifirla();
      addTearDown(GuncellemeSeridi.testSifirla);
      final d = await _durum(ek: {
        '/indir/pos/surum.json': jsonEncode({
          'surum': '1.2.176',
          'notlar': 'Yeni sürüm uyarısı: güncelleme olduğunda açılışta pencere çıkar. Tezgâh ve hızlı satışta akıcılık iyileştirmeleri.',
          'indir': {'android': 'https://bambumpos.com/indir/pos/BamBumPOS-1.2.176.apk'},
        }),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const PinEkrani()));
      await _bekle(t);
      await t.pump(const Duration(seconds: 1));
      await _bekle(t);
      expect(find.text('Yeni sürüm hazır'), findsOneWidget);
      expect(find.text('Şimdi güncelle'), findsOneWidget);
      await _yaz(t, '2-guncelleme-modal-$ad');
      await t.tap(find.text('Sonra'));
      await _bekle(t);
      expect(find.text('Yeni sürüm hazır'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 21));
    }, skip: _dizin == null);

    testWidgets('pin $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum();
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const PinEkrani()));
      await _bekle(t);
      await _yaz(t, '2-pin-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);

    // 1.2.180 giriş ekranı: logo + tanımlı servisler (yazıcı, mutfak, online 2 bekleyen) + bakım duyurusu.
    _girisV2(ad, boyut, kritik: ad == 'tablet');

    for (final istasyon in ['order_entry', 'kasa']) {
      testWidgets('kabuk $istasyon $ad', (t) async {
        await _boyut(t, boyut);
        final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
        final cihaz = Map<String, dynamic>.from(ham['cihaz'] as Map)..['istasyon'] = istasyon;
        final d = await _durum(oturumDegis: {
          'cihaz': cihaz,
          'yetkiler': [...(ham['yetkiler'] as List), 'payments.take'],
        });
        await t.runAsync(d.oturumuYenile);
        await t.pumpWidget(_uygulama(d, const Kabuk()));
        await _bekle(t);
        await _yaz(t, '3-pano-$istasyon-$ad');
        if (istasyon == 'order_entry') {
          await t.tap(find.text('Ayşe Yıldız').last);
          await _bekle(t);
          expect(find.text('Personel değiştir'), findsOneWidget);
          await _yaz(t, '6-kisi-$ad');
          await t.tapAt(const Offset(5, 300));
          await _bekle(t);
          await t.tap(find.text('Tümü'));
          await _bekle(t);
          await _yaz(t, '8-tumu-$ad');
          await t.tapAt(const Offset(5, 300));
          await _bekle(t);
          await t.tap(find.byIcon(Icons.public_rounded).last);
          await _bekle(t);
          expect(find.textContaining('Son yanıt'), findsOneWidget);
          await _yaz(t, '9-internet-$ad');
          await t.tapAt(const Offset(5, 300));
          await _bekle(t);
          await t.tap(find.byIcon(Icons.wifi_tethering_rounded).last);
          await _bekle(t);
          await _yaz(t, '9-ajan-$ad');
          await t.tapAt(const Offset(5, 300));
          await _bekle(t);
          final yazici = find.byIcon(Icons.print_outlined);
          if (yazici.evaluate().isNotEmpty) {
            await t.tap(yazici.last);
            await _bekle(t);
            await _yaz(t, '9-yazici-$ad');
            await t.tapAt(const Offset(5, 300));
            await _bekle(t);
          }
        }
        await t.pumpWidget(const SizedBox());
      }, skip: _dizin == null);
    }

    testWidgets('adisyon $ad', (t) async {
      await _boyut(t, boyut);
      final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
      final d = await _durum(oturumDegis: {
        'yetkiler': [...(ham['yetkiler'] as List), 'payments.take'],
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const AdisyonEkrani(adisyonId: 300)));
      await _bekle(t);
      await _yaz(t, '4-adisyon-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      // Görsel önbelleğinin kendi zamanlayıcıları bitsin.
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // EKRAN YÖNETİMİ (2026-11-29): Posbank 15" (1024×768) sipariş ekranı —
  // ayarsız (bugünkü) ve "küçük ekran: 5 sütun, kompakt" ayarıyla.
  const posbank = Size(1024, 768);
  final ekranAyari = {
    'masa_sekme_sirasi': 'durum_once',
    'ekran_duzeni': {
      'turler': {
        'telefon': {'sutun': 0, 'boyut': 'oto', 'gorsel': 'oto'},
        'kucuk': {'sutun': 5, 'boyut': 'komp', 'gorsel': 'oto'},
        'orta': {'sutun': 0, 'boyut': 'oto', 'gorsel': 'oto'},
        'genis': {'sutun': 0, 'boyut': 'oto', 'gorsel': 'oto'},
      },
      'sinirlar': {
        'telefon': {'min': 0, 'max': 639},
        'kucuk': {'min': 640, 'max': 1279},
        'orta': {'min': 1280, 'max': 1535},
        'genis': {'min': 1536, 'max': null},
      },
    },
  };
  for (final (ad, ayarli) in [('once', false), ('sonra', true)]) {
    testWidgets('ekran-duzeni posbank $ad', (t) async {
      await _boyut(t, posbank);
      final d = await _durum(oturumDegis: {if (ayarli) 'ayarlar': ekranAyari});
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const AdisyonEkrani(adisyonId: 300)));
      await _bekle(t);
      await _yaz(t, '10-ekran-duzeni-posbank-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // Masalar › Şahıslar: web ile aynı kişi kartı.
  // Ayar yoksa eski kart AYNEN; ayarlar.sahis_kart == 'yeni' ise yeni kart.
  for (final (ad, boyut, yeni) in [('tablet-eski', tablet, false), ('tablet', tablet, true), ('posbank', posbank, true)]) {
    testWidgets('ekran-duzeni sahislar $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum(oturumDegis: {if (yeni) 'ayarlar': {'sahis_kart': 'yeni'}});
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: MasaPanosu())));
      await _bekle(t);
      await t.ensureVisible(find.text('Şahıslar').first);
      await t.pump();
      await t.tap(find.text('Şahıslar').first);
      await _bekle(t);
      await _yaz(t, '11-sahislar-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // Mutfak / Bar / Nargile v2 (web Kitchen.vue 2026-11-28 ile aynı düzen).
  String kdsKuyrugu() {
    final simdi = DateTime.now().toUtc();
    String once(int dk) => simdi.subtract(Duration(minutes: dk)).toIso8601String();
    Map<String, dynamic> kalem(int id, String ad, {int qty = 1, String status = 'sent_to_station', int dk = 3, List<String> options = const [], String? variant, String? note, List<Map<String, String>> recete = const [], List<Map<String, String>> alerjen = const [], String? recipe}) => {
          'id': id, 'qty': qty, 'name': ad, 'variant_name': variant, 'image_url': null, 'note': note, 'status': status,
          'station': 'kitchen', 'station_label': 'Mutfak', 'target_minutes': 15, 'created_at': once(dk), 'updated_at': once(dk),
          'allergens': alerjen, 'diets': <String>[], 'recipe': recipe, 'recete_satirlari': recete, 'options': options,
        };
    Map<String, dynamic> kart(int id, String masa, List<Map<String, dynamic>> ks, {String? alan, String? garson, String? servis, String? servisAd, String? not, int dk = 3}) => {
          'id': id, 'version': 1, 'table_name': masa, 'area_name': alan, 'waiter': garson, 'service_type': servis, 'service_type_label': servisAd,
          'channel_label': 'Masa', 'note': not, 'placed_at': once(dk), 'items': ks,
        };
    return jsonEncode({
      'server_time': simdi.toIso8601String(),
      'cursor': 10,
      'orders': [
        kart(301, 'Bahçe 3', [
          kalem(1, 'Izgara Köfte', qty: 2, dk: 2, options: ['Acılı', 'Ekstra pilav'], recete: [
            {'ad': 'Dana kıyma', 'miktar': '360 g'}, {'ad': 'Soğan', 'miktar': '40 g'}, {'ad': 'Pilav', 'miktar': '2 adet'},
          ]),
          kalem(2, 'Mercimek Çorbası', dk: 2, note: 'Limon ayrı gelsin'),
        ], alan: 'Bahçe', garson: 'Ayşe Yıldız', dk: 2),
        kart(300, 'Salon 2', [
          kalem(3, 'Penne Arabiata', dk: 18, alerjen: [{'name': 'Gluten'}], variant: 'Büyük'),
        ], alan: 'Salon', garson: 'Mehmet Arslan', dk: 18),
        kart(292, 'Seda Aydın', [
          kalem(4, 'Fettuccine Alfredo', qty: 2, dk: 30),
          kalem(5, 'Sezar Salata', dk: 30, status: 'ready'),
        ], servis: 'takeaway', servisAd: 'Paket', not: 'Kapıda kartla ödeme', dk: 30),
        kart(290, 'Masa 7', [kalem(6, 'Kaşarlı Tost', dk: 6, status: 'ready')], alan: 'Salon', garson: 'Ayşe Yıldız', dk: 6),
      ],
    });
  }

  for (final (ad, boyut, serit, recete) in [
    ('posbank', posbank, 'kitchen', false),
    ('genis', const Size(1440, 900), 'kitchen', true),
    ('nargile', const Size(1280, 800), 'nargile', false),
    ('telefon', const Size(400, 860), 'barista', false),
  ]) {
    testWidgets('kds-v2 $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum(ek: {
        '/api/v1/kds/queue': kdsKuyrugu(),
        '/api/v1/kds/updates': kdsKuyrugu(),
        '/api/v1/print/targets': '{"printers":[],"agent_online":false,"defaults":{}}',
      });
      if (recete) await t.runAsync(() async => (await SharedPreferences.getInstance()).setString('kds_v2_kitchen_recete', '1'));
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, Scaffold(body: KdsEkrani(kip: 'kitchen', serit: serit == 'kitchen' ? null : serit))));
      await _bekle(t);
      await _yaz(t, '12-kds-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  String onlineDurumu() {
    Map<String, dynamic> kalem(String ad, int adet, int birim, {List<String> sec = const [], String? not}) =>
        {'ad': ad, 'adet': adet, 'birim_minor': birim, 'secenekler': sec, 'secenek_minor': 0, 'not': not};
    Map<String, dynamic> sip(int id, String durum, String platform, String renk, String kod, String musteri,
            {String kurye = 'platform', Map<String, dynamic>? kuryeAt, int? kalan, int dk = 4, List<Map<String, dynamic>>? es}) =>
        {
          'id': id, 'platform': platform, 'platform_ad': platform, 'renk': renk, 'kod': kod, 'durum': durum, 'durum_ad': durum,
          'musteri': musteri, 'tel': '0532 *** 45 67', 'adres': 'Atatürk Cd. No:12 D:4, Kadıköy', 'tarif': 'Eczanenin üstü',
          'lat': null, 'lng': null, 'toplam_minor': 68500, 'indirim_minor': 0, 'odeme': 'kapida_nakit', 'odeme_ad': 'Kapıda nakit',
          'kurye_tipi': kurye, 'kurye': kuryeAt, 'not': id == 901 ? 'Zili çalmayın, bebek uyuyor' : null, 'saat': '19:42', 'dakika': dk,
          'hazirlik_dk': 20, 'kalan_dk': kalan, 'test': false, 'hata': null, 'order_id': id, 'red_nedeni': null,
          'kalemler': [kalem('Izgara Köfte', 2, 24000, sec: ['Acılı', 'Ekstra pilav']), kalem('Ayran', 2, 4500), kalem('Künefe', 1, 11500, not: 'Az şerbet')],
          'eslesmeler': ?es,
        };
    return jsonEncode({
      'ozellik': {'online': true, 'cagri': false, 'kurye': true},
      'ayar': {'ses': true, 'cagri_ses': true},
      'yetki': {'islem': true, 'yonet': false, 'kurye_ata': true},
      'siparisler': [
        sip(901, 'yeni', 'Yemeksepeti', '#EA004B', 'YS-4821', 'Elif Kaya', kurye: 'restoran', es: [
          {'ad': 'Izgara Köfte', 'product_id': 11, 'variant_id': null},
          {'ad': 'Ayran', 'product_id': 12, 'variant_id': null},
          {'ad': 'Künefe', 'product_id': null, 'variant_id': null},
        ]),
        sip(902, 'kabul', 'Trendyol Yemek', '#F27A1A', 'TY-1190', 'Mert Demir', kurye: 'restoran', kuryeAt: {'id': 3, 'ad': 'Kurye Ali'}, kalan: 12, dk: 9),
        sip(903, 'hazir', 'Getir', '#5D3EBC', 'GT-7702', 'Zeynep Ak', kalan: -3, dk: 27),
      ],
      'kuryeler': [{'id': 3, 'ad': 'Kurye Ali'}, {'id': 4, 'ad': 'Kurye Veli'}],
      'kurye_bildirimleri': [
        {'id': 51, 'tur': 'ulasilamiyor', 'not': 'Kapıyı açan yok', 'kurye': 'Kurye Ali', 'saat': '19:51', 'siparis': 'Mert Demir'},
      ],
    });
  }

  // Online sipariş: Kabuk'suz (Kabuk'un senkron uzun yoklaması sahte sunucuda
  // beklemesiz döner — mevcut kabuk testleri de bu yüzden takılıyor).
  for (final (ad, boyut) in [('posbank', posbank), ('telefon', const Size(400, 860))]) {
    testWidgets('online-siparis $ad', (t) async {
      await _boyut(t, boyut);
      final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
      final d = await _durum(oturumDegis: {
        'eklentiler': {...(ham['eklentiler'] as Map), 'online_siparis': true, 'kurye_takip': true},
      }, ek: {
        '/api/v1/online/durum': onlineDurumu(),
        '/api/v1/online/urunler': jsonEncode({'urunler': [
          {'id': 11, 'ad': 'Izgara Köfte', 'varyantlar': []},
          {'id': 12, 'ad': 'Ayran', 'varyantlar': []},
          {'id': 13, 'ad': 'Künefe', 'varyantlar': []},
        ]}),
      });
      await t.runAsync(d.oturumuYenile);
      final m = d.online;
      await t.pumpWidget(_uygulama(
        d,
        Scaffold(
          body: OnlineKatmani(merkez: m, child: const Center(child: Text('Sipariş ekranı'))),
          bottomNavigationBar: Container(
            height: 52,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 12),
            child: OnlineDugmesi(merkez: m),
          ),
        ),
      ));
      m.ayarla(true);
      await _bekle(t);
      await _bekle(t);
      expect(find.text('Yeni sipariş'), findsOneWidget);
      await _yaz(t, '13-online-yeni-$ad');
      await t.tap(find.text('Sonra'));
      await _bekle(t);
      await _yaz(t, '13-online-serit-$ad');
      await t.tap(find.text('Online').last);
      await _bekle(t);
      await t.tap(find.textContaining('Aktif').last);
      await _bekle(t);
      await _yaz(t, '13-online-cekmece-$ad');
      m.durdur();
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null, timeout: const Timeout(Duration(minutes: 3)));
  }

  // Eklenti anahtarı yok / kapalı → online sistemi hiç başlamaz (mevcut işletmeler aynen).
  testWidgets('online: eklenti kapalıyken kapalı', (t) async {
    final d = await _durum();
    await t.runAsync(d.oturumuYenile);
    expect(onlineAcik(d.oturum!), isFalse);
    final d2 = await _durum(oturumDegis: {'eklentiler': {'kurye_takip': true}});
    await t.runAsync(d2.oturumuYenile);
    expect(onlineAcik(d2.oturum!), isTrue);
    d.ajan?.dispose();
    d2.ajan?.dispose();
  });

  // 1.2.206: hazır indirim yokken Sadakat ince şerit (web .tz-serit), İndirim düğmesi yok.
  testWidgets('tezgah sadakat şeridi (indirimsiz)', (t) async {
    await _boyut(t, const Size(1366, 600));
    final d = await _durum(oturumDegis: {
      'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
    }, ek: {
      '/api/v1/orders/catalog': _servisliKatalog(),
      '/api/v1/tezgah/ayarlar': jsonEncode({
        'yontemler': [{'k': 'cash', 'ad': 'Nakit'}, {'k': 'credit_card', 'ad': 'Kredi kartı'}],
        'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 42,
        'sadakat': true, 'indirim_yetkisi': true, 'manuel_indirim': false, 'onay_esigi': 10, 'indirimler': [],
      }),
      '/api/v1/tezgah/yazici': jsonEncode({'yazicilar': [], 'ayarYetkisi': true, 'etiketDestekli': true, 'isletme': 'Demo Kafe'}),
      '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 42, 'siparisler': []}),
    });
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
    await _bekle(t);
    expect(find.byKey(const ValueKey('tz-sadakat-serit')), findsOneWidget);
    expect(find.text('Üye bul'), findsOneWidget);
    expect(find.text('Hazır indirimler'), findsNothing);
    if (_dizin != null) await _yaz(t, '14-tezgah-sadakat-serit-cofil');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    d.ajan?.dispose();
  });

  for (final (ad, boyut) in [('posbank', posbank), ('genis', const Size(1440, 900)), ('cofil', const Size(1366, 600)), ('telefon', const Size(400, 860))]) {
    testWidgets('tezgah $ad', (t) async {
      await _boyut(t, boyut);
      final d = await _durum(oturumDegis: {
        'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
      }, ek: {
        // 2026-12-16: servis grubu (Fincan | Karton, soğukta Bardak | Karton) bağlı içecekler.
        '/api/v1/orders/catalog': _servisliKatalog(),
        '/api/v1/tezgah/ayarlar': jsonEncode({
          'yontemler': [{'k': 'cash', 'ad': 'Nakit'}, {'k': 'credit_card', 'ad': 'Kredi kartı'}, {'k': 'meal_card', 'ad': 'Yemek kartı'}],
          'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 42,
          'sadakat': true, 'indirim_yetkisi': true, 'manuel_indirim': true, 'onay_esigi': 10,
          'indirimler': [{'id': 1, 'ad': 'Öğrenci', 'etiket': '%10', 'onay': false, 'tur': 'percent', 'tutar_minor': 0}],
          'ikram': true, 'ikram_yetkisi': false, 'ikram_sebepleri': ['Müdavim', 'Gecikme özrü', 'Personel'],
        }),
        // Sunucu hesabı (happy hour + indirim) — ekran bunu gösterir.
        '/api/v1/tezgah/hesapla': jsonEncode({
          'kalemler': [
            {'i': 0, 'birim_minor': 6000, 'liste_birim_minor': 6000, 'toplam_minor': 5400, 'ikram': false, 'hh': null},
            {'i': 1, 'birim_minor': 6800, 'liste_birim_minor': 8500, 'toplam_minor': 12240, 'ikram': false, 'hh': 'İkindi kahvesi'},
          ],
          'ara_minor': 19600, 'hh_minor': 3400, 'indirim_minor': 1960, 'indirim_ad': 'Öğrenci', 'iskonto_minor': 0, 'iskonto_ad': null,
          'ikram_minor': 0, 'odul': null, 'puan_minor': 0, 'toplam_minor': 17640,
          'sadakat_onizleme': [{'kart': 'Kahve kartı', 'damga': 3}],
        }),
        '/api/v1/tezgah/yazici': jsonEncode({'yazicilar': [], 'ayarYetkisi': true, 'etiketDestekli': true, 'isletme': 'Demo Kafe'}),
        '/api/v1/tezgah/aktif': jsonEncode({
          'siradaki_no': 42,
          'siparisler': [
            {'id': 1, 'no': 41, 'baslik': 'Sipariş #41 · Elif', 'musteri': 'Elif', 'not': null, 'durum': 'hazir', 'odendi': true, 'toplam_minor': 18500, 'saat': '09:12', 'dakika': 3,
             'kalemler': [{'id': 1, 'ad': 'Caffè Latte', 'adet': 1, 'durum': 'ready', 'detay': 'Büyük · Yulaf sütü', 'not': 'Az sıcak'}]},
            {'id': 2, 'no': 40, 'baslik': 'Sipariş #40', 'musteri': null, 'not': null, 'durum': 'hazirlaniyor', 'odendi': true, 'toplam_minor': 9000, 'saat': '09:10', 'dakika': 5,
             'kalemler': [{'id': 2, 'ad': 'Americano', 'adet': 2, 'durum': 'pending', 'detay': null, 'not': null}]},
          ],
        }),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
      await _bekle(t);
      // İki ürünü sepete koy; seçenek penceresi açılırsa varsayılanlarla ekle.
      for (final ad in ['Türk Kahvesi', 'Latte', 'Latte']) {
        await t.tap(find.text(ad).first, warnIfMissed: false);
        await _bekle(t);
        final karton = find.text('Karton bardak'); // servis grubu zorunlu, varsayılansız (v5 kutu adı)
        if (karton.evaluate().isNotEmpty && boyut == const Size(1366, 600)) {
          await _yaz(t, '14-tezgah-bardak-tipi-cofil');
          await t.enterText(find.descendant(of: find.byKey(const ValueKey('tz-isim')), matching: find.byType(TextField)), 'Elif');
          await t.tap(karton.first);
          await _bekle(t);
          await _yaz(t, '14-tezgah-bardak-tipi-dolu-cofil');
        }
        if (karton.evaluate().isNotEmpty) {
          await t.tap(karton.last, warnIfMissed: false);
          await _bekle(t);
        }
        final ekle = find.text('Sepete ekle');
        if (ekle.evaluate().isNotEmpty) {
          await t.tap(ekle.last, warnIfMissed: false);
          await _bekle(t);
        }
      }
      await _yaz(t, '14-tezgah-$ad');
      // Seçerek ödeme: ilk satırı seç → "1 ürün seçili" kutusu.
      final sec = find.text('Türk Kahvesi');
      if (sec.evaluate().isNotEmpty) {
        await t.tap(sec.last, warnIfMissed: false);
        await _bekle(t);
        await _yaz(t, '14-tezgah-secili-$ad');
        await t.tap(sec.last, warnIfMissed: false);
        await _bekle(t);
      }
      // İPTAL (2026-12-16): serbest sebep alanına FAREYLE tıklayınca da ekran klavyesi açılır, pencere klavyenin üstüne kalkar.
      if (ad == 'genis') {
        await t.tap(find.text('İptal').first);
        await _bekle(t);
        final alan = find.byKey(const ValueKey('iptal-sebep-alan'));
        expect(alan, findsOneWidget);
        await t.tap(alan, kind: PointerDeviceKind.mouse);
        await _bekle(t);
        expect(find.text('Ekran klavyesi'), findsOneWidget);
        await t.pump(const Duration(milliseconds: 600));
        await _yaz(t, '14-tezgah-iptal-klavye-$ad');
        await t.tap(find.text('Tamam').last);
        await _bekle(t);
        await t.tap(find.text('Vazgeç').last);
        await _bekle(t);
      }
      // Siparişler: geniş ekranda sepet sekmelerinin 4. bölmesi, telefonda üst çubuk.
      final sip4 = find.byKey(const ValueKey('sepet-siparisler'));
      await t.tap(sip4.evaluate().isNotEmpty ? sip4.first : find.byIcon(Icons.assignment_outlined).first);
      await _bekle(t);
      await _yaz(t, '14-tezgah-siparisler-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // TEZGÂH KATEGORİ BİÇİMİ (2026-12-23): sol (varsayılan) / ust (adisyon şeritleri + ızgarası) /
  // yok (tek ızgara, sık satılana göre). Gerçek Cofil kataloğu (ZEMIN_KATALOG) + 3 kalemli sepet;
  // görseller ZEMIN_GORSEL'den. Çıktı: tezgah-{bicim}-{G}x{Y}.png
  // + tezgah-ust-altkat-1366x768: Espresso Bar'a iki alt kategori ve Happy Hour bandı eklenmiş hali.
  for (final (bicim, boyut, altkat) in const [
    ('sol', Size(1366, 768), false), ('sol', Size(1920, 1080), false),
    ('ust', Size(1366, 768), false), ('ust', Size(1920, 1080), false),
    ('yok', Size(1366, 768), false), ('yok', Size(1920, 1080), false),
    ('ust', Size(1366, 768), true),
  ]) {
    {
      final ad = 'tezgah-$bicim${altkat ? '-altkat' : ''}-${boyut.width.toInt()}x${boyut.height.toInt()}';
      testWidgets(ad, (t) async {
        final dosya = Platform.environment['ZEMIN_KATALOG'];
        if (dosya == null) return;
        await _boyut(t, boyut);
        Map<String, dynamic> satir(String anahtar, int id, String ad, int birim, String gorsel, String detay) => {
              'anahtar': anahtar, 'urunId': id, 'ad': ad, 'gorsel': gorsel, 'varyantId': null, 'secenekIdler': <int>[],
              'detay': detay, 'adet': 1, 'not': '', 'birim': birim, 'kisi': null,
            };
        // Sunucu sözleşmesi: her ürüne sik_sira (1 = en çok satılan; ilk 18 ürün dışı null).
        final kat = (jsonDecode(File(dosya).readAsStringSync()) as Map).cast<String, dynamic>();
        final urunler = (kat['products'] as List).cast<Map<String, dynamic>>();
        final sira = [...urunler]..sort((a, b) => ((a['id'] as int) * 37 % 61).compareTo((b['id'] as int) * 37 % 61));
        for (final (i, u) in sira.indexed) {
          u['sik_sira'] = i < 18 ? i + 1 : null;
        }
        if (altkat) {
          (kat['categories'] as List).addAll([
            {'id': 9001, 'name': 'Sade', 'parent_id': 375, 'icon': 'espresso'},
            {'id': 9002, 'name': 'Sütlü', 'parent_id': 375, 'icon': 'espresso'},
          ]);
          for (final u in urunler.where((u) => u['category_id'] == 375)) {
            u['category_id'] = const {'Americano', 'Espresso', 'Cortado'}.contains(u['name']) ? 9001 : 9002;
          }
          kat['happy_hour'] = {
            'aktif': [{'ad': 'İkindi kahvesi', 'bitis': '17:00', 'bitis_ts': DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000}],
            'fiyatlar': {},
          };
        }
        const g = 'https://qrmenu.bambumpos.com/storage/tenants/29/demo';
        final d = await _durum(oturumDegis: {
          'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
          'ayarlar': {'tezgah_kategori_bicimi': bicim},
        }, ek: {
          '/api/v1/orders/catalog': jsonEncode(kat),
          '/api/v1/tezgah/ayarlar': jsonEncode({
            'yontemler': [{'k': 'cash', 'ad': 'Nakit'}, {'k': 'credit_card', 'ad': 'Kredi kartı'}, {'k': 'meal_card', 'ad': 'Yemek kartı'}],
            'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 42,
          }),
          '/api/v1/tezgah/hesapla': jsonEncode({
            'kalemler': [
              {'i': 0, 'birim_minor': 18500, 'liste_birim_minor': 18500, 'toplam_minor': 18500, 'ikram': false, 'hh': null},
              {'i': 1, 'birim_minor': 17000, 'liste_birim_minor': 17000, 'toplam_minor': 17000, 'ikram': false, 'hh': null},
              {'i': 2, 'birim_minor': 26000, 'liste_birim_minor': 26000, 'toplam_minor': 26000, 'ikram': false, 'hh': null},
            ],
            'ara_minor': 61500, 'hh_minor': 0, 'indirim_minor': 0, 'iskonto_minor': 0, 'ikram_minor': 0, 'odul': null, 'puan_minor': 0, 'toplam_minor': 61500,
          }),
          '/api/v1/tezgah/yazici': jsonEncode({'yazicilar': [], 'ayarYetkisi': true, 'etiketDestekli': true, 'isletme': 'Cofil'}),
          '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 42, 'siparisler': []}),
          '/api/v1/tezgah/sepetler': jsonEncode({'surum': 1, 'max': 3, 'sepetler': [
            {'no': 1, 'surum': 1, 'veri': {'id': 1, 'musteri': 'Elif', 'nerede': 'burada', 'satirlar': [
              satir('a1', 2642, 'Caffè Latte', 18500, '$g/caffe-latte-tzll.webp', 'Fincanda · Yulaf sütü'),
              satir('a2', 2661, 'Iced Americano', 17000, '$g/iced-americano-fhml.webp', 'Plastik bardakta'),
              satir('a3', 2686, 'San Sebastian Cheesecake', 26000, '$g/san-sebastian-cheesecake-qaeh.webp', ''),
            ]}},
          ]}),
        });
        final gd = Platform.environment['ZEMIN_GORSEL'];
        if (gd != null) {
          final resimler = <String, ui.Image>{};
          await t.runAsync(() async {
            for (final f in Directory(gd).listSync().whereType<File>()) {
              final k = await ui.instantiateImageCodec(f.readAsBytesSync());
              resimler[f.uri.pathSegments.last] = (await k.getNextFrame()).image;
            }
          });
          UrunGorseli.testCizici = (url, fit) {
            final r = resimler[url.split('/').last];
            return r == null ? null : RawImage(image: r, fit: fit, width: double.infinity, height: double.infinity);
          };
          addTearDown(() => UrunGorseli.testCizici = null);
        }
        await t.runAsync(d.oturumuYenile);
        expect(d.tezgahKategoriBicimi.value, bicim);
        await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
        await _bekle(t);
        if (bicim != 'yok') {
          await t.tap(find.text('Espresso Bar').first);
          await _bekle(t);
        }
        await _yaz(t, ad);
        await t.pumpWidget(const SizedBox());
        d.ajan?.dispose();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await t.pump(const Duration(seconds: 30));
      }, skip: _dizin == null, timeout: const Timeout(Duration(minutes: 3)));
    }
  }

  // TEZGAH › FİRE (2026-12-11): stok eklentisi açık + stock.waste → üst çubukta Fire, çekmece açılır.
  // ÜRÜN ETİKETİ (web 0.38.78): kartın sağ üst köşesine yaslı turuncu sekme (ör. GYM SHAKE).
  // ROZET_KATALOG verilirse gerçek katalog + ROZET_KAT sekmesi, yoksa sentetik menü.
  for (final (ad, boyut) in [('masaustu', const Size(1440, 900)), ('tablet', const Size(1024, 768))]) {
    testWidgets('tezgah-rozet $ad', (t) async {
      await _boyut(t, boyut);
      final dosya = Platform.environment['ROZET_KATALOG'];
      final sekme = Platform.environment['ROZET_KAT'] ?? 'Frozen & GYM Shake';
      final katalog = dosya != null ? File(dosya).readAsStringSync() : jsonEncode({
        'categories': [{'id': 1, 'name': 'Frozen & GYM Shake', 'parent_id': null}],
        'products': [
          for (var i = 1; i <= 6; i++)
            {'id': 100 + i, 'name': i > 4 ? 'Protein Shake $i' : 'Frozen $i', 'rozet': i > 4 ? 'GYM SHAKE' : null, 'category_id': 1, 'price_minor': 23000, 'is_available': true, 'variants': [], 'option_groups': [], 'eklenme_adedi': 0},
        ],
      });
      final d = await _durum(oturumDegis: {
        'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
      }, ek: {
        '/api/v1/orders/catalog': katalog,
        '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 1}),
        '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 1, 'siparisler': []}),
        '/api/v1/tezgah/sepetler': jsonEncode({'surum': 0, 'max': 3, 'sepetler': []}),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
      await _bekle(t);
      if (find.text(sekme).evaluate().isEmpty) {
        await t.dragUntilVisible(find.text(sekme), find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal).first, const Offset(-200, 0));
      }
      await t.tap(find.text(sekme).first);
      await _bekle(t);
      expect(find.text('GYM SHAKE'), findsWidgets);
      await _yaz(t, '14-tezgah-rozet-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // ÇAPRAZ SATIŞ (web 0.38.82): Çay penceresi, öneriler seç/bırak. CAPRAZ_KATALOG = gerçek Cofil kataloğu.
  for (final (ad, boyut) in [('masaustu', const Size(1440, 900)), ('tablet', const Size(1024, 768))]) {
    testWidgets('tezgah-capraz $ad', (t) async {
      final dosya = Platform.environment['CAPRAZ_KATALOG'];
      if (dosya == null) return;
      await _boyut(t, boyut);
      final d = await _durum(oturumDegis: {
        'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
      }, ek: {
        '/api/v1/orders/catalog': File(dosya).readAsStringSync(),
        '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 1}),
        '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 1, 'siparisler': []}),
        '/api/v1/tezgah/sepetler': jsonEncode({'surum': 0, 'max': 3, 'sepetler': []}),
        '/api/v1/capraz-satis/olay': jsonEncode({'ok': true}),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
      await _bekle(t);
      const sekme = 'Sıcak İçecekler';
      if (find.text(sekme).evaluate().isEmpty) {
        await t.dragUntilVisible(find.text(sekme), find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal).first, const Offset(-200, 0));
      }
      await t.tap(find.text(sekme).first);
      await _bekle(t);
      await t.tap(find.text('Çay').first);
      await _bekle(t);
      expect(find.text('Çapraz satış önerileri'), findsOneWidget);
      for (final (u, n) in [('Sweet cookie', 3), ('Sade Cookie', 2), ('Çikolatalı Cookie', 1)]) {
        for (var i = 0; i < n; i++) {
          await t.tap(find.descendant(of: find.byKey(const ValueKey('tz-capraz')), matching: find.text(u)));
          await t.pump(const Duration(milliseconds: 200));
        }
      }
      await _bekle(t);
      await _yaz(t, '14-tezgah-capraz-$ad');
      await t.tap(find.text('Sepete ekle').first);
      await _bekle(t);
      expect(find.text('Sweet cookie'), findsWidgets);
      expect(find.text('Çikolatalı Cookie'), findsWidgets);
      await _yaz(t, '14-tezgah-capraz-sepet-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  // AKICILIK ÖLÇÜMÜ (2026-12-21): süs döngüsü kare isteği ve tezgâh ürün kartı kurulum sayısı.
  // OLCUM=1 ile çalışır; sonuçları yazdırır.
  testWidgets('akicilik-olcum ortam', (t) async {
    if (Platform.environment['OLCUM'] == null) return;
    CanliLogoKarti.testteCanli = true;
    addTearDown(() {
      CanliLogoKarti.testteCanli = false;
      OrtamDongusu.testWindows = null;
    });
    Future<int> kareSay({required bool windows, bool dokunuyor = false}) async {
      OrtamDongusu.testWindows = windows;
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: CanliLogoKarti(isim: 'Cofil', kare: 120, logo: const SizedBox())))));
      await t.pump(const Duration(milliseconds: 100));
      var n = 0;
      for (var i = 0; i < 180; i++) { // 3 sn, 60 Hz
        if (dokunuyor && i % 6 == 0) OrtamDongusu.etkilesim();
        await t.binding.delayed(const Duration(microseconds: 16667));
        if (t.binding.hasScheduledFrame) n++;
        await t.pump();
      }
      await t.pumpWidget(const SizedBox());
      return n ~/ 3;
    }
    final once = await kareSay(windows: false);
    final sonra = await kareSay(windows: true);
    final dokunurken = await kareSay(windows: true, dokunuyor: true);
    // ignore: avoid_print
    print('OLCUM ortam kare/sn: eski(.repeat)=$once yeni(Windows)=$sonra dokunurken=$dokunurken');
  });

  testWidgets('akicilik-olcum tezgah', (t) async {
    final dosya = Platform.environment['TEKLIF_KATALOG'];
    if (Platform.environment['OLCUM'] == null || dosya == null) return;
    await _boyut(t, const Size(1366, 768));
    final d = await _durum(oturumDegis: {
      'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
    }, ek: {
      '/api/v1/orders/catalog': File(dosya).readAsStringSync(),
      '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 1}),
      '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 1, 'siparisler': []}),
      '/api/v1/tezgah/sepetler': jsonEncode({'surum': 0, 'max': 3, 'sepetler': []}),
      '/api/v1/tezgah/hesapla': jsonEncode({'kalemler': [], 'toplam_minor': 0}),
      '/api/v1/capraz-satis/olay': jsonEncode({'ok': true}),
    });
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
    await _bekle(t);
    await t.tap(find.text('Sıcak Kahveler').first);
    await _bekle(t);
    TezgahEkrani.kartKurulum = 0;
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    final bosta = TezgahEkrani.kartKurulum;
    TezgahEkrani.kartKurulum = 0;
    final sw = Stopwatch()..start();
    if (Platform.environment['OLCUM_IZ'] != null) debugPrintScheduleBuildForStacks = true;
    await t.tap(find.text('Latte').first);
    await t.pump();

    final ilkKare = sw.elapsedMilliseconds;
    await _bekle(t);
    debugPrintScheduleBuildForStacks = false;
    final pencere = TezgahEkrani.kartKurulum;
    TezgahEkrani.kartKurulum = 0;
    await t.tap(find.text('SÜT').first);
    await t.pump(const Duration(milliseconds: 50));
    final secenek = TezgahEkrani.kartKurulum;
    // ignore: avoid_print
    print('OLCUM tezgah: 30 sn boşta kart kurulumu=$bosta, pencere açılışı kart kurulumu=$pencere ilk kare=${ilkKare}ms, seçenek dokunuşu kart kurulumu=$secenek');
    await t.pumpWidget(const SizedBox());
    d.ajan?.dispose();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(seconds: 30));
  });

  // MÜŞTERİ EKRANI UÇTAN UCA (2026-12-21, Cofil): personel (kasiyer yetkili) PIN'iyle girişte
  // ekran cihaz düzeyinde açılır; Çay / Latte penceresinde öneri sahnesi ikinci ekrana gider.
  for (final (ad, urun, sekme) in [('cay', 'Çay', 'Sıcak İçecekler'), ('latte', 'Latte', 'Sıcak Kahveler')]) {
    testWidgets('musteri-ekrani-uctan-uca $ad', (t) async {
      final dosya = Platform.environment['TEKLIF_KATALOG'];
      if (dosya == null) return;
      final me = MusteriEkrani.ornek;
      me.testSifirla();
      final paketler = <String>[];
      me
        ..sahteDestekli = true
        ..sahteEkranVar = (() async => true)
        ..sahteAc = (() async => true)
        ..sahteAcikMi = (() async => true)
        ..sahteGonder = paketler.add;
      addTearDown(me.testSifirla);
      await _boyut(t, const Size(1366, 768));
      final d = await _durum(oturumDegis: {
        'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
        // Personel: yalnız kasiyer/barista yetkileri (ayar/cihaz yönetimi yok).
        'operator': {'id': 275, 'name': 'Test Barista', 'rol': 'Barista'},
        'yetkiler': ['cash.view', 'catalog.view', 'customers.view', 'kds.deliver', 'kds.view', 'orders.create', 'orders.update', 'orders.view', 'payments.take', 'stock.waste'],
      }, ek: {
        '/api/v1/orders/catalog': File(dosya).readAsStringSync(),
        '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 1}),
        '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 1, 'siparisler': []}),
        '/api/v1/tezgah/sepetler': jsonEncode({'surum': 0, 'max': 3, 'sepetler': []}),
        '/api/v1/capraz-satis/olay': jsonEncode({'ok': true}),
      });
      await t.runAsync(d.oturumuYenile);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(me.acik.value, isTrue, reason: 'oturum gelince (tezgâh açılmadan) cihaz düzeyinde açılmalı');
      await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
      await _bekle(t);
      if (find.text(sekme).evaluate().isEmpty) {
        await t.dragUntilVisible(find.text(sekme), find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal).first, const Offset(-200, 0));
      }
      await t.tap(find.text(sekme).first);
      await _bekle(t);
      paketler.clear();
      await t.tap(find.text(urun).first);
      await _bekle(t);
      final son = (jsonDecode(paketler.last) as Map).cast<String, dynamic>();
      final pen = son['oneri_pencere'] as Map?;
      expect(pen, isNotNull, reason: 'pencere açıkken öneri ikinci ekrana gitmeli');
      // ignore: avoid_print
      print('UCTAN-UCA $ad: tetik=${(pen!['tetik'] as Map)['ad']} oneriler=${[for (final o in pen['oneriler'] as List) '${o['ad']}${o['teklif'] != null ? ' (${o['teklif']['rozet']})' : ''}']}');
      await t.tap(find.text('Vazgeç').evaluate().isNotEmpty ? find.text('Vazgeç').first : find.byIcon(Icons.close_rounded).first);
      await _bekle(t);
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 30));
      // İkinci ekran süreci bu paketi alınca sahne çizilir (Windows'ta aynı JSON soketten gelir).
      await _boyut(t, const Size(1920, 1080));
      await t.pumpWidget(RepaintBoundary(key: _sinir, child: MusteriEkraniUygulamasi(ilkVeri: son)));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 1500));
      expect(find.textContaining('bu da gider', findRichText: true), findsWidgets);
      if (_dizin != null) await _yaz(t, '16-musteri-ekrani-uctan-uca-$ad');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }

  // ÇAPRAZ TEKLİF (web 0.38.86): Cofil Latte → Tiramisu ₺230 yerine ₺200. TEKLIF_KATALOG = canlı katalog dökümü.
  testWidgets('tezgah-capraz-teklif', (t) async {
    final dosya = Platform.environment['TEKLIF_KATALOG'];
    if (dosya == null) return;
    await _boyut(t, const Size(1440, 900));
    final hesap = {
      'kalemler': [
        {'i': 0, 'birim_minor': 17000, 'liste_birim_minor': 17000, 'toplam_minor': 17000, 'ikram': false, 'hh': null, 'capraz': null},
        {'i': 1, 'birim_minor': 27500, 'liste_birim_minor': 27500, 'toplam_minor': 24500, 'ikram': false, 'hh': null,
          'capraz': {'kural_id': 3, 'tur': 'oneri_fiyat', 'islem': 'indirim', 'metin': 'Latte yanında Tiramisu ₺230 yerine ₺200', 'indirim_minor': 3000, 'tetik_product_id': 2868, 'onerilen_product_id': 2923}},
      ],
      'ara_minor': 44500, 'hh_minor': 0, 'capraz_minor': 3000, 'capraz_eslesmeler': [], 'indirim_minor': 0, 'indirim_ad': null, 'iskonto_minor': 0, 'iskonto_ad': null,
      'ikram_minor': 0, 'ikram_satir_minor': 0, 'odul': null, 'puan_minor': 0, 'toplam_minor': 41500, 'sadakat_onizleme': [],
    };
    final d = await _durum(oturumDegis: {
      'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
    }, ek: {
      '/api/v1/orders/catalog': File(dosya).readAsStringSync(),
      '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 1}),
      '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 1, 'siparisler': []}),
      '/api/v1/tezgah/sepetler': jsonEncode({'surum': 0, 'max': 3, 'sepetler': []}),
      '/api/v1/tezgah/hesapla': jsonEncode(hesap),
      '/api/v1/capraz-satis/olay': jsonEncode({'ok': true}),
    });
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
    await _bekle(t);
    const sekme = 'Sıcak Kahveler';
    if (find.text(sekme).evaluate().isEmpty) {
      await t.dragUntilVisible(find.text(sekme), find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal).first, const Offset(-200, 0));
    }
    await t.tap(find.text(sekme).first);
    await _bekle(t);
    await t.tap(find.text('Latte').first);
    await _bekle(t);
    expect(find.text('FIRSAT'), findsOneWidget);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('tz-capraz')), matching: find.text('Tiramisu')));
    await t.tap(find.text('SÜT').first);
    await _bekle(t);
    await _yaz(t, '14-tezgah-capraz-teklif-pencere');
    await t.tap(find.text('Sepete ekle').first);
    await _bekle(t);
    // Tiramisu'nun zorunlu seçimi: ayrı pencere.
    await t.tap(find.text('EKSTRA SHOT').first);
    await _bekle(t);
    await t.tap(find.text('Sepete ekle').first);
    await _bekle(t);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await _bekle(t);
    expect(find.text('Kampanya'), findsOneWidget);
    expect(find.text('Kampanya indirimi'), findsOneWidget);
    await _yaz(t, '14-tezgah-capraz-teklif-sepet');
    await t.pumpWidget(const SizedBox());
    d.ajan?.dispose();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(seconds: 30));
  }, skip: _dizin == null);

  // ALT KATEGORİ (web 0.38.77 tasarım C): ana kategori solda, alt kategoriler çip şeridi + başlıklı bölümler.
  // ALTKAT_KATALOG verilirse gerçek katalog (yerel karşılaştırma), yoksa sentetik iki seviyeli menü.
  for (final (ad, boyut) in [('masaustu', const Size(1440, 900)), ('tablet', const Size(1024, 768))]) {
    testWidgets('tezgah-altkat $ad', (t) async {
      await _boyut(t, boyut);
      final dosya = Platform.environment['ALTKAT_KATALOG'];
      final katalog = dosya != null ? File(dosya).readAsStringSync() : jsonEncode(() {
        final kat = [
          {'id': 1, 'name': 'Sıcaklar', 'parent_id': null}, {'id': 2, 'name': 'Soğuklar', 'parent_id': null}, {'id': 3, 'name': 'Gıda', 'parent_id': null},
          {'id': 11, 'name': 'Sıcak Kahveler', 'parent_id': 1}, {'id': 21, 'name': 'Soğuk Kahveler', 'parent_id': 2},
          {'id': 22, 'name': 'Soğuk İçecekler', 'parent_id': 2}, {'id': 23, 'name': 'Frozenler', 'parent_id': 2}, {'id': 31, 'name': 'Tatlılar', 'parent_id': 3},
        ];
        var id = 100;
        final ur = <Map<String, dynamic>>[];
        for (final (k, n, onek) in [(11, 6, 'Latte'), (21, 9, 'Ice Latte'), (22, 7, 'Limonata'), (23, 5, 'Frozen'), (3, 4, 'Tost'), (31, 5, 'Cheesecake')]) {
          for (var i = 1; i <= n; i++) {
            ur.add({'id': id++, 'name': '$onek $i', 'category_id': k, 'price_minor': 15000 + i * 1000, 'is_available': true, 'variants': [], 'option_groups': [], 'eklenme_adedi': 0});
          }
        }
        return {'categories': kat, 'products': ur};
      }());
      final d = await _durum(oturumDegis: {
        'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
      }, ek: {
        '/api/v1/orders/catalog': katalog,
        '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 1}),
        '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 1, 'siparisler': []}),
        '/api/v1/tezgah/sepetler': jsonEncode({'surum': 0, 'max': 3, 'sepetler': []}),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
      await _bekle(t);
      await t.tap(find.text('Soğuklar').first);
      await _bekle(t);
      expect(find.text('Tümü'), findsWidgets);
      expect(find.text('Soğuk Kahveler'), findsWidgets);
      await _yaz(t, '14-tezgah-altkat-soguklar-$ad');
      await t.tap(find.text('Frozenler').first);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await _bekle(t);
      await _yaz(t, '14-tezgah-altkat-frozen-$ad');
      // Elle kaydırma: görünen bölümün çipi seçili olur, başlık yapışık kalır.
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, -500));
      await _bekle(t);
      await _yaz(t, '14-tezgah-altkat-kaydir-$ad');
      // Arama tüm menüde: şerit gizlenir.
      await t.enterText(find.byType(TextField).first, 'lim');
      await _bekle(t);
      await _yaz(t, '14-tezgah-altkat-ara-$ad');
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }

  for (final (fad, fboyut) in [('genis', const Size(1440, 900)), ('telefon', const Size(400, 860))]) {
  testWidgets('tezgah-fire $fad', (t) async {
    await _boyut(t, fboyut);
    final d = await _durum(oturumDegis: {
      'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
      'yetkiler': ['catalog.view', 'orders.create', 'orders.view', 'payments.take', 'stock.waste'],
    }, ek: {
      '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 42}),
      '/api/v1/tezgah/stok': jsonEncode({'acik': true, 'kalemler': []}),
      '/api/v1/fire/secenekler': jsonEncode({
        'urunler': [
          for (final (i, ad, kat) in [(1, 'Caffè Latte', 'Espresso Bar'), (2, 'Cappuccino', 'Espresso Bar'), (3, 'Iced Latte', 'Soğuk Kahveler'), (4, 'Brownie', 'Tatlılar'), (5, 'Americano', 'Espresso Bar'), (6, 'Mocha Frappe', 'Frappe & Frozen')])
            {'id': i, 'ad': ad, 'receteli': true, 'barkod': null, 'tartili': false, 'kategori': kat, 'gorsel': null,
             'boylar': i == 4 ? [] : [{'id': i * 10 + 1, 'ad': 'Küçük'}, {'id': i * 10 + 2, 'ad': 'Orta'}, {'id': i * 10 + 3, 'ad': 'Büyük'}],
             'gruplar': i == 4 ? [] : [{'id': 9, 'ad': 'Servis · sıcak', 'coklu': false, 'secenekler': [{'id': 91, 'ad': 'Fincanda', 'stoklu': false, 'varsayilan': false}, {'id': 92, 'ad': 'Karton bardakta', 'stoklu': true, 'varsayilan': true}]}]},
        ],
        'malzemeler': [{'id': 1, 'ad': 'Karton bardak orta', 'birim': 'adet', 'alt_birim': null, 'alt_carpan': null, 'stok_milli': 497000, 'maliyet_minor': 350}],
        'kategoriler': ['Espresso Bar', 'Soğuk Kahveler', 'Frappe & Frozen', 'Tatlılar'],
        'sebepler': [for (final (k, l) in [('hatali_uretim', 'Hatalı yapıldı'), ('dokuldu', 'Döküldü / düştü'), ('kirildi', 'Kırıldı / hasar'), ('bozuldu', 'Bozuldu'), ('skt', 'Son kullanma tarihi geçti'), ('musteri_iade', 'Müşteri beğenmedi / iade')]) {'value': k, 'label': l}],
      }),
      '/api/v1/fire/onizle': jsonEncode({
        'satirlar': [
          {'ad': 'Espresso çekirdeği', 'miktar_milli': 18, 'birim': 'kg', 'maliyet_minor': 1980},
          {'ad': 'Süt', 'miktar_milli': 280, 'birim': 'lt', 'maliyet_minor': 1260},
          {'ad': 'Karton bardak orta', 'miktar_milli': 1000, 'birim': 'adet', 'maliyet_minor': 350},
          {'ad': 'Bardak kapağı', 'miktar_milli': 1000, 'birim': 'adet', 'maliyet_minor': 120},
        ],
        'maliyet_minor': 3710, 'recetesiz': false,
      }),
    });
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
    await _bekle(t);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    await _yaz(t, '14-tezgah-fire-dugme-$fad');
    await t.tap(find.byIcon(Icons.delete_outline_rounded), warnIfMissed: false);
    await _bekle(t);
    await _yaz(t, '14-tezgah-fire-cekmece-$fad');
    await t.tap(find.text('Caffè Latte').first);
    await _bekle(t);
    await _yaz(t, '14-tezgah-fire-urun-$fad');
    await t.pumpWidget(const SizedBox());
    d.ajan?.dispose();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(seconds: 30));
  }, skip: _dizin == null);
  }

  // TEZGAH + EKRAN YÖNETİMİ: küçük ekranda 3 sütun / büyük kart / görselsiz.
  testWidgets('tezgah-ekran-duzeni', (t) async {
    await _boyut(t, posbank);
    final d = await _durum(oturumDegis: {
      'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
      'ayarlar': {
        'ekran_duzeni': {
          'turler': {'kucuk': {'sutun': 3, 'boyut': 'buyuk', 'gorsel': 'gizle'}},
          'sinirlar': {'kucuk': {'min': 0, 'max': 1279}},
        },
      },
    }, ek: {
      '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 42}),
      '/api/v1/tezgah/yazici': jsonEncode({'yazicilar': [], 'ayarYetkisi': true, 'etiketDestekli': true, 'isletme': 'Demo Kafe'}),
      '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 42, 'siparisler': []}),
    });
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
    await _bekle(t);
    await _yaz(t, '14-tezgah-ekran-duzeni');
    await t.pumpWidget(const SizedBox());
    d.ajan?.dispose();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(seconds: 30));
  }, skip: _dizin == null);

  // TEZGAH PENCERELERİ (web birebir): düzenle modu, ürünü düzenle, ek ürünler,
  // fiş ve etiket paneli (örnek kâğıtlar), sipariş fiş/etiket önizlemesi.
  testWidgets('tezgah-pencereler', (t) async {
    await _boyut(t, const Size(1280, 800));
    final kat = (jsonDecode(_veri('katalog')) as Map).cast<String, dynamic>();
    for (final p in (kat['products'] as List).cast<Map>()) {
      // Az seçenekli + buz gruplu (Ice Americano örneği): pencere sabit boyda kalmalı.
      if (p['name'] == 'Americano') {
        p['variants'] = [
          {'id': 9101, 'name': 'Orta', 'price_minor': 12000, 'is_default': true},
          {'id': 9102, 'name': 'Büyük', 'price_minor': 14000, 'is_default': false},
        ];
        p['option_groups'] = [
          {'id': 90, 'name': 'Buz', 'selection_type': 'single', 'is_required': false, 'max_select': 1, 'options': [
            {'id': 901, 'name': 'Normal buz', 'price_minor': 0, 'is_default': true}, {'id': 902, 'name': 'Az buz', 'price_minor': 0}, {'id': 903, 'name': 'Bol buz', 'price_minor': 0}, {'id': 904, 'name': 'Buzsuz', 'price_minor': 0},
          ]},
          {'id': 91, 'name': 'Ekstra shot', 'selection_type': 'single', 'is_required': false, 'max_select': 1, 'options': [
            {'id': 911, 'name': '+1 shot espresso', 'price_minor': 3000},
          ]},
        ];
      }
      if (p['name'] == 'Latte') {
        p['variants'] = [
          {'id': 9001, 'name': 'Küçük', 'price_minor': 11000, 'is_default': false},
          {'id': 9002, 'name': 'Orta', 'price_minor': 13500, 'is_default': true},
          {'id': 9003, 'name': 'Büyük', 'price_minor': 15500, 'is_default': false},
        ];
        p['option_groups'] = [
          {'id': 77, 'name': 'Süt seçimi', 'selection_type': 'single', 'is_required': true, 'min_select': 0, 'max_select': 1, 'options': [
            {'id': 770, 'name': 'Normal süt', 'price_minor': 0, 'is_default': true}, {'id': 773, 'name': 'Laktozsuz süt', 'price_minor': 1500},
            {'id': 771, 'name': 'Yulaf sütü', 'price_minor': 2500}, {'id': 772, 'name': 'Badem sütü', 'price_minor': 2500}, {'id': 774, 'name': 'Hindistan cevizi sütü', 'price_minor': 2500},
          ]},
          {'id': 79, 'name': 'Ekstra shot', 'selection_type': 'single', 'is_required': false, 'max_select': 1, 'options': [
            {'id': 791, 'name': '+1 shot espresso', 'price_minor': 3000}, {'id': 792, 'name': '+2 shot espresso', 'price_minor': 5500},
          ]},
          {'id': 78, 'name': 'Şurup', 'selection_type': 'multiple', 'is_required': false, 'max_select': 3, 'options': [
            {'id': 781, 'name': 'Vanilya', 'price_minor': 2000}, {'id': 782, 'name': 'Karamel', 'price_minor': 2000}, {'id': 783, 'name': 'Fındık', 'price_minor': 2000},
            {'id': 784, 'name': 'Beyaz çikolata', 'price_minor': 2000}, {'id': 785, 'name': 'Şekersiz vanilya', 'price_minor': 2000},
          ]},
          {'id': 80, 'name': 'Sos ve krema', 'selection_type': 'multiple', 'is_required': false, 'max_select': 4, 'options': [
            {'id': 801, 'name': 'Krem şanti', 'price_minor': 2000}, {'id': 802, 'name': 'Karamel sos', 'price_minor': 1500},
            {'id': 803, 'name': 'Çikolata sos', 'price_minor': 1500}, {'id': 804, 'name': 'Tarçın', 'price_minor': 0},
          ]},
        ];
      }
    }
    final d = await _durum(oturumDegis: {
      'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
      'yetkiler': ['catalog.view', 'catalog.update', 'catalog.change_price', 'orders.create', 'orders.view', 'payments.take'],
    }, ek: {
      '/api/v1/orders/catalog': jsonEncode(kat),
      '/api/v1/tezgah/ayarlar': jsonEncode({
        'yontemler': [{'k': 'cash', 'ad': 'Nakit'}, {'k': 'credit_card', 'ad': 'Kredi kartı'}],
        'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 42,
      }),
      '/api/v1/tezgah/yazici': jsonEncode({
        'yazicilar': [
          {'id': 1, 'ad': 'Kasa yazıcısı', 'istasyon': 'Kasa', 'fis': true, 'hazirlik': false, 'etiket': 0, 'genislik': 80},
          {'id': 2, 'ad': 'Etiket (Xprinter)', 'istasyon': 'Bar', 'fis': false, 'hazirlik': false, 'etiket': 2, 'genislik': 58},
        ],
        'ayarYetkisi': true, 'etiketDestekli': true, 'isletme': 'Demo Kafe',
      }),
      '/api/v1/tezgah/ekler': jsonEncode({'gruplar': [
        {'id': 77, 'ad': 'Süt seçimi', 'urunler': ['Latte', 'Cappuccino', 'Flat White', 'Mocha'], 'secenekler': [
          {'id': 771, 'ad': 'Yulaf sütü', 'fiyat_minor': 2000, 'aktif': true}, {'id': 772, 'ad': 'Badem sütü', 'fiyat_minor': 2500, 'aktif': false}, {'id': 773, 'ad': 'Laktozsuz', 'fiyat_minor': 0, 'aktif': true},
        ]},
        {'id': 78, 'ad': 'Şurup', 'urunler': ['Latte'], 'secenekler': [
          {'id': 781, 'ad': 'Karamel', 'fiyat_minor': 1500, 'aktif': true}, {'id': 782, 'ad': 'Vanilya', 'fiyat_minor': 1500, 'aktif': true},
        ]},
      ]}),
      '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 42, 'siparisler': [
        {'id': 1, 'no': 41, 'baslik': 'Sipariş #41 · Elif', 'musteri': 'Elif', 'not': null, 'durum': 'hazir', 'odendi': true, 'toplam_minor': 18500, 'saat': '09:12', 'dakika': 3,
         'kalemler': [{'id': 1, 'ad': 'Caffè Latte', 'adet': 1, 'durum': 'ready', 'detay': 'Büyük · Yulaf sütü', 'not': 'Az sıcak'}]},
      ]}),
      '/api/v1/tezgah/1/onizleme': jsonEncode({
        'fis': {'business': 'DEMO KAFE', 'branch': 'Merkez', 'title': 'Sipariş #41 · Elif', 'time': '04.12.2026 09:12',
          'lines': [{'name': '1x Caffè Latte (Büyük)', 'amount': '185,00 TL'}], 'totals': [{'label': 'TOPLAM', 'value': '185,00 TL', 'big': true}],
          'payments': [{'label': 'Kart', 'value': '185,00 TL'}], 'footer': ['Afiyet olsun']},
        'etiketler': [{'no': 'SİPARİŞ #41', 'count': '1/1', 'customer': 'Elif', 'name': 'Caffè Latte', 'detail': 'Büyük · Yulaf sütü', 'note': 'Az sıcak', 'orderNote': null, 'business': 'Demo Kafe', 'time': '09:12'}],
        'hazirlik': [{'yazici': 'Bar', 'veri': {'business': 'Demo Kafe', 'station': 'BARİSTA', 'orderNo': 41, 'time': '09:12', 'destination': 'Sipariş #41 · Elif', 'serviceType': 'Gel-al',
          'lines': [{'qty': 1, 'name': 'Caffè Latte', 'variant': 'Büyük', 'options': ['Yulaf sütü'], 'note': 'Az sıcak'}], 'note': null}}],
      }),
    });
    await t.runAsync(d.oturumuYenile);
    await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
    await _bekle(t);
    await _yaz(t, '15-tezgah-kob');

    // Seçim penceresi (web tzp birebir): Latte → boy + özel istek + gruplar.
    await t.tap(find.text('Latte').first);
    await _bekle(t);
    await t.tap(find.byKey(const ValueKey('tz-sec-782')));
    await t.tap(find.text('Az buzlu'));
    await _bekle(t);
    await _yaz(t, '15-tezgah-secim');
    await t.tap(find.byTooltip('Kapat').last);
    await _bekle(t);
    await t.tap(find.text('Americano').first);
    await _bekle(t);
    await _yaz(t, '15-tezgah-secim-az');
    await t.tap(find.byTooltip('Kapat').last);
    await _bekle(t);
    await t.tap(find.text('Latte').first);
    await _bekle(t);
    await t.tap(find.byKey(const ValueKey('tz-sec-782')));
    await _bekle(t);
    await t.tap(find.byKey(const ValueKey('tz-secim-ekle')));
    await _bekle(t);
    await _yaz(t, '15-tezgah-secim-sepet');

    await t.tap(find.byTooltip('Ürün, fiyat ve ek ürünleri düzenle'));
    await _bekle(t);
    await _yaz(t, '15-tezgah-duzenle-modu');

    await t.tap(find.text('Latte').first, warnIfMissed: false);
    await _bekle(t);
    await _yaz(t, '15-tezgah-urun-duzenle');
    await t.tap(find.text('Vazgeç'));
    await _bekle(t);

    await t.tap(find.text('Ek ürünler · şurup · süt · shot'));
    await _bekle(t);
    await _yaz(t, '15-tezgah-ek-urunler');
    await t.tap(find.byTooltip('Kapat').last);
    await _bekle(t);

    await t.tap(find.byTooltip('Fiş ve etiket — yazıcı, önizleme'));
    await _bekle(t);
    await _yaz(t, '15-tezgah-fis-etiket');
    await t.tap(find.byIcon(Icons.close_rounded).last);
    await _bekle(t);

    await t.tap(find.byKey(const ValueKey('sepet-siparisler')).first);
    await _bekle(t);
    await t.tap(find.text('Fiş · etiket').first);
    await _bekle(t);
    await _yaz(t, '15-tezgah-onizleme');

    await t.pumpWidget(const SizedBox());
    d.ajan?.dispose();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(seconds: 30));
  }, skip: _dizin == null);

  // Müşteri ekranı boyutu: MUSTERI_BOYUT=1024x768 ile ikinci ekran ölçüleri denenir.
  final meB = (Platform.environment['MUSTERI_BOYUT'] ?? '1280x720').split('x').map(double.parse).toList();
  final meBoyut = Size(meB[0], meB[1]);
  // MÜŞTERİ EKRANI (web Panel/MusteriEkran birebir): sipariş + bekleme + teşekkür.
  for (final (ad, veri) in [
    ('siparis', {
      'durum': 'siparis', 'marka': 'Demo Kafe', 'baslik': 'Elif',
      'kalemler': [
        {'ad': 'Caffè Latte', 'varyant': 'Büyük · Yulaf sütü', 'adet': 2, 'birim_fiyat_minor': 18500, 'tutar_minor': 37000, 'not': 'Az sıcak'},
        {'ad': 'San Sebastian', 'adet': 1, 'birim_fiyat_minor': 21000, 'tutar_minor': 21000},
        {'ad': 'Su', 'adet': 1, 'birim_fiyat_minor': 2000, 'tutar_minor': 2000, 'ikram': true},
      ],
      'ara_toplam_minor': 58000, 'indirim_minor': 0, 'toplam_minor': 58000, 'odenen_minor': 0, 'kalan_minor': 58000,
    }),
    // 2026-12-15: sunucu şablonu (gece) + HH/indirim/sadakat — tema jetonları uygulamaya kendiliğinden gelir.
    ('siparis-gece', {
      'durum': 'siparis', 'marka': 'Demo Kafe', 'baslik': 'Masa 4',
      'kalemler': [
        {'ad': 'Caffè Latte', 'adet': 2, 'birim_fiyat_minor': 15000, 'tutar_minor': 30000, 'liste_tutar_minor': 37000, 'etiket': 'HH'},
        {'ad': 'Cheesecake', 'adet': 1, 'birim_fiyat_minor': 21000, 'tutar_minor': 21000},
      ],
      'ara_toplam_minor': 58000, 'hh_minor': 7000, 'indirim_minor': 2000, 'toplam_minor': 49000, 'odenen_minor': 0, 'kalan_minor': 49000,
      'sadakat': {'uye_adi': 'Elif Y.', 'bakiye_metni': '120 puan', 'kazanim': [{'kart': 'Kahve kartı', 'metin': '7/10'}]},
      'ek': {'tema': {'sablon': 'gece', 'renk': {'zemin': '#0b1020', 'kart': '#151b2e', 'ink': '#f1f5f9', 'ikinci': '#a7b0c4', 'soluk': '#7c859b', 'cizgi': '#232b44', 'ayrac': '#1d2439', 'marka': '#a78bfa', 'marka_acik': '#2a2552', 'son_kalem': '#1f1d3d', 'toplam_zemin': '#5b4bdb', 'bulut_1': '#312e81', 'bulut_2': '#064e3b'}}},
    }),
    ('bos', {'durum': 'bos', 'marka': 'Demo Kafe'}),
    ('markasiz', {'durum': 'bos'}),
    ('tesekkur', {'durum': 'odendi', 'marka': 'Demo Kafe', 'toplam_minor': 58000}),
    // 2026-12-19: SADAKAT QR — üye yokken QR kartı; bağlanınca maskeli ad + damga ızgarası; ödeme sonrası güncel ızgara.
    ('sadakat-qr', {
      'durum': 'siparis', 'marka': 'Demo Kafe',
      'kalemler': [{'ad': 'Iced Latte', 'varyant': 'Orta', 'adet': 1, 'birim_fiyat_minor': 19000, 'tutar_minor': 19000}],
      'ara_toplam_minor': 19000, 'indirim_minor': 0, 'toplam_minor': 19000, 'odenen_minor': 0, 'kalan_minor': 19000,
      'sadakat_qr': {'url': 'https://bambumpos.com/sadakat-qr/oRnEkKoD0123456789abcdefABCDEF01', 'bitis': DateTime.now().add(const Duration(minutes: 9)).millisecondsSinceEpoch, 'program': '8 kahveye 1 kahve hediye'},
    }),
    ('sadakat-bagli', {
      'durum': 'siparis', 'marka': 'Demo Kafe',
      'kalemler': [{'ad': 'Iced Latte', 'varyant': 'Orta', 'adet': 1, 'birim_fiyat_minor': 19000, 'tutar_minor': 19000}],
      'ara_toplam_minor': 19000, 'indirim_minor': 0, 'toplam_minor': 19000, 'odenen_minor': 0, 'kalan_minor': 19000,
      'sadakat': {
        'uye_adi': 'Deniz Mavi', 'bakiye_metni': null,
        'kazanim': [{'kart': 'Kahve kartı', 'metin': '+1 damga'}],
        'kartlar': [{'ad': 'Kahve kartı', 'damga': 5, 'hedef': 8, 'artis': 1}, {'ad': 'Tatlı kartı', 'damga': 2, 'hedef': 5, 'artis': 0}],
      },
    }),
    ('sadakat-tesekkur', {
      'durum': 'odendi', 'marka': 'Demo Kafe', 'toplam_minor': 19000,
      'sadakat': {'uye_adi': 'Deniz Mavi', 'kazanim': [], 'kartlar': [{'ad': 'Kahve kartı', 'damga': 6, 'hedef': 8, 'artis': 1}, {'ad': 'Tatlı kartı', 'damga': 5, 'hedef': 5, 'artis': 0}], 'islendi': true},
    }),
    // 2026-12-14: boşta reklam (alt bilgi şeridiyle) — görsel ağdan gelmez, yerleşim denetlenir.
    ('reklam-serit', {
      'durum': 'bos', 'marka': 'Demo Kafe', 'ayar': {'karsilama': 'Hoş geldiniz'},
      'ek': {
        'reklam': {'acik': true, 'gecikme_sn': 0, 'yerlesim': 'serit', 'medya': [{'tur': 'gorsel', 'url': 'https://ornek.invalid/a.png', 'sure_ms': 8000}]},
        'gorseller': <String, String>{},
      },
    }),
    // 2026-12-22 v5 Kurumsal şablon (duzen: kavis) — karşılama / sipariş / ödendi.
    for (final (kd, v) in [
      ('karsilama', <String, dynamic>{'durum': 'bos', 'kalemler': <Object>[]}),
      ('siparis', <String, dynamic>{
        'durum': 'siparis', 'siparis_no': 42,
        'kalemler': [
          {'ad': 'Latte', 'varyant': 'Büyük · Yulaf sütü', 'adet': 1, 'birim_fiyat_minor': 17000, 'tutar_minor': 17000},
          {'ad': 'Brownie', 'varyant': 'Sıcak servis', 'adet': 1, 'birim_fiyat_minor': 23000, 'tutar_minor': 23000},
          {'ad': 'Çay', 'varyant': 'İnce belli', 'adet': 2, 'birim_fiyat_minor': 3500, 'tutar_minor': 7000},
          {'ad': 'Ice Americano', 'varyant': 'Orta · Ekstra shot', 'adet': 1, 'birim_fiyat_minor': 17000, 'tutar_minor': 17000},
        ],
        'ara_toplam_minor': 64000, 'indirim_minor': 4000, 'toplam_minor': 60000, 'odenen_minor': 0, 'kalan_minor': 60000,
        'sadakat': {'uye_adi': 'Ayşe Yılmaz', 'kartlar': [{'ad': 'Kahve kartı', 'damga': 7, 'hedef': 10, 'artis': 1}]},
      }),
      ('odendi', <String, dynamic>{
        'durum': 'odendi', 'siparis_no': 42, 'odeme_yontemi': 'Kart', 'kalemler': <Object>[], 'toplam_minor': 60000, 'ara_toplam_minor': 60000,
        'indirim_minor': 0, 'odenen_minor': 60000, 'kalan_minor': 0,
        'sadakat': {'uye_adi': 'Ayşe Yılmaz', 'islendi': true, 'kartlar': [{'ad': 'Kahve kartı', 'damga': 8, 'hedef': 10, 'artis': 1}]},
      }),
    ])
      ('kavis-$kd', {
        ...v,
        'marka': 'Örnek Kafe', 'ayar': {'karsilama': 'Hoş geldiniz', 'tesekkur': 'Teşekkürler!'},
        'kunye': {'sube': 'Merkez şube', 'kasa': 'Kasa 1', 'kasiyer': 'Hamza'},
        'ek': {
          'tema': {'sablon': 'pin', 'duzen': 'kavis', 'goster': {'konfeti': false}, 'yazi': {'kampanya': '10 kahveye 1 kahve bizden', 'kampanya_alt': 'Sadakat kartınızı sorun'}},
          'gorseller': <String, String>{},
        },
      }),
    // 2026-12-20 çapraz satış: seçenek penceresi açıkken (sepet boş) öneri katmanı, biri seçili.
    ('capraz-pencere', {
      'durum': 'bos', 'kalemler': <Object>[], 'marka': 'Demo Kafe', 'ayar': {'karsilama': 'Hoş geldiniz'},
      'oneri_pencere': {
        'tetik': {'ad': 'Çay', 'fiyat_minor': 7000},
        'oneriler': [
          {'urun_id': 1, 'ad': 'Sweet cookie', 'fiyat_minor': 8000, 'secili': true},
          {'urun_id': 2, 'ad': 'Sade Cookie', 'fiyat_minor': 10000, 'secili': false},
          {'urun_id': 3, 'ad': 'Çikolatalı Cookie', 'fiyat_minor': 10000, 'secili': true},
        ],
      },
    }),
    // Sepet altı tek öneri (ürün doğrudan eklendi).
    ('capraz-sepet', {
      'durum': 'siparis', 'marka': 'Demo Kafe', 'ayar': {'karsilama': 'Hoş geldiniz'},
      'kalemler': [{'ad': 'Su', 'adet': 1, 'birim_fiyat_minor': 3000, 'tutar_minor': 3000}],
      'ara_toplam_minor': 3000, 'indirim_minor': 0, 'toplam_minor': 3000, 'odenen_minor': 0, 'kalan_minor': 3000,
      'oneri': {'ad': 'Sade Cookie', 'fiyat_minor': 10000, 'urun_id': 2},
    }),
    // Çapraz kampanya (web 0.38.86): kampanyalı satır + "Kampanya indirimi" + teklifli tek öneri.
    ('capraz-kampanya', {
      'durum': 'siparis', 'marka': 'Demo Kafe', 'ayar': {'karsilama': 'Hoş geldiniz'},
      'kalemler': [
        {'ad': 'Latte', 'varyant': 'SÜT', 'adet': 1, 'birim_fiyat_minor': 17000, 'tutar_minor': 17000},
        {'ad': 'Tiramisu', 'varyant': 'EKSTRA SHOT', 'adet': 1, 'birim_fiyat_minor': 27500, 'tutar_minor': 24500, 'liste_tutar_minor': 27500, 'etiket': 'Kampanya'},
      ],
      'ara_toplam_minor': 44500, 'indirim_minor': 0, 'hh_minor': 0, 'capraz_minor': 3000, 'toplam_minor': 41500, 'odenen_minor': 0, 'kalan_minor': 41500,
      'oneri': {'ad': 'Brownie', 'fiyat_minor': 20000, 'eski_fiyat_minor': 23000, 'teklif_metin': 'Latte yanında Brownie ₺200', 'urun_id': 5},
    }),
  ]) {
    testWidgets('musteri-ekrani $ad', (t) async {
      await _boyut(t, meBoyut);
      await t.pumpWidget(RepaintBoundary(key: _sinir, child: MusteriEkraniUygulamasi(ilkVeri: veri)));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 900));
      await _yaz(t, '16-musteri-ekrani-$ad');
      await t.pumpWidget(const SizedBox()); // reklam zamanlayıcıları kapanır
    }, skip: _dizin == null);
  }

  // ÇAPRAZ SATIŞ v2 öneri sahnesi (web 0.38.84): yatay/dikey ekran + teklif.
  for (final (ad, boyut, teklif) in [
    ('1920', const Size(1920, 1080), false),
    ('1366', const Size(1366, 768), false),
    ('dikey', const Size(1080, 1920), false),
    ('teklif-1920', const Size(1920, 1080), true),
    ('teklif-dikey', const Size(1080, 1920), true),
  ]) {
    testWidgets('musteri-ekrani-capraz-v2 $ad', (t) async {
      await _boyut(t, boyut);
      final veri = {
        'durum': 'bos', 'kalemler': <Object>[], 'marka': 'Cofil Coffee', 'ayar': {'karsilama': 'Hoş geldiniz'},
        'oneri_pencere': {
          'tetik': {'ad': 'Çay', 'fiyat_minor': 7000},
          'oneriler': [
            {'urun_id': 1, 'ad': teklif ? 'Sandviç' : 'Sweet cookie', 'fiyat_minor': teklif ? 25000 : 8000, 'secili': true,
              if (teklif) 'teklif': {'tur': 'indirim', 'rozet': 'FIRSAT', 'metin': 'Çayın yanında 200 ₺', 'eski_fiyat_minor': 25000, 'yeni_fiyat_minor': 20000}},
            {'urun_id': 2, 'ad': 'Sade Cookie', 'fiyat_minor': 10000, 'secili': false,
              if (teklif) 'teklif': {'tur': 'ikram', 'rozet': 'İKRAM', 'metin': 'Bugüne özel ikram!', 'eski_fiyat_minor': 10000, 'yeni_fiyat_minor': 0}},
            {'urun_id': 3, 'ad': 'Çikolatalı Cookie', 'fiyat_minor': 10000, 'secili': true},
          ],
        },
      };
      await t.pumpWidget(RepaintBoundary(key: _sinir, child: MusteriEkraniUygulamasi(ilkVeri: veri)));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
      await _yaz(t, '16-musteri-ekrani-capraz-v2-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

  // HIZLI SATIŞ (web Panel/HizliSatis birebir): demo bakkal / kuruyemişçi gerçek
  // yanıtlarıyla (test/veri/hs_*), görseller dosyadan (hs_gorsel_yardim.dart).
  for (final (ad, boyut, tur) in [
    ('posbank', posbank, 'market'),
    ('genis', const Size(1366, 800), 'market'),
    ('telefon', const Size(400, 860), 'market'),
    ('kuruyemis', const Size(1366, 800), 'kuruyemisci'),
  ]) {
    testWidgets('hizli-satis $ad', (t) async {
      await _boyut(t, boyut);
      final kuru = tur == 'kuruyemisci';
      final dosya = kuru ? 'kuruyemis' : 'bakkal';
      final katalog = jsonDecode(_veri('hs_${dosya}_katalog')) as Map<String, dynamic>;
      final urunler = (katalog['urunler'] as List).cast<Map<String, dynamic>>();
      // Gerçekçi durumlar: biri stokta yok, biri satışta değil, biri SKT'si geçmiş / yaklaşmış, biri zararına.
      if (!kuru) {
        urunler.firstWhere((u) => u['ad'] == 'Yoğurt 1 kg')['stok'] = 0;
        urunler.firstWhere((u) => u['ad'] == 'Un 2 kg')['satista'] = false;
        urunler.firstWhere((u) => u['ad'] == 'Süt 1 L')['alis_minor'] = 3600;
        katalog['skt'] = [
          {'urun_id': 1718, 'gun': 2, 'skt': '07.12.2026', 'kalan': '6', 'lot': 'L12'},
          {'urun_id': 1719, 'gun': -1, 'skt': '04.12.2026', 'kalan': '2', 'lot': 'P7'},
        ];
      }
      final d = await _durum(oturumDegis: {
        'isletme_turu': {'tur': tur, 'akis': 'hizli_satis'},
      }, ek: {
        '/api/v1/hizli-satis/ayarlar': _veri('hs_${dosya}_ayarlar'),
        '/api/v1/hizli-satis/katalog': jsonEncode(katalog),
      });
      await t.runAsync(d.oturumuYenile);
      await hsGorselleriYukle(t);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: HizliSatisEkrani())));
      await _bekle(t);
      await _yaz(t, '15-hizli-$ad-0panel');
      await t.tap(find.text('Tümü').first);
      await _bekle(t);
      await _yaz(t, '15-hizli-$ad-1tumu');
      if (kuru) {
        // Tutarla (₺): 50 liralık fındık.
        await t.tap(find.text('Fındık İçi').first);
        await _bekle(t);
        await _yaz(t, '15-hizli-tarti-$ad-gram');
        await t.tap(find.text('Tutar ₺'));
        await _bekle(t);
        await t.enterText(find.byType(TextField).last, '50');
        await _bekle(t);
        await _yaz(t, '15-hizli-tarti-$ad-tl');
        await t.tap(find.textContaining('Sepete ekle').last);
        await _bekle(t);
        // Gramla 250 g leblebi (hazır gramaj).
        await t.tap(find.text('Sarı Leblebi').first);
        await _bekle(t);
        await t.tap(find.text('250 g').first);
        await _bekle(t);
        await t.tap(find.textContaining('Sepete ekle').last);
        await _bekle(t);
        await _yaz(t, '15-hizli-$ad');
      } else {
        // Barkodla süt (2 adet, zararına), dokunarak ekmek ve kola.
        await t.enterText(find.byType(TextField).first, '2*8690000020133');
        await t.testTextInput.receiveAction(TextInputAction.done);
        await _bekle(t);
        // Telefonda ızgara tembel çizilir: adla arayıp Enter (tek eşleşme sepete gider).
        Future<void> ekle(String urun) async {
          if (ad == 'telefon') {
            await t.enterText(find.byType(TextField).first, urun);
            await t.testTextInput.receiveAction(TextInputAction.done);
          } else {
            await t.tap(find.text(urun).first);
          }
          await _bekle(t);
        }

        await ekle('Ekmek');
        await ekle('Kola 1 L');
        // Tartılı ürün: pencere.
        await ekle('Beyaz Peynir');
        await t.enterText(find.byType(TextField).last, '1,250');
        await t.tap(find.text('Dara (kap / poşet)'));
        await _bekle(t);
        await t.tap(find.textContaining('Kese kağıdı (küçük)').first);
        await _bekle(t);
        await _yaz(t, '15-hizli-tarti-$ad');
        await t.tap(find.textContaining('Sepete ekle').last);
        await _bekle(t);
        await _yaz(t, '15-hizli-$ad');
        if (ad == 'telefon') {
          await t.tap(find.textContaining('Sepet ·').first);
          await _bekle(t);
          await _yaz(t, '15-hizli-$ad-sepet');
        }
        await t.tap(find.text('Parçalı').last);
        await _bekle(t);
        await _yaz(t, '15-hizli-parcali-$ad');
        if (ad == 'genis') {
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await _bekle(t);
          await t.tap(find.text('NAKİT').first);
          await _bekle(t);
          await _yaz(t, '15-hizli-nakit-$ad');
        }
      }
      await t.pumpWidget(const SizedBox());
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 30));
    }, skip: _dizin == null);
  }


  // 2026-12-16: tezgâh logo kartı canlı — parıltı ortası, nefes, dönen karşılama.
  testWidgets('logo-canli', (t) async {
    await _boyut(t, const Size(460, 120));
    CanliLogoKarti.testteCanli = true;
    addTearDown(() => CanliLogoKarti.testteCanli = false);
    final logo = Container(width: 64, height: 64, color: const Color(0x2EFFFFFF), alignment: Alignment.center,
        child: const Text('B', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)));
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: temaKur(),
      home: Scaffold(body: Padding(padding: const EdgeInsets.all(20), child: RepaintBoundary(key: _sinir, child: CanliLogoKarti(isim: 'BamBumPOS Demo Kafe', kare: 64, logo: logo)))),
    ));
    for (final (ms, ad) in [(0, 'a'), (900, 'b'), (1200, 'c'), (4500, 'd'), (220, 'e'), (2000, 'f')]) {
      await t.pump(Duration(milliseconds: ms));
      await _yaz(t, '17-logo-canli-$ad');
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  }, skip: _dizin == null);

  // 2026-12-16: müşteri ekranı karşılama v5 — sahne kareleri (açılış, dalga, başlık dönüşü).
  testWidgets('musteri-karsilama', (t) async {
    await _boyut(t, const Size(1280, 720));
    await t.pumpWidget(RepaintBoundary(
        key: _sinir,
        child: MusteriEkraniUygulamasi(ilkVeri: const {'durum': 'bos', 'marka': 'Cofil Kafe', 'ayar': {'karsilama': 'Hoş geldiniz'}})));
    for (final (ms, ad) in [(250, 'a'), (900, 'b'), (2600, 'c'), (6200, 'd'), (700, 'e')]) {
      await t.pump(Duration(milliseconds: ms));
      await _yaz(t, '18-karsilama-$ad');
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  }, skip: _dizin == null);


  // ÖZEL GÜN TEMASI (2026-12-24): gerçek kabukta üst bölüm + alt şerit (kasa) ve tezgâh;
  // yılbaşı açık / standart. Süs yalnız üst/alt bölümde, çalışma alanı aynen.
  for (final (ad, boyut) in [('1366x768', const Size(1366, 768)), ('1024x768', const Size(1024, 768)), ('390x844', const Size(390, 844))]) {
    for (final tema in [true, false]) {
      final te = tema ? 'yilbasi' : 'standart';
      testWidgets('özel gün kasa kabuk $ad $te', (t) async {
        await _boyut(t, boyut);
        OzelGunSerit.testTema = tema ? PinTemasi.coz(const {'tema': 'yilbasi'}) : PinTemasi.standart;
        addTearDown(() => OzelGunSerit.testTema = null);
        final ham = (jsonDecode(_veri('oturum')) as Map).cast<String, dynamic>();
        final cihaz = Map<String, dynamic>.from(ham['cihaz'] as Map)..['istasyon'] = 'kasa';
        final d = await _durum(oturumDegis: {
          'cihaz': cihaz,
          'yetkiler': [...(ham['yetkiler'] as List), 'payments.take', 'orders.view'],
        }, ek: _kasaVerisi());
        await t.runAsync(d.oturumuYenile);
        // Kabuk (bildirim/senkron döngüleri) yerine aynı üst çubuk + alt şerit doğrudan.
        await t.pumpWidget(_uygulama(d, Scaffold(
          appBar: UstCubuk(baslik: d.oturum!.isletme, altSatir: 'MERKEZ', rozet: 'Kasa', zil: true),
          body: const KasaEkrani(),
          bottomNavigationBar: Builder(builder: (c) => posAltSerit(c, secili: PosEkrani.kasa, git: (_) {})),
        )));
        await _bekle(t);
        await _yaz(t, 'ozelgun-kasa-$ad-$te');
        await t.pumpWidget(const SizedBox());
        d.ajan?.dispose();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await t.pump(const Duration(seconds: 30));
      }, skip: _dizin == null);

      testWidgets('özel gün tezgah kabuk $ad $te', (t) async {
        await _boyut(t, boyut);
        OzelGunSerit.testTema = tema ? PinTemasi.coz(const {'tema': 'yilbasi'}) : PinTemasi.standart;
        addTearDown(() => OzelGunSerit.testTema = null);
        final d = await _durum(oturumDegis: {
          'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
        }, ek: {
          '/api/v1/orders/catalog': _servisliKatalog(),
          '/api/v1/tezgah/ayarlar': jsonEncode({
            'yontemler': [{'k': 'cash', 'ad': 'Nakit'}, {'k': 'credit_card', 'ad': 'Kredi kartı'}],
            'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 42,
          }),
          '/api/v1/tezgah/yazici': jsonEncode({'yazicilar': [], 'ayarYetkisi': true, 'etiketDestekli': true, 'isletme': 'Demo Kafe'}),
          '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 42, 'siparisler': []}),
        });
        await t.runAsync(d.oturumuYenile);
        await t.pumpWidget(_uygulama(d, Scaffold(
          body: const SafeArea(child: TezgahEkrani()),
          bottomNavigationBar: Builder(builder: (c) => posAltSerit(c, secili: PosEkrani.tezgah, git: (_) {})),
        )));
        await _bekle(t);
        await _yaz(t, 'ozelgun-tezgah-$ad-$te');
        await t.pumpWidget(const SizedBox());
        d.ajan?.dispose();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await t.pump(const Duration(seconds: 30));
      }, skip: _dizin == null);
    }
  }

  // ALERJEN ÖNİZLEMESİ (2026-12-30): ALERJEN_KATALOG = Cofil kataloğu (alerjenli ya da değil), AL=1 → müşteri ekranı verisinde alerjen.
  final alKat = Platform.environment['ALERJEN_KATALOG'];
  final alVar = Platform.environment['AL'] == '1';
  List<Map<String, Object>> al(List<String> k) => !alVar ? const [] : [
        for (final c in k)
          {'code': c, 'kind': c == 'glutensiz' ? 'diet' : 'allergen', 'name': c, 'color': const {'gluten': '#f59e0b', 'sut': '#3b82f6', 'yumurta': '#eab308', 'sert-kabuklu': '#a855f7', 'yer-fistigi': '#84cc16', 'soya': '#22c55e', 'glutensiz': '#16a34a'}[c]!},
      ];
  for (final (ad, boyut) in [('1366', const Size(1366, 768)), ('1920', const Size(1920, 1080))]) {
    testWidgets('alerjen secim $ad', (t) async {
      if (alKat == null) return;
      await _boyut(t, boyut);
      final d = await _durum(oturumDegis: {
        'isletme_turu': {'tur': 'kafe_self', 'akis': 'adisyon', 'tezgah': true},
      }, ek: {
        '/api/v1/orders/catalog': File(alKat).readAsStringSync(),
        '/api/v1/tezgah/ayarlar': jsonEncode({'yontemler': [{'k': 'cash', 'ad': 'Nakit'}], 'odeme_yetkisi': true, 'hazirlama_yetkisi': true, 'siradaki_no': 1}),
        '/api/v1/tezgah/aktif': jsonEncode({'siradaki_no': 1, 'siparisler': []}),
        '/api/v1/tezgah/sepetler': jsonEncode({'surum': 0, 'max': 3, 'sepetler': []}),
        '/api/v1/capraz-satis/olay': jsonEncode({'ok': true}),
      });
      await t.runAsync(d.oturumuYenile);
      await t.pumpWidget(_uygulama(d, const Scaffold(body: TezgahEkrani())));
      await _bekle(t);
      const sekme = 'Sıcak Kahveler';
      if (find.text(sekme).evaluate().isEmpty) {
        await t.dragUntilVisible(find.text(sekme), find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal).first, const Offset(-200, 0));
      }
      await t.tap(find.text(sekme).first);
      await _bekle(t);
      await t.tap(find.text('Latte').first);
      await _bekle(t);
      await _yaz(t, 'al-secim-$ad');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
      d.ajan?.dispose();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    }, skip: _dizin == null);
  }
  for (final (ad, boyut) in [('1920', const Size(1920, 1080)), ('dikey', const Size(1080, 1920))]) {
    testWidgets('alerjen musteri-pencere $ad', (t) async {
      await _boyut(t, boyut);
      final veri = {
        'durum': 'bos', 'kalemler': <Object>[], 'marka': 'Cofil Coffee', 'ayar': {'karsilama': 'Hoş geldiniz'},
        'oneri_pencere': {
          'tetik': {'ad': 'Latte', 'fiyat_minor': 17000},
          'oneriler': [
            {'urun_id': 2923, 'ad': 'Tiramisu', 'fiyat_minor': 23000, 'secili': true, 'allergens': al(['gluten', 'sut', 'yumurta'])},
            {'urun_id': 2948, 'ad': 'San Sebastian', 'fiyat_minor': 27000, 'secili': false, 'allergens': al(['gluten', 'sut', 'yumurta'])},
            {'urun_id': 3034, 'ad': 'Brownie', 'fiyat_minor': 23000, 'secili': false, 'allergens': al(['gluten', 'sut', 'yumurta', 'soya'])},
          ],
        },
      };
      await t.pumpWidget(RepaintBoundary(key: _sinir, child: MusteriEkraniUygulamasi(ilkVeri: veri)));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
      await _yaz(t, 'al-musteri-pencere-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
    testWidgets('alerjen musteri-siparis $ad', (t) async {
      await _boyut(t, boyut);
      final veri = {
        'durum': 'siparis', 'marka': 'Cofil Coffee', 'ayar': {'karsilama': 'Hoş geldiniz'},
        'kalemler': [
          {'ad': 'Latte', 'varyant': 'Take Away', 'adet': 1, 'birim_fiyat_minor': 19000, 'tutar_minor': 19000, 'allergens': al(['sut'])},
          {'ad': 'Pistachio Latte', 'adet': 1, 'birim_fiyat_minor': 21000, 'tutar_minor': 21000, 'allergens': al(['sut', 'sert-kabuklu'])},
          {'ad': 'Dubai Cheesecake', 'adet': 1, 'birim_fiyat_minor': 32000, 'tutar_minor': 32000, 'allergens': al(['gluten', 'sut', 'yumurta', 'sert-kabuklu'])},
          {'ad': 'Glutensiz Haşhaşlı Çubuk', 'adet': 2, 'birim_fiyat_minor': 9000, 'tutar_minor': 18000, 'allergens': al(['glutensiz'])},
        ],
        'ara_toplam_minor': 90000, 'indirim_minor': 0, 'toplam_minor': 90000, 'odenen_minor': 0, 'kalan_minor': 90000,
        'oneri': {'ad': 'Brownie', 'fiyat_minor': 23000, 'urun_id': 3034, 'allergens': al(['gluten', 'sut', 'yumurta', 'soya'])},
      };
      await t.pumpWidget(RepaintBoundary(key: _sinir, child: MusteriEkraniUygulamasi(ilkVeri: veri)));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
      await _yaz(t, 'al-musteri-siparis-$ad');
      await t.pumpWidget(const SizedBox());
    }, skip: _dizin == null);
  }

}

/// Örnek menüde kahvelere "Servis · sıcak/soğuk" grubu; Latte boylu (K/O/B).
String _servisliKatalog() {
  final k = (jsonDecode(_veri('katalog')) as Map).cast<String, dynamic>();
  Map<String, dynamic> grup(int id, String ad, String yerinde) => {
        'id': id, 'name': ad, 'selection_type': 'single', 'is_required': true, 'min_select': 1, 'max_select': 1, 'free_limit': 0,
        'options': [
          {'id': id * 10 + 1, 'name': yerinde, 'price_minor': 0, 'is_default': false},
          if (ad.endsWith('soğuk')) {'id': id * 10 + 3, 'name': 'Pipetli bardakta', 'price_minor': 0, 'is_default': false},
          {'id': id * 10 + 2, 'name': ad.endsWith('soğuk') ? 'Plastik bardakta' : 'Karton bardakta', 'price_minor': 0, 'is_default': false},
        ],
      };
  for (final u in (k['products'] as List).cast<Map<String, dynamic>>()) {
    final ad = u['name'] as String;
    if (['Latte', 'Cappuccino', 'Americano', 'Espresso', 'Filtre Kahve', 'Salep', 'Sıcak Çikolata'].contains(ad)) {
      u['option_groups'] = [grup(9001, 'Servis · sıcak', 'Fincanda')];
    } else if (['Ice Latte', 'Ice Americano', 'Limonata', 'Milkshake'].contains(ad)) {
      u['option_groups'] = [grup(9002, 'Servis · soğuk', 'Bardakta')];
    }
    if (ad == 'Çay') {
      u['variants'] = [
        {'id': 9201, 'name': 'Bardak', 'price_minor': 3000, 'is_default': true},
        {'id': 9202, 'name': 'Fincan', 'price_minor': 4500, 'is_default': false},
      ];
    }
    if (ad == 'Latte') {
      u['variants'] = [
        {'id': 9101, 'name': 'Küçük', 'price_minor': 12000, 'is_default': false},
        {'id': 9102, 'name': 'Orta', 'price_minor': 14000, 'is_default': true},
        {'id': 9103, 'name': 'Büyük', 'price_minor': 16000, 'is_default': false},
      ];
    }
  }
  return jsonEncode(k);
}
