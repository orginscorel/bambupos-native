// Market / bakkal "Tümü" menüsü ekranları — web Panel/HizliSatis birebir:
//   HsSktEkrani          ← Skt.vue            (GET /api/v1/hizli-satis/skt?gun=14)
//   HsManavKodlariEkrani ← ManavBarkodlari.vue (GET /api/v1/hizli-satis/manav-barkodlari)
//   HsStokListesiEkrani  ← StokListesi.vue    (GET /api/v1/hizli-satis/stok-listesi)
// Masaüstünde (≥1024) tablo, telefonda kart — web kırılımlarıyla aynı.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../ortak.dart';
import 'hs_modeller.dart';
import '../../app/dokun.dart';

/* ───────── ortak parçalar ───────── */

const _genisEsik = 1024.0;

String _kucuk(String s) => aramaAnahtari(s);

/// tr-TR sayı: binlik nokta, kesir virgül (en çok 3 hane).
String hsSayi(num n) {
  final neg = n < 0;
  final a = n.abs();
  final tam = a.truncate();
  var kesir = ((a - tam) * 1000).round();
  var t = tam;
  if (kesir >= 1000) {
    t += 1;
    kesir = 0;
  }
  final s = t.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  final k = kesir == 0 ? '' : ',${kesir.toString().padLeft(3, '0').replaceAll(RegExp(r'0+$'), '')}';
  return '${neg ? '-' : ''}$s$k';
}

String _tl(int? m) => m == null ? '—' : para(m);

TextStyle get _mono => const TextStyle(fontSize: 12.5, letterSpacing: .3, fontFeatures: [FontFeature.tabularFigures()]);

/// Web .yn: 32–34 px, kenarlı, köşe 8.
Widget _yn(String etiket, IconData ikon, VoidCallback? bas, {bool ana = false, double yukseklik = 32}) => SizedBox(
      height: yukseklik,
      child: OutlinedButton.icon(
        onPressed: bas,
        icon: Icon(ikon, size: 15),
        label: Text(etiket, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          minimumSize: Size(0, yukseklik),
          foregroundColor: ana ? Renk.marka : Renk.yazi,
          side: BorderSide(color: ana ? Renk.marka : Renk.cizgi),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          backgroundColor: Renk.yuzey,
        ),
      ),
    );

/// Web .skt-seg / .sl-seg: kenarlı kutu içinde sayılı süzgeç düğmeleri.
class _Seg<T> extends StatelessWidget {
  const _Seg({required this.ogeler, required this.secili, required this.sec});
  final List<(T, String, int, Color?)> ogeler;
  final T secili;
  final ValueChanged<T> sec;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: Renk.yuzey, border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (k, ad, n, renk) in ogeler)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Material(
                color: k == secili ? Renk.ic : Colors.transparent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: k == secili ? BorderSide(color: Renk.cizgi) : BorderSide.none),
                child: Dokun(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => sec(k),
                  child: Container(
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(ad, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: k == secili ? Renk.yazi : Renk.soluk)),
                      const SizedBox(width: 6),
                      Container(
                        constraints: const BoxConstraints(minWidth: 20),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(6)),
                        alignment: Alignment.center,
                        child: Text('$n', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: renk ?? Renk.yazi)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// Web .skt-ara: büyüteçli arama kutusu (36 px).
class _Ara extends StatelessWidget {
  const _Ara({required this.denetci, required this.ipucu, this.genislik = 220, this.yukseklik = 36});
  final TextEditingController denetci;
  final String ipucu;
  final double? genislik;
  final double yukseklik;

  @override
  Widget build(BuildContext context) {
    final kenar = OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: Renk.cizgi));
    return SizedBox(
      width: genislik,
      height: yukseklik,
      child: TextField(
        controller: denetci,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          isDense: true,
          hintText: ipucu,
          hintStyle: TextStyle(fontSize: 13, color: Renk.soluk),
          prefixIcon: Icon(Icons.search_rounded, size: 16, color: Renk.soluk),
          prefixIconConstraints: const BoxConstraints(minWidth: 31),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          filled: true,
          fillColor: Renk.yuzey,
          border: kenar,
          enabledBorder: kenar,
          focusedBorder: kenar.copyWith(borderSide: BorderSide(color: Renk.marka)),
        ),
      ),
    );
  }
}

/// Başlık satırı (web .skt-bas): solda ad + düğmeler + alt yazı, sağda süzgeç + arama.
/// Dar ekranda ad gizlenir, sağ grup tam genişliğe iner.
Widget _baslikSatiri({required bool genis, required String baslik, required List<Widget> dugmeler, String? alt, Widget? seg, Widget? ara, double yatay = 18}) {
  if (genis) {
    return Padding(
      padding: EdgeInsets.fromLTRB(yatay, 16, yatay, 12),
      child: _SolSag(aralik: 10, children: [
        Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(baslik, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -.2)),
          ...dugmeler,
          if (alt != null) Text(alt, style: TextStyle(fontSize: 12, color: Renk.soluk)),
        ]),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [?seg, ?ara]),
      ]),
    );
  }
  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        ...dugmeler,
        if (alt != null) Text(alt, style: TextStyle(fontSize: 12, color: Renk.soluk)),
      ]),
      if (seg != null) ...[const SizedBox(height: 10), SingleChildScrollView(scrollDirection: Axis.horizontal, child: seg)],
      if (ara != null) ...[const SizedBox(height: 10), ara],
    ]),
  );
}

/// Web "margin-left:auto" + flex-wrap: iki grup sığarsa aynı satırda (sağdaki
/// sona yaslı), sığmazsa alt alta (sağdaki yine sona yaslı).
class _SolSag extends MultiChildRenderObjectWidget {
  const _SolSag({required super.children, this.aralik = 10});
  final double aralik;
  @override
  RenderObject createRenderObject(BuildContext context) => _SolSagKutu(aralik);
  @override
  void updateRenderObject(BuildContext context, _SolSagKutu r) => r.aralik = aralik;
}

class _SolSagVeri extends ContainerBoxParentData<RenderBox> {}

