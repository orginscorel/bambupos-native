// TARTI v4 — TERAZİ EKRANI (web Index.vue .t4 birebir). Hesap mantığı v2/v3 ile aynı
// (tartiAc / kgGram / hedefGram / tartiOnay):
//  • Ürün şeridi (görsel, ad, kg fiyatı, PLU) + koyu terazi göstergesi:
//    Ağırlık | Tutar ₺ sekmesi, durum (ELLE GİRİŞ / TERAZİ · SABİT / BEKLEYİN),
//    büyük değer, alt satır DARA · NET (ya da TARTILACAK) · TUTAR.
//  • Dara OTOMATİK: terazi NT (net) gönderiyorsa dara terazide düşülmüş sayılır;
//    yoksa ürünün son darası hatırlanır ([daraOtomatik] = hafızadan geldi).
//  • Sağda fiyatlı hazır gramaj (en çok 5) + büyük tuş takımı.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/bicim.dart';
import 'hs_modeller.dart';
import 'hs_gorsel.dart';
import 'hs_ortak.dart';
import 'hs_terazi.dart';
import '../../app/dokun.dart';

typedef HsTartiSonuc = ({int gram, HsDara? dara, int? tutar});

/// [teraziBagla]: verilirse "Terazi bağla" bağlantısı görünür; pencere kapanır ve çağrılır.
Future<HsTartiSonuc?> hsTartiPenceresi(
  BuildContext context, {
  required HsUrun urun,
  required List<HsDara> daralar,
  required HsTerazi terazi,
  HsDara? baslangicDara,
  bool daraOtomatik = false,
  bool yenidenTart = false,
  String birim = 'kg',
  List<int> gramajlar = const [50, 100, 150, 200, 250, 500, 750, 1000],
  ValueChanged<HsDara?>? daraSecildi,
  Future<List<HsDara>?> Function()? daraDuzenle,
  VoidCallback? teraziBagla,
  int sonGram = 0,
}) =>
    hsPencere<HsTartiSonuc>(
      context,
      baslik: yenidenTart ? 'Yeniden tart' : 'Tartılı ürün',
      genislik: HsBoy.xl,
      govde: (_) => HsTarti(
        urun: urun,
        daralar: daralar,
        terazi: terazi,
        baslangicDara: baslangicDara,
        daraOtomatik: daraOtomatik,
        yenidenTart: yenidenTart,
        birim: birim,
        gramajlar: gramajlar,
        daraSecildi: daraSecildi,
        daraDuzenle: daraDuzenle,
        teraziBagla: teraziBagla,
        sonGram: sonGram,
      ),
    );

class HsTarti extends StatefulWidget {
  const HsTarti({
    super.key,
    required this.urun,
    required this.daralar,
    required this.terazi,
    this.baslangicDara,
    this.daraOtomatik = false,
    this.yenidenTart = false,
    this.birim = 'kg',
    this.gramajlar = const [50, 100, 150, 200, 250, 500, 750, 1000],
    this.daraSecildi,
    this.daraDuzenle,
    this.teraziBagla,
    this.sonGram = 0,
  });
  final HsUrun urun;
  final List<HsDara> daralar;
  final HsTerazi terazi;
  final HsDara? baslangicDara;
  final bool daraOtomatik;
  final bool yenidenTart;
  final String birim;
  final List<int> gramajlar;
  final ValueChanged<HsDara?>? daraSecildi;
  final Future<List<HsDara>?> Function()? daraDuzenle;
  final VoidCallback? teraziBagla;

  /// TARTI v5: bu ürünün son tartılan gramajı (0 = yok) → "son" kısayolu.
  final int sonGram;

  @override
  State<HsTarti> createState() => _HsTartiState();
}

const _tabular = [FontFeature.tabularFigures()];

