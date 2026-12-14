import 'dart:typed_data';

import 'package:bambumpos_patron/core/api.dart';
import 'package:dio/dio.dart';
import 'package:bambumpos_patron/core/durum.dart';
import 'package:bambumpos_patron/core/hesaplar.dart';
import 'package:bambumpos_patron/ekranlar/isletme_sec.dart';
import 'package:bambumpos_patron/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sahte_api.dart';

/// ÇOKLU İŞLETME (2026-12-14): eski eşleme kopmaz, aynı işletme ikinci kez eklenmez.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Hesap kimliği → o oturumun "bağlı" olduğu işletme (sahte sunucu).
  late Map<String, (int, String)> bagli;

  // Bağlı işletme her istekte okunur (eşleme sonradan tamamlanır).
  Api kur(String id) => Api.bellekte(_Dinamik(() {
        final b = bagli[id];
        return {
          '/api/v1/boss/overview': b == null
              ? (401, {'message': 'Oturum yok'})
              : (200, {'data': {'isletme': {'id': b.$1, 'ad': b.$2, 'tur': 'restoran', 'tezgah': false}}}),
          '/api/v1/notifications': b == null ? (401, {'message': 'Oturum yok'}) : (200, {'data': []}),
        };
      }));

  Future<void> baslat(Map<String, Object> tercihler) async {
    SharedPreferences.setMockInitialValues(tercihler);
    final p = await SharedPreferences.getInstance();
    await Uyg.kur(p: p, hazirApi: kur(Hesaplar.ilkId));
    Hesaplar.kurucu = kur;
    Hesaplar.yukle();
    Api.hesapOnEki(Hesaplar.aktifId);
  }

  setUp(() => bagli = {Hesaplar.ilkId: (10, 'Lotus Kafe')});

  test('eski tek eşleme ilk işletme olur; önbellek ve ad anahtarları korunur', () async {
    await baslat({'ad': 'Ali Patron', 'onb:/api/v1/branches': '{"eski":1}'});
    expect(Hesaplar.liste, isEmpty);
    expect(await Uyg.oturumVarMi(), isTrue);
    await Hesaplar.eskiyiTasi();
    expect(Hesaplar.liste.single.id, Hesaplar.ilkId);
    expect(Hesaplar.liste.single.isletme, 'Lotus Kafe');
    expect(Hesaplar.liste.single.tenantId, 10);
    expect(Hesaplar.liste.single.kisi, 'Ali Patron');
    expect(Uyg.ad, 'Ali Patron');
    expect(Api.sonYanit('/api/v1/branches'), {'eski': 1});
    expect(Hesaplar.secimGerekli, isFalse);
  });

  test('yeni işletme eklenir, ikisi ayrı; açılışta seçim gerekir', () async {
    await baslat({'ad': 'Ali'});
    await Hesaplar.eskiyiTasi();
    await Hesaplar.yeniBaslat();
    final yeni = Hesaplar.aktifId;
    expect(Hesaplar.ekleniyor, isTrue);
    bagli[yeni] = (22, 'Demo Market');
    expect(await Hesaplar.tamamlandi(kisi: 'Ali'), isNull);
    expect(Hesaplar.liste.map((h) => h.tenantId), [10, 22]);
    expect(Hesaplar.ekleniyor, isFalse);
    expect(Hesaplar.secimGerekli, isTrue);
    // Kalıcı: yeniden yüklenince ikisi de durur, son açılan aktif.
    Hesaplar.yukle();
    expect(Hesaplar.liste.length, 2);
    expect(Hesaplar.aktifId, yeni);
    await Hesaplar.gec(Hesaplar.ilkId);
    expect(Hesaplar.aktifId, Hesaplar.ilkId);
    expect(Hesaplar.aktif!.isletme, 'Lotus Kafe');
  });

  test('aynı işletme (başka kişiyle bile) ikinci kez eklenmez; mevcut giriş kalır', () async {
    await baslat({'ad': 'Ali'});
    await Hesaplar.eskiyiTasi();
    await Hesaplar.yeniBaslat();
    // Eşleme ekranı tamamla'dan önce yakalar:
    expect(Hesaplar.ekliIsletme(10)?.id, Hesaplar.ilkId);
    expect(Hesaplar.ekliIsletme(99), isNull);
    // Yedek güvenlik: yine de tamamlanırsa mevcut kayıt korunur, fazlası atılır.
    bagli[Hesaplar.aktifId] = (10, 'Lotus Kafe');
    final mevcut = await Hesaplar.tamamlandi(kisi: 'Veli Müdür');
    expect(mevcut?.id, Hesaplar.ilkId);
    expect(Hesaplar.liste.length, 1);
    expect(Hesaplar.liste.single.kisi, 'Ali');
    expect(Hesaplar.aktifId, Hesaplar.ilkId);
  });

  test('vazgeç önceki işletmeye döner, listeye bir şey eklenmez', () async {
    await baslat({'ad': 'Ali'});
    await Hesaplar.eskiyiTasi();
    await Hesaplar.yeniBaslat();
    await Hesaplar.vazgec();
    expect(Hesaplar.aktifId, Hesaplar.ilkId);
    expect(Hesaplar.liste.length, 1);
    expect(await Uyg.oturumVarMi(), isTrue);
  });

  test('bir işletmenin eşlemesi kaldırılınca yalnız o çıkar', () async {
    await baslat({'ad': 'Ali'});
    await Hesaplar.eskiyiTasi();
    await Hesaplar.yeniBaslat();
    bagli[Hesaplar.aktifId] = (22, 'Demo Market');
    await Hesaplar.tamamlandi(kisi: 'Ali');
    expect(await Hesaplar.dustu(), isTrue, reason: 'başka işletme kaldı');
    expect(Hesaplar.secimGerekli, isFalse, reason: 'tek kaldı → doğrudan açılır');
    expect(Hesaplar.liste.single.tenantId, 10);
    expect(Hesaplar.aktifId, Hesaplar.ilkId);
    expect(await Uyg.oturumVarMi(), isTrue);
  });

  testWidgets('seçim ekranı kayıtlı işletmeleri ve "Yeni işletme ekle"yi gösterir', (t) async {
    await t.runAsync(() async {
      await baslat({'ad': 'Ali'});
      await Hesaplar.eskiyiTasi();
      await Hesaplar.yeniBaslat();
      bagli[Hesaplar.aktifId] = (22, 'Demo Market');
      await Hesaplar.tamamlandi(kisi: 'Ali');
    });
    await t.pumpWidget(const PatronUygulamasi(ana: IsletmeSecEkrani()));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('İşletme seçin'), findsOneWidget);
    expect(find.text('Lotus Kafe'), findsOneWidget);
    expect(find.text('Demo Market'), findsOneWidget);
    expect(find.text('Yeni işletme ekle'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}

class _Dinamik implements HttpClientAdapter {
  _Dinamik(this.yanitlar);
  final Map<String, (int, Object?)> Function() yanitlar;
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) =>
      SahteSunucu(yanitlar()).fetch(o, requestStream, cancelFuture);
  @override
  void close({bool force = false}) {}
}
