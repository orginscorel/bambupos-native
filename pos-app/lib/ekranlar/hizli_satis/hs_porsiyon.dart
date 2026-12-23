// HIZLI SATIŞ — börekçi porsiyon seçimi (2026-12-06). Porsiyonlu (tartılı +
// porsiyon fiyatı olan) ürüne dokununca: "Kilo ile (tart)" → tartı penceresi,
// "Porsiyon / tabak" → adet (1–6 hızlı, + / −) ve tutar özeti → "Sepete ekle".
// Klavye: 1–9 adet, + / − artır-azalt, Enter sepete ekle, K kilo ile.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/bicim.dart';
import 'hs_modeller.dart';
import 'hs_ortak.dart';
import '../../app/dokun.dart';

/// [kilo] true → tartı penceresi açılmalı; değilse [adet] porsiyon eklenir.
typedef HsPorsiyonSonuc = ({bool kilo, int adet});

Future<HsPorsiyonSonuc?> hsPorsiyonPenceresi(BuildContext context, {required HsUrun urun, int adet = 1}) => hsPencere<HsPorsiyonSonuc>(
      context,
      baslik: urun.ad,
      genislik: HsBoy.md,
      govde: (_) => _PorsiyonSecimi(urun: urun, ilk: adet),
    );

const _tabular = [FontFeature.tabularFigures()];

class _PorsiyonSecimi extends StatefulWidget {
  const _PorsiyonSecimi({required this.urun, required this.ilk});
  final HsUrun urun;
  final int ilk;

  @override
  State<_PorsiyonSecimi> createState() => _PorsiyonSecimiState();
}

class _PorsiyonSecimiState extends State<_PorsiyonSecimi> {
  late int _adet = widget.ilk.clamp(1, hsEnCokPorsiyon);
  final _odak = FocusNode(debugLabel: 'porsiyon');

  HsUrun get _u => widget.urun;
  int get _fiyat => _u.porsiyonMinor ?? 0;
  int get _gram => _u.porsiyonGram ?? 250;

  @override
  void dispose() {
    _odak.dispose();
    super.dispose();
  }

  void _degis(int n) => setState(() => _adet = n.clamp(1, hsEnCokPorsiyon));
  void _ekle() => Navigator.pop(context, (kilo: false, adet: _adet));
  void _kilo() => Navigator.pop(context, (kilo: true, adet: 0));

  KeyEventResult _tus(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final c = e.character ?? '';
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _ekle();
    } else if (c == '+' || k == LogicalKeyboardKey.numpadAdd) {
      _degis(_adet + 1);
    } else if (c == '-' || k == LogicalKeyboardKey.numpadSubtract) {
      _degis(_adet - 1);
    } else if (RegExp(r'^[1-9]$').hasMatch(c)) {
      _degis(int.parse(c));
    } else if (c.toLowerCase() == 'k') {
      _kilo();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _kiloKarti() {
    final r = BorderRadius.circular(12);
    return Material(
      color: Renk.yuzey,
      shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: Renk.cizgi, width: 1.5)),
      child: Dokun(
        key: const ValueKey('porsiyon-kilo'),
        borderRadius: r,
        onTap: _kilo,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(color: Color(0xFF8B5E3C), shape: BoxShape.circle),
              child: const Icon(Icons.balance_rounded, size: 19, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Kilo ile (tart)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi)),
                Text('${para(_u.fiyat)} / kg · terazide tartılır',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Renk.ikinci, fontFeatures: _tabular)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, size: 22, color: Renk.soluk),
          ]),
        ),
      ),
    );
  }

  Widget _adimDugmesi(IconData ikon, String ipucu, int d) => SizedBox(
        width: 56,
        height: 52,
        child: Tooltip(
          message: ipucu,
          child: Material(
            color: Renk.yuzey,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Renk.cizgi, width: 1.5)),
            child: Dokun(
              borderRadius: BorderRadius.circular(12),
              onTap: (d < 0 && _adet <= 1) || (d > 0 && _adet >= hsEnCokPorsiyon) ? null : () => _degis(_adet + d),
              child: Icon(ikon, size: 22, color: Renk.yazi),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final toplam = _fiyat * _adet;
    final icerik = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _kiloKarti(),
      const SizedBox(height: 16),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Icon(Icons.restaurant_rounded, size: 16, color: Renk.marka),
        const SizedBox(width: 6),
        Text('Porsiyon / tabak', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi)),
        const SizedBox(width: 8),
        Expanded(
          child: Text('${para(_fiyat)} · $_gram g',
              maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.ikinci, fontFeatures: _tabular)),
        ),
      ]),
      const SizedBox(height: 10),
      hsIzgara(sutun: 6, cocuklar: [
        for (var n = 1; n <= 6; n++)
          hsSecCip(
            secili: _adet == n,
            minGenislik: 0,
            yukseklik: 44,
            bas: () => _degis(n),
            child: Text('$n', key: ValueKey('porsiyon-hizli-$n'), style: const TextStyle(fontSize: 16)),
          ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        _adimDugmesi(Icons.remove_rounded, 'Azalt', -1),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '$_adet', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Renk.yazi)),
              TextSpan(text: ' porsiyon', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Renk.ikinci)),
            ]),
            key: const ValueKey('porsiyon-adet'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontFeatures: _tabular),
          ),
        ),
        _adimDugmesi(Icons.add_rounded, 'Artır', 1),
      ]),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Expanded(
            child: Text('$_adet porsiyon · ${hsGramKisa(_gram * _adet)}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Renk.yazi)),
          ),
          Text(para(toplam), key: const ValueKey('porsiyon-toplam'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.marka, fontFeatures: _tabular)),
        ]),
      ),
    ]);
    return Focus(
      focusNode: _odak,
      autofocus: true,
      onKeyEvent: _tus,
      child: hsGovde(
        icerik: icerik,
        altSatir: true,
        alt: [
          Expanded(child: hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false, buyuk: true)),
          Expanded(flex: 2, child: hsAltDugme('Sepete ekle', _ekle, ikon: Icons.add_shopping_cart_rounded, buyuk: true)),
        ],
      ),
    );
  }
}
