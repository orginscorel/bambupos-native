// Özel gün simgesi: karar kuralları, önbellek, ayar, tekrar uygulamama.
import 'dart:convert';

import 'package:bambumpos_patron/core/uygulama_simgesi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sahte implements SimgeUygulayici {
  String simdiki = 'varsayilan';
  final uygulananlar = <String>[];
  @override
  Future<String?> mevcut() async => simdiki;
  @override
  Future<bool> uygula(String tema) async {
    uygulananlar.add(tema);
    simdiki = tema;
    return true;
  }
}

Future<void> _bekle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final simdi = DateTime.utc(2026, 12, 31, 12);

  group('etkinTema', () {
    test('bilinmeyen tema → varsayilan', () {
      expect(UygulamaSimgesi.etkinTema(ayarAcik: true, yanit: const SimgeYaniti(tema: 'uzayli'), simdi: simdi), 'varsayilan');
      expect(UygulamaSimgesi.normal(null), 'varsayilan');
      expect(UygulamaSimgesi.normal('yilbasi'), 'yilbasi');
    });
    test('bitis geçmiş → varsayilan, gelecekte → tema', () {
      expect(UygulamaSimgesi.etkinTema(ayarAcik: true, yanit: SimgeYaniti(tema: 'yilbasi', bitis: simdi.subtract(const Duration(minutes: 1))), simdi: simdi),
          'varsayilan');
      expect(UygulamaSimgesi.etkinTema(ayarAcik: true, yanit: SimgeYaniti(tema: 'yilbasi', bitis: simdi.add(const Duration(days: 1))), simdi: simdi), 'yilbasi');
      expect(UygulamaSimgesi.etkinTema(ayarAcik: true, yanit: const SimgeYaniti(tema: 'milli'), simdi: simdi), 'milli');
    });
    test('ayar kapalı → varsayilan', () {
      expect(UygulamaSimgesi.etkinTema(ayarAcik: false, yanit: const SimgeYaniti(tema: 'yilbasi'), simdi: simdi), 'varsayilan');
    });
    test('çözümleme savunmalı', () {
      expect(SimgeYaniti.coz('x'), isNull);
      expect(SimgeYaniti.coz({'tema': 3}), isNull);
      final y = SimgeYaniti.coz({'tema': 'kurban', 'logo': true, 'bitis': '2027-01-02T00:00:00+03:00', 'kontrol_sn': 5})!;
      expect(y.logo, isTrue);
      expect(y.bitis, DateTime.utc(2027, 1, 1, 21));
      expect(y.kontrolSn, 60); // alt sınır
    });
  });

  group('akış', () {
    late _Sahte sahte;
    late int istek;
    Object? cevap;

    Future<SharedPreferences> kur(Map<String, Object> ilk, {DateTime? saat}) async {
      SharedPreferences.setMockInitialValues(ilk);
      final p = await SharedPreferences.getInstance();
      sahte = _Sahte();
      istek = 0;
      UygulamaSimgesi.testKur(
        uygulayici: sahte,
        saat: () => saat ?? simdi,
        getir: (uri) async {
          istek++;
          expect(uri.queryParameters['uygulama'], 'patron');
          if (cevap is Exception) throw cevap!;
          return cevap;
        },
      );
      return p;
    }

    test('sunucu yanıtı uygulanır, önbelleğe yazılır, logo teması yayınlanır', () async {
      cevap = {'tema': 'yilbasi', 'logo': true, 'bitis': null, 'kontrol_sn': 1800};
      final p = await kur({});
      await UygulamaSimgesi.baslat(p);
      await _bekle();
      expect(istek, 1);
      expect(sahte.uygulananlar, ['yilbasi']);
      expect(UygulamaSimgesi.logoTemasi.value, 'yilbasi');
      expect(jsonDecode(p.getString(UygulamaSimgesi.onbellekAnahtari)!)['tema'], 'yilbasi');
    });

    test('çevrimdışı: önbellekteki yanıt kullanılır; hata sessiz', () async {
      cevap = Exception('ağ yok');
      final p = await kur({UygulamaSimgesi.onbellekAnahtari: jsonEncode({'tema': 'ekim29', 'logo': false, 'bitis': null, 'kontrol_sn': 1800})});
      await UygulamaSimgesi.baslat(p);
      await _bekle();
      expect(istek, 1);
      expect(sahte.uygulananlar, ['ekim29']);
      expect(UygulamaSimgesi.logoTemasi.value, isNull); // logo:false
    });

    test('önbellekteki yanıtın süresi bitmişse varsayilan', () async {
      cevap = Exception('ağ yok');
      final p = await kur({
        UygulamaSimgesi.onbellekAnahtari: jsonEncode({'tema': 'yilbasi', 'logo': true, 'bitis': '2026-12-01T00:00:00Z', 'kontrol_sn': 1800}),
      });
      sahte.simdiki = 'yilbasi';
      await UygulamaSimgesi.baslat(p);
      await _bekle();
      expect(sahte.uygulananlar, ['varsayilan']);
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
    });

    test('kontrol_sn dolmadan tekrar sorulmaz; zorla sorulur', () async {
      cevap = {'tema': 'yaz', 'logo': false, 'kontrol_sn': 1800};
      final p = await kur({UygulamaSimgesi.kontrolAnahtari: simdi.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch});
      await UygulamaSimgesi.baslat(p);
      await _bekle();
      expect(istek, 0);
      await UygulamaSimgesi.kontrol(zorla: true);
      await _bekle();
      expect(istek, 1);
      expect(sahte.uygulananlar, ['yaz']);
    });

    test('aynı tema tekrar uygulanmaz; cihaz zaten o temadaysa kanal çağrılmaz', () async {
      cevap = {'tema': 'kurban', 'logo': false, 'kontrol_sn': 60};
      final p = await kur({});
      sahte.simdiki = 'kurban';
      await UygulamaSimgesi.baslat(p);
      await _bekle();
      await UygulamaSimgesi.kontrol(zorla: true);
      await UygulamaSimgesi.simdiUygula();
      await _bekle();
      expect(istek, 2);
      expect(sahte.uygulananlar, isEmpty);
      expect(UygulamaSimgesi.uygulanan, 'kurban');
    });

    test('ayar kapatılınca varsayilan, açılınca tema geri gelir; tercih saklanır', () async {
      cevap = {'tema': 'sevgililer', 'logo': true, 'kontrol_sn': 1800};
      final p = await kur({});
      await UygulamaSimgesi.baslat(p);
      await _bekle();
      await UygulamaSimgesi.ayarDegistir(false);
      await _bekle();
      expect(p.getBool(UygulamaSimgesi.ayarAnahtari), isFalse);
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
      await UygulamaSimgesi.ayarDegistir(true);
      await _bekle();
      expect(sahte.uygulananlar, ['sevgililer', 'varsayilan', 'sevgililer']);
    });

    test('ayar kapalı kaydedilmişse açılışta tema uygulanmaz', () async {
      cevap = {'tema': 'yilbasi', 'logo': true, 'kontrol_sn': 1800};
      final p = await kur({UygulamaSimgesi.ayarAnahtari: false});
      await UygulamaSimgesi.baslat(p);
      await _bekle();
      expect(UygulamaSimgesi.acik.value, isFalse);
      expect(sahte.uygulananlar, isEmpty); // cihaz zaten varsayılanda
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
    });

    test('bilinmeyen tema sunucudan gelirse varsayilan', () async {
      cevap = {'tema': 'yeni_tema_2030', 'logo': true, 'kontrol_sn': 1800};
      final p = await kur({});
      sahte.simdiki = 'yilbasi';
      await UygulamaSimgesi.baslat(p);
      await _bekle();
      expect(sahte.uygulananlar, ['varsayilan']);
      expect(UygulamaSimgesi.logoTemasi.value, isNull);
    });

    test('Android: ön plandayken uygulanmaz, arka plana geçince uygulanır', () async {
      cevap = {'tema': 'yilbasi', 'logo': false, 'kontrol_sn': 1800};
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      sahte = _Sahte();
      UygulamaSimgesi.testKur(uygulayici: sahte, saat: () => simdi, getir: (_) async => cevap, android: true);
      await UygulamaSimgesi.baslat(p);
      await _bekle();
      expect(sahte.uygulananlar, isEmpty);
      expect(UygulamaSimgesi.istenen, 'yilbasi');
      await UygulamaSimgesi.simdiUygula(); // onPause/onHide ile aynı yol
      expect(sahte.uygulananlar, ['yilbasi']);
    });
  });
}
