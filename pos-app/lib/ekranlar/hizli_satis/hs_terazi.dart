// TERAZİ (web composables/useTerazi.ts) — platformdan bağımsız kısım.
//
// Web, Chrome'un Web Serial API'siyle teraziden canlı ağırlık okur. Uygulamada
// henüz seri port sürücüsü yok (lib/core/usb*.dart yalnız cihaz listeler ve
// yazıcıya yazar); bu yüzden [HsTerazi] soyut bırakıldı, varsayılanı
// [HsElleTerazi] (bağlı değil → tartı penceresi elle giriş). Bir sürücü
// eklendiğinde satırları [HsTeraziOkuyucu.satir] ile beslemesi yeterli:
// çözüm, sabitlik ve tazelik buradadır.
import 'package:flutter/foundation.dart';

/// Tek satırı çöz → (gram, sabit?). Sayı yoksa / hata satırıysa null.
/// useTerazi.ts teraziSatirCoz ile birebir.
({int gram, bool? sabit, bool? net})? teraziSatirCoz(String satir, [int ondalik = 3]) {
  final s = satir.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
  if (s.isEmpty) return null;
  bool? sabit;
  if (RegExp(r'\b(US|MO|MOTION|UNSTABLE)\b', caseSensitive: false).hasMatch(s)) {
    sabit = false;
  } else if (RegExp(r'\b(ST|STABLE)\b', caseSensitive: false).hasMatch(s)) {
    sabit = true;
  }
  if (RegExp(r'\b(OL|OVER|HATA|ERR)\b', caseSensitive: false).hasMatch(s)) return null;
  // NT/NET = terazi darayı kendi DARA tuşuyla düşmüş; GS/GROSS = brüt.
  bool? net;
  if (RegExp(r'\b(NT|NET)\b', caseSensitive: false).hasMatch(s)) {
    net = true;
  } else if (RegExp(r'\b(GS|GROSS)\b', caseSensitive: false).hasMatch(s)) {
    net = false;
  }

  RegExpMatch? secilen;
  for (final m in RegExp(r'([-+])?\s*(\d+(?:[.,]\d+)?)\s*(kg|g|lb)?', caseSensitive: false).allMatches(s)) {
    secilen = m;
    if (m.group(3) != null) break; // birimli sayı öncelikli
  }
  if (secilen == null) return null;
  final eksi = secilen.group(1) == '-';
  final sayi = secilen.group(2)!;
  final birim = (secilen.group(3) ?? '').toLowerCase();
  if (birim == 'lb') return null;
  double kg;
  if (birim == 'g') {
    kg = double.parse(sayi.replaceAll(',', '.')) / 1000;
  } else if (RegExp(r'[.,]').hasMatch(sayi)) {
    kg = double.parse(sayi.replaceAll(',', '.'));
  } else {
    kg = int.parse(sayi) / _us(ondalik);
  }
  if (!kg.isFinite) return null;
  final gram = eksi ? 0 : (kg * 1000).round().clamp(0, 1 << 31);
  return (gram: gram, sabit: sabit, net: net);
}

int _us(int n) {
  var r = 1;
  for (var i = 0; i < n; i++) {
    r *= 10;
  }
  return r;
}

/// Terazi bağlantı ayarı (web bbp_terazi_v1).
class HsTeraziAyar {
  const HsTeraziAyar({this.baud = 9600, this.veriBit = 8, this.parity = 'none', this.stopBit = 1, this.istek = '', this.ondalik = 3});
  final int baud;
  final int veriBit;
  final String parity;
  final int stopBit;

  /// '' (sürekli gönderen) | 'W' | 'ENQ' | 'P' | 'S'
  final String istek;
  final int ondalik;

  /// Web bbp_terazi_v1 biçimi.
  Map<String, Object> json() => {'baud': baud, 'dataBits': veriBit, 'parity': parity, 'stopBits': stopBit, 'istek': istek, 'ondalik': ondalik};

  static HsTeraziAyar jsondan(Object? j) {
    if (j is! Map) return const HsTeraziAyar();
    int s(Object? v, int d) => v is num ? v.toInt() : int.tryParse('$v') ?? d;
    return HsTeraziAyar(
      baud: s(j['baud'], 9600),
      veriBit: s(j['dataBits'], 8) == 7 ? 7 : 8,
      parity: const ['none', 'even', 'odd'].contains(j['parity']) ? j['parity'] as String : 'none',
      stopBit: s(j['stopBits'], 1) == 2 ? 2 : 1,
      istek: const ['', 'W', 'ENQ', 'P', 'S'].contains(j['istek']) ? j['istek'] as String : '',
      ondalik: s(j['ondalik'], 3),
    );
  }