class _SolSagKutu extends RenderBox with ContainerRenderObjectMixin<RenderBox, _SolSagVeri>, RenderBoxContainerDefaultsMixin<RenderBox, _SolSagVeri> {
  _SolSagKutu(this.aralik);
  double aralik;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SolSagVeri) child.parentData = _SolSagVeri();
  }

  @override
  void performLayout() {
    final sol = firstChild!, sag = childAfter(sol)!;
    final gev = BoxConstraints(maxWidth: constraints.maxWidth);
    sag.layout(gev, parentUsesSize: true);
    final tekSatir = sol.getMaxIntrinsicWidth(double.infinity) + aralik + sag.size.width <= constraints.maxWidth;
    sol.layout(tekSatir ? BoxConstraints(maxWidth: constraints.maxWidth - aralik - sag.size.width) : gev, parentUsesSize: true);
    final sv = sol.parentData! as _SolSagVeri, gv = sag.parentData! as _SolSagVeri;
    if (tekSatir) {
      final h = sol.size.height > sag.size.height ? sol.size.height : sag.size.height;
      sv.offset = Offset(0, (h - sol.size.height) / 2);
      gv.offset = Offset(constraints.maxWidth - sag.size.width, (h - sag.size.height) / 2);
      size = constraints.constrain(Size(constraints.maxWidth, h));
    } else {
      sv.offset = Offset.zero;
      gv.offset = Offset(constraints.maxWidth - sag.size.width, sol.size.height + aralik);
      size = constraints.constrain(Size(constraints.maxWidth, sol.size.height + aralik + sag.size.height));
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}

/// Yükleniyor / hata / boş durumları.
Widget _durum(String baslik, String alt, {IconData ikon = Icons.info_outline_rounded, VoidCallback? yenile}) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(ikon, size: 30, color: Renk.soluk),
          const SizedBox(height: 10),
          Text(baslik, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(alt, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Renk.soluk)),
          if (yenile != null) ...[const SizedBox(height: 12), _yn('Yeniden dene', Icons.refresh_rounded, yenile)],
        ]),
      ),
    );

/// Tablo başlık hücresi (web .sy-tbl th: 38 px, 11 px, harf aralıklı, büyük harf).
Widget _th(String s, {bool sag = false}) => Text(hsBuyuk(s),
    textAlign: sag ? TextAlign.right : TextAlign.left, maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .66));

String hsBuyuk(String s) => s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

Widget _thSatir(List<(double?, Widget)> h) => Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: Renk.ic, border: Border(top: BorderSide(color: Renk.cizgi), bottom: BorderSide(color: Renk.cizgiKoyu))),
      child: Row(children: [for (final (g, w) in h) _hucre(g, w)]),
    );

Widget _hucre(double? genislik, Widget w) {
  final ic = Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: w);
  return genislik == null ? Expanded(child: ic) : SizedBox(width: genislik, child: ic);
}

Widget _ikiSatir(String ust, String? alt, {bool sag = false, bool kalin = true, Color? renk, TextDecoration? cizgi, TextStyle? stil}) => Column(
      crossAxisAlignment: sag ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(ust,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (stil ?? const TextStyle(fontSize: 13.5)).copyWith(fontWeight: kalin ? FontWeight.w700 : FontWeight.w400, color: renk, decoration: cizgi)),
        if (alt != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Renk.soluk))),
      ],
    );

/// Uç çağrısı + hata kodu.
Future<({dynamic veri, int? kod, String? mesaj})> _getir(BuildContext context, String yol, [Map<String, dynamic>? sorgu]) async {
  try {
    return (veri: await context.durum.api.get(yol, sorgu: sorgu), kod: 200, mesaj: null);
  } on ApiHata catch (e) {
    return (veri: null, kod: e.kod, mesaj: e.mesaj);
  }
}

/* ═════════ SKT YAKLAŞAN ÜRÜNLER ═════════ */

/// Parti (lot) bazlı SKT kalemi (SktListesi::kalemler).
class HsSktKalem {
  HsSktKalem(this.h);
  final Map<String, dynamic> h;
  int get partiId => hsI(h['parti_id']);
  String get ad => '${h['ad'] ?? ''}';
  String get barkod => '${h['barkod'] ?? ''}';
  String get reyon => '${h['reyon'] ?? ''}';
  String get birim => '${h['birim'] ?? ''}';
  String get skt => '${h['skt'] ?? ''}';
  int get gun => hsI(h['gun']);
  String get lot => '${h['lot'] ?? ''}';
  num get giris => h['giris'] is num ? h['giris'] as num : 0;
  num get kalan => h['kalan'] is num ? h['kalan'] as num : 0;
  bool get satildi => h['satildi'] == true;
  num get bugunSatilan => h['bugun_satilan'] is num ? h['bugun_satilan'] as num : 0;
  String? get sonSatis => h['son_satis'] as String?;

  /// Web durum(): (metin, sınıf) — ok / gecti / yakin / izle.
  (String, String) get durum {
    if (satildi) return ('Satıldı ✓', 'ok');
    if (gun < 0) return ('SKT geçti · ${-gun} gün', 'gecti');
    if (gun == 0) return ('SKT bugün', 'yakin');
    if (gun <= 2) return ('$gun gün kaldı', 'yakin');
    return ('$gun gün kaldı', 'izle');
  }

  String get ne {
    if (satildi) return 'Partinin tamamı satıldı, rafta kalmadı.';
    if (gun < 0) return 'Raftan kaldır, fire kaydı gir. Satma.';
    if (gun <= 2) return 'Rafta öne al, indirim etiketi as.';
    return 'Rafta öne al.';
  }
}

/// Web miktar(): bin'e bölünmüş miktar + birim.
String hsSktMiktar(num m, String b) => '${hsSayi(m / 1000)} $b';

class HsSktEkrani extends StatefulWidget {
  const HsSktEkrani({super.key});

  @override
  State<HsSktEkrani> createState() => _HsSktEkraniState();
}

class _HsSktEkraniState extends State<HsSktEkrani> {
  final _ara = TextEditingController();
  List<HsSktKalem> _kalemler = [];
  int _gun = 14;
  bool _stokVar = true;
  String _saat = '';
  String _suz = 'hepsi';
  bool _yukleniyor = true;
  bool _yenileniyor = false;
  ({int? kod, String? mesaj})? _hata;
  Timer? _zaman;

  @override
  void initState() {
    super.initState();
    _ara.addListener(() => setState(() {}));
    _yukle();
    _zaman = Timer.periodic(const Duration(seconds: 60), (_) => _yukle(sessiz: true));
  }

  @override
  void dispose() {
    _zaman?.cancel();
    _ara.dispose();
    super.dispose();
  }

  Future<void> _yukle({bool sessiz = false}) async {
    if (!sessiz) setState(() => _yenileniyor = true);
    final r = await _getir(context, '/api/v1/hizli-satis/skt', {'gun': _gun});
    if (!mounted) return;
    setState(() {
      _yukleniyor = false;
      _yenileniyor = false;
      if (r.kod != 200) {
        if (!sessiz || _kalemler.isEmpty) _hata = (kod: r.kod, mesaj: r.mesaj);
        return;
      }
      _hata = null;
      final v = hsJ(r.veri);
      _kalemler = hsL(v['kalemler']).map(HsSktKalem.new).toList();
      _gun = hsI(v['gun'], _gun);
      _stokVar = v['stok_var'] != false;
      _saat = '${v['saat'] ?? ''}';
    });
  }

