// TARTI v2 (web Index.vue TARTI: tartiAc / kgGram / hedefGram / tartiOnay birebir).
//  • Ağırlıkla: canlı terazi (bağlıysa; dara düşülmüş, sabitlik) ya da elle giriş
//    (kg ya da gram — kuruyemişçi/tatlıcıda varsayılan gram). Elle yazılan ağırlık
//    BRÜTTÜR, dara düşülür; hazır gramaj NET hedeftir.
//  • Tutarla (₺): "50 liralık fıstık" → hedef gram; terazi yoksa hedef gram satılır ve
//    satır tutarı müşterinin istediği tutardır (sunucuya tutar_minor gider).
//  • Hazır gramaj (türe göre), dara listesi (+ Kabı tart = dara, Düzenle), kg/500/250/100 g fiyatları.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/bicim.dart';
import '../ortak.dart';
import '../tezgah_pencereleri.dart' show tezgahPencere;
import 'hs_modeller.dart';
import 'hs_ortak.dart';
import 'hs_terazi.dart';

typedef HsTartiSonuc = ({int gram, HsDara? dara, int? tutar});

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
}) =>
    tezgahPencere<HsTartiSonuc>(
      context,
      baslik: '${urun.ad} — ${yenidenTart ? 'yeniden tart' : 'tartı'}',
      altBaslik: '${para(urun.fiyat)} / kg',
      genislik: 900,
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

  @override
  State<HsTarti> createState() => _HsTartiState();
}

class _HsTartiState extends State<HsTarti> {
  final _kg = TextEditingController();
  final _tl = TextEditingController();
  final _odak = FocusNode();
  String _mod = 'kg'; // 'kg' | 'tl'
  late String _birim = widget.birim;
  bool _elle = false;
  bool _hazir = false;
  HsDara? _dara;
  late List<HsDara> _daralar = widget.daralar;
  String _uyari = '';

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

