// TEZGÂH › ÖDEME AL (web Panel/Tezgah/Index.vue "par" penceresi, 0.36.6 → 0.38.9 birebir).
//
// Sepet altındaki tek "Ödeme al" düğmesi bu pencereyi açar:
//  - SOL: tuş takımı (Tamamı · 1/2 · 1/3 · Temizle; Ürün seçte pasif),
//  - ORTA: alınan ödemeler (satır içi "Para geri verildi mi?" onayı),
//  - SAĞ: Tutar | Ürün seç | Eşit böl anahtarı + alınacak tutar (+ ürün listesi ya da
//    kişi kartları), altta Nakit / Kart / Diğer.
// Ara ödemeler sepette (Sepet.odenen) birikir — sipariş GİTMEZ. Kalanı kapatan ödeme
// alınınca pencere ~600 ms "Ödendi" gösterip kapanır ve ekran TEK sipariş, TEK mali fiş
// gönderir (tamamla: önceki ödemeler + son ödeme). En çok 12 ödeme (sunucu sınırı).
// "Diğer": mali cihaz kurulu işletmede (ayarlar.mali_disi) cihaza göndermeden kapatma;
// tek parça mali_yok ise TÜM satış mali dışı gider (sunucu kuralı).
//
// Pencere tezgâh ekranının iç yapısını bilmez; [OdemeAlKaynak] üzerinden çalışır
// (tezgah_ekrani.dart sonundaki _OdemeAlKopru; testlerde sahte kaynak).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/hareket.dart';
import '../../app/tema.dart';
import '../../core/bicim.dart';
import '../ortak.dart';
import '../../app/dokun.dart';

/// Sunucu: tamamla gövdesinde `odemeler` en çok 12.
const odemeAlMax = 12;

/// Pencerede listelenen sepet satırı (tutarlar sunucu hesabından).
class OdemeAlSatir {
  const OdemeAlSatir({
    required this.anahtar,
    required this.ad,
    required this.adet,
    required this.birimMinor,
    this.detay = '',
    this.kisi,
    this.odenenAdet = 0,
    this.ikram = false,
    this.elleIkram = false,
  });

  final String anahtar;
  final String ad;
  final String detay;
  final String? kisi;
  final int adet;

  /// Seçerek ödemeyle parası alınmış adet.
  final int odenenAdet;

  /// Sunucu birim fiyatı (happy hour düşülmüş).
  final int birimMinor;

  /// Satır 0 ₺ (ikram ya da sadakat ödülü).
  final bool ikram;

  /// true → elle ikram ("İkram"), false + [ikram] → sadakat ödülü ("Ödül").
  final bool elleIkram;

  int get kalanAdet => math.max(0, adet - odenenAdet);
  int get tutar => ikram ? 0 : birimMinor * adet;
}

/// Alınmış (henüz gönderilmemiş) ödeme — web `Odenen` birebir.
class OdemeAlParca {
  const OdemeAlParca({required this.method, required this.tutar, this.verilen, this.adet = const {}, this.maliYok = false});