  Map<String, int> get _sayilar => {
        'hepsi': _kalemler.length,
        'gecti': _kalemler.where((k) => !k.satildi && k.gun < 0).length,
        'yakin': _kalemler.where((k) => !k.satildi && k.gun >= 0 && k.gun <= 7).length,
        'satildi': _kalemler.where((k) => k.satildi).length,
      };

  List<HsSktKalem> get _liste {
    final q = _kucuk(_ara.text.trim());
    return _kalemler.where((k) {
      if (_suz == 'gecti' && (k.satildi || k.gun >= 0)) return false;
      if (_suz == 'yakin' && (k.satildi || k.gun < 0 || k.gun > 7)) return false;
      if (_suz == 'satildi' && !k.satildi) return false;
      return q.isEmpty || _kucuk(k.ad).contains(q) || k.barkod.contains(q) || _kucuk(k.lot).contains(q);
    }).toList();
  }

  Widget _rozet(HsSktKalem k) {
    final (t, c) = k.durum;
    final (zemin, renk, kenar) = switch (c) {
      'gecti' => (const Color(0xFFFEF3F2), const Color(0xFFB42318), const Color(0xFFFECDCA)),
      'yakin' => (const Color(0xFFFFFAEB), const Color(0xFFB54708), const Color(0xFFFEDF89)),
      'ok' => (const Color(0xFFECFDF3), const Color(0xFF067647), const Color(0xFFABEFC6)),
      _ => (Renk.ic, Renk.soluk, Renk.cizgi),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: zemin, border: Border.all(color: kenar), borderRadius: BorderRadius.circular(7)),
      child: Text(t, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: renk)),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, k) {
        final genis = k.maxWidth >= _genisEsik;
        final s = _sayilar;
        final bas = _baslikSatiri(
          genis: genis,
          baslik: 'SKT yaklaşan ürünler',
          dugmeler: [_yn('Yenile', Icons.refresh_rounded, _yenileniyor ? null : _yukle)],
          alt: 'Son 30 gün + önümüzdeki $_gun gün · parti (lot) bazında${_saat.isEmpty ? '' : ' · $_saat'}',
          seg: _Seg<String>(
            ogeler: [
              ('hepsi', 'Tümü', s['hepsi']!, null),
              ('gecti', 'Tarihi geçti', s['gecti']!, const Color(0xFFB42318)),
              ('yakin', '7 gün içinde', s['yakin']!, null),
              ('satildi', 'Satıldı', s['satildi']!, const Color(0xFF067647)),
            ],
            secili: _suz,
            sec: (v) => setState(() => _suz = v),
          ),
          ara: _Ara(denetci: _ara, ipucu: 'Ürün, barkod, lot', genislik: genis ? 220 : null),
        );
        Widget govde;
        if (_yukleniyor) {
          govde = const Center(child: CircularProgressIndicator());
        } else if (_hata != null) {
          govde = _hata!.kod == 404
              ? _durum('SKT takibi bu işletmede kapalı', 'Son kullanma tarihi takibi yalnız market / bakkal türlerinde ve SKT özelliği açıkken kullanılır.', ikon: Icons.event_busy_outlined)
              : _durum('Liste alınamadı', _hata!.mesaj ?? 'Bağlantıyı kontrol edip yeniden deneyin.', ikon: Icons.cloud_off_rounded, yenile: _yukle);
        } else if (!_stokVar) {
          govde = Padding(
            padding: EdgeInsets.symmetric(horizontal: genis ? 18 : 12, vertical: 8),
            child: Text('Stok eklentisi kapalı. SKT takibi stok partileriyle yapılır.', style: TextStyle(color: Renk.soluk)),
          );
        } else {
          govde = genis ? _tablo() : _kartlar();
        }
        return ColoredBox(
          color: Renk.yuzey,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [bas, Expanded(child: govde)]),
        );
      });

  Widget get _not => Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Text(
          'Rafta kalan "önce gelen önce çıkar" kabulüyle hesaplanır: satış önce eski partiden düşer, parti bitince "Satıldı ✓" olur. Bugün satılan, ürünün bugünkü toplam satışıdır.',
          style: TextStyle(fontSize: 12, color: Renk.soluk),
        ),
      );

  Widget _bos({required bool tablo}) {
    final b = _kalemler.isEmpty ? "SKT'si yaklaşan ürün yok" : 'Bu süzgece uyan parti yok';
    const a = "SKT'li mal girişi işletme yönetimi › Stok › Son kullanma (SKT) ekranından yapılır.";
    if (tablo) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 18),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: '$b  ', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi)),
            const TextSpan(text: a),
          ]),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, color: Renk.soluk),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 12),
      decoration: BoxDecoration(border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(8)),
      child: Column(children: [
        Text(b, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(a, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Renk.soluk)),
      ]),
    );
  }

  static const _gen = <double?>[150, null, 150, 110, 120, 130, 130, 260];

  Widget _tablo() {
    final l = _liste;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _thSatir([
        (_gen[0], _th('Durum')),
        (_gen[1], _th('Ürün')),
        (_gen[2], _th('Barkod')),
        (_gen[3], _th('Lot')),
        (_gen[4], _th('SKT')),
        (_gen[5], _th('Rafta kalan', sag: true)),
        (_gen[6], _th('Bugün satılan', sag: true)),
        (_gen[7], _th('Ne yapılmalı')),
      ]),
      Expanded(
        child: ListView(children: [
          for (var i = 0; i < l.length; i++) _tabloSatir(l[i], son: i == l.length - 1),
          if (l.isEmpty) _bos(tablo: true),
          _not,
        ]),
      ),
    ]);
  }

  Widget _tabloSatir(HsSktKalem k, {required bool son}) {
    final soluk = k.satildi ? Renk.soluk : null;
    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
      decoration: BoxDecoration(border: son ? null : Border(bottom: BorderSide(color: Renk.cizgi.withValues(alpha: .8)))),
      child: Row(children: [
        _hucre(_gen[0], Align(alignment: Alignment.centerLeft, child: _rozet(k))),
        _hucre(_gen[1], _ikiSatir(k.ad, k.reyon, renk: soluk)),
        _hucre(_gen[2], Text(k.barkod.isEmpty ? '—' : k.barkod, style: _mono.copyWith(color: soluk))),
        _hucre(_gen[3], Text(k.lot.isEmpty ? '—' : k.lot, style: _mono.copyWith(color: soluk))),
        _hucre(_gen[4], _ikiSatir(k.skt, k.gun < 0 ? '${-k.gun} gün önce' : (k.gun == 0 ? 'bugün' : '${k.gun} gün sonra'), cizgi: k.satildi ? TextDecoration.lineThrough : null, renk: soluk)),
        _hucre(_gen[5], _ikiSatir(k.satildi ? '—' : hsSktMiktar(k.kalan, k.birim), 'giriş ${hsSktMiktar(k.giris, k.birim)}', sag: true, renk: soluk)),
        _hucre(
          _gen[6],
          k.bugunSatilan > 0
              ? _ikiSatir(hsSktMiktar(k.bugunSatilan, k.birim), k.sonSatis == null ? null : 'son ${k.sonSatis}', sag: true, renk: soluk)
              : Text('—', textAlign: TextAlign.right, style: TextStyle(color: Renk.soluk)),
        ),
        _hucre(_gen[7], Text(k.ne, style: TextStyle(fontSize: 12.5, color: Renk.soluk))),
      ]),
    );
  }

  Widget _kartlar() {
    final l = _liste;
    TextSpan b(String s, {bool ciz = false}) => TextSpan(text: s, style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi, decoration: ciz ? TextDecoration.lineThrough : null));
    return ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
      for (final k in l)
        Opacity(
          opacity: k.satildi ? .75 : 1,
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(color: Renk.yuzey, border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(k.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
                const SizedBox(width: 8),
                _rozet(k),
              ]),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: k.barkod.isEmpty ? '—' : k.barkod, style: _mono.copyWith(fontSize: 12)),
                  const TextSpan(text: ' · lot '),
                  TextSpan(text: k.lot.isEmpty ? '—' : k.lot, style: _mono.copyWith(fontSize: 12)),
                  TextSpan(text: ' · ${k.reyon}'),
                ]),
                style: TextStyle(fontSize: 12, color: Renk.soluk),
              ),
              const SizedBox(height: 4),
              Wrap(spacing: 14, runSpacing: 4, children: [
                Text.rich(TextSpan(children: [const TextSpan(text: 'SKT '), b(k.skt, ciz: k.satildi)]), style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
                Text.rich(TextSpan(children: [const TextSpan(text: 'Rafta '), b(k.satildi ? '—' : hsSktMiktar(k.kalan, k.birim))]), style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
                if (k.bugunSatilan > 0)
                  Text.rich(TextSpan(children: [const TextSpan(text: 'Bugün '), b(hsSktMiktar(k.bugunSatilan, k.birim))]), style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
              ]),
              const SizedBox(height: 4),
              Text(k.ne, style: TextStyle(fontSize: 12, color: Renk.soluk)),
            ]),
          ),
        ),
      if (l.isEmpty) _bos(tablo: false),
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 24),
        child: Text(
          'Rafta kalan "önce gelen önce çıkar" kabulüyle hesaplanır: satış önce eski partiden düşer, parti bitince "Satıldı ✓" olur. Bugün satılan, ürünün bugünkü toplam satışıdır.',
          style: TextStyle(fontSize: 12, color: Renk.soluk),
        ),
      ),
    ]);
  }
}

