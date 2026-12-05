// TARTI v2 (web Index.vue TARTI: tartiAc / kgGram / hedefGram / tartiOnay birebir).
//  • Ağırlıkla: canlı terazi (bağlıysa; dara düşülmüş, sabitlik) ya da elle giriş
//    (kg ya da gram — kuruyemişçi/tatlıcıda varsayılan gram). Elle yazılan ağırlık
//    BRÜTTÜR, dara düşülür; hazır gramaj NET hedeftir.
//  • Tutarla (₺): "50 liralık fıstık" → hedef gram; terazi yoksa hedef gram satılır ve
//    satır tutarı müşterinin istediği tutardır (sunucuya tutar_minor gider).
//  • Hazır gramaj (türe göre), dara listesi (+ Kabı tart = dara, Düzenle), kg/500/250/100 g fiyatları.
// Görünüm web .tt-* / .hs-tz ölçüleriyle birebir (round 3). "Etiket bas" (gramajlı
// terazi barkodu etiketi) uygulamada yok: yerel yazıcıya keyfî baskı yolu bulunmuyor.
import 'dart:math' as math;

import 'package:flutter/material.dart';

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
      baslik: '${urun.ad} — ${yenidenTart ? 'yeniden tart' : 'tartı'}',
      genislik: HsBoy.xl,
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

  /// Web .tt-mod düğmesi: 42 px, 2 px kenar, seçili marka.
  Widget _modDugme(String e, IconData i, bool secili, VoidCallback bas) => SizedBox(
        height: 42,
        child: Material(
          color: secili ? Renk.markaAcik : Renk.yuzey,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: secili ? Renk.marka : Renk.cizgi, width: 2)),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: bas,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(i, size: 16, color: secili ? Renk.marka : Renk.yazi),
              const SizedBox(width: 6),
              Text(e, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: secili ? Renk.marka : Renk.yazi)),
            ]),
          ),
        ),
      );

  Widget _baglanti(String e, VoidCallback bas) => GestureDetector(
        onTap: bas,
        child: Text(e, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Renk.marka)),
      );

  Widget _blok(String baslik, List<Widget> cipler) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(baslik, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.ikinci)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: cipler),
      ]);

  /// Web .hs-tz: canlı terazi kutusu (sabitse yeşil, oynuyorsa turuncu).
  Widget _canliKutu() {
    final r = _t.sabit ? Renk.basari : Renk.uyari;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: _t.sabit ? Renk.basariZemin : Renk.uyariZemin, borderRadius: BorderRadius.circular(16), border: Border.all(color: r, width: 2)),
      child: Column(children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: r, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(_t.sabit ? 'Teraziden · sabit' : 'Teraziden · bekleyin, ağırlık oynuyor', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.ikinci)),
        ]),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: _kg.text.isEmpty ? '0,000' : _kg.text),
            TextSpan(text: ' kg', style: TextStyle(fontSize: 18, color: Renk.ikinci)),
          ]),
          style: TextStyle(fontSize: 44, height: 1.1, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: _tabular),
        ),
        if (_daraG > 0) Text('Dara $_daraG g düşüldü', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
        if (_mod == 'tl' && _hedef > 0) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: math.min(1, _kgGram / _hedef),
              minHeight: 10,
              color: _kgGram > _hedef * 1.03 ? Renk.uyari : Renk.basari,
              backgroundColor: const Color(0x1A000000),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Hedef $_hedef g · ${_kgGram < _hedef ? '${_hedef - _kgGram} g ekleyin' : (_kgGram > _hedef ? '${_kgGram - _hedef} g fazla' : 'tam')}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = _fiyat;
    final ozelDara = _dara != null && !_daralar.contains(_dara);
    return LayoutBuilder(builder: (context, k) {
      final dar = k.maxWidth < 700;
      final sol = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: _modDugme('Ağırlıkla', Icons.balance_rounded, _mod == 'kg', () => _modSec('kg'))),
          const SizedBox(width: 6),
          Expanded(child: _modDugme('Tutarla (₺)', Icons.payments_outlined, _mod == 'tl', () => _modSec('tl'))),
        ]),
        const SizedBox(height: 10),
        if (_mod == 'tl') ...[
          hsBuyukKutu(_tl, odak: _odak, ipucu: 'Kaç liralık? örn. 50', enCok: 8, degis: (_) => setState(() {}), gonder: (_) => _onay()),
          const SizedBox(height: 10),
        ],
        if (_canli) ...[
          _canliKutu(),
          const SizedBox(height: 10),
        ] else if (_mod == 'kg') ...[
          Text.rich(
            TextSpan(children: [
              TextSpan(text: _t.bagli ? 'Elle giriş. ' : 'Ağırlığı yazın ya da hazır gramaj seçin. '),
              if (_t.bagli)
                WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: _baglanti('Teraziden oku', _teraziyeDon))
              else if (widget.teraziBagla != null)
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: _baglanti('Terazi bağla', () {
                    Navigator.pop(context);
                    widget.teraziBagla!();
                  }),
                ),
            ]),
            style: TextStyle(fontSize: 13.5, color: Renk.ikinci),
          ),
          const SizedBox(height: 10),
          hsBuyukKutu(
            _kg,
            odak: _odak,
            birim: _birim,
            ondalik: _birim != 'g',
            enCok: 9,
            ipucu: _birim == 'g' ? '0' : '0,000',
            gonder: (_) => _onay(),
            degis: (_) => setState(() {
              _elle = true;
              _hazir = false;
              _uyari = '';
            }),
          ),
          const SizedBox(height: 10),
          Row(children: [
            for (final b in const ['g', 'kg']) ...[
              if (b == 'kg') const SizedBox(width: 6),
              Expanded(
                child: hsSecCip(
                  secili: _birim == b,
                  yukseklik: 36,
                  bas: () {
                    setState(() {
                      _birim = b;
                      _kg.clear();
                    });
                    _odak.requestFocus();
                  },
                  child: Text(b == 'g' ? 'Gram' : 'Kilogram', style: const TextStyle(fontSize: 13)),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 10),
        ] else if (_hedef > 0) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: Renk.bilgiZemin, borderRadius: BorderRadius.circular(10)),
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Tartılacak miktar: '),
                TextSpan(text: hsKg(_hedef), style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: ' ($_hedef g)'),
              ]),
              style: TextStyle(fontSize: 13.5, color: Renk.bilgi),
            ),
          ),
          const SizedBox(height: 10),
        ],
        HsTuslar(bas: _tus),
      ]);

      final sag = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: dar ? MainAxisSize.min : MainAxisSize.max, children: [
        _blok('Hazır gramaj', [
          for (final g in widget.gramajlar) hsSecCip(secili: _mod == 'kg' && _hazir && _kgGram == g, bas: () => _gramaj(g), child: Text(hsGramKisa(g))),
        ]),
        const SizedBox(height: 10),
        _blok('Dara (kap / poşet / kese kâğıdı)', [
          hsSecCip(secili: _dara == null, bas: () => _daraAyarla(null), child: const Text('Yok')),
          for (final d in _daralar)
            hsSecCip(
              secili: _dara == d,
              ipucu: d.urunId != null ? 'Satışta 1 adet stoktan düşer' : null,
              bas: () => _daraAyarla(d),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: Text(d.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, height: 1.1, fontWeight: FontWeight.w600)),
                ),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('${d.gram} g', style: const TextStyle(fontSize: 13, height: 1.1)),
                  if (d.urunId != null) ...[const SizedBox(width: 3), const Icon(Icons.inventory_2_outlined, size: 11)],
                ]),
              ]),
            ),
          if (_t.bagli)
            hsSecCip(
              secili: false,
              ipucu: 'Boş kabı teraziye koyup basın',
              bas: () {
                if ((_t.gram ?? 0) > 0) _daraAyarla(HsDara(ad: 'Tartılan kap', gram: _t.gram!));
              },
              child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.balance_rounded, size: 14), SizedBox(width: 5), Text('Kabı tart = dara')]),
            ),
          if (widget.daraDuzenle != null)
            hsSecCip(
              secili: false,
              kesikli: true,
              ipucu: 'İşletmenin dara listesini düzenle',
              bas: () async {
                final l = await widget.daraDuzenle!();
                if (l != null && mounted) setState(() => _daralar = l);
              },
              child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.edit_outlined, size: 13), SizedBox(width: 5), Text('Düzenle')]),
            ),
        ]),
        if (ozelDara) ...[
          const SizedBox(height: 4),
          Text('Dara ${_dara!.gram} g${_dara!.ad.isNotEmpty ? ' (${_dara!.ad})' : ''}', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
        ],
        const SizedBox(height: 10),
        Row(children: [
          for (final (e, b) in const [('1 kg', 1), ('500 g', 2), ('250 g', 4), ('100 g', 10)]) ...[
            if (b > 1) const SizedBox(width: 6),
            Expanded(
              flex: b == 1 ? 135 : 100,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                decoration: BoxDecoration(
                  color: b == 1 ? const Color(0xFF8B5E3C) : const Color(0xFFFAF5F0),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: b == 1 ? const Color(0xFF8B5E3C) : const Color(0xFFE7D5C4), width: 1.5),
                ),
                child: Column(children: [
                  Text(e, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: b == 1 ? Colors.white : const Color(0xFF8B5E3C))),
                  FittedBox(
                    child: Text(para((f / b).round()),
                        style: TextStyle(fontSize: 15, letterSpacing: -.3, fontWeight: FontWeight.w800, color: b == 1 ? Colors.white : const Color(0xFF5B3A1E), fontFeatures: _tabular)),
                  ),
                ]),
              ),
            ),
          ],
        ]),
        if (dar) const SizedBox(height: 10) else const Spacer(),
        if (!dar) const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: Renk.basariZemin, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_gram > 0 ? '${hsKg(_gram)}${_daraG > 0 ? ' net' : ''}' : 'Ağırlık bekleniyor',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.basari, fontFeatures: _tabular)),
            if (_daraElleDus)
              Text('Brüt ${hsKgSayi(_kgGram)} − dara ${hsKgSayi(_daraG)} = net ${hsKgSayi(_gram)} kg',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.basari.withValues(alpha: .85)))
            else if (_daraG > 0 && _canli && _mod == 'kg')
              Text('Teraziden dara $_daraG g düşüldü', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.basari.withValues(alpha: .85))),
            Align(
              alignment: Alignment.centerRight,
              child: FittedBox(child: Text(para(_tutar), style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: Renk.basari, fontFeatures: _tabular))),
            ),
          ]),
        ),
        if (_uyari.isNotEmpty) ...[const SizedBox(height: 8), hsUyari(_uyari, hata: false)],
      ]);

      return hsGovde(
        icerik: dar
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 16), sag])
            : IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: sol), const SizedBox(width: 16), Expanded(child: sag)]),
              ),
        alt: [
          hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false, buyuk: dar),
          hsAltDugme('${widget.yenidenTart ? 'Güncelle' : 'Sepete ekle'} (Enter)', _gram > 0 ? _onay : null, buyuk: dar),
        ],
      );
    });
  }
}