  Widget _baslik(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(s, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
      );

  Widget _kutu(TextEditingController c, {required String ipucu, required String sonEk, required ValueChanged<String> degis, bool ondalik = true}) => TextField(
        controller: c,
        focusNode: _odak,
        autofocus: true,
        keyboardType: TextInputType.numberWithOptions(decimal: ondalik),
        inputFormatters: [FilteringTextInputFormatter.allow(ondalik ? RegExp(r'[0-9.,]') : RegExp(r'[0-9]'))],
        textAlign: TextAlign.right,
        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
        onChanged: degis,
        onSubmitted: (_) => _onay(),
        decoration: InputDecoration(hintText: ipucu, suffixText: sonEk, border: const OutlineInputBorder()),
      );

  @override
  Widget build(BuildContext context) {
    final f = _fiyat;
    final ozelDara = _dara != null && !_daralar.contains(_dara);
    final sol = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(child: SecimHapi(etiket: 'Ağırlıkla', ikon: Icons.scale_outlined, secili: _mod == 'kg', bas: () => _modSec('kg'))),
        const SizedBox(width: 6),
        Expanded(child: SecimHapi(etiket: 'Tutarla (₺)', ikon: Icons.payments_outlined, secili: _mod == 'tl', bas: () => _modSec('tl'))),
      ]),
      const SizedBox(height: 10),
      if (_mod == 'tl') ...[
        _kutu(_tl, ipucu: 'Kaç liralık? örn. 50', sonEk: '₺', degis: (_) => setState(() {})),
        const SizedBox(height: 8),
      ],
      if (_canli)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _t.sabit ? Renk.basariZemin : Renk.uyariZemin,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _t.sabit ? Renk.basariKenar : Renk.uyariKenar),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_t.sabit ? 'Teraziden · sabit' : 'Teraziden · bekleyin, ağırlık oynuyor',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _t.sabit ? Renk.basari : Renk.uyari)),
            Text('${_kg.text.isEmpty ? '0,000' : _kg.text} kg', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
            if (_daraG > 0) Text('Dara $_daraG g düşüldü', style: TextStyle(fontSize: 12, color: Renk.soluk)),
            if (_mod == 'tl' && _hedef > 0) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: math.min(1, _kgGram / _hedef),
                  minHeight: 10,
                  color: _kgGram > _hedef * 1.03 ? Renk.hata : Renk.basari,
                  backgroundColor: Renk.ic,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Hedef $_hedef g · ${_kgGram < _hedef ? '${_hedef - _kgGram} g ekleyin' : (_kgGram > _hedef ? '${_kgGram - _hedef} g fazla' : 'tam')}',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ],
          ]),
        )
      else if (_mod == 'kg') ...[
        Row(children: [
          Expanded(
            child: Text(_t.bagli ? 'Elle giriş.' : 'Ağırlığı yazın ya da hazır gramaj seçin.', style: TextStyle(fontSize: 13, color: Renk.ikinci)),
          ),
          if (_t.bagli) TextButton(onPressed: _teraziyeDon, child: const Text('Teraziden oku')),
        ]),
        const SizedBox(height: 6),
        _kutu(_kg,
            ipucu: _birim == 'g' ? '0' : '0,000',
            sonEk: _birim,
            ondalik: _birim != 'g',
            degis: (_) => setState(() {
                  _elle = true;
                  _hazir = false;
                  _uyari = '';
                })),
        const SizedBox(height: 8),
        Row(children: [
          for (final b in const ['g', 'kg']) ...[
            Expanded(
              child: SecimHapi(
                etiket: b == 'g' ? 'Gram' : 'Kilogram',
                secili: _birim == b,
                bas: () {
                  setState(() {
                    _birim = b;
                    _kg.clear();
                  });
                  _odak.requestFocus();
                },
              ),
            ),
            if (b == 'g') const SizedBox(width: 6),
          ],
        ]),
      ] else if (_hedef > 0)
        Text.rich(TextSpan(children: [
          const TextSpan(text: 'Tartılacak miktar: '),
          TextSpan(text: hsKg(_hedef), style: const TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(text: ' ($_hedef g)'),
        ])),
      const SizedBox(height: 10),
      HsTusTakimi(bas: _tus, yukseklik: 48),
    ]);

    final sag = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _baslik('Hazır gramaj'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final g in widget.gramajlar) SecimHapi(etiket: hsGramKisa(g), secili: _mod == 'kg' && _hazir && _kgGram == g, bas: () => _gramaj(g)),
      ]),
      const SizedBox(height: 12),
      _baslik('Dara (kap / poşet / kese kâğıdı)'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        SecimHapi(etiket: 'Yok', secili: _dara == null, bas: () => _daraAyarla(null)),
        for (final d in _daralar)
          Tooltip(
            message: d.urunId != null ? 'Satışta 1 adet stoktan düşer' : '',
            child: SecimHapi(
              etiket: '${d.ad} ${d.gram} g',
              ikon: d.urunId != null ? Icons.inventory_2_outlined : null,
              secili: _dara == d,
              bas: () => _daraAyarla(d),
            ),
          ),
        if (_t.bagli)
          SecimHapi(
            etiket: 'Kabı tart = dara',
            ikon: Icons.scale_outlined,
            secili: false,
            bas: () {
              if ((_t.gram ?? 0) > 0) _daraAyarla(HsDara(ad: 'Tartılan kap', gram: _t.gram!));
            },
          ),
        if (widget.daraDuzenle != null)
          SecimHapi(
            etiket: 'Düzenle',
            ikon: Icons.edit_outlined,
            secili: false,
            bas: () async {
              final l = await widget.daraDuzenle!();
              if (l != null && mounted) setState(() => _daralar = l);
            },
          ),
      ]),
      if (ozelDara) ...[
        const SizedBox(height: 4),
        Text('Dara ${_dara!.gram} g${_dara!.ad.isNotEmpty ? ' (${_dara!.ad})' : ''}', style: TextStyle(fontSize: 12, color: Renk.soluk)),
      ],
      const SizedBox(height: 12),
      Row(children: [
        for (final (e, b) in const [('1 kg', 1), ('500 g', 2), ('250 g', 4), ('100 g', 10)])
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(10)),
              child: Column(children: [
                Text(e, style: TextStyle(fontSize: 11.5, color: Renk.soluk, fontWeight: FontWeight.w600)),
                FittedBox(child: Text(para((f / b).round()), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800))),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.markaKenar)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(_gram > 0 ? '${hsKg(_gram)}${_daraG > 0 ? ' net' : ''}' : 'Ağırlık bekleniyor',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            Text(para(_tutar), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Renk.marka)),
          ]),
          if (_daraElleDus)
            Text('Brüt ${hsKgSayi(_kgGram)} − dara ${hsKgSayi(_daraG)} = net ${hsKgSayi(_gram)} kg', style: TextStyle(fontSize: 12.5, color: Renk.ikinci))
          else if (_daraG > 0 && _canli && _mod == 'kg')
            Text('Teraziden dara $_daraG g düşüldü', style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
        ]),
      ),
      if (_uyari.isNotEmpty) ...[const SizedBox(height: 8), hsUyari(_uyari, hata: false)],
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: hsDugme('Vazgeç', () => Navigator.pop(context), ikincil: true, yukseklik: 52)),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: hsDugme('${widget.yenidenTart ? 'Güncelle' : 'Sepete ekle'} (Enter)', _gram > 0 ? _onay : null, ikon: Icons.check_rounded, yukseklik: 52)),
      ]),
    ]);

    return LayoutBuilder(builder: (_, k) {
      final genis = k.maxWidth >= 640;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: genis
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: sol), const SizedBox(width: 16), Expanded(child: sag)])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 14), sag]),
      );
    });
  }
}