/* ═════════ SEBZE & MEYVE KODLARI (manav barkodları) ═════════ */

const _eanL = ['0001101', '0011001', '0010011', '0111101', '0100011', '0110001', '0101111', '0111011', '0110111', '0001011'];
const _eanG = ['0100111', '0110011', '0011011', '0100001', '0011101', '0111001', '0000101', '0010001', '0001001', '0010111'];
const _eanR = ['1110010', '1100110', '1101100', '1000010', '1011100', '1001110', '1010000', '1000100', '1001000', '1110100'];
const _eanP = ['LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', 'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL'];

/// EAN-13 çubuk dizisi (95 modül) — web etiket.ts ean13Svg birebir.
/// Geçersiz (13 rakam değil) koda null.
String? hsEan13Bitler(String kod) {
  if (!RegExp(r'^\d{13}$').hasMatch(kod)) return null;
  final d = kod.split('').map(int.parse).toList();
  final b = StringBuffer('101');
  for (var i = 1; i <= 6; i++) {
    b.write((_eanP[d[0]][i - 1] == 'L' ? _eanL : _eanG)[d[i]]);
  }
  b.write('01010');
  for (var i = 7; i <= 12; i++) {
    b.write(_eanR[d[i]]);
  }
  b.write('101');
  return b.toString();
}

/// Web ean13Svg(kod, yukseklik) görünümü: çubuklar + altta üç grup rakam.
class HsEan13 extends StatelessWidget {
  const HsEan13(this.kod, {super.key, this.yukseklik = 40});
  final String kod;
  final double yukseklik;

  @override
  Widget build(BuildContext context) {
    const m = 1.6, sol = 11 * m;
    final gen = sol * 2 + 95 * m;
    final boy = yukseklik + 17;
    return AspectRatio(aspectRatio: gen / boy, child: CustomPaint(painter: _Ean13Boya(kod, yukseklik, DefaultTextStyle.of(context).style.fontFamily)));
  }
}

class _Ean13Boya extends CustomPainter {
  _Ean13Boya(this.kod, this.yukseklik, this.aile);
  final String kod;
  final double yukseklik;
  final String? aile;

  @override
  void paint(Canvas c, Size s) {
    final bit = hsEan13Bitler(kod);
    if (bit == null) return;
    const m = 1.6, sol = 11 * m;
    final gen = sol * 2 + 95 * m;
    final o = s.width / gen; // ölçek (SVG viewBox → piksel)
    final p = Paint()..color = const Color(0xFF000000);
    for (var i = 0; i < bit.length; i++) {
      if (bit[i] != '1') continue;
      final uzun = i < 3 || (i >= 45 && i < 50) || i >= 92;
      c.drawRect(Rect.fromLTWH((sol + i * m) * o, 0, m * o + .3, (uzun ? yukseklik + 6 : yukseklik) * o), p);
    }
    void yaz(String t, double x, TextAlign hiza, {double aralik = 0}) {
      final tp = TextPainter(
        text: TextSpan(text: t, style: TextStyle(fontFamily: aile, fontSize: 12 * o, color: const Color(0xFF000000), letterSpacing: aralik * o, fontWeight: FontWeight.w500)),
        textDirection: TextDirection.ltr,
      )..layout();
      final w = tp.width - aralik * o; // son harfin ardındaki boşluğu sayma
      final dx = switch (hiza) { TextAlign.end => x * o - w, TextAlign.center => x * o - w / 2, _ => x * o };
      tp.paint(c, Offset(dx, (yukseklik + 15) * o - tp.height * .82));
    }

    yaz(kod[0], sol - 3, TextAlign.end);
    yaz(kod.substring(1, 7), sol + 3 * m + 21 * m, TextAlign.center, aralik: 2);
    yaz(kod.substring(7), sol + 50 * m + 21 * m, TextAlign.center, aralik: 2);
  }

  @override
  bool shouldRepaint(_Ean13Boya e) => e.kod != kod || e.yukseklik != yukseklik;
}

class HsManavKodlariEkrani extends StatefulWidget {
  const HsManavKodlariEkrani({super.key});

  @override
  State<HsManavKodlariEkrani> createState() => _HsManavKodlariEkraniState();
}