  factory OdemeAlParca.map(Map<String, dynamic> m) => OdemeAlParca(
        method: '${m['method']}',
        tutar: (m['amount_minor'] as num?)?.toInt() ?? 0,
        verilen: (m['tendered_minor'] as num?)?.toInt(),
        adet: {for (final e in ((m['adet'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()},
        maliYok: m['mali_yok'] == true,
      );

  final String method;
  final int tutar;
  final int? verilen;

  /// Seçerek ödemede ödenen satırlar (anahtar → adet); tutarla/eşit bölde boş.
  final Map<String, int> adet;

  /// "Diğer · cihazsız": mali cihaza gönderilmez.
  final bool maliYok;

  /// Sepette saklanan biçim (web Sepet.odenen).
  Map<String, dynamic> sepetMap() => {'method': method, 'amount_minor': tutar, 'tendered_minor': verilen, 'adet': adet, if (maliYok) 'mali_yok': true};

  /// /tezgah/tamamla `odemeler.*` biçimi.
  Map<String, dynamic> gonderim() => {'method': method, 'amount_minor': tutar, 'tendered_minor': verilen, if (maliYok) 'mali_yok': true};
}

/// Pencerenin kapanış sonucu: ekran siparişi gönderir. [son] null → yalnız önceki
/// ödemelerle gönder (kalan zaten 0 — "Siparişi gönder").
class OdemeAlSonuc {
  const OdemeAlSonuc(this.son);
  final OdemeAlParca? son;
}

/// Tezgâh ekranının pencereye açtığı yüz. Seçim (sec) ekranla ORTAKTIR (web ile aynı:
/// sepette seçilen ürünlerle pencere o seçimde açılır).
abstract class OdemeAlKaynak {
  /// Sunucu hesabı / seçim tutarı gelince tetiklenir.
  Listenable get degisim;

  /// "Sepet 1 · Elif · 3 ürün · Al-götür"
  String get altBaslik;
  List<OdemeAlSatir> get satirlar;

  /// Sunucu toplamı (indirim, sadakat ödülü, ikram, happy hour düşülmüş).
  int get toplam;
  bool get hesaplaniyor;
  String? get hesapHata;

  /// Arkada süren toplam tazelemesi bitince tamamlanır (yoksa hemen).
  Future<void> hesapBekle();

  List<OdemeAlParca> get odemeler;

  /// Ara parçayı al. Mali cihazlı tezgâhta (2026-12-24) parça HEMEN siparişe/cihaza gider ve
  /// sonucu beklenir; false → alınmadı (neden [sonHata]).
  Future<bool> odemeEkle(OdemeAlParca p);

  /// Alınmış parçayı geri ver; null → geri alınamadı (neden [sonHata]).
  Future<OdemeAlParca?> odemeSil(int i);

  /// Son ara ödeme / geri alma hatası.
  String? get sonHata;

  List<({String k, String ad})> get yontemler;

  /// ayarlar.mali_disi (muhasebeleştirme özelliği — mali cihaz kurulu işletme).
  bool get maliDisi;

  Map<String, int> get secim;
  void secimYaz(Map<String, int> yeni);

  /// Seçilenlerin sunucu tutarı; hesaplanıyorsa / hata varsa null.
  int? get secimTutari;
  bool get secimHesaplaniyor;
  String? get secimHata;
}

/// Saf hesaplar (birim testli).
abstract final class OdemeAlHesap {
  /// Eşit böl KURUŞ HASSAS (web kisiPayi): taban = ⌊kalan/n⌋, artan kuruşlar sıradakilere
  /// birer kuruş (980 ÷ 3 = 326,67 + 326,67 + 326,66).
  static int kisiPayi(int kalan, int kisi, [int sira = 0]) {
    if (kisi <= 1) return math.max(0, kalan);
    final taban = (kalan / kisi).floor();
    return taban + (sira < kalan - taban * kisi ? 1 : 0);
  }

  /// Kişi sayısı en çok alınabilecek ödeme sayısı kadar (web parKisiMax).
  static int kisiMax(int odemeSayisi, int kisiBas) => math.max(2, math.min(20, odemeAlMax - (odemeSayisi - kisiBas)));

  /// 1250 → "12,5", 1200 → "12" (web kurusMetin).
  static String kurusMetin(int m) {
    final t = (math.max(0, m) / 100).toStringAsFixed(2).replaceAll('.', ',');
    return t.endsWith(',00') ? t.substring(0, t.length - 3) : t;
  }

  /// "12,5" → 1250 (web metinKurus).
  static int metinKurus(String t) => math.max(0, ((double.tryParse((t.isEmpty ? '0' : t).replaceAll(',', '.')) ?? 0) * 100).round());

  /// Tuş takımı (web parTus): [oto] = metin otomatik dolu → ilk rakam/virgül siler.
  /// Sonuç null → tuş yok sayıldı.
  static ({String metin, bool oto})? tus(String metin, bool oto, String k) {
    var t = metin;
    if (oto && RegExp(r'^[0-9,]$').hasMatch(k)) t = '';
    if (k == 'del') {
      t = t.isEmpty ? t : t.substring(0, t.length - 1);
    } else if (k == 'C') {
      t = '';
    } else if (k == ',') {
      if (!t.contains(',')) t = '${t.isEmpty ? '0' : t},';
    } else if (RegExp(r'^[0-9]$').hasMatch(k)) {
      final p = t.split(',');
      if (p.length > 1 && p[1].length >= 2) return null;
      if (t.replaceAll(',', '').length >= 9) return null;
      t = t == '0' ? k : t + k;
    } else {
      return null;
    }
    return (metin: t, oto: false);
  }

  /// Ödeme alınabilir mi? Hata metni ya da null (web parAl kuralları).
  static String? dogrula({required int kalan, required int tutar, required int odemeSayisi, bool urunModu = false}) {
    if (kalan <= 0) return 'Kalan yok — siparişi gönderin.';
    if (tutar <= 0) return urunModu ? 'Ödenecek ürünleri listeden seçin.' : 'Tutar yazın.';
    if (tutar > kalan) return 'Tutar kalanı (${para(kalan)}) aşamaz.';
    if (tutar != kalan && odemeSayisi >= odemeAlMax - 1) return 'En çok $odemeAlMax ödeme alınabilir — son ödeme kalanın tamamı olmalı.';
    return null;
  }

  /// "nakit" / "kart" / "yemek kartı" (web yontemAdi).
  static String yontemAdi(String k, List<({String k, String ad})> yontemler) {
    if (k == 'cash') return 'nakit';
    if (k == 'credit_card') return 'kart';
    final ad = yontemler.where((y) => y.k == k).firstOrNull?.ad ?? k;
    return ad.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();
  }

  /// CSS text-transform: uppercase (Türkçe: i → İ, ı → I).
  static String buyukHarf(String t) => t.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

  /// CSS text-transform: capitalize (Türkçe i → İ).
  static String buyukBas(String t) => t.split(' ').map((w) {
        if (w.isEmpty) return w;
        final h = w[0] == 'i' ? 'İ' : w[0].toUpperCase();
        return h + w.substring(1);
      }).join(' ');
}

enum OdemeAlMod { tutar, urun, kisi }

/// Pencereyi açar. [urunModu]: sepette ürün seçiliyken "Ürün seç" sekmesinde açılır.
Future<OdemeAlSonuc?> odemeAlAc(BuildContext context, OdemeAlKaynak kaynak, {bool urunModu = false}) => pencereAc<OdemeAlSonuc>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OdemeAlPenceresi(kaynak: kaynak, urunModu: urunModu),
    );

class OdemeAlPenceresi extends StatefulWidget {
  const OdemeAlPenceresi({super.key, required this.kaynak, this.urunModu = false, this.bitisBekleme = const Duration(milliseconds: 600)});

  final OdemeAlKaynak kaynak;
  final bool urunModu;

  /// Kalanı kapatan ödemeden sonra tüm satırların "Ödendi" göründüğü süre.
  final Duration bitisBekleme;

  @override
  State<OdemeAlPenceresi> createState() => _OdemeAlPenceresiState();
}

// Web CSS sabit renkleri (.pr-ym .nk #0f172a, .kr #059669, .pr-ust .al #047857 …).
const _yesil = Color(0xFF059669);
const _yesilKoyu = Color(0xFF047857);
const _kirmizi = Color(0xFFB91C1C);
const _amber = Color(0xFFB45309);

class _OdemeAlPenceresiState extends State<OdemeAlPenceresi> {
  OdemeAlKaynak get k => widget.kaynak;

  late OdemeAlMod _mod = widget.urunModu ? OdemeAlMod.urun : OdemeAlMod.tutar;
  String _tutar = '';
  bool _oto = true;
  int _kisi = 2;
  int _kisiBas = 0;
  bool _digerAcik = false;
  bool get _diger => _digerAcik;
  set _diger(bool v) {
    _digerAcik = v;
    if (v) {
      _digerKatman.show();
    } else {
      _digerKatman.hide();
    }
  }

  int? _sil;
  String _hata = '';
  List<({int tutar, String method})> _kisiT = [];
  bool _bitti = false;
  final _odak = FocusNode(debugLabel: 'odeme-al');
  final _digerBag = LayerLink();
  final _digerKatman = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    k.degisim.addListener(_degisti);
    _sonKalan = _kalan;
    if (_mod != OdemeAlMod.urun) _tutarYaz(_kalan);
  }

  @override
  void dispose() {
    k.degisim.removeListener(_degisti);
    _odak.dispose();
    super.dispose();
  }

  /// Otomatik yazılan tutarın dayandığı kalan: arkadaki tazeleme toplamı değiştirirse
  /// (elle yazılmamışsa) tutar yeni kalana eşitlenir.
  int _sonKalan = 0;
  bool _bekliyor = false;

  void _degisti() {
    if (!mounted) return;
    setState(() {
      final y = _kalan;
      if (y != _sonKalan && _mod == OdemeAlMod.tutar && _oto && _tutar == OdemeAlHesap.kurusMetin(math.max(0, _sonKalan))) _tutarYaz(y);
      _sonKalan = y;
    });
  }

  // ───────── türetilenler (web computed) ─────────
  int get _alinan => k.odemeler.fold(0, (t, o) => t + o.tutar);
  int get _kalan => k.toplam - _alinan;
  int get _secAdedi => k.secim.values.fold(0, (a, b) => a + b);
  bool get _tumuSecili => k.satirlar.every((x) => (k.secim[x.anahtar] ?? 0) >= x.kalanAdet);
  bool get _secHazir => _mod == OdemeAlMod.urun && _secAdedi > 0 && !_tumuSecili && !k.secimHesaplaniyor && k.secimHata == null && k.secimTutari != null;

  /// Seçilenlerin tutarı (kalanla sınırlı); -1 = hesaplanıyor.
  int get _secToplam {
    if (_mod != OdemeAlMod.urun || _secAdedi == 0) return 0;
    if (_tumuSecili) return math.max(0, _kalan);
    if (_secHazir) return math.min(k.secimTutari!, math.max(0, _kalan));
    return -1;
  }

  int get _etkinTutar => _mod == OdemeAlMod.urun ? math.max(0, _secToplam) : OdemeAlHesap.metinKurus(_tutar);
  int get _kalanKisi => math.max(1, _kisi - _kisiBas);
  int get _kisiMax => OdemeAlHesap.kisiMax(k.odemeler.length, _kisiBas);
  int get _kisiPayi => OdemeAlHesap.kisiPayi(_kalan, _kalanKisi);
  int get _adet => k.satirlar.fold(0, (t, x) => t + x.adet);
  int get _tutarla => k.odemeler.where((o) => o.adet.isEmpty).fold(0, (t, o) => t + o.tutar);
  bool get _hepOdendi => _bitti || (_kalan <= 0 && k.odemeler.isNotEmpty);
  bool get _nakitVar => k.yontemler.any((y) => y.k == 'cash');
  ({String k, String ad})? get _kart => k.yontemler.where((y) => y.k == 'credit_card').firstOrNull ?? k.yontemler.where((y) => y.k != 'cash').firstOrNull;
  List<({String k, String ad})> get _digerYontemler => k.yontemler.where((y) => y.k != 'cash' && y.k != _kart?.k).toList();
  bool get _maliDisiVar => k.maliDisi && (_nakitVar || _kart != null);
  bool get _digerVar => _maliDisiVar || _digerYontemler.isNotEmpty;
  bool get _maliDisiSatis => k.odemeler.any((o) => o.maliYok);
  String _yontemAdi(String m) => OdemeAlHesap.yontemAdi(m, k.yontemler);

  // ───────── eylemler ─────────
  void _tutarYaz(int m) {
    _tutar = OdemeAlHesap.kurusMetin(math.max(0, m));
    _oto = true;
  }

  void _modDegis(OdemeAlMod m) => setState(() {
        _mod = m;
        _hata = '';
        _sil = null;
        if (m != OdemeAlMod.urun) k.secimYaz(const {});
        if (m == OdemeAlMod.kisi) {
          _kisiBas = 0;
          _kisiT = [];
          _kisi = math.min(_kisi, _kisiMax);
          _tutarYaz(OdemeAlHesap.kisiPayi(_kalan, _kisi));
        } else if (m == OdemeAlMod.tutar) {
          _tutarYaz(_kalan);
        }
      });

  void _kisiDegis(int n) => setState(() {
        _kisi = n.clamp(2, _kisiMax);
        if (_kisiBas >= _kisi) _kisiBas = _kisi - 1;
        _tutarYaz(_kisiPayi);
      });

  void _tus(String t) {
    if (_mod == OdemeAlMod.urun) return; // seçerek öde: tutar elle değişmez
    final r = OdemeAlHesap.tus(_tutar, _oto, t);
    setState(() {
      _hata = '';
      if (r != null) {
        _tutar = r.metin;
        _oto = r.oto;
      }
    });
  }

  void _hizli(double oran) => setState(() {
        _hata = '';
        _tutarYaz(oran >= 1 ? _kalan : (_kalan * oran).ceil());
      });

  void _secimDegis(void Function(Map<String, int> m) f) {
    final m = Map<String, int>.of(k.secim);
    f(m);
    k.secimYaz(m);
  }

  void _satirSec(OdemeAlSatir x) {
    if (x.kalanAdet <= 0) return;
    setState(() {
      _hata = '';
      if (_mod != OdemeAlMod.urun) {
        _diger = false;
        _mod = OdemeAlMod.urun;
        _sil = null;
        _secimDegis((m) => m
          ..clear()
          ..[x.anahtar] = x.kalanAdet);
        return;
      }
      _secimDegis((m) {
        if (m.remove(x.anahtar) == null) m[x.anahtar] = x.kalanAdet;
      });
    });
  }

  void _tumunuSec() => setState(() {
        _hata = '';
        if (_mod != OdemeAlMod.urun) {
          _mod = OdemeAlMod.urun;
          _sil = null;
        }
        _secimDegis((m) {
          for (final x in k.satirlar) {
            if (x.kalanAdet > 0) m[x.anahtar] = x.kalanAdet;
          }
        });
      });

  void _secAdet(OdemeAlSatir x, int d) => setState(() => _secimDegis((m) {
        final n = (m[x.anahtar] ?? 0) + d;
        if (n <= 0) {
          m.remove(x.anahtar);
        } else {
          m[x.anahtar] = math.min(x.kalanAdet, n);
        }
      }));

  void _kapat() {
    if (_bitti) return;
    Navigator.of(context).pop();
  }

  Future<void> _al(String method, {bool maliYok = false}) async {
    if (_bitti || _bekliyor) return;
    setState(() {
      _hata = '';
      _sil = null;
    });
    if (k.hesaplaniyor) {
      // Pencere ağ beklemeden açıldı: tazeleme sürüyorsa yanıtı bekle, yeni tutarla devam.
      setState(() {
        _bekliyor = true;
        _hata = 'Tutar hesaplanıyor, bir saniye…';
      });
      try {
        await k.hesapBekle().timeout(const Duration(seconds: 6), onTimeout: () {});
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _bekliyor = false;
        _hata = '';
      });
      if (_bitti) return;
    }
    final kalan = _kalan;
    final tutar = _etkinTutar;
    final h = k.hesaplaniyor
        ? 'Tutar hesaplanıyor, bir saniye…'
        : (k.hesapHata ?? OdemeAlHesap.dogrula(kalan: kalan, tutar: tutar, odemeSayisi: k.odemeler.length, urunModu: _mod == OdemeAlMod.urun));
    if (h != null) {
      setState(() => _hata = h);
      return;
    }
    final sonMu = tutar == kalan;
    // Seçerek ödeme: tam seçilenlerin tutarı alınıyorsa ürünler "ödendi" işaretlenir.
    final ps = _mod == OdemeAlMod.urun && !_tumuSecili && _secHazir && tutar < kalan ? Map<String, int>.of(k.secim) : const <String, int>{};
    final parca = OdemeAlParca(method: method, tutar: tutar, adet: ps, maliYok: maliYok);
    _diger = false;
    if (sonMu) {
      // Son ödeme: pencere kapanır (mali bekleme penceresi üst üste binmez), sipariş gider.
      setState(() => _bitti = true);
      await Future<void>.delayed(widget.bitisBekleme);
      if (mounted) Navigator.of(context).pop(OdemeAlSonuc(OdemeAlParca(method: method, tutar: tutar, maliYok: maliYok)));
      return;
    }
    setState(() => _bekliyor = true);
    final alindi = await k.odemeEkle(parca);
    if (!mounted) return;
    setState(() => _bekliyor = false);
    if (!alindi) {
      setState(() => _hata = k.sonHata ?? 'Ödeme alınamadı.');
      return;
    }
    if (ps.isNotEmpty) k.secimYaz(const {});
    setState(() {
      if (_mod == OdemeAlMod.kisi) {
        _kisiT = [..._kisiT.take(_kisiBas), (tutar: tutar, method: method)];
        _kisiBas = math.min(_kisi - 1, _kisiBas + 1);
      }
      if (_mod == OdemeAlMod.kisi) {
        _tutarYaz(_kisiPayi);
      } else if (_mod == OdemeAlMod.tutar) {
        _tutarYaz(_kalan);
      }
    });
    context.bildir2('${para(tutar)} ${maliYok ? 'Diğer · ' : ''}${_yontemAdi(method)} alındı', 'Kalan ${para(_kalan)}');
  }

  /// Kalan 0 (ör. toplam düştü) ve ödemeler alınmış: siparişi gönder.
  Future<void> _gonder() async {
    if (_bitti || _kalan != 0 || k.odemeler.isEmpty) return;
    setState(() => _bitti = true);
    await Future<void>.delayed(widget.bitisBekleme);
    if (mounted) Navigator.of(context).pop(const OdemeAlSonuc(null));
  }

  /// Alınmış ödemeyi geri ver — satır içinde onaylanır.
  Future<void> _geriVer(int i) async {
    if (_sil != i) {
      setState(() => _sil = i);
      return;
    }
    final o = await k.odemeSil(i);
    if (!mounted) return;
    if (o == null && k.sonHata != null) {
      setState(() {
        _sil = null;
        _hata = k.sonHata!;
      });
      return;
    }
    setState(() {
      _sil = null;
      if (_mod == OdemeAlMod.kisi && o != null && o.adet.isEmpty && _kisiBas > 0) {
        _kisiBas -= 1;
        _kisiT = _kisiT.take(_kisiBas).toList();
      }
      if (_mod == OdemeAlMod.kisi) {
        _tutarYaz(_kisiPayi);
      } else if (_mod == OdemeAlMod.tutar) {
        _tutarYaz(_kalan);
      }
    });
    if (o != null) context.bildir2('${para(o.tutar)} ${_yontemAdi(o.method)} geri verildi (iade edin)', 'Kalan ${para(_kalan)}');
  }

  KeyEventResult _klavye(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final l = e.logicalKey;
    if (l == LogicalKeyboardKey.escape) {
      _kapat();
      return KeyEventResult.handled;
    }
    final c = e.character;
    if (c != null && RegExp(r'^[0-9]$').hasMatch(c)) {
      _tus(c);
    } else if (c == ',' || c == '.' || l == LogicalKeyboardKey.numpadDecimal || l == LogicalKeyboardKey.numpadComma) {
      _tus(',');
    } else if (l == LogicalKeyboardKey.backspace) {
      _tus('del');
    } else if (l == LogicalKeyboardKey.delete) {
      _tus('C');
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ───────── çizim ─────────
  @override
  Widget build(BuildContext context) {
    final ekran = MediaQuery.sizeOf(context);
    final dar = ekran.width <= 700;
    final orta = ekran.width <= 1100;
    final alcak = ekran.height <= 760;
    final w = dar ? ekran.width : math.min(1340.0, ekran.width - 32);
    final h = dar ? ekran.height : math.min(860.0, ekran.height - 32);
    final o = _Olcu(alcak: alcak, dar: dar, orta: orta);
    return Focus(
      focusNode: _odak,
      autofocus: true,
      onKeyEvent: _klavye,
      child: Center(
        child: Material(
          key: const ValueKey('odeme-al'),
          color: Renk.yuzey,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(dar ? 0 : 24),
          child: SizedBox(
            width: w,
            height: h,
            child: SafeArea(
              top: dar,
              bottom: dar,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _baslik(o),
                _ilerleme(),
                Expanded(child: _govde(o)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _govde(_Olcu o) {
    final pad = EdgeInsets.symmetric(horizontal: o.alcak ? 14 : 18, vertical: o.alcak ? 10 : 16);
    final ara = o.alcak ? 10.0 : 14.0;
    final sutunAra = o.alcak ? 12.0 : 16.0;
    if (o.dar) {
      // Telefon: tek sütun, gövde kayar (web ≤700: sol · pad · yk · ls).
      return SingleChildScrollView(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _sag(o, kaydir: false),
          SizedBox(height: ara),
          _tusTakimi(o, satir: 54),
          SizedBox(height: ara),
          _yontemBolumu(o),
          SizedBox(height: ara),
          _odemeler(o, kaydir: false),
        ]),
      );
    }
    final tuslar = Center(child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 520), child: _tusTakimi(o)));
    if (o.orta) {
      // Tablet / 1024: iki sütun (web ≤1100: "pad sol" / "pad ls" / "pad yk").
      return Padding(
        padding: pad,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 115, child: tuslar),
          SizedBox(width: sutunAra),
          Expanded(
            flex: 100,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: _sag(o)),
              SizedBox(height: ara),
              ConstrainedBox(constraints: BoxConstraints(minHeight: 64, maxHeight: o.alcak ? 130 : 170), child: _odemeler(o)),
              SizedBox(height: ara),
              _yontemBolumu(o),
            ]),
          ),
        ]),
      );
    }
    // Masaüstü (web v11): tuş takımı SOL | alınan ödemeler ORTA | tutar + ürünler + yöntemler SAĞ.
    return Padding(
      padding: pad,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(flex: 140, child: tuslar),
        SizedBox(width: sutunAra),
        Expanded(flex: 80, child: _odemeler(o)),
        SizedBox(width: sutunAra),
        Expanded(
          flex: 95,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _sag(o)),
            SizedBox(height: ara),
            _yontemBolumu(o),
          ]),
        ),
      ]),
    );
  }

  /// Başlık: simge + "Ödeme al" + sepet özeti · Toplam / Alınan / Kalan kutuları · kapat.
  Widget _baslik(_Olcu o) {
    final alinan = _alinan;
    final kalan = _kalan;
    final kismi = alinan > 0 && kalan > 0;
    Widget kutu(String e, int t, {Color? zemin, Color? yazi, Color? etiket, double min = 120, double boy = 22, Border? kenar}) => Container(
          constraints: BoxConstraints(minWidth: o.dar ? 0 : (o.alcak ? math.min(min, 140) - 20 : min)),
          padding: EdgeInsets.symmetric(horizontal: o.dar ? 8 : (o.alcak ? 12 : 16), vertical: o.dar ? 5 : (o.alcak ? 4 : 7)),
          decoration: BoxDecoration(color: zemin ?? Renk.ic, borderRadius: BorderRadius.circular(14), border: kenar),
          child: Column(crossAxisAlignment: o.dar ? CrossAxisAlignment.start : CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            Text(OdemeAlHesap.buyukHarf(e), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .5, color: etiket ?? Renk.soluk)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(para(t), style: TextStyle(fontSize: o.dar ? (boy > 22 ? 17 : 15) : (o.alcak ? boy * .8 : boy), fontWeight: FontWeight.w800, height: 1.2, color: yazi ?? Renk.yazi, fontFeatures: tabloRakam)),
            ),
          ]),
        );
    final kalanZemin = kalan < 0 ? _kirmizi : (kalan == 0 ? _yesil : Renk.marka);
    final kutular = [
      kutu('Toplam', k.toplam),
      kutu(kismi ? 'Kısmi ödeme alındı' : 'Alınan', alinan,
          yazi: _yesilKoyu,
          zemin: kismi ? const Color(0xFFECFDF5) : null,
          etiket: kismi ? _yesilKoyu : null,
          kenar: kismi ? Border.all(color: const Color(0xFFA7F3D0)) : null),
      kutu(kalan < 0 ? 'Fazla' : 'Kalan', kalan.abs(), zemin: kalanZemin, yazi: Colors.white, etiket: Colors.white.withValues(alpha: .8), min: 170, boy: 28),
    ];
    final simge = Container(
      width: o.alcak ? 38 : 46,
      height: o.alcak ? 38 : 46,
      decoration: BoxDecoration(color: Renk.marka, borderRadius: BorderRadius.circular(o.alcak ? 12 : 14)),
      child: Icon(Icons.account_balance_wallet_outlined, color: Colors.white, size: o.alcak ? 20 : 22),
    );
    final baslik = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('Ödeme al', style: TextStyle(fontFamily: baslikYaziTipi, fontSize: o.alcak ? 18 : 21, fontWeight: FontWeight.w800, color: Renk.yazi)),
      if (!o.dar) Text(k.altBaslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: Renk.soluk)),
    ]);
    final kapat = IconButton(
      key: const ValueKey('odeme-al-kapat'),
      tooltip: 'Kapat',
      onPressed: _bitti ? null : _kapat,
      icon: const Icon(Icons.close_rounded, size: 22),
    );
    final govde = o.orta
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [simge, const SizedBox(width: 12), Expanded(child: baslik), kapat]),
            const SizedBox(height: 8),
            Row(children: [
              for (var i = 0; i < kutular.length; i++) ...[
                if (i > 0) SizedBox(width: o.dar ? 6 : 10),
                Expanded(child: kutular[i]),
              ],
            ]),
          ])
        : Row(children: [
            simge,
            const SizedBox(width: 14),
            Flexible(child: baslik),
            const SizedBox(width: 14),
            Expanded(
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                for (var i = 0; i < kutular.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Flexible(child: kutular[i]),
                ],
              ]),
            ),
            const SizedBox(width: 6),
            kapat,
          ]);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: o.alcak ? 14 : 18, vertical: o.alcak ? 8 : 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.alphaBlend(Renk.marka.withValues(alpha: .06), Renk.yuzey), Renk.yuzey]),
      ),
      child: govde,
    );
  }

  Widget _ilerleme() {
    final t = k.toplam;
    final f = t > 0 ? (_alinan / t).clamp(0.0, 1.0) : 0.0;
    return Container(
      height: 5,
      color: Renk.ic,
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: f,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFF10B981), _yesil]),
            borderRadius: BorderRadius.horizontal(right: Radius.circular(999)),
          ),
        ),
      ),
    );
  }

  /// Web .pr-pad: 4×4 tuş takımı; Ürün seçte soluk ve pasif.
  Widget _tusTakimi(_Olcu o, {double? satir}) {
    final ara = o.alcak ? 7.0 : 10.0;
    Widget tus(String etiket, VoidCallback bas, {bool hizli = false, bool temizle = false, Widget? ic, Key? anahtar}) {
      final r = BorderRadius.circular(o.alcak ? 13 : 16);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: hizli && !temizle ? Color.alphaBlend(Renk.marka.withValues(alpha: .09), Renk.yuzey) : Renk.yuzey,
          borderRadius: r,
          boxShadow: const [BoxShadow(color: Color(0x140F172A), offset: Offset(0, 1)), BoxShadow(color: Color(0x2E0F172A), blurRadius: 6, spreadRadius: -3, offset: Offset(0, 2))],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Dokun(
            key: anahtar ?? ValueKey('tus-$etiket'),
            borderRadius: r,
            canRequestFocus: false,
            onTap: bas,
            child: Center(
              child: ic ??
                  Text(etiket,
                      style: TextStyle(
                        fontSize: hizli ? 16 : (o.alcak ? 24 : 30),
                        fontWeight: hizli ? FontWeight.w800 : FontWeight.w700,
                        color: temizle ? Renk.soluk : (hizli ? Renk.marka : Renk.yazi),
                        fontFeatures: tabloRakam,
                      )),
            ),
          ),
        ),
      );
    }

    final satirlar = [
      [tus('1', () => _tus('1')), tus('2', () => _tus('2')), tus('3', () => _tus('3')), tus('Tamamı', () => _hizli(1), hizli: true)],
      [tus('4', () => _tus('4')), tus('5', () => _tus('5')), tus('6', () => _tus('6')), tus('1/2', () => _hizli(1 / 2), hizli: true)],
      [tus('7', () => _tus('7')), tus('8', () => _tus('8')), tus('9', () => _tus('9')), tus('1/3', () => _hizli(1 / 3), hizli: true)],
      [
        tus('', () => _tus('del'), ic: const Icon(Icons.arrow_back_rounded, size: 22, color: _kirmizi), anahtar: const ValueKey('tus-sil')),
        tus('0', () => _tus('0')),
        tus(',', () => _tus(',')),
        tus('Temizle', () => _tus('C'), hizli: true, temizle: true),
      ],
    ];
    final pasif = _mod == OdemeAlMod.urun;
    Widget sat(List<Widget> l) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < l.length; i++) ...[if (i > 0) SizedBox(width: ara), Expanded(child: l[i])],
        ]);
    final govde = Container(
      key: const ValueKey('odeme-al-tuslar'),
      padding: EdgeInsets.all(o.alcak ? 8 : 12),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(20)),
      child: satir != null
          ? Column(children: [
              for (var i = 0; i < satirlar.length; i++) ...[if (i > 0) SizedBox(height: ara), SizedBox(height: satir, child: sat(satirlar[i]))],
            ])
          : Column(children: [
              for (var i = 0; i < satirlar.length; i++) ...[if (i > 0) SizedBox(height: ara), Expanded(child: sat(satirlar[i]))],
            ]),
    );
    return IgnorePointer(ignoring: pasif, child: Opacity(opacity: pasif ? .38 : 1, child: govde));
  }

  /// Sağ üst: Tutar | Ürün seç | Eşit böl + alınacak tutar + ürün listesi / kişi kartları.
  Widget _sag(_Olcu o, {bool kaydir = true}) {
    final ara = o.alcak ? 7.0 : 10.0;
    final kisiMax = _kisiMax;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _anahtar(o),
      SizedBox(height: ara),
      _tutarKutusu(o),
      if (_mod == OdemeAlMod.kisi) ...[
        SizedBox(height: ara),
        _kisiSayaci(o, kisiMax),
        SizedBox(height: ara),
        if (kaydir) Flexible(child: _kisiKartlari(o)) else _kisiKartlari(o, kaydir: false),
        if (_kisi >= kisiMax) ...[
          const SizedBox(height: 6),
          Text('Bir siparişte en çok $odemeAlMax ödeme alınabilir.', style: TextStyle(fontSize: 12, color: Renk.soluk)),
        ],
      ] else ...[
        SizedBox(height: ara),
        if (kaydir) Expanded(child: _urunler(o)) else _urunler(o, kaydir: false),
      ],
    ]);
  }

  Widget _anahtar(_Olcu o) {
    Widget dugme(OdemeAlMod m, IconData ikon, String ad) {
      final on = _mod == m;
      return Expanded(
        child: Material(
          color: on ? Renk.yuzey : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          elevation: on ? 1 : 0,
          shadowColor: const Color(0x330F172A),
          child: Dokun(
            key: ValueKey('mod-${m.name}'),
            borderRadius: BorderRadius.circular(9),
            canRequestFocus: false,
            onTap: () => _modDegis(m),
            child: SizedBox(
              height: o.alcak ? 36 : 42,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: 15, color: on ? Renk.marka : Renk.soluk),
                const SizedBox(width: 6),
                Flexible(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: on ? Renk.yazi : Renk.soluk))),
              ]),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        dugme(OdemeAlMod.tutar, Icons.edit_outlined, 'Tutar'),
        dugme(OdemeAlMod.urun, Icons.checklist_rounded, 'Ürün seç'),
        dugme(OdemeAlMod.kisi, Icons.group_outlined, 'Eşit böl'),
      ]),
    );
  }

  /// Web .pr-gir: yazılabilir "Alınacak tutar" (Ürün seçte "Seçilenlerin tutarı").
  Widget _tutarKutusu(_Olcu o) {
    final urun = _mod == OdemeAlMod.urun;
    final st = _secToplam;
    final deger = urun ? (_secAdedi == 0 ? '0' : (st < 0 ? '…' : OdemeAlHesap.kurusMetin(st))) : (_tutar.isEmpty ? '0' : _tutar);
    final vurgu = _oto && _tutar.isNotEmpty && !urun;
    String? ipucu;
    var ipucuMarka = true;
    if (urun) {
      ipucu = _secAdedi == 0 ? 'Ürün seçin' : (st < 0 ? 'Hesaplanıyor…' : 'Ödeme sonrası kalan ${para(math.max(0, _kalan - st))}');
      ipucuMarka = false;
    } else if (_mod == OdemeAlMod.tutar && !o.alcak) {
      ipucu = vurgu ? 'Başka tutar için yazmaya başlayın' : 'Tutarı yazın';
    }
    return Container(
      padding: EdgeInsets.symmetric(horizontal: o.alcak ? 14 : 16, vertical: o.alcak ? 10 : 14),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Renk.marka, width: 2),
        boxShadow: [BoxShadow(color: Renk.marka.withValues(alpha: o.alcak ? .10 : .12), spreadRadius: o.alcak ? 3 : 5)],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(urun ? 'Seçilenlerin tutarı' : 'Alınacak tutar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Renk.ikinci)),
        SizedBox(height: o.alcak ? 3 : 4),
        Container(
          constraints: BoxConstraints(minHeight: o.alcak ? 40 : 58),
          padding: EdgeInsets.symmetric(horizontal: o.alcak ? 10 : 12, vertical: 2),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.center, children: [
            Text('₺', style: TextStyle(fontSize: o.alcak ? 20 : 26, fontWeight: FontWeight.w700, color: Renk.soluk)),
            const SizedBox(width: 4),
            Flexible(
              child: Container(
                padding: vurgu ? const EdgeInsets.symmetric(horizontal: 6) : EdgeInsets.zero,
                decoration: vurgu ? BoxDecoration(color: Renk.marka.withValues(alpha: .18), borderRadius: BorderRadius.circular(8)) : null,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(deger,
                      key: const ValueKey('odeme-al-tutar'),
                      maxLines: 1,
                      style: TextStyle(fontSize: o.alcak ? 28 : 44, fontWeight: FontWeight.w800, height: 1.15, color: Renk.yazi, fontFeatures: tabloRakam)),
                ),
              ),
            ),
            if (!urun) ...[
              const SizedBox(width: 3),
              Container(width: 3, height: o.alcak ? 28 : 38, decoration: BoxDecoration(color: Renk.marka, borderRadius: BorderRadius.circular(2))),
            ],
          ]),
        ),
        if (ipucu != null) ...[
          SizedBox(height: o.alcak ? 3 : 4),
          Row(children: [
            if (ipucuMarka) ...[Icon(Icons.keyboard_outlined, size: 14, color: Renk.marka), const SizedBox(width: 6)],
            Expanded(
              child: Text(ipucu,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: ipucuMarka ? FontWeight.w600 : FontWeight.w700, color: ipucuMarka ? Renk.marka : Renk.ikinci)),
            ),
          ]),
        ],
      ]),
    );
  }

  Widget _kisiSayaci(_Olcu o, int kisiMax) {
    final b = o.alcak ? 36.0 : 42.0;
    Widget dugme(String t, String etiket, VoidCallback? bas, Key anahtar) => SizedBox(
          width: b,
          height: b,
          child: Material(
            color: Renk.ic,
            borderRadius: BorderRadius.circular(10),
            child: Dokun(
              key: anahtar,
              borderRadius: BorderRadius.circular(10),
              onTap: bas,
              child: Center(
                child: Text(t, semanticsLabel: etiket, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: bas == null ? Renk.soluk.withValues(alpha: .5) : Renk.yazi)),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.cizgi)),
      child: Row(children: [
        Expanded(child: Text('Kaç kişi?', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Renk.ikinci))),
        dugme('−', 'Azalt', _kisi <= 2 || _kisi - 1 <= _kisiBas ? null : () => _kisiDegis(_kisi - 1), const ValueKey('kisi-azalt')),
        SizedBox(
          width: 44,
          child: Text('$_kisi', key: const ValueKey('kisi-sayi'), textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: tabloRakam)),
        ),
        dugme('+', 'Artır', _kisi >= kisiMax ? null : () => _kisiDegis(_kisi + 1), const ValueKey('kisi-artir')),
      ]),
    );
  }

  /// Kişi kartları (Ödendi ✓ / sıradaki / bekliyor) — web .pr-kl.
  Widget _kisiKartlari(_Olcu o, {bool kaydir = true}) {
    final kalan = _kalan;
    final l = [
      for (var i = 0; i < _kisi; i++)
        if (i < _kisiBas)
          (no: i + 1, durum: 'odendi', tutar: i < _kisiT.length ? _kisiT[i].tutar : 0, method: i < _kisiT.length ? _kisiT[i].method : '')
        else if (i == _kisiBas)
          (no: i + 1, durum: 'sirada', tutar: _kisiPayi, method: '')
        else
          (no: i + 1, durum: 'bekliyor', tutar: OdemeAlHesap.kisiPayi(kalan, _kisi - _kisiBas, i - _kisiBas), method: ''),
    ];
    return LayoutBuilder(builder: (_, c) {
      const ara = 6.0;
      final n = math.max(1, ((c.maxWidth + ara) / (118 + ara)).floor());
      final gen = (c.maxWidth - ara * (n - 1)) / n;
      final w = Wrap(spacing: ara, runSpacing: ara, children: [
        for (final x in l)
          Container(
            key: ValueKey('kisi-kart-${x.no}'),
            width: gen,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: x.durum == 'odendi' ? const Color(0xFFF0FDF4) : Renk.yuzey,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: x.durum == 'odendi' ? const Color(0xFFBBF7D0) : (x.durum == 'sirada' ? Renk.marka : Renk.cizgi)),
              boxShadow: x.durum == 'sirada' ? [BoxShadow(color: Renk.marka.withValues(alpha: .14), spreadRadius: 3)] : null,
            ),
            child: Row(children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: x.durum == 'odendi' ? _yesil : (x.durum == 'sirada' ? Renk.marka : Renk.ic)),
                child: x.durum == 'odendi'
                    ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                    : Text('${x.no}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: x.durum == 'sirada' ? Colors.white : Renk.ikinci)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  FittedBox(fit: BoxFit.scaleDown, child: Text(para(x.tutar), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: tabloRakam))),
                  SizedBox(
                    height: 13,
                    child: Text(
                      x.durum == 'odendi' ? OdemeAlHesap.buyukBas(_yontemAdi(x.method)) : (x.durum == 'sirada' ? 'sıradaki' : ''),
                      style: TextStyle(fontSize: 11, height: 1.1, fontWeight: FontWeight.w700, color: x.durum == 'odendi' ? _yesilKoyu : (x.durum == 'sirada' ? Renk.marka : Renk.soluk)),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
      ]);
      return kaydir ? SingleChildScrollView(child: w) : w;
    });
  }

  /// Web .pr-ur: sepetteki ürünler; Ürün seçte satıra dokun = seç, adet azalt/artır.
  Widget _urunler(_Olcu o, {bool kaydir = true}) {
    final urun = _mod == OdemeAlMod.urun;
    final secAdedi = _secAdedi;
    final hep = _hepOdendi;
    final tutarla = _tutarla;
    final satirlar = k.satirlar;
    final govde = [
      for (final x in satirlar) _urunSatiri(o, x, urun: urun, hep: hep),
    ];
    final bas = Container(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: o.alcak ? 7 : 9),
      decoration: BoxDecoration(color: Renk.ic, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        Icon(Icons.receipt_long_outlined, size: 15, color: Renk.ikinci),
        const SizedBox(width: 6),
        Text(OdemeAlHesap.buyukHarf('Ürünler'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: .5, color: Renk.ikinci)),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(999)),
          child: Text(urun && secAdedi > 0 ? '$secAdedi seçili' : '$_adet', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Renk.ikinci)),
        ),
        if (tutarla > 0 && !hep) ...[
          const SizedBox(width: 6),
          Flexible(child: Text('Tutarla ${para(tutarla)} alındı', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.ikinci))),
        ] else
          const Spacer(),
        const SizedBox(width: 6),
        SizedBox(
          height: 26,
          child: OutlinedButton(
            key: const ValueKey('urun-tumu'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              minimumSize: const Size(0, 26),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: Renk.marka,
              side: BorderSide(color: Renk.markaKenar),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              textStyle: const TextStyle(fontFamily: yaziTipi, fontSize: 11.5, fontWeight: FontWeight.w800),
            ),
            onPressed: hep ? null : (urun && secAdedi > 0 ? () => setState(() => k.secimYaz(const {})) : _tumunuSec),
            child: Text(urun && secAdedi > 0 ? 'Seçimi temizle' : 'Tümünü seç'),
          ),
        ),
      ]),
    );
    final liste = kaydir ? ListView(padding: EdgeInsets.zero, children: govde) : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: govde);
    return Container(
      key: const ValueKey('odeme-al-urunler'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: urun ? Color.alphaBlend(Renk.marka.withValues(alpha: .45), Renk.cizgi) : Renk.cizgi),
        boxShadow: urun ? [BoxShadow(color: Renk.marka.withValues(alpha: .08), spreadRadius: 3)] : null,
      ),
      child: kaydir
          ? LayoutBuilder(
              // Çok kısa alanda başlık da listeyle birlikte kayar (taşma olmaz).
              builder: (_, c) => c.maxHeight < 110
                  ? ListView(padding: EdgeInsets.zero, children: [bas, ...govde])
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [bas, Expanded(child: liste)]),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [bas, liste]),
    );
  }

  Widget _urunSatiri(_Olcu o, OdemeAlSatir x, {required bool urun, required bool hep}) {
    final sec = k.secim[x.anahtar] ?? 0;
    final on = !hep && urun && sec > 0;
    final odenen = x.odenenAdet;
    final od = hep || (x.kalanAdet == 0 && odenen > 0);
    final kilit = x.kalanAdet <= 0;
    final isaret = hep || on || kilit;
    final alt = [if ((x.kisi ?? '').isNotEmpty) x.kisi!, if (x.detay.isNotEmpty) x.detay].join(' · ');
    Widget rozet(String t, Color z, Color y) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: z, borderRadius: BorderRadius.circular(6)),
          child: Text(t, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: y)),
        );
    final kutuRenk = od ? _yesil : (on ? Renk.marka : null);
    final satir = Dokun(
      key: ValueKey('urun-${x.anahtar}'),
      onTap: hep || kilit ? null : () => _satirSec(x),
      child: Opacity(
        opacity: od ? .6 : 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: o.alcak ? 40 : 46),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: o.alcak ? 4 : 6),
            child: Row(children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: kutuRenk ?? Renk.yuzey,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: kutuRenk ?? Renk.cizgiKoyu, width: 2),
                ),
                child: isaret ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: '${x.adet}× ', style: TextStyle(fontWeight: FontWeight.w800, color: Renk.marka, fontFeatures: tabloRakam)),
                      TextSpan(text: x.ad),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi),
                  ),
                  if (alt.isNotEmpty) Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
                ]),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                if (x.ikram)
                  x.elleIkram ? rozet('İkram', const Color(0xFFFCE7F3), const Color(0xFFBE185D)) : rozet('Ödül', _yesil, Colors.white)
                else
                  Text(para(x.tutar), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: tabloRakam)),
                if (hep || odenen > 0)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.check_rounded, size: 11, color: _yesilKoyu),
                    const SizedBox(width: 3),
                    Text(hep || x.kalanAdet == 0 ? 'Ödendi' : '$odenen/${x.adet} ödendi', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _yesilKoyu)),
                  ]),
              ]),
            ]),
          ),
        ),
      ),
    );
    final adetSatiri = urun && sec > 0 && x.kalanAdet > 1
        ? Padding(
            padding: const EdgeInsets.fromLTRB(43, 0, 12, 8),
            child: Row(children: [
              Text('Adet', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.ikinci)),
              const SizedBox(width: 8),
              _kucukDugme('−', () => _secAdet(x, -1), ValueKey('adet-azalt-${x.anahtar}')),
              SizedBox(
                width: 46,
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '$sec', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.yazi)),
                    TextSpan(text: '/${x.kalanAdet}', style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
                  ]),
                  textAlign: TextAlign.center,
                ),
              ),
              _kucukDugme('+', sec >= x.kalanAdet ? null : () => _secAdet(x, 1), ValueKey('adet-artir-${x.anahtar}')),
            ]),
          )
        : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: on ? Color.alphaBlend(Renk.marka.withValues(alpha: .07), Renk.yuzey) : null,
        border: Border(left: BorderSide(color: on ? Renk.marka : Colors.transparent, width: 3), bottom: BorderSide(color: Renk.cizgi)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [satir, ?adetSatiri]),
    );
  }

  Widget _kucukDugme(String t, VoidCallback? bas, Key anahtar) => SizedBox(
        width: 32,
        height: 32,
        child: Material(
          color: Renk.yuzey,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9), side: BorderSide(color: Renk.cizgi)),
          child: Dokun(
            key: anahtar,
            borderRadius: BorderRadius.circular(9),
            onTap: bas,
            child: Center(child: Text(t, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: bas == null ? Renk.soluk : Renk.yazi))),
          ),
        ),
      );

  /// Web .pr-ls: alınan ödemeler (boşsa "Henüz ödeme yok").
  Widget _odemeler(_Olcu o, {bool kaydir = true}) {
    final l = k.odemeler;
    final bas = Container(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: o.alcak ? 7 : 10),
      decoration: BoxDecoration(color: Renk.ic, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        Icon(Icons.history_rounded, size: 15, color: Renk.ikinci),
        const SizedBox(width: 6),
        Expanded(child: Text(OdemeAlHesap.buyukHarf('Alınan ödemeler'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: .5, color: Renk.ikinci))),
        if (l.isNotEmpty) Text('${l.length}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.ikinci)),
      ]),
    );
    final satirlar = [for (var i = 0; i < l.length; i++) _odemeSatiri(o, i, l[i])];
    final Widget icerik = l.isEmpty
        ? Padding(
            padding: const EdgeInsets.all(12),
            child: Center(child: Text('Henüz ödeme yok', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Renk.soluk))),
          )
        : (kaydir ? ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: satirlar) : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: satirlar));
    return Container(
      key: const ValueKey('odeme-al-odemeler'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(18), border: Border.all(color: Renk.cizgi)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        bas,
        if (kaydir) Flexible(child: icerik) else icerik,
      ]),
    );
  }

  Widget _odemeSatiri(_Olcu o, int i, OdemeAlParca p) {
    final sil = _sil == i;
    final nakit = p.method == 'cash';
    final alt = p.adet.isNotEmpty
        ? 'seçili ürünler'
        : (p.verilen != null && p.verilen! > p.tutar ? 'verilen ${para(p.verilen!)} · üstü ${para(p.verilen! - p.tutar)}' : '${i + 1}. ödeme');
    final ust = Row(children: [
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: nakit ? const Color(0xFFECFDF5) : Color.alphaBlend(Renk.marka.withValues(alpha: .10), Renk.yuzey),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(nakit ? Icons.payments_outlined : Icons.credit_card_rounded, size: 16, color: nakit ? _yesilKoyu : Renk.marka),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(OdemeAlHesap.buyukBas('${p.maliYok ? 'Diğer · ' : ''}${_yontemAdi(p.method)}'),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
          Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Renk.soluk)),
        ]),
      ),
      const SizedBox(width: 10),
      Text(para(p.tutar), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: tabloRakam)),
      if (!sil) ...[
        const SizedBox(width: 10),
        SizedBox(
          width: 34,
          height: 34,
          child: Material(
            color: Renk.yuzey,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: Renk.cizgi)),
            child: Dokun(
              key: ValueKey('odeme-sil-$i'),
              borderRadius: BorderRadius.circular(10),
              onTap: _bitti ? null : () => _geriVer(i),
              child: Tooltip(message: 'Ödemeyi geri ver: ${para(p.tutar)}', child: Icon(Icons.close_rounded, size: 15, color: Renk.soluk)),
            ),
          ),
        ),
      ],
    ]);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: o.alcak ? 6 : 9),
      decoration: BoxDecoration(color: sil ? const Color(0xFFFFF5F5) : null, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ust,
        if (sil)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 4, children: [
              const Text('Para geri verildi mi?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _kirmizi)),
              FilledButton(
                key: ValueKey('odeme-sil-evet-$i'),
                style: FilledButton.styleFrom(backgroundColor: _kirmizi, minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
                onPressed: () => _geriVer(i),
                child: const Text('Evet', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
                onPressed: () => setState(() => _sil = null),
                child: const Text('Vazgeç', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
      ]),
    );
  }

  /// Web .pr-yk: durum satırı + (Siparişi gönder) + Diğer paneli + Nakit / Kart / Diğer.
  Widget _yontemBolumu(_Olcu o) {
    final kalan = _kalan;
    final tutar = _etkinTutar;
    final kapali = _bitti || kalan <= 0 || tutar <= 0;
    Widget? durum;
    Widget mesaj(String t, Color yazi, Color zemin, {IconData? ikon}) => Container(
          padding: EdgeInsets.symmetric(horizontal: o.alcak ? 10 : 12, vertical: o.alcak ? 6 : 9),
          decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            if (ikon != null) ...[Icon(ikon, size: 15, color: yazi), const SizedBox(width: 7)],
            Expanded(child: Text(t, style: TextStyle(fontSize: o.alcak ? 12.5 : 13.5, fontWeight: FontWeight.w700, color: yazi))),
          ]),
        );
    if (_hata.isNotEmpty) {
      durum = mesaj(_hata, _kirmizi, const Color(0xFFFEF2F2), ikon: Icons.error_outline_rounded);
    } else if (kalan < 0) {
      durum = mesaj('Toplam alınanın altına düştü (${para(-kalan)} fazla) — fazla ödemeyi geri verin.', _kirmizi, const Color(0xFFFEF2F2), ikon: Icons.error_outline_rounded);
    } else if (_maliDisiSatis) {
      durum = mesaj('Bu satış mali cihaza gönderilmeyecek.', const Color(0xFF92400E), const Color(0xFFFFFBEB), ikon: Icons.info_outline_rounded);
    } else if (_mod == OdemeAlMod.urun && k.secimHata != null && _secAdedi > 0 && !_tumuSecili) {
      durum = mesaj(k.secimHata!, _kirmizi, const Color(0xFFFEF2F2), ikon: Icons.error_outline_rounded);
    } else if (_mod != OdemeAlMod.urun && tutar > 0 && tutar < kalan) {
      durum = mesaj('Ara ödeme · sonra kalan ${para(kalan - tutar)}', Renk.marka, Color.alphaBlend(Renk.marka.withValues(alpha: .07), Renk.yuzey));
    }
    final yuk = o.dar ? 58.0 : (o.alcak ? 54.0 : 64.0);
    Widget dugme({required Key anahtar, required IconData ikon, required String ad, required Color zemin, required Color yazi, VoidCallback? bas, BorderSide? kenar}) => SizedBox(
          height: yuk,
          child: Material(
            color: bas == null ? Renk.ic : zemin,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: bas == null ? BorderSide.none : (kenar ?? BorderSide.none)),
            child: Dokun(
              key: anahtar,
              borderRadius: BorderRadius.circular(16),
              onTap: bas,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(ikon, size: 22, color: bas == null ? Renk.soluk : yazi),
                  const SizedBox(width: 6),
                  Flexible(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: bas == null ? Renk.soluk : yazi))),
                ]),
              ),
            ),
          ),
        );
    final kart = _kart;
    final md = _maliDisiSatis;
    final dugmeler = <Widget>[
      if (_nakitVar)
        Expanded(
          child: dugme(
            anahtar: const ValueKey('odeme-nakit'),
            ikon: Icons.payments_outlined,
            ad: 'Nakit',
            zemin: const Color(0xFF0F172A),
            yazi: Colors.white,
            bas: kapali ? null : () => _al('cash', maliYok: md),
          ),
        ),
      if (kart != null)
        Expanded(
          child: dugme(
            anahtar: const ValueKey('odeme-kart'),
            ikon: Icons.credit_card_rounded,
            ad: kart.k == 'credit_card' ? 'Kart' : kart.ad,
            zemin: _yesil,
            yazi: Colors.white,
            bas: kapali ? null : () => _al(kart.k, maliYok: md),
          ),
        ),
      if (_digerVar)
        dugme(
          anahtar: const ValueKey('odeme-diger'),
          ikon: Icons.more_vert_rounded,
          ad: 'Diğer',
          zemin: _diger ? const Color(0xFFFFFBEB) : Renk.yuzey,
          yazi: _diger ? _amber : Renk.yazi,
          kenar: BorderSide(color: _diger ? const Color(0xFFD97706) : Renk.cizgi, width: 1.5),
          bas: _bitti || kalan <= 0 ? null : () => setState(() => _diger = !_diger),
        ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (durum != null) ...[durum, SizedBox(height: o.alcak ? 7 : 10)],
      if (kalan == 0 && k.odemeler.isNotEmpty) ...[
        SizedBox(
          height: 60,
          child: FilledButton.icon(
            key: const ValueKey('odeme-gonder'),
            style: FilledButton.styleFrom(backgroundColor: _yesil, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            onPressed: _bitti ? null : _gonder,
            icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
            label: const Text('Siparişi gönder', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
        ),
        SizedBox(height: o.alcak ? 7 : 10),
      ],
      // Diğer paneli düğmelerin ÜSTÜNDE açılır, yer kaplamaz (web .pr-dg position:absolute).
      LayoutBuilder(
        builder: (_, c) => CompositedTransformTarget(
          link: _digerBag,
          child: OverlayPortal(
            controller: _digerKatman,
            overlayChildBuilder: (_) => Align(
              alignment: Alignment.topLeft,
              child: CompositedTransformFollower(
                link: _digerBag,
                targetAnchor: Alignment.topLeft,
                followerAnchor: Alignment.bottomLeft,
                offset: const Offset(0, -8),
                child: SizedBox(width: c.maxWidth, child: Material(type: MaterialType.transparency, child: _digerPaneli(kapali))),
              ),
            ),
            child: Row(children: [
              for (var i = 0; i < dugmeler.length; i++) ...[if (i > 0) const SizedBox(width: 8), dugmeler[i]],
            ]),
          ),
        ),
      ),
    ]);
  }

  /// "Diğer": POS / mali cihaz bağlı değilken cihazsız kapatma + diğer yöntemler.
  Widget _digerPaneli(bool kapali) {
    final kart = _kart;
    Widget dugme(String ad, IconData? ikon, VoidCallback? bas, Key anahtar) => SizedBox(
          height: 44,
          child: OutlinedButton(
            key: anahtar,
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF78350F),
              side: const BorderSide(color: Color(0xFFFCD34D)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            onPressed: bas,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (ikon != null) ...[Icon(ikon, size: 18), const SizedBox(width: 6)],
              Flexible(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
            ]),
          ),
        );
    Widget izgara(List<Widget> l) => LayoutBuilder(builder: (_, c) {
          const ara = 6.0;
          final n = math.max(1, math.min(l.length, ((c.maxWidth + ara) / (120 + ara)).floor()));
          final gen = (c.maxWidth - ara * (n - 1)) / n;
          return Wrap(spacing: ara, runSpacing: ara, children: [for (final d in l) SizedBox(width: gen, child: d)]);
        });
    return Container(
      key: const ValueKey('odeme-diger-panel'),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFCD34D)),
        boxShadow: const [BoxShadow(color: Color(0x730F172A), blurRadius: 40, spreadRadius: -16, offset: Offset(0, 18))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const Expanded(child: Text('Diğer ödeme', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF92400E)))),
          IconButton(
            tooltip: 'Kapat',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _diger = false),
            icon: const Icon(Icons.close_rounded, size: 16, color: Color(0xFF92400E)),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (_maliDisiVar) ...[
              const Text.rich(
                TextSpan(children: [
                  TextSpan(text: 'POS ya da mali cihaz bağlı değilken kullanın: ödeme '),
                  TextSpan(text: 'mali cihaza gönderilmez', style: TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: ', raporda normal nakit / kart görünür.'),
                ]),
                style: TextStyle(fontSize: 12.5, height: 1.4, color: Color(0xFF78350F)),
              ),
              const SizedBox(height: 8),
              izgara([
                if (_nakitVar) dugme('Nakit · cihazsız', Icons.payments_outlined, kapali ? null : () => _al('cash', maliYok: true), const ValueKey('diger-nakit-cihazsiz')),
                if (kart != null) dugme('Kart · cihazsız', Icons.credit_card_rounded, kapali ? null : () => _al(kart.k, maliYok: true), const ValueKey('diger-kart-cihazsiz')),
              ]),
            ],
            if (_digerYontemler.isNotEmpty && !_maliDisiSatis) ...[
              if (_maliDisiVar) const SizedBox(height: 6),
              izgara([
                for (final y in _digerYontemler) dugme(y.ad, null, kapali ? null : () => _al(y.k), ValueKey('diger-${y.k}')),
              ]),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _Olcu {
  const _Olcu({required this.alcak, required this.dar, required this.orta});
  final bool alcak;
  final bool dar;
  final bool orta;
}
