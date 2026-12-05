// TARTI v3 — SADE (web Index.vue .t3 birebir). Hesap mantığı v2 ile aynı
// (tartiAc / kgGram / hedefGram / tartiOnay):
//  • Tek gösterge: solda ağırlık (ya da "₺ ile sat"ta tutar), sağda sonuç.
//  • Hazır gramaj tek satır (en çok 5), tuş takımı.
//  • Dara / Tutarla sat / Etiket küçük bağlantılarda; dara listesi tıklanınca açılır.
//  • Birim işletme türünden gelir (kuruyemişçi/tatlıcı gram, diğerleri kg) — anahtar yok.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/bicim.dart';
import 'hs_modeller.dart';
import 'hs_ortak.dart';
import 'hs_terazi.dart';

typedef HsTartiSonuc = ({int gram, HsDara? dara, int? tutar});

/// [teraziBagla]: verilirse "Terazi bağla" bağlantısı görünür; pencere kapanır ve çağrılır.
Future<HsTartiSonuc?> hsTartiPenceresi(
  BuildContext context, {
  required HsUrun urun,
  required List<HsDara> daralar,
  required HsTerazi terazi,
  HsDara? baslangicDara,
  bool yenidenTart = false,
  String birim = 'kg',
  List<int> gramajlar = const [50, 100, 150, 200, 250, 500, 750, 1000],
  ValueChanged<HsDara?>? daraSecildi,
  Future<List<HsDara>?> Function()? daraDuzenle,
  VoidCallback? teraziBagla,
}) =>
    hsPencere<HsTartiSonuc>(
      context,
      baslik: '${urun.ad}${yenidenTart ? ' — yeniden tart' : ''}',
      genislik: HsBoy.md + 48,
      govde: (_) => HsTarti(
        urun: urun,
        daralar: daralar,
        terazi: terazi,
        baslangicDara: baslangicDara,
        yenidenTart: yenidenTart,
        birim: birim,
        gramajlar: gramajlar,
        daraSecildi: daraSecildi,
        daraDuzenle: daraDuzenle,
        teraziBagla: teraziBagla,
      ),
    );

class HsTarti extends StatefulWidget {
  const HsTarti({
    super.key,
    required this.urun,
    required this.daralar,
    required this.terazi,
    this.baslangicDara,
    this.yenidenTart = false,
    this.birim = 'kg',
    this.gramajlar = const [50, 100, 150, 200, 250, 500, 750, 1000],
    this.daraSecildi,
    this.daraDuzenle,
    this.teraziBagla,
  });
  final HsUrun urun;
  final List<HsDara> daralar;
  final HsTerazi terazi;
  final HsDara? baslangicDara;
  final bool yenidenTart;
  final String birim;
  final List<int> gramajlar;
  final ValueChanged<HsDara?>? daraSecildi;
  final Future<List<HsDara>?> Function()? daraDuzenle;
  final VoidCallback? teraziBagla;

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
    final n = math.max(0, g - _daraG);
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
    setState(() => _dara = (d?.gram ?? 0) > 0 ? d : null);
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

