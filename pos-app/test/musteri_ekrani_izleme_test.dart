// Müşteri ekranı ikinci ekran izleme politikası (2026-12-15).
import 'package:bambumpos_pos/core/musteri_ekrani.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final me = MusteriEkrani.ornek;
  late bool ekran;
  late bool surecAcik;
  late int acmaSayisi;
  String? tercih;

  setUp(() {
    me.testSifirla();
    ekran = false;
    surecAcik = false;
    acmaSayisi = 0;
    tercih = null;
    me
      ..sahteDestekli = true
      ..sahteEkranVar = (() async => ekran)
      ..sahteAc = (() async {
        acmaSayisi++;
        surecAcik = true;
        return true;
      })
      ..sahteAcikMi = (() async => surecAcik);
    me.marka('Cofil', null, const {'otomatik': true});
  });
  tearDown(me.testSifirla);

  Future<void> adim() async {
    await me.yokla();
  }

  test('ikinci ekran sonradan gelince kendiliğinden açılır', () async {
    me.izle(() => tercih);
    me.izlemeyiBirak();
    await Future<void>.delayed(Duration.zero); // izle()'nin ilk yoklaması bitsin // zamanlayıcı yerine elle adım
    await adim();
    expect(me.acik.value, isFalse);
    ekran = true; // monitör geç açıldı
    await adim();
    expect(me.acik.value, isTrue);
    expect(acmaSayisi, 1);
    await adim();
    expect(acmaSayisi, 1, reason: 'açıkken tekrar açılmaz');
  });

  test('ekran çıkarılınca kapanır, geri gelince yeniden açılır', () async {
    me.izle(() => tercih);
    me.izlemeyiBirak();
    await Future<void>.delayed(Duration.zero); // izle()'nin ilk yoklaması bitsin
    ekran = true;
    await adim();
    expect(me.acik.value, isTrue);
    ekran = false;
    await adim();
    expect(me.acik.value, isFalse, reason: 'kasa ekranını örtmesin');
    ekran = true;
    await adim();
    expect(me.acik.value, isTrue);
    expect(acmaSayisi, 2);
  });

  test('cihazda elle kapatıldıysa (0) açılmaz; elle açıldıysa (1) ayar kapalı olsa da açılır', () async {
    tercih = '0';
    me.izle(() => tercih);
    me.izlemeyiBirak();
    await Future<void>.delayed(Duration.zero); // izle()'nin ilk yoklaması bitsin
    ekran = true;
    await adim();
    expect(me.acik.value, isFalse);
    tercih = '1';
    me.marka('Cofil', null, const {'otomatik': false});
    await adim();
    expect(me.acik.value, isTrue);
  });

  test('işletme ayarı kapalıysa ve cihaz tercihi yoksa açılmaz', () async {
    me.marka('Cofil', null, const {'otomatik': false});
    me.izle(() => tercih);
    me.izlemeyiBirak();
    await Future<void>.delayed(Duration.zero); // izle()'nin ilk yoklaması bitsin
    ekran = true;
    await adim();
    expect(me.acik.value, isFalse);
  });

  test('işletme ayarı gelmeden kendiliğinden açılmaz', () async {
    me.testSifirla();
    me
      ..sahteDestekli = true
      ..sahteEkranVar = (() async => true)
      ..sahteAc = (() async => true)
      ..sahteAcikMi = (() async => true);
    me.izle(() => null);
    me.izlemeyiBirak();
    await Future<void>.delayed(Duration.zero); // izle()'nin ilk yoklaması bitsin
    await adim();
    expect(me.acik.value, isFalse);
    me.marka('Cofil', null, const {});
    await adim();
    expect(me.acik.value, isTrue);
  });

  test('müşteri ekranı süreci çökerse yeniden açılır, dakikada en çok 3 deneme', () async {
    me.izle(() => tercih);
    me.izlemeyiBirak();
    await Future<void>.delayed(Duration.zero); // izle()'nin ilk yoklaması bitsin
    ekran = true;
    for (var i = 0; i < 6; i++) {
      await adim();
      surecAcik = false; // her açılıştan sonra çöküyor
    }
    expect(acmaSayisi, 3);
  });
}