class _HsManavKodlariEkraniState extends State<HsManavKodlariEkrani> {
  /// Türe göre ad: markette "Sebze & meyve kodları", kuruyemişçi/tatlıcıda "Terazi ürün kodları".
  static String _baslik(BuildContext context) {
    final et = context.durum.oturum?.isletmeTuru['etiketler'];
    final ozel = et is Map ? et['manav-barkod'] : null;
    return ozel is String && ozel.isNotEmpty ? ozel : 'Sebze & meyve kodları';
  }

  final _ara = TextEditingController();
  List<Map<String, dynamic>> _urunler = [];
  bool _yukleniyor = true;
  ({int? kod, String? mesaj})? _hata;

  @override
  void initState() {
    super.initState();
    _ara.addListener(() => setState(() {}));
    _yukle();
  }

  @override
  void dispose() {
    _ara.dispose();
    super.dispose();
  }

  Future<void> _yukle() async {
    setState(() => _yukleniyor = true);
    final r = await _getir(context, '/api/v1/hizli-satis/manav-barkodlari');
    if (!mounted) return;
    setState(() {
      _yukleniyor = false;
      if (r.kod != 200) {
        _hata = (kod: r.kod, mesaj: r.mesaj);
        return;
      }
      _hata = null;
      _urunler = hsL(hsJ(r.veri)['urunler']);
    });
  }

  List<Map<String, dynamic>> get _liste {
    final q = _kucuk(_ara.text.trim());
    return _urunler
        .where((u) => q.isEmpty || _kucuk('${u['ad'] ?? ''}').contains(q) || '${u['plu'] ?? ''}'.contains(q) || '${u['barkod'] ?? ''}'.contains(q))
        .toList();
  }

  String _fiyat(Map<String, dynamic> u) => '${para(hsI(u['fiyat_minor']))}${u['tartili'] == true ? ' / kg' : ''}';

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, k) {
        final genis = k.maxWidth >= _genisEsik;
        final eksik = _urunler.where((u) => u['ean'] != true).length;
        final bas = _baslikSatiri(
          genis: genis,
          baslik: _baslik(context),
          dugmeler: const [],
          alt: '${_urunler.length} ürün · sabit barkod: kasada okutunca ürün gelir, tartı açılır',
          ara: _Ara(denetci: _ara, ipucu: 'Ürün, PLU, barkod', genislik: genis ? 210 : null, yukseklik: 34),
        );
        final yatay = genis ? 18.0 : 12.0;
        Widget govde;
        if (_yukleniyor) {
          govde = const Center(child: CircularProgressIndicator());
        } else if (_hata != null) {
          govde = _hata!.kod == 404
              ? _durum('Bu ekran bu işletmede kullanılmıyor', 'Sebze & meyve kodları yalnız tartılı ürün satan market / bakkal türlerinde açılır.', ikon: Icons.scale_outlined)
              : _durum('Liste alınamadı', _hata!.mesaj ?? 'Bağlantıyı kontrol edip yeniden deneyin.', ikon: Icons.cloud_off_rounded, yenile: _yukle);
        } else {
          final l = _liste;
          govde = CustomScrollView(slivers: [
            if (eksik > 0)
              SliverToBoxAdapter(
                child: Container(
                  margin: EdgeInsets.fromLTRB(yatay, 0, yatay, 12),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFFFFFAEB), border: Border.all(color: const Color(0xFFFEDF89)), borderRadius: BorderRadius.circular(8)),
                  child: Row(children: [
                    const Icon(Icons.info_outline_rounded, size: 15, color: Color(0xFFB54708)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('$eksik ürünün barkodu ya da PLU kodu yok — yönetici ürünü düzenleyip PLU (1–5 rakam) girerse sabit barkodu otomatik oluşur.',
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFFB54708))),
                    ),
                  ]),
                ),
              ),
            if (l.isEmpty)
              SliverToBoxAdapter(
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Text('Eşleşen ürün yok.', textAlign: TextAlign.center, style: TextStyle(color: Renk.soluk))),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(yatay, 0, yatay, 26),
                sliver: SliverLayoutBuilder(builder: (context, c) {
                  final w = c.crossAxisExtent;
                  final sutun = ((w + 10) / (230 + 10)).floor().clamp(1, 12);
                  final kartW = (w - (sutun - 1) * 10) / sutun;
                  // Satır yüksekliği: üst + alt metin + barkod (genişlikle orantılı) + kod satırı.
                  final barkodH = (kartW - 24 - 8) * 57 / 187.2;
                  return SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: sutun, crossAxisSpacing: 10, mainAxisSpacing: 10, mainAxisExtent: 112 + barkodH),
                    delegate: SliverChildBuilderDelegate((_, i) => _kart(l[i]), childCount: l.length),
                  );
                }),
              ),
          ]);
        }
        return ColoredBox(color: Renk.yuzey, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [bas, Expanded(child: govde)]));
      });

  Widget _kart(Map<String, dynamic> u) {
    final ean = u['ean'] == true;
    final barkod = u['barkod'] as String?;
    final plu = u['plu'] as String?;
    return Opacity(
      opacity: ean ? 1 : .75,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: Renk.yuzey, border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${u['ad'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('${_fiyat(u)}${plu != null ? ' · PLU $plu' : ''} · ${u['reyon'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.soluk)),
          const SizedBox(height: 4),
          Expanded(
            child: ean && barkod != null
                ? Container(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
                    decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(6)),
                    alignment: Alignment.center,
                    child: HsEan13(barkod),
                  )
                : Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(6)),
                    child: Text(barkod != null ? '$barkod (EAN-13 değil, görsel çizilemedi)' : 'Barkod / PLU yok', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Renk.soluk)),
                  ),
          ),
          const SizedBox(height: 4),
          Row(children: [
            Text(barkod ?? '—', style: _mono.copyWith(fontSize: 12)),
            const Spacer(),
            if (u['sabit'] == true)
              Text("PLU'dan sabit barkod", style: TextStyle(fontSize: 11, color: Renk.soluk))
            else if (barkod != null)
              Text('ürün barkodu', style: TextStyle(fontSize: 11, color: Renk.soluk)),
          ]),
        ]),
      ),
    );
  }
}

/* ═════════ STOK VE BARKOD LİSTESİ ═════════ */

class HsStokListesiEkrani extends StatefulWidget {
  const HsStokListesiEkrani({super.key});

  @override
  State<HsStokListesiEkrani> createState() => _HsStokListesiEkraniState();
}

class _HsStokListesiEkraniState extends State<HsStokListesiEkrani> {
  final _ara = TextEditingController();
  List<Map<String, dynamic>> _reyonlar = [];
  Map<String, dynamic> _kpi = {};
  bool _yukleniyor = true;
  ({int? kod, String? mesaj})? _hata;
  String _suz = 'hepsi';
  final _kapaliReyon = <int>{};
  final _acikUrun = <int>{};