  HsTeraziAyar kopya({int? baud, int? veriBit, String? parity, int? stopBit, String? istek, int? ondalik}) => HsTeraziAyar(
        baud: baud ?? this.baud,
        veriBit: veriBit ?? this.veriBit,
        parity: parity ?? this.parity,
        stopBit: stopBit ?? this.stopBit,
        istek: istek ?? this.istek,
        ondalik: ondalik ?? this.ondalik,
      );

  @override
  bool operator ==(Object other) =>
      other is HsTeraziAyar && other.baud == baud && other.veriBit == veriBit && other.parity == parity && other.stopBit == stopBit && other.istek == istek && other.ondalik == ondalik;

  @override
  int get hashCode => Object.hash(baud, veriBit, parity, stopBit, istek, ondalik);
}

/// Web TeraziPenceresi HAZIR: terazi tipleri.
const hsTeraziHazir = <({String ad, HsTeraziAyar ayar})>[
  (ad: 'Sürekli gönderen (CAS, Dibal, çoğu yerli terazi)', ayar: HsTeraziAyar()),
  (ad: 'Toledo / NCI — "W" komutu', ayar: HsTeraziAyar(veriBit: 7, parity: 'even', istek: 'W')),
  (ad: 'CAS ENQ (PD-II / AP)', ayar: HsTeraziAyar(istek: 'ENQ')),
];

/// Kasaya bağlı terazi. Dinleyiciler her okumada haber alır.
abstract class HsTerazi extends ChangeNotifier {
  /// Bu platformda canlı terazi desteği var mı.
  bool get destek;
  bool get bagli;

  /// Son okunan net ağırlık (gram); null = okuma yok.
  int? get gram;
  bool get sabit;

  /// Terazi NET gönderiyor (dara terazide düşülmüş) → yazılım darası düşülmez.
  bool get net => false;
  String get hamSatir;
  String get hata;

  /// Son okuma 3 sn'den yeni mi.
  bool get taze;
  Future<void> bagla();
  Future<void> kes();
}

/// Satır işleyici: çözüm + "art arda 3 aynı okuma = sabit" (useTerazi okumaIsle).
class HsTeraziOkuyucu extends HsTerazi {
  HsTeraziOkuyucu({this.ayar = const HsTeraziAyar(), DateTime Function()? saat}) : _saat = saat ?? DateTime.now;
  HsTeraziAyar ayar;
  final DateTime Function() _saat;

  bool _bagli = false;
  int? _gram;
  bool _sabit = false;
  bool _net = false;
  String _ham = '';
  String _hata = '';
  DateTime? _son;
  List<int> _son3 = const [];

  @override
  bool get destek => true;
  @override
  bool get bagli => _bagli;
  @override
  int? get gram => _gram;
  @override
  bool get sabit => _sabit;
  @override
  bool get net => _net;
  @override
  String get hamSatir => _ham;
  @override
  String get hata => _hata;
  @override
  bool get taze => _son != null && _saat().difference(_son!).inMilliseconds < 3000;

  /// Sürücü bağlantı durumunu bildirir.
  void baglandi(bool b, {String hata = ''}) {
    _bagli = b;
    _hata = hata;
    if (!b) {
      _gram = null;
      _sabit = false;
      _son3 = const [];
    }
    notifyListeners();
  }

  /// Teraziden gelen bir satır (CR/LF/ETX ile ayrılmış).
  void satir(String s) {
    _ham = s.length > 80 ? s.substring(0, 80) : s;
    final r = teraziSatirCoz(s, ayar.ondalik);
    if (r == null) return;
    _son3 = [..._son3, r.gram];
    if (_son3.length > 3) _son3 = _son3.sublist(_son3.length - 3);
    _gram = r.gram;
    _sabit = r.sabit ?? (_son3.length == 3 && _son3.every((g) => g == _son3.first));
    _net = r.net ?? false;
    _son = _saat();
    _hata = '';
    notifyListeners();
  }

  @override
  Future<void> bagla() async {}
  @override
  Future<void> kes() async => baglandi(false);
}

/// Seri port sürücüsü olmayan platformlar: terazi yok, ağırlık elle girilir.
class HsElleTerazi extends HsTerazi {
  @override
  bool get destek => false;
  @override
  bool get bagli => false;
  @override
  int? get gram => null;
  @override
  bool get sabit => false;
  @override
  String get hamSatir => '';
  @override
  String get hata => '';
  @override
  bool get taze => false;
  @override
  Future<void> bagla() async {}
  @override
  Future<void> kes() async {}
}
