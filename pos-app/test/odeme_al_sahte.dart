// Ödeme al penceresi için sahte kaynak (tezgâh ekranı yerine): sunucu hesabını
// taklit eder — toplam sabit, seçilenlerin tutarı satır tutarlarının toplamı.
import 'dart:async';

import 'package:bambumpos_pos/ekranlar/tezgah/odeme_al_penceresi.dart';
import 'package:flutter/foundation.dart';

class SahteOdemeKaynak implements OdemeAlKaynak {
  SahteOdemeKaynak({
    required this.ham,
    required this.toplam,
    this.yontemler = const [(k: 'cash', ad: 'Nakit'), (k: 'credit_card', ad: 'Kredi kartı')],
    this.maliDisi = false,
    this.altBaslik = 'Sepet 1 · 3 ürün',
  });

  /// Sepet satırları (ödenen adet hariç; o, alınan ödemelerden hesaplanır).
  final List<OdemeAlSatir> ham;
  final ValueNotifier<int> _degisim = ValueNotifier(0);

  @override
  Listenable get degisim => _degisim;
  @override
  final String altBaslik;
  @override
  int toplam;
  @override
  bool hesaplaniyor = false;
  @override
  String? hesapHata;
  /// Arkadaki toplam tazelemesi (tezgâh: pencere ağ beklemeden açılır).
  Completer<void>? tazeleme;
  @override
  Future<void> hesapBekle() => tazeleme?.future ?? Future<void>.value();

  /// "Sunucu" yanıtı geldi: değişimi duyur.
  void bildir() => _degisim.value++;
  @override
  final List<({String k, String ad})> yontemler;
  @override
  bool maliDisi;

  @override
  final List<OdemeAlParca> odemeler = [];

  int _odenen(String k) => odemeler.fold(0, (t, o) => t + (o.adet[k] ?? 0));

  @override
  List<OdemeAlSatir> get satirlar => [
        for (final x in ham)
          OdemeAlSatir(
            anahtar: x.anahtar,
            ad: x.ad,
            detay: x.detay,
            kisi: x.kisi,
            adet: x.adet,
            birimMinor: x.birimMinor,
            ikram: x.ikram,
            elleIkram: x.elleIkram,
            odenenAdet: _odenen(x.anahtar),
          ),
      ];

  /// Ara parça reddi (mali cihaz red / sunucu hatası) — verilirse parça alınmaz.
  String? red;

  @override
  Future<bool> odemeEkle(OdemeAlParca p) async {
    if (red != null) return false;
    odemeler.add(p);
    _degisim.value++;
    return true;
  }

  @override
  String? get sonHata => red;

  @override
  Future<OdemeAlParca?> odemeSil(int i) async {
    if (i < 0 || i >= odemeler.length) return null;
    final o = odemeler.removeAt(i);
    _degisim.value++;
    return o;
  }

  @override
  Map<String, int> secim = {};
  @override
  void secimYaz(Map<String, int> yeni) {
    secim = Map.of(yeni);
    _degisim.value++;
  }

  /// Seçim tutarını "sunucu" hemen döner (gecikmesiz); [secimBekle] true ise hesaplanıyor.
  bool secimBekle = false;
  @override
  int? get secimTutari => secimBekle
      ? null
      : ham.fold<int>(0, (t, x) => t + (x.ikram ? 0 : x.birimMinor * (secim[x.anahtar] ?? 0)));
  @override
  bool get secimHesaplaniyor => secimBekle;
  @override
  String? secimHata;
}

/// Demo sepet: Latte (HH), Türk kahvesi, ikram edilen kurabiye, 2 adetli cheesecake.
SahteOdemeKaynak demoKaynak({bool maliDisi = false, List<({String k, String ad})>? yontemler}) => SahteOdemeKaynak(
      toplam: 52000,
      maliDisi: maliDisi,
      altBaslik: 'Sepet 1 · Elif · 5 ürün',
      yontemler: yontemler ?? const [(k: 'cash', ad: 'Nakit'), (k: 'credit_card', ad: 'Kredi kartı'), (k: 'meal_card', ad: 'Yemek kartı')],
      ham: const [
        OdemeAlSatir(anahtar: 'a', ad: 'Caffè Latte', detay: 'Büyük · Yulaf sütü', kisi: 'Elif', adet: 1, birimMinor: 13000),
        OdemeAlSatir(anahtar: 'b', ad: 'Türk Kahvesi', detay: 'Orta şekerli', adet: 1, birimMinor: 9000),
        OdemeAlSatir(anahtar: 'c', ad: 'Kurabiye', adet: 1, birimMinor: 6000, ikram: true, elleIkram: true),
        OdemeAlSatir(anahtar: 'd', ad: 'San Sebastian Cheesecake', kisi: 'Can', adet: 2, birimMinor: 15000),
      ],
    );