  @override
  void initState() {
    super.initState();
    _ara.addListener(() => setState(() {}));
    _yukle();
  }

  @override
  void dispose() {
    _ara.dispose();
    super.dispose();
  }

  Future<void> _yukle() async {
    setState(() => _yukleniyor = true);
    final r = await _getir(context, '/api/v1/hizli-satis/stok-listesi');
    if (!mounted) return;
    setState(() {
      _yukleniyor = false;
      if (r.kod != 200) {
        _hata = (kod: r.kod, mesaj: r.mesaj);
        return;
      }
      _hata = null;
      final v = hsJ(r.veri);
      _reyonlar = hsL(v['reyonlar']);
      _kpi = hsJ(v['kpi']);
    });
  }

  static num? _n(Object? v) => v is num ? v : null;
  static List<Map<String, dynamic>> _bk(Map<String, dynamic> u) => hsL(u['barkodlar']);

  bool _uyar(Map<String, dynamic> u) {
    final stok = _n(u['stok']);
    final kar = _n(u['kar_minor']);
    return switch (_suz) {
      'stoksuz' => stok != null && stok <= 0,
      'zararina' => kar != null && kar < 0,
      'kutulu' => _bk(u).any((b) => b['ana'] != true),
      'barkodsuz' => _bk(u).every((b) => b['barkod'] == null),
      _ => true,
    };
  }

  bool get _aramaVar => _ara.text.trim().isNotEmpty;

  List<(Map<String, dynamic>, List<Map<String, dynamic>>)> get _gorunen {
    final q = _kucuk(_ara.text.trim());
    return [
      for (final r in _reyonlar)
        (
          r,
          hsL(r['urunler'])
              .where((u) =>
                  _uyar(u) &&
                  (q.isEmpty || _kucuk('${u['ad'] ?? ''}').contains(q) || '${u['plu'] ?? ''}'.contains(q) || _bk(u).any((b) => '${b['barkod'] ?? ''}'.contains(q))))
              .toList()
        ),
    ].where((e) => e.$2.isNotEmpty).toList();
  }

  bool _urunAcik(Map<String, dynamic> u) => _acikUrun.contains(hsI(u['id'])) || (_aramaVar && _bk(u).length > 1);

  void _hepsiniAc(bool ac) => setState(() {
        _acikUrun.clear();
        _kapaliReyon.clear();
        if (ac) {
          for (final r in _reyonlar) {
            for (final u in hsL(r['urunler'])) {
              _acikUrun.add(hsI(u['id']));
            }
          }
        }
      });

  void _reyonDegis(int id) => setState(() => _kapaliReyon.contains(id) ? _kapaliReyon.remove(id) : _kapaliReyon.add(id));
  void _urunDegis(int id) => setState(() => _acikUrun.contains(id) ? _acikUrun.remove(id) : _acikUrun.add(id));

  String _stokYazi(Map<String, dynamic> u) {
    final s = _n(u['stok']);
    return s == null ? 'takipsiz' : '${hsSayi(s)} ${u['birim'] ?? ''}';
  }

  String _kutuYazi(Map<String, dynamic> u, Map<String, dynamic> b) {
    if (b['ana'] == true) return _n(u['stok']) == null ? '—' : _stokYazi(u);
    final kutu = _n(b['kutu']);
    if (kutu == null) return '—';
    final ad = '${b['etiket'] ?? ''}'.split(' ×').first.toLowerCase();
    final artan = _n(b['artan']);
    return '${hsSayi(kutu)} $ad${artan != null && artan != 0 ? ' + ${hsSayi(artan)} adet' : ''}';
  }

  /// Web oranSinif: (zemin, renk) — iyi / dusuk / kotu / nötr.
  (Color, Color) _oranRenk(Map<String, dynamic> u) {
    final o = _n(u['kar_orani']);
    if (o == null) return (Renk.ic, Renk.yazi);
    if (o < 0) return (const Color(0xFFFEF3F2), const Color(0xFFB42318));
    if ((_n(u['marj']) ?? 0) < 8) return (const Color(0xFFFFFAEB), const Color(0xFFB54708));
    return (const Color(0xFFECFDF3), const Color(0xFF067647));
  }