class _HsTartiState extends State<HsTarti> {
  final _kg = TextEditingController();
  final _tl = TextEditingController();
  final _odak = FocusNode();
  String _mod = 'kg'; // 'kg' | 'tl'
  late final String _birim = widget.birim;
  bool _elle = false;
  bool _hazir = false;
  HsDara? _dara;
  late List<HsDara> _daralar = widget.daralar;
  String _uyari = '';
  bool _daraAcik = false;
  late bool _daraOto = widget.daraOtomatik;

  HsTerazi get _t => widget.terazi;
  int get _fiyat => widget.urun.fiyat;
  int get _daraG => _dara?.gram ?? 0;

  @override
  void initState() {
    super.initState();
    _dara = (widget.baslangicDara?.gram ?? 0) > 0 ? widget.baslangicDara : null;
    if (_t.bagli) _kg.text = _teraziKg();
    _t.addListener(_teraziDegisti);
  }

  @override
  void dispose() {
    _t.removeListener(_teraziDegisti);
    _kg.dispose();
    _tl.dispose();
    _odak.dispose();
    super.dispose();
  }

  String _teraziKg() {
    final g = _t.gram;
    if (g == null) return '';
    final n = math.max(0, g - (_t.net ? 0 : _daraG));
    return n > 0 ? hsKgSayi(n) : '';
  }

  void _teraziDegisti() {
    if (!mounted) return;
    setState(() {
      if (!_elle && _t.bagli) _kg.text = _teraziKg();
    });
  }

  bool get _canli => _t.bagli && !_elle;