  /// Web .t3-alt: küçük hap düğme.
  Widget _hap(String e, IconData i, {bool acik = false, VoidCallback? bas, IconData? son}) {
    final r = BorderRadius.circular(999);
    return Opacity(
      opacity: bas == null ? .45 : 1,
      child: Material(
        color: acik ? Renk.markaAcik : Renk.ic,
        shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: acik ? Renk.marka : Renk.cizgi)),
        child: InkWell(
          borderRadius: r,
          onTap: bas,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(i, size: 15, color: acik ? Renk.marka : Renk.yazi),
              const SizedBox(width: 5),
              Flexible(child: Text(e, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: acik ? Renk.marka : Renk.yazi))),
              if (son != null) ...[const SizedBox(width: 3), Icon(son, size: 15, color: acik ? Renk.marka : Renk.ikinci)],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _baglanti(String e, VoidCallback bas) => InkWell(
        onTap: bas,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.balance_rounded, size: 14, color: Renk.marka),
            const SizedBox(width: 4),
            Text(e, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.marka)),
          ]),
        ),
      );

  /// Tek gösterge: giriş (ağırlık / ₺) + sonuç (tutar / tartılacak).
  Widget _gosterge() {
    final tl = _mod == 'tl';
    final c = tl ? _tl : _kg;
    final birim = tl ? '₺' : (_canli ? 'kg' : _birim);
    final ondalik = tl || _canli || _birim != 'g';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(16), border: Border.all(color: Renk.marka, width: 2)),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(
                child: TextField(
                  key: ValueKey(tl),
                  controller: c,
                  focusNode: _odak,
                  autofocus: true,
                  readOnly: _canli && !tl,
                  keyboardType: TextInputType.numberWithOptions(decimal: ondalik),
                  inputFormatters: [FilteringTextInputFormatter.allow(ondalik ? RegExp(r'[0-9.,]') : RegExp(r'[0-9]')), LengthLimitingTextInputFormatter(tl ? 8 : 9)],
                  style: TextStyle(fontSize: 36, height: 1.15, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: _tabular),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    hintText: tl ? '0' : (_birim == 'g' && !_canli ? '0' : '0,000'),
                    hintStyle: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: Renk.soluk),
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
              const SizedBox(width: 6),
              Text(birim, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Renk.ikinci)),
            ]),
          ),
          const SizedBox(width: 12),
          Container(width: 1.5, color: Renk.cizgi),
          const SizedBox(width: 12),
          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(tl ? 'Tartılacak' : 'Tutar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.ikinci)),
            Text(
              tl ? (_hedef > 0 ? hsKg(_hedef) : '—') : para(_tutar),
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: tl ? Renk.yazi : Renk.basari, fontFeatures: _tabular),
            ),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dar = MediaQuery.sizeOf(context).width < 640;
    final canliTl = _canli && _mod == 'tl' && _hedef > 0;
    final daraYazi = _dara == null ? 'Yok' : '${_dara!.ad.isNotEmpty ? _dara!.ad : 'Kap'} ${_dara!.gram} g';
    return hsGovde(
      icerik: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Kilo fiyatı '),
              TextSpan(text: para(_fiyat), style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi, fontFeatures: _tabular)),
            ]),
            style: TextStyle(fontSize: 14, color: Renk.ikinci),
          ),
          const Spacer(),
          if (_canli)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(color: _t.sabit ? Renk.basari : Renk.uyari, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(_t.sabit ? 'Teraziden' : 'Ağırlık oynuyor…', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _t.sabit ? Renk.basari : Renk.uyari)),
            ])
          else if (_t.bagli)
            _baglanti('Teraziden oku', _teraziyeDon)
          else if (widget.teraziBagla != null)
            _baglanti('Terazi bağla', () {
              Navigator.pop(context);
              widget.teraziBagla!();
            }),
        ]),
        const SizedBox(height: 10),
        _gosterge(),
        if (canliTl) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: math.min(1, _kgGram / _hedef),
                  minHeight: 10,
                  color: _kgGram > _hedef * 1.03 ? Renk.uyari : Renk.basari,
                  backgroundColor: const Color(0x1A000000),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(_kgGram < _hedef ? '${_hedef - _kgGram} g ekleyin' : (_kgGram > _hedef ? '${_kgGram - _hedef} g fazla' : 'Tam'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ]),
        ],
        if (_daraG > 0 && _gram > 0) ...[
          const SizedBox(height: 6),
          Text(
            _daraElleDus ? 'Dara $_daraG g düşüldü · net ${hsKg(_gram)}' : 'Net ${hsKg(_gram)} (dara $_daraG g)',
            style: TextStyle(fontSize: 13, color: Renk.ikinci, fontFeatures: _tabular),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [
          for (final (i, g) in _gramajKisa.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: hsSecCip(
                secili: _mod == 'kg' && _hazir && _kgGram == g,
                minGenislik: 0,
                yukseklik: 44,
                bas: () => _gramaj(g),
                child: FittedBox(child: Text(hsGramKisa(g), style: const TextStyle(fontSize: 15))),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 12),
        HsTuslar(bas: _tus, yukseklik: dar ? 50 : 52),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _hap('Dara: $daraYazi', Icons.inventory_2_outlined,
              acik: _daraAcik || _dara != null, son: _daraAcik ? Icons.expand_less_rounded : Icons.expand_more_rounded, bas: () => setState(() => _daraAcik = !_daraAcik)),
          _hap(_mod == 'tl' ? 'Ağırlıkla sat' : 'Tutarla sat (₺)', _mod == 'tl' ? Icons.balance_rounded : Icons.payments_outlined,
              acik: _mod == 'tl', bas: () => _modSec(_mod == 'tl' ? 'kg' : 'tl')),
        ]),
        if (_daraAcik) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              hsSecCip(
                secili: _dara == null,
                yukseklik: 38,
                bas: () {
                  _daraAyarla(null);
                  setState(() => _daraAcik = false);
                },
                child: const Text('Yok', style: TextStyle(fontSize: 13)),
              ),
              for (final d in _daralar)
                hsSecCip(
                  secili: _dara == d,
                  yukseklik: 38,
                  ipucu: d.urunId != null ? 'Satışta 1 adet stoktan düşer' : null,
                  bas: () {
                    _daraAyarla(d);
                    setState(() => _daraAcik = false);
                  },
                  child: Text('${d.ad} · ${d.gram} g', style: const TextStyle(fontSize: 13)),
                ),
              if (_t.bagli)
                hsSecCip(
                  secili: false,
                  yukseklik: 38,
                  ipucu: 'Boş kabı teraziye koyup basın',
                  bas: () {
                    if ((_t.gram ?? 0) > 0) _daraAyarla(HsDara(ad: 'Tartılan kap', gram: _t.gram!));
                    setState(() => _daraAcik = false);
                  },
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.balance_rounded, size: 14), SizedBox(width: 5), Text('Kabı tart', style: TextStyle(fontSize: 13))]),
                ),
              if (widget.daraDuzenle != null)
                hsSecCip(
                  secili: false,
                  kesikli: true,
                  yukseklik: 38,
                  ipucu: 'İşletmenin dara listesini düzenle',
                  bas: () async {
                    final l = await widget.daraDuzenle!();
                    if (l != null && mounted) setState(() => _daralar = l);
                  },
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.edit_outlined, size: 13), SizedBox(width: 5), Text('Düzenle', style: TextStyle(fontSize: 13))]),
                ),
            ]),
          ),
        ],
        if (_uyari.isNotEmpty) ...[const SizedBox(height: 8), hsUyari(_uyari, hata: false)],
      ]),
      altSatir: true,
      alt: [
        hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false, buyuk: true),
        Expanded(child: hsAltDugme(widget.yenidenTart ? 'Güncelle' : 'Sepete ekle', _gram > 0 ? _onay : null, buyuk: true)),
      ],
    );
  }
}