  Widget _oran(Map<String, dynamic> u, {String? yazi}) {
    final (z, r) = _oranRenk(u);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: z, borderRadius: BorderRadius.circular(6)),
      child: Text(yazi ?? '%${hsSayi(_n(u['kar_orani']) ?? 0)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: r)),
    );
  }

  static const _kirmizi = Color(0xFFB42318);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, k) {
        final genis = k.maxWidth >= _genisEsik;
        final bas = _baslikSatiri(
          genis: genis,
          baslik: 'Stok ve barkod listesi',
          dugmeler: [
            _yn('Yenile', Icons.refresh_rounded, _yukle),
            _yn(_acikUrun.isEmpty ? 'Tüm barkodları aç' : 'Hepsini kapat', _acikUrun.isEmpty ? Icons.expand_more_rounded : Icons.chevron_right_rounded, () => _hepsiniAc(_acikUrun.isEmpty)),
          ],
          seg: _Seg<String>(
            ogeler: [
              ('hepsi', 'Tümü', hsI(_kpi['cesit']), null),
              ('stoksuz', 'Stokta yok', hsI(_kpi['stoksuz']), _kirmizi),
              ('zararina', 'Zararına', hsI(_kpi['zararina']), _kirmizi),
              ('kutulu', 'Kutulu', hsI(_kpi['kutulu']), null),
              ('barkodsuz', 'Barkodsuz', hsI(_kpi['barkodsuz']), null),
            ],
            secili: _suz,
            sec: (v) => setState(() => _suz = v),
          ),
          ara: _Ara(denetci: _ara, ipucu: 'Ürün, barkod, PLU', genislik: genis ? 220 : null),
        );
        if (_yukleniyor) return ColoredBox(color: Renk.yuzey, child: const Center(child: CircularProgressIndicator()));
        if (_hata != null) {
          return ColoredBox(
            color: Renk.yuzey,
            child: _hata!.kod == 403
                ? _durum('Bu liste yalnız yöneticiye açıktır', 'Stok ve barkod listesi alış fiyatı ve kâr içerdiği için yalnız rapor yetkisi olan kişiler görür.', ikon: Icons.lock_outline_rounded)
                : _hata!.kod == 404
                    ? _durum('Bu ekran bu işletmede kullanılmıyor', 'Stok ve barkod listesi market / bakkal türlerinde açılır.', ikon: Icons.inventory_2_outlined)
                    : _durum('Liste alınamadı', _hata!.mesaj ?? 'Bağlantıyı kontrol edip yeniden deneyin.', ikon: Icons.cloud_off_rounded, yenile: _yukle),
          );
        }
        final g = _gorunen;
        final not = Padding(
          padding: EdgeInsets.fromLTRB(genis ? 18 : 12, 12, genis ? 18 : 12, 26),
          child: Text(
            'Alış: ürün kartı maliyeti ile stok kartındaki son alış fiyatından yüksek olanı. Kâr oranı alışın üstüne eklenen kâr (%), marj satış fiyatı içindeki kâr payıdır. Kutu/koli satırı: stok o pakete bölündüğünde kaç kutu + kaç adet ettiği.',
            style: TextStyle(fontSize: 12, color: Renk.soluk),
          ),
        );
        final bos = Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Text('Bu süzgece uyan ürün yok.', textAlign: TextAlign.center, style: TextStyle(color: Renk.soluk)));
        if (genis) {
          return ColoredBox(
            color: Renk.yuzey,
            child: CustomScrollView(slivers: [
              SliverToBoxAdapter(child: bas),
              SliverToBoxAdapter(child: _kpiSerit(genis: true, sutun: k.maxWidth >= 1280 ? 6 : 3)),
              SliverPersistentHeader(pinned: true, delegate: _BasDelege(_tabloBas())),
              for (final (r, ul) in g) ...[
                SliverToBoxAdapter(child: _reyonSatir(r, ul)),
                if (!_kapaliReyon.contains(hsI(r['id'])))
                  SliverList.builder(
                    itemCount: ul.length,
                    itemBuilder: (_, i) => _urunSatirlari(ul[i]),
                  ),
              ],
              if (g.isEmpty) SliverToBoxAdapter(child: bos),
              SliverToBoxAdapter(child: not),
            ]),
          );
        }
        return ColoredBox(
          color: Renk.yuzey,
          child: ListView(children: [
            bas,
            _kpiSerit(genis: false, sutun: 2),
            for (final (r, ul) in g) _reyonKart(r, ul),
            if (g.isEmpty) bos,
            not,
          ]),
        );
      });

  Widget _kpiSerit({required bool genis, required int sutun}) {
    final kp = _kpi;
    final kg = _n(kp['kg']) ?? 0;
    final stoksuz = hsI(kp['stoksuz']), zarar = hsI(kp['zararina']);
    final ogeler = <(String, String, String, Color?)>[
      ('Ürün çeşidi', hsSayi(hsI(kp['cesit'])), '${hsI(kp['kutulu'])} üründe kutu/koli barkodu', null),
      ('Stoktaki ürün', '${hsSayi(_n(kp['adet']) ?? 0)} adet', kg != 0 ? '+ ${hsSayi(kg)} kg tartılı' : 'tartılı yok', null),
      ('Stok maliyeti', _tl(hsI(kp['maliyet'])), 'alış fiyatıyla', null),
      ('Stok satış değeri', _tl(hsI(kp['satis'])), 'satış fiyatıyla', null),
      ('Beklenen kâr', _tl(hsI(kp['kar'])), 'kâr oranı %${hsSayi(_n(kp['ort_kar_orani']) ?? 0)} · ort. marj %${hsSayi(_n(kp['ort_marj']) ?? 0)}', const Color(0xFF067647)),
      ('Dikkat', '$stoksuz stoksuz', '$zarar zararına · ${hsI(kp['barkodsuz'])} barkodsuz', stoksuz > 0 || zarar > 0 ? _kirmizi : null),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(genis ? 18 : 12, 0, genis ? 18 : 12, 14),
      child: LayoutBuilder(builder: (_, c) {
        final w = (c.maxWidth - (sutun - 1) * 8) / sutun;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (e, b, a, renk) in ogeler)
            Container(
              width: w,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: Renk.yuzey, border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(8)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hsBuyuk(e), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .55, color: Renk.soluk)),
                const SizedBox(height: 2),
                Text(b, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: renk, fontFeatures: const [FontFeature.tabularFigures()])),
                const SizedBox(height: 2),
                Text(a, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
              ]),
            ),
        ]);
      }),
    );
  }

  static const _gen = <double?>[null, 160, 130, 110, 110, 110, 110, 140];

  Widget _tabloBas() => _thSatir([
        (_gen[0], _th('Ürün')),
        (_gen[1], _th('Barkod')),
        (_gen[2], _th('Stok', sag: true)),
        (_gen[3], _th('Alış', sag: true)),
        (_gen[4], _th('Satış', sag: true)),
        (_gen[5], _th('Kâr', sag: true)),
        (_gen[6], _th('Kâr oranı', sag: true)),
        (_gen[7], _th('Stok değeri', sag: true)),
      ]);

  Widget _satirKutu({required Widget child, Color? zemin, double h = 52, VoidCallback? bas}) => Material(
        color: zemin ?? Renk.yuzey,
        child: Dokun(
          onTap: bas,
          child: Container(
            constraints: BoxConstraints(minHeight: h),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi.withValues(alpha: .8)))),
            child: child,
          ),
        ),
      );

  Widget _reyonSatir(Map<String, dynamic> r, List<Map<String, dynamic>> ul) {
    final id = hsI(r['id']);
    final stoksuz = hsI(r['stoksuz']);
    final genSol = _gen[1]!;
    return _satirKutu(
      zemin: Renk.ic,
      h: 42,
      bas: () => _reyonDegis(id),
      child: Row(children: [
        _hucre(
          null,
          Row(children: [
            Icon(_kapaliReyon.contains(id) ? Icons.chevron_right_rounded : Icons.expand_more_rounded, size: 16, color: Renk.soluk),
            const SizedBox(width: 6),
            Flexible(child: Text('${r['ad'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
            const SizedBox(width: 6),
            Text('${ul.length} ürün${stoksuz > 0 ? ' · $stoksuz stoksuz' : ''}', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
          ]),
        ),
        SizedBox(width: genSol),
        _hucre(_gen[2], Text('${hsSayi(_n(r['adet']) ?? 0)} adet', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13.5))),
        SizedBox(width: _gen[3]! + _gen[4]! + _gen[5]! + _gen[6]!),
        _hucre(_gen[7], _ikiSatir(_tl(hsI(r['maliyet'])), 'satış ${_tl(hsI(r['satis']))}', sag: true)),
      ]),
    );
  }

  Widget _urunSatirlari(Map<String, dynamic> u) {
    final id = hsI(u['id']);
    final acik = _urunAcik(u);
    final bk = _bk(u);
    final stok = _n(u['stok']);
    final yok = stok != null && stok <= 0;
    final kar = _n(u['kar_minor']);
    TextStyle sag([Color? r]) => TextStyle(fontSize: 13.5, color: r, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget rz(String s) => Container(
          margin: const EdgeInsets.only(left: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: Renk.ic, border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(6)),
          child: Text(s, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
        );
    final ana = _satirKutu(
      zemin: acik ? Color.lerp(Renk.ic, Renk.yuzey, .4) : null,
      bas: () => _urunDegis(id),
      child: Row(children: [
        _hucre(
          _gen[0],
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(acik ? Icons.expand_more_rounded : Icons.chevron_right_rounded, size: 15, color: Renk.soluk),
              const SizedBox(width: 6),
              Flexible(child: Text('${u['ad'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: yok ? Renk.soluk : null))),
              if (bk.length > 1) rz('${bk.length} barkod'),
              if (u['tartili'] == true) rz('kg'),
            ]),
            if (u['plu'] != null) Padding(padding: const EdgeInsets.only(left: 20, top: 2), child: Text('PLU ${u['plu']}', style: TextStyle(fontSize: 11.5, color: Renk.soluk))),
          ]),
        ),
        _hucre(_gen[1], Text(bk.isEmpty ? '—' : '${bk.first['barkod'] ?? '—'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _mono)),
        _hucre(_gen[2], Text(_stokYazi(u), textAlign: TextAlign.right, style: sag(yok ? _kirmizi : null).copyWith(fontWeight: FontWeight.w700))),
        _hucre(_gen[3], Text(_tl(hsIn(u['alis_minor'])), textAlign: TextAlign.right, style: sag())),
        _hucre(_gen[4], Text(_tl(hsIn(u['satis_minor'])), textAlign: TextAlign.right, style: sag().copyWith(fontWeight: FontWeight.w700))),
        _hucre(_gen[5], Text(_tl(kar?.toInt()), textAlign: TextAlign.right, style: sag(kar != null && kar < 0 ? _kirmizi : null))),
        _hucre(
          _gen[6],
          Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            if (_n(u['kar_orani']) != null) _oran(u) else Text('—', style: TextStyle(color: Renk.soluk)),
            if (_n(u['marj']) != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text('marj %${hsSayi(_n(u['marj'])!)}', style: TextStyle(fontSize: 11.5, color: Renk.soluk))),
          ]),
        ),
        _hucre(_gen[7], Text((_n(u['stok_maliyet']) ?? 0) != 0 ? _tl(hsI(u['stok_maliyet'])) : '—', textAlign: TextAlign.right, style: sag())),
      ]),
    );
    if (!acik) return ana;
    return Column(children: [
      ana,
      for (final b in bk)
        _satirKutu(
          zemin: Color.lerp(Renk.ic, Renk.yuzey, .65),
          h: 40,
          child: Row(children: [
            _hucre(
              _gen[0],
              Padding(
                padding: const EdgeInsets.only(left: 20),
                child: Row(children: [
                  Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(bottom: 6, right: 8),
                    decoration: BoxDecoration(border: Border(left: BorderSide(color: Renk.soluk), bottom: BorderSide(color: Renk.soluk))),
                  ),
                  Flexible(child: Text('${b['etiket'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                  if (b['sabit'] == true) ...[const SizedBox(width: 8), Text('sabit terazi barkodu', style: TextStyle(fontSize: 11, color: Renk.soluk))],
                ]),
              ),
            ),
            _hucre(_gen[1], Text('${b['barkod'] ?? 'barkod yok'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _mono)),
            _hucre(_gen[2], Text(_kutuYazi(u, b), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
            _hucre(_gen[3], Text(_tl(hsIn(b['alis_minor'])), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
            _hucre(_gen[4], Text(_tl(hsIn(b['fiyat_minor'])), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
            _hucre(_gen[5], Text(hsIn(b['alis_minor']) != null ? _tl(hsI(b['fiyat_minor']) - hsI(b['alis_minor'])) : '—', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
            _hucre(
              _gen[6]! + _gen[7]!,
              Text(b['ana'] == true ? (u['tartili'] == true ? 'kg başına' : 'tek adet') : '${hsSayi(_n(b['carpan']) ?? 1)} adetlik paket',
                  style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
            ),
          ]),
        ),
    ]);
  }

  Widget _reyonKart(Map<String, dynamic> r, List<Map<String, dynamic>> ul) {
    final id = hsI(r['id']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Dokun(
          onTap: () => _reyonDegis(id),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Row(children: [
              Icon(_kapaliReyon.contains(id) ? Icons.chevron_right_rounded : Icons.expand_more_rounded, size: 16),
              const SizedBox(width: 6),
              Text('${r['ad'] ?? ''}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const Spacer(),
              Text('${ul.length} ürün · ${_tl(hsI(r['maliyet']))}', style: TextStyle(fontSize: 12, color: Renk.soluk)),
            ]),
          ),
        ),
        if (!_kapaliReyon.contains(id))
          for (final u in ul) _urunKart(u),
      ]),
    );
  }

  Widget _urunKart(Map<String, dynamic> u) {
    final bk = _bk(u);
    final stok = _n(u['stok']);
    final yok = stok != null && stok <= 0;
    return GestureDetector(
      onTap: () => _urunDegis(hsI(u['id'])),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        decoration: BoxDecoration(color: Renk.yuzey, border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${u['ad'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
            const SizedBox(width: 8),
            Text(_stokYazi(u), style: TextStyle(fontWeight: FontWeight.w700, color: yok ? _kirmizi : null)),
          ]),
          const SizedBox(height: 4),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Alış ${_tl(hsIn(u['alis_minor']))} · Satış ', style: TextStyle(fontSize: 12, color: Renk.soluk)),
            Text(_tl(hsIn(u['satis_minor'])), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.yazi)),
            Text(' · ', style: TextStyle(fontSize: 12, color: Renk.soluk)),
            _oran(u, yazi: '%${_n(u['kar_orani']) == null ? '—' : hsSayi(_n(u['kar_orani'])!)}'),
          ]),
          const SizedBox(height: 4),
          if (_urunAcik(u))
            Container(
              padding: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
              child: Column(children: [
                for (final b in bk)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(children: [
                      ConstrainedBox(constraints: const BoxConstraints(minWidth: 80), child: Text('${b['etiket'] ?? ''}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                      const SizedBox(width: 8),
                      Text('${b['barkod'] ?? '—'}', style: _mono.copyWith(fontSize: 12)),
                      const Spacer(),
                      Text(_kutuYazi(u, b), style: TextStyle(fontSize: 12, color: Renk.soluk)),
                    ]),
                  ),
              ]),
            )
          else
            Text(
              '${bk.isEmpty ? 'barkod yok' : (bk.first['barkod'] ?? 'barkod yok')}${bk.length > 1 ? ' · +${bk.length - 1} barkod' : ''}',
              style: _mono.copyWith(fontSize: 12, color: Renk.soluk),
            ),
        ]),
      ),
    );
  }
}

class _BasDelege extends SliverPersistentHeaderDelegate {
  _BasDelege(this.cocuk);
  final Widget cocuk;
  @override
  double get minExtent => 38;
  @override
  double get maxExtent => 38;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => cocuk;
  @override
  bool shouldRebuild(_BasDelege e) => true;
}