  /// Kutudaki ağırlık (gram). Elle gram yazımında kutu gram; canlı terazi her zaman kg.
  int get _kgGram {
    if (_elle && _birim == 'g') {
      final g = int.tryParse(_kg.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
      return g > 0 ? math.min(99999, g) : 0;
    }
    return hsGramOku(_kg.text);
  }

  int get _tlMinor => hsKurus(_tl.text);
  int get _hedef => hsTutardanGram(_tlMinor, _fiyat);
  bool get _daraElleDus => _mod == 'kg' && _elle && !_hazir && _daraG > 0 && _kgGram > 0;
  int get _gram => _mod == 'tl' && !_canli ? _hedef : (_daraElleDus ? math.max(0, _kgGram - _daraG) : _kgGram);
  int? get _sabitTutar => _mod == 'tl' && !_canli && _tlMinor > 0 && _hedef > 0 ? _tlMinor : null;
  int get _tutar => _sabitTutar ?? hsGramTutar(_fiyat, _gram);

  void _modSec(String m) {
    setState(() => _mod = m);
    _odak.requestFocus();
  }

  void _gramaj(int g) => setState(() {
        _mod = 'kg';
        _elle = true;
        _hazir = true;
        _kg.text = _birim == 'g' ? '$g' : hsKgSayi(g);
      });

  void _daraAyarla(HsDara? d) {
    setState(() {
      _dara = (d?.gram ?? 0) > 0 ? d : null;
      _daraOto = true;
      if (_t.bagli && !_elle) _kg.text = _teraziKg();
    });
    widget.daraSecildi?.call(_dara);
  }

  void _teraziyeDon() => setState(() {
        _elle = false;
        _hazir = false;
        _kg.text = _teraziKg();
      });

  void _tus(String t) {
    setState(() {
      _uyari = '';
      if (_mod == 'tl') {
        _tl.text = hsTusUygula(_tl.text, t, enCok: 8);
        return;
      }
      if (!_elle || _hazir) {
        _elle = true;
        _hazir = false;
        _kg.text = '';
      }
      if (t == ',' && _birim == 'g') return;
      _kg.text = hsTusUygula(_kg.text, t, enCok: 9);
    });
  }

  void _onay() {
    if (_gram <= 0) return;
    if (!_elle && _t.bagli && !_t.sabit && _mod == 'kg') {
      setState(() => _uyari = 'Ağırlık sabitlenmedi, bir an bekleyin.');
      return;
    }
    Navigator.pop(context, (gram: _gram, dara: _dara, tutar: _sabitTutar));
  }

  /// Web gramajKisa: en çok 5 hazır gramaj (ara değerler elenir).
  List<int> get _gramajKisa {
    final l = widget.gramajlar;
    if (l.length <= 5) return l;
    final az = l.where((g) => !const [50, 150, 750, 1500].contains(g)).toList();
    return (az.length >= 3 ? az : l).take(5).toList();
  }

  // Terazi ekranı renkleri (web .t4-lcd).
  static const _lcdUst = Color(0xFF1E293B), _lcdAlt = Color(0xFF0F172A), _lcdHucre = Color(0xFF172033);
  static const _lcdYazi = Color(0xFFF8FAFC), _lcdSoluk = Color(0xFF94A3B8), _lcdKoyu = Color(0xFF64748B);
  static const _lcdYesil = Color(0xFF4ADE80), _lcdSari = Color(0xFFFBBF24);

  Widget _urunSerit() {
    final u = widget.urun;
    final harf = u.ad.trim().isEmpty ? '?' : u.ad.trim().characters.first.toUpperCase();
    final yedek = Center(child: Text(harf, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.marka)));
    return Row(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 52,
          height: 52,
          color: u.gorsel != null ? Renk.ic : Renk.markaAcik,
          child: u.gorsel != null ? hsGorselCiz(u.gorsel!, yedek: yedek) : yedek,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(u.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.yazi)),
          Text('${para(_fiyat)} / kg · 100 g ${para((_fiyat / 10).round())}${u.kod != null ? ' · PLU ${u.kod}' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Renk.ikinci, fontFeatures: _tabular)),
        ]),
      ),
      if (u.stokTakip) ...[
        const SizedBox(width: 10),
        Builder(builder: (_) {
          final s = u.stok ?? 0;
          final az = s <= 1;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: az ? Renk.uyariZemin : Renk.ic,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: az ? Renk.uyariKenar : Renk.cizgi),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
              Text('Stok', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: az ? Renk.uyari : Renk.ikinci)),
              Text('${_kgMetin(s)} kg', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: az ? Renk.uyari : Renk.yazi, fontFeatures: _tabular)),
            ]),
          );
        }),
      ],
    ]);
  }

  Widget _segDugme(String e, bool sec, VoidCallback bas) => GestureDetector(
        onTap: bas,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: sec ? _lcdYazi : Colors.transparent, borderRadius: BorderRadius.circular(8)),
          child: Text(e, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: sec ? _lcdAlt : const Color(0xFFCBD5E1))),
        ),
      );

  Widget _hucre(String baslik, String deger, {bool tutar = false}) => Expanded(
        flex: tutar ? 13 : 10,
        child: Container(
          color: _lcdHucre,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Column(crossAxisAlignment: tutar ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
            Text(baslik, style: const TextStyle(fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w800, color: _lcdKoyu)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(deger,
                  maxLines: 1,
                  style: TextStyle(fontSize: tutar ? 21 : 15, fontWeight: tutar ? FontWeight.w800 : FontWeight.w700, color: tutar ? _lcdYesil : const Color(0xFFE2E8F0), fontFeatures: _tabular)),
            ),
          ]),
        ),
      );

  /// Koyu terazi göstergesi (web .t4-lcd).
  Widget _lcd() {
    final tl = _mod == 'tl';
    final c = tl ? _tl : _kg;
    final birim = tl ? '₺' : (_canli ? 'kg' : _birim);
    final ondalik = tl || _canli || _birim != 'g';
    final oynuyor = _canli && !_t.sabit;
    final durumRenk = _canli ? (_t.sabit ? _lcdYesil : _lcdSari) : _lcdSoluk;
    final durumYazi = _canli ? (_t.sabit ? 'TERAZİ · SABİT' : 'TERAZİ · BEKLEYİN') : 'ELLE GİRİŞ';
    final netG = tl ? _hedef : _gram;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_lcdUst, _lcdAlt]),
        boxShadow: const [BoxShadow(color: Color(0x660F172A), blurRadius: 24, offset: Offset(0, 8), spreadRadius: -12)],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _segDugme('Ağırlık', !tl, () => _modSec('kg')),
              _segDugme('Tutar ₺', tl, () => _modSec('tl')),
            ]),
          ),
          const Spacer(),
          Container(width: 8, height: 8, decoration: BoxDecoration(color: _canli ? durumRenk : _lcdKoyu, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(durumYazi, style: TextStyle(fontSize: 11, letterSpacing: .9, fontWeight: FontWeight.w800, color: durumRenk)),
        ]),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(color: const Color(0x47000000), borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(
              child: TextField(
                key: ValueKey(tl),
                controller: c,
                focusNode: _odak,
                autofocus: true,
                readOnly: _canli && !tl,
                textAlign: TextAlign.right,
                cursorColor: _lcdYesil,
                keyboardType: TextInputType.numberWithOptions(decimal: ondalik),
                inputFormatters: [FilteringTextInputFormatter.allow(ondalik ? RegExp(r'[0-9.,]') : RegExp(r'[0-9]')), LengthLimitingTextInputFormatter(tl ? 8 : 9)],
                style: TextStyle(fontSize: 50, height: 1.15, letterSpacing: -.5, fontWeight: FontWeight.w800, color: oynuyor ? _lcdSari : _lcdYazi, fontFeatures: _tabular),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  hintText: tl ? '0' : (_birim == 'g' && !_canli ? '0' : '0,000'),
                  hintStyle: const TextStyle(fontSize: 50, fontWeight: FontWeight.w800, color: Color(0xFF475569)),
                ),
                onSubmitted: (_) => _onay(),
                onChanged: (_) => setState(() {
                  _uyari = '';
                  if (!tl) {
                    _elle = true;
                    _hazir = false;
                  }
                }),
              ),
            ),
            const SizedBox(width: 8),
            Text(birim, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _lcdSoluk)),
          ]),
        ),
        if (_canli && tl && _hedef > 0) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: math.min(1, _kgGram / _hedef),
                  minHeight: 8,
                  color: _kgGram > _hedef * 1.03 ? _lcdSari : _lcdYesil,
                  backgroundColor: const Color(0x1FFFFFFF),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(_kgGram < _hedef ? '${_hedef - _kgGram} g ekleyin' : (_kgGram > _hedef ? '${_kgGram - _hedef} g fazla' : 'Tam'),
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFFE2E8F0))),
          ]),
        ],
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            color: const Color(0x14FFFFFF),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _hucre('DARA', _daraG > 0 ? '$_daraG g' : '—'),
                const SizedBox(width: 1),
                _hucre(tl ? 'TARTILACAK' : 'NET', netG > 0 ? hsKg(netG) : '—'),
                const SizedBox(width: 1),
                _hucre('TUTAR', para(_tutar), tutar: true),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _etiket(String e, Color zemin, Color renk) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(99)),
        child: Text(e, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: renk)),
      );

  Widget _daraBolum() {
    final daraYazi = _dara == null ? 'Yok' : '${_dara!.ad.isNotEmpty ? _dara!.ad : 'Kap'} · ${_dara!.gram} g';
    final kenar = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: _daraAcik ? Renk.marka : Renk.cizgi, width: 1.5));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(
          child: Material(
            color: Renk.yuzey,
            shape: kenar,
            child: Dokun(
              customBorder: kenar,
              onTap: () => setState(() => _daraAcik = !_daraAcik),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Row(children: [
                  Icon(Icons.inventory_2_outlined, size: 17, color: Renk.yazi),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Dara (kap / poşet)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Renk.ikinci)),
                      Text(daraYazi, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
                    ]),
                  ),
                  if (_canli && _t.net)
                    _etiket('terazide düşüldü', Renk.basariZemin, Renk.basari)
                  else if (_daraOto)
                    _etiket('otomatik', Renk.markaAcik, Renk.marka),
                  const SizedBox(width: 6),
                  Icon(_daraAcik ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: Renk.ikinci),
                ]),
              ),
            ),
          ),
        ),
        if (_t.bagli) ...[
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () {
              if ((_t.gram ?? 0) > 0) _daraAyarla(HsDara(ad: 'Tartılan kap', gram: _t.gram!));
            },
            icon: const Icon(Icons.balance_rounded, size: 16),
            label: const Text('Kabı tart'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          ),
        ],
      ]),
    ]);
  }

  /// Dara listesi: dara düğmesinin ÜSTÜNDE açılan katman (web .t4-dara-liste) —
  /// sütun boyu değişmez.
  Widget _daraListe() => Material(
        color: Renk.yuzey,
        elevation: 10,
        shadowColor: const Color(0x4D101828),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Renk.cizgi)),
        child: Container(
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              hsSecCip(
                secili: _dara == null,
                yukseklik: 36,
                bas: () {
                  _daraAyarla(null);
                  setState(() => _daraAcik = false);
                },
                child: const Text('Yok', style: TextStyle(fontSize: 13)),
              ),
              for (final d in _daralar)
                hsSecCip(
                  secili: _dara == d,
                  yukseklik: 36,
                  ipucu: d.urunId != null ? 'Satışta 1 adet stoktan düşer' : null,
                  bas: () {
                    _daraAyarla(d);
                    setState(() => _daraAcik = false);
                  },
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${d.ad}  '),
                    TextSpan(text: '${d.gram} g', style: TextStyle(color: Renk.ikinci, fontFeatures: _tabular)),
                  ]), style: const TextStyle(fontSize: 13)),
                ),
              if (widget.daraDuzenle != null)
                hsSecCip(
                  secili: false,
                  kesikli: true,
                  yukseklik: 36,
                  ipucu: 'İşletmenin dara listesini düzenle',
                  bas: () async {
                    final l = await widget.daraDuzenle!();
                    if (l != null && mounted) setState(() => _daralar = l);
                  },
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.edit_outlined, size: 13), SizedBox(width: 5), Text('Listeyi düzenle', style: TextStyle(fontSize: 13))]),
                ),
            ]),
            const SizedBox(height: 6),
            Text('Seçtiğiniz dara bu ürün için hatırlanır.', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
          ]),
        ),
      );

  /// Stok kg metni (web toLocaleString, en çok 3 ondalık).
  static String _kgMetin(num n) {
    final s = (n * 1000).round() / 1000;
    return s == s.roundToDouble() ? '${s.toInt()}' : s.toString().replaceAll('.', ',');
  }

  static const _tlHazir = [25, 50, 100, 150, 200];

  void _tlSec(int tl) => setState(() {
        _mod = 'tl';
        _tl.text = '$tl';
        _uyari = '';
      });

  /// Web .t4-hazir-bas: "Hazır gramaj · teraziyi geçer" / "Hazır tutar".
  Widget _hazirBaslik() => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: _mod == 'tl' ? 'Hazır tutar' : 'Hazır gramaj'),
            if (_canli && _mod == 'kg') TextSpan(text: '  · teraziyi geçer', style: TextStyle(fontWeight: FontWeight.w500, color: Renk.soluk)),
          ]),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .3, color: Renk.ikinci),
        ),
      );

  Widget _hazirSecenekler() => _mod == 'tl' ? _hazirTutar() : _hazirGramaj();

  Widget _hazirTutar() => Row(children: [
        for (final (i, t) in _tlHazir.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: hsSecCip(
              secili: hsKurus(_tl.text) == t * 100,
              minGenislik: 0,
              yukseklik: 52,
              bas: () => _tlSec(t),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                FittedBox(child: Text('$t ₺', style: const TextStyle(fontSize: 15, height: 1.1, fontWeight: FontWeight.w800))),
                FittedBox(
                    child: Text('≈ ${hsTutardanGram(t * 100, _fiyat)} g',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Renk.ikinci, fontFeatures: _tabular))),
              ]),
            ),
          ),
        ],
      ]);

  Widget _hazirGramaj() => Row(children: [
        // TARTI v5: bu ürünün son tartılan miktarı (web .son).
        if (widget.sonGram > 0) ...[
          Expanded(
            child: Tooltip(
              message: 'Bu ürünün son tartılan miktarı',
              child: hsSecCip(
                secili: _hazir && _kgGram == widget.sonGram,
                minGenislik: 0,
                yukseklik: 52,
                bas: () => _gramaj(widget.sonGram),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  FittedBox(
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.history_rounded, size: 13, color: Renk.marka),
                      const SizedBox(width: 3),
                      Text(hsGramKisa(widget.sonGram), style: TextStyle(fontSize: 15, height: 1.1, fontWeight: FontWeight.w800, color: Renk.marka)),
                    ]),
                  ),
                  Text('son', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Renk.marka)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
        for (final (i, g) in (widget.sonGram > 0 ? _gramajKisa.take(4) : _gramajKisa).indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: hsSecCip(
              secili: _mod == 'kg' && _hazir && _kgGram == g,
              minGenislik: 0,
              yukseklik: 52,
              bas: () => _gramaj(g),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                FittedBox(child: Text(hsGramKisa(g), style: const TextStyle(fontSize: 15, height: 1.1, fontWeight: FontWeight.w800))),
                FittedBox(
                    child: Text(para(hsGramTutar(_fiyat, g)),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Renk.ikinci, fontFeatures: _tabular))),
              ]),
            ),
          ),
        ],
      ]);

  Widget _ipucu() {
    final st = TextStyle(fontSize: 12.5, color: Renk.ikinci);
    Widget bag(String e, IconData? i, VoidCallback bas) => Dokun(
          onTap: bas,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (i != null) ...[Icon(i, size: 14, color: Renk.marka), const SizedBox(width: 4)],
            Text(e, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.marka)),
          ]),
        );
    if (_t.bagli && !_canli) return Center(child: bag('Teraziden oku', Icons.balance_rounded, _teraziyeDon));
    if (_canli) return Center(child: Text('Ağırlık teraziden canlı geliyor.', style: st));
    if (widget.teraziBagla == null) return const SizedBox.shrink();
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      bag('Terazi bağla', Icons.balance_rounded, () {
        Navigator.pop(context);
        widget.teraziBagla!();
      }),
      Text(' · canlı ağırlık için', style: st),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final ekle = _gram > 0 ? _onay : null;
    return LayoutBuilder(builder: (context, k) {
      final dar = k.maxWidth < 600;
      final sol = Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          _urunSerit(),
          const SizedBox(height: 12),
          _lcd(),
          const SizedBox(height: 12),
          _daraBolum(),
        ]),
        if (_daraAcik) Positioned(left: 0, right: 0, bottom: 58, child: _daraListe()),
      ]);
      final sag = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        _hazirBaslik(),
        _hazirSecenekler(),
        const SizedBox(height: 12),
        HsTuslar(bas: _tus, yukseklik: dar ? 46 : 62, kose: 14, yazi: 22),
        const SizedBox(height: 10),
        _ipucu(),
      ]);
      return hsGovde(
        icerik: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          if (dar) ...[sol, const SizedBox(height: 12), sag] else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 112, child: sol), const SizedBox(width: 20), Expanded(flex: 100, child: sag)]),
          if (_uyari.isNotEmpty) ...[const SizedBox(height: 10), hsUyari(_uyari, hata: false)],
        ]),
        altSatir: true,
        alt: [
          hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false, buyuk: true),
          Expanded(
            child: SizedBox(
              height: 44,
              child: FilledButton(
                onPressed: ekle,
                style: FilledButton.styleFrom(
                  backgroundColor: Renk.marka,
                  disabledBackgroundColor: Renk.marka.withValues(alpha: .45),
                  disabledForegroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                child: Row(children: [
                  Text(widget.yenidenTart ? 'Güncelle' : 'Sepete ekle', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 8),
                  const Spacer(),
                  if (_gram > 0)
                    Flexible(
                      flex: 100,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text('${hsKg(_gram)} · ${para(_tutar)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: _tabular)),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ],
      );
    });
  }
}
