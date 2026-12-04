// TEZGÂH SEÇİM PENCERESİ — web Panel/Tezgah/Index.vue "secim" (tzp) birebir.
//
// Başlıkta ürün görseli + ad + seçim özeti; solda (gri) Boy kartları (bardak
// simgesi boya göre büyür) ve Özel istek (hazır notlar + yazı kutusu); sağda
// seçenek grupları iki sütunlu kartlar (simge, ad, kural: "birini seçin",
// "en çok 3", "isteğe bağlı"), seçenekler onay kutulu karolar; altta adet
// − n + ve "Sepete ekle ₺…" (zorunlu grup eksikse "<Grup> seçin").
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/tema.dart';
import '../core/bicim.dart';
import '../core/modeller.dart';
import 'urun_gorseli.dart';
import 'urun_secimi.dart' show UrunSecimi;

/// Web NOTLAR ile aynı hazır özel istekler.
const tezgahNotlari = ['Az buzlu', 'Ekstra sıcak', 'Ilık', 'Az şekerli', 'Kapaklı', 'Pipetsiz'];

Future<UrunSecimi?> tezgahSecimiAc(
  BuildContext context,
  Urun urun, {
  int? varyantId,
  List<int>? secili,
  int adet = 1,
  String? not,
  bool duzenle = false,
}) {
  return showGeneralDialog<UrunSecimi>(
    context: context,
    barrierDismissible: true,
    barrierLabel: urun.ad,
    barrierColor: const Color(0x8C0F172A),
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (ctx, _, _) {
      final g = MediaQuery.sizeOf(ctx);
      final dar = g.width < 860;
      final icerik = _TezgahSecim(urun: urun, varyantId: varyantId, secili: secili, adet: adet, not: not, duzenle: duzenle, dar: dar, genislik: math.min(1200, g.width - 32));
      final kutu = Material(
        color: Renk.yuzey,
        borderRadius: dar ? null : BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(top: dar, bottom: dar, child: icerik),
      );
      if (dar) return kutu;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            // Kompakt (2026-12-04): 1120 tam ekran gibi duruyordu → 940; yükseklik ekranı aşmaz.
            constraints: BoxConstraints(maxWidth: 1200, maxHeight: g.height - 32),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 60, spreadRadius: -20, offset: Offset(0, 30))],
              ),
              child: kutu,
            ),
          ),
        ),
      );
    },
    transitionBuilder: (_, a, _, c) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .98, end: 1.0).animate(a), child: c),
    ),
  );
}

class _TezgahSecim extends StatefulWidget {
  const _TezgahSecim({required this.urun, this.varyantId, this.secili, required this.adet, this.not, required this.duzenle, required this.dar, this.genislik = 940});
  final Urun urun;
  final int? varyantId;
  final List<int>? secili;
  final int adet;
  final String? not;
  final bool duzenle;
  final bool dar;
  /// Pencere genişliği (geniş ekranda sağ sütun hesabı — LayoutBuilder yerine,
  /// gövde IntrinsicHeight ile içeriğe göre kısalabilsin).
  final double genislik;

  @override
  State<_TezgahSecim> createState() => _TezgahSecimDurum();
}

class _TezgahSecimDurum extends State<_TezgahSecim> {
  Urun get u => widget.urun;
  int? _varyant;
  final _secim = <int, List<int>>{};
  late int _adet = widget.adet;
  late final _not = TextEditingController(text: widget.not ?? '');

  @override
  void initState() {
    super.initState();
    final vs = u.varyantlar;
    _varyant = widget.varyantId ?? (vs.isEmpty ? null : (vs.where((v) => v.varsayilan).firstOrNull ?? vs.first).id);
    for (final g in u.gruplar) {
      _secim[g.id] = widget.secili != null
          ? [for (final s in g.secenekler) if (widget.secili!.contains(s.id)) s.id]
          : [for (final s in g.secenekler) if (s.varsayilan) s.id];
    }
    _not.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _not.dispose();
    super.dispose();
  }

  bool _tekli(SecenekGrubu g) => g.tekli || g.enCok == 1;

  void _dokun(SecenekGrubu g, Secenek s) => setState(() {
        final l = _secim[g.id]!;
        if (l.contains(s.id)) {
          if (_tekli(g) && g.zorunlu) return;
          l.remove(s.id);
          return;
        }
        if (_tekli(g)) {
          _secim[g.id] = [s.id];
          return;
        }
        if (g.enCok != null && g.enCok! > 0 && l.length >= g.enCok!) return;
        l.add(s.id);
      });

  /// Grup fiyatı: seçilen ücretli seçenekler pahalıdan ucuza; ilk free_limit ücretsiz.
  int _grupFiyati(SecenekGrubu g) {
    final f = [for (final s in g.secenekler) if (_secim[g.id]!.contains(s.id) && !s.varsayilan) s.fiyat]..sort((a, b) => b.compareTo(a));
    return f.skip(g.ucretsizLimit).fold(0, (t, x) => t + x);
  }

  int get _birim {
    final v = u.varyantlar.where((x) => x.id == _varyant).firstOrNull;
    return (v?.fiyat ?? u.kanalFiyati('pickup')) + u.gruplar.fold(0, (t, g) => t + _grupFiyati(g));
  }

  SecenekGrubu? get _eksik => u.gruplar.where((g) {
        final n = _secim[g.id]!.length;
        return (g.zorunlu && g.secenekler.isNotEmpty && n < math.max(1, g.enAz)) || n < g.enAz;
      }).firstOrNull;

  String _kural(SecenekGrubu g) {
    if (g.zorunlu && _tekli(g)) return 'birini seçin';
    final p = <String>[
      if (!_tekli(g) && (g.enCok ?? 0) > 0) 'en çok ${g.enCok}',
      if (g.ucretsizLimit > 0) '${g.ucretsizLimit} tanesi ücretsiz',
    ];
    return p.isEmpty ? 'isteğe bağlı' : p.join(' · ');
  }

  String get _ozet {
    final v = u.varyantlar.where((x) => x.id == _varyant).firstOrNull;
    final sec = [
      for (final g in u.gruplar)
        for (final s in g.secenekler)
          if (_secim[g.id]!.contains(s.id) && !s.varsayilan) s.ad,
    ];
    final n = _not.text.trim();
    final p = [if (v != null) v.ad, ...sec, if (n.isNotEmpty) '“$n”'];
    return p.isEmpty ? 'Standart hazırlanır' : p.join(' · ');
  }

  void _onayla() {
    if (_eksik != null) return;
    final v = u.varyantlar.where((x) => x.id == _varyant).firstOrNull;
    final n = _not.text.trim();
    Navigator.pop(
      context,
      UrunSecimi(
        varyantId: _varyant,
        secenekler: [for (final g in u.gruplar) ..._secim[g.id]!],
        adet: _adet,
        not: n.isEmpty ? null : n,
        birimFiyat: _birim,
        etiket: v != null && u.varyantlar.length > 1 ? '${u.ad} (${v.ad})' : u.ad,
      ),
    );
  }

  /* ───────── görünüm ───────── */

  @override
  Widget build(BuildContext context) {
    final dar = widget.dar;
    final sol = Container(
      color: Renk.ic,
      padding: EdgeInsets.symmetric(horizontal: dar ? 10 : 14, vertical: dar ? 8 : 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (u.varyantlar.isNotEmpty) ...[
          _baslikSatiri(_BoyIkon(boyut: 18, renk: Renk.marka), 'Boy'),
          _boylar(dar),
          SizedBox(height: dar ? 8 : 14),
        ],
        _baslikSatiri(Icon(Icons.chat_outlined, size: 17, color: Renk.marka), 'Özel istek'),
        _notlar(dar),
        // Buz grubu sol panelde, özel isteğin altında (web solGruplar birebir).
        for (final g in _solGruplar) ...[
          SizedBox(height: dar ? 8 : 14),
          _grupKarti(g, 0, dar, sol: true),
        ],
      ]),
    );
    Widget sagYap(BoxConstraints k) {
      if (_sagGruplar.isEmpty) {
        return Padding(padding: const EdgeInsets.all(14), child: Text('Bu ürünün ek seçeneği yok.', style: TextStyle(fontSize: 13, color: Renk.soluk)));
      }
      final ic = dar ? 10.0 : 16.0;
      final w = k.maxWidth - ic * 2;
      // Web .sc-p v3: sütun ≥300 px (1200 px pencerede 2 sütun).
      final n = dar ? 1 : math.max(1, ((w + 12) / (300 + 12)).floor());
      final kartW = (w - 12 * (n - 1)) / n;
      // SÜTUN (masonry) YERLEŞİMİ (2026-12-04): satırdaki kartlar artık en uzuna
      // uzatılmaz; her grup o an en kısa sütuna eklenir, kart kendi boyunda kalır.
      final ici = kartW - (dar ? 16 : 20) - 2.5;
      final kutuSay = dar ? 2 : math.max(1, ((ici + 8) / (124 + 8)).floor());
      final sutun = List.generate(n, (_) => <SecenekGrubu>[]);
      final boy = List.filled(n, 0.0);
      for (final g in _sagGruplar) {
        var k = 0;
        for (var j = 1; j < n; j++) {
          if (boy[j] < boy[k] - 1) k = j;
        }
        sutun[k].add(g);
        boy[k] += 48 + (g.secenekler.length / kutuSay).ceil() * 60;
      }
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: ic, vertical: dar ? 8 : 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var j = 0; j < n; j++) ...[
            if (j > 0) const SizedBox(width: 12),
            SizedBox(
              width: kartW,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < sutun[j].length; i++)
                  Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : (dar ? 8 : 10)), child: _grupKarti(sutun[j][i], kartW, dar)),
              ]),
            ),
          ],
        ]),
      );
    }

    final sag = dar ? LayoutBuilder(builder: (_, k) => sagYap(k)) : sagYap(BoxConstraints(maxWidth: widget.genislik - 291));

    final govde = dar
        ? SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, Container(height: 1, color: Renk.cizgi), sag]))
        // Gövde içeriğe göre kısalır (az seçenekli üründe pencere küçük), uzunsa kayar.
        : SingleChildScrollView(
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: 290, child: sol),
                Container(width: 1, color: Renk.cizgi),
                Expanded(child: sag),
              ]),
            ),
          );

    return Column(mainAxisSize: dar ? MainAxisSize.max : MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _ust(dar),
      if (dar) Expanded(child: govde) else Flexible(child: govde),
      _alt(dar),
    ]);
  }

  Widget _ust(bool dar) {
    final gs = dar ? 40.0 : 52.0;
    final gorsel = u.gorsel;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: gs,
            height: gs,
            child: gorsel == null
                ? Container(color: Renk.ic, child: Icon(Icons.local_cafe_outlined, size: 26, color: Renk.soluk))
                : UrunGorseli(gorsel, yedek: Container(color: Renk.ic, child: Icon(Icons.local_cafe_outlined, size: 26, color: Renk.soluk)), onbellekGenislik: 160),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(u.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Renk.yazi)),
            const SizedBox(height: 2),
            Text(_ozet, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: Renk.soluk)),
          ]),
        ),
        const SizedBox(width: 8),
        _kutuDugme(Icons.close_rounded, 'Kapat', () => Navigator.pop(context), boyut: 46),
      ]),
    );
  }

  Widget _kutuDugme(IconData ikon, String ipucu, VoidCallback? bas, {double boyut = 50}) => Tooltip(
        message: ipucu,
        child: Material(
          color: Renk.yuzey,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Renk.cizgi)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: bas,
            child: SizedBox(width: boyut, height: boyut, child: Icon(ikon, size: 22, color: Renk.yazi)),
          ),
        ),
      );

  Widget _baslikSatiri(Widget ikon, String ad, [String? kural, bool uyari = false]) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Row(children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(9)),
            child: ikon,
          ),
          const SizedBox(width: 7),
          Expanded(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi))),
          if (kural != null) Text(kural, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: uyari ? Renk.uyari : Renk.soluk)),
        ]),
      );

  Widget _boylar(bool dar) {
    final vs = u.varyantlar;
    return Row(children: [
      for (var i = 0; i < vs.length; i++) ...[
        if (i > 0) const SizedBox(width: 6),
        Expanded(child: _boyKarti(vs[i], i, vs.length, dar)),
      ],
    ]);
  }

  Widget _boyKarti(Varyant v, int i, int n, bool dar) {
    final on = _varyant == v.id;
    final olcek = n <= 1 ? 1.0 : .7 + .3 * i / (n - 1);
    return Material(
      color: on ? Renk.markaAcik : Renk.yuzey,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: on ? Renk.marka : Renk.cizgi, width: 2)),
      child: InkWell(
        key: ValueKey('tz-boy-${v.id}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _varyant = v.id),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: dar ? 50 : 74),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(mainAxisAlignment: MainAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
              if (!dar)
                SizedBox(
                  width: 30,
                  height: 28,
                  child: Align(alignment: Alignment.bottomCenter, child: _BoyIkon(boyut: 28 * olcek, renk: on ? Renk.marka : Renk.soluk)),
                ),
              Text(v.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: dar ? 13.5 : 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
              Text(para(v.fiyat), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.soluk)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _notlar(bool dar) {
    final secili = _not.text.trim();
    Widget cip(String n) {
      final on = secili == n;
      return Material(
        color: on ? Renk.marka : Renk.yuzey,
        shape: StadiumBorder(side: BorderSide(color: on ? Renk.marka : Renk.cizgi)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => setState(() => _not.text = on ? '' : n),
          child: Container(
            constraints: BoxConstraints(minHeight: dar ? 34 : 40),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: Text(n, maxLines: 1, style: TextStyle(fontSize: dar ? 12 : 13, fontWeight: FontWeight.w700, color: on ? Colors.white : Renk.yazi)),
          ),
        ),
      );
    }

    if (dar) {
      return SizedBox(
        height: 34,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: tezgahNotlari.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) => cip(tezgahNotlari[i]),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < tezgahNotlari.length; i += 2)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            Expanded(child: cip(tezgahNotlari[i])),
            const SizedBox(width: 6),
            Expanded(child: i + 1 < tezgahNotlari.length ? cip(tezgahNotlari[i + 1]) : const SizedBox()),
          ]),
        ),
      SizedBox(
        height: 42,
        child: TextField(
          controller: _not,
          maxLength: 160,
          style: TextStyle(fontSize: 14, color: Renk.yazi),
          decoration: InputDecoration(
            counterText: '',
            isDense: true,
            filled: true,
            fillColor: Renk.yuzey,
            hintText: 'Yazın: bardağa ve barista ekranına çıkar',
            hintStyle: TextStyle(fontSize: 14, color: Renk.soluk),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.marka, width: 1.5)),
          ),
        ),
      ),
    ]);
  }

  static bool _solGrupMu(String ad) => RegExp(r'(^|\s)(buz|buzlu|ice)', caseSensitive: false).hasMatch(ad);
  List<SecenekGrubu> get _solGruplar => [for (final g in u.gruplar) if (_solGrupMu(g.ad)) g];
  List<SecenekGrubu> get _sagGruplar => [for (final g in u.gruplar) if (!_solGrupMu(g.ad)) g];

  Widget _grupKarti(SecenekGrubu g, double kartW, bool dar, {bool sol = false}) {
    final eksik = _eksik?.id == g.id;
    if (sol) {
      // Sol panel: çerçevesiz, 2 sütun (Özel istek düzeniyle aynı).
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _baslikSatiri(Icon(_grupIkon(g.ad), size: 17, color: Renk.marka), g.ad, _kural(g), eksik),
        LayoutBuilder(builder: (_, k) {
          final w = (k.maxWidth - 8) / 2;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in g.secenekler) SizedBox(width: w, child: _secenek(g, s, dar)),
          ]);
        }),
      ]);
    }
    final ic = kartW - (dar ? 16 : 20) - 2.5; // iç boşluk + 1px kenarlık
    final n = dar ? 2 : math.max(1, ((ic + 8) / (124 + 8)).floor());
    final w = (ic - 8 * (n - 1)) / n;
    return Container(
      padding: EdgeInsets.fromLTRB(dar ? 8 : 10, dar ? 7 : 9, dar ? 8 : 10, dar ? 8 : 10),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: eksik ? Renk.uyari : Renk.cizgi)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _baslikSatiri(Icon(_grupIkon(g.ad), size: 17, color: Renk.marka), g.ad, _kural(g), eksik),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in g.secenekler) SizedBox(width: w, child: _secenek(g, s, dar)),
        ]),
      ]),
    );
  }

  Widget _secenek(SecenekGrubu g, Secenek s, bool dar) {
    final on = _secim[g.id]!.contains(s.id);
    return Material(
      color: on ? Renk.markaAcik : Renk.yuzey,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13), side: BorderSide(color: on ? Renk.marka : Renk.cizgi, width: 2)),
      child: InkWell(
        key: ValueKey('tz-sec-${s.id}'),
        borderRadius: BorderRadius.circular(13),
        onTap: () => _dokun(g, s),
        child: ConstrainedBox(
          // Web v3: onay kutusu yok, ad ortalı, ek fiyat yeşil "+₺".
          constraints: BoxConstraints(minHeight: dar ? 46 : 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              Text(s.ad, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w700, color: on ? Renk.marka : Renk.yazi)),
              if (s.fiyat > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('+${para(s.fiyat)}',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Renk.basari, fontFeatures: const [FontFeature.tabularFigures()])),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _alt(bool dar) {
    final eksik = _eksik;
    return Container(
      padding: EdgeInsets.fromLTRB(14, 10, 14, dar ? 10 : 12),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        _kutuDugme(Icons.remove_rounded, 'Azalt', () => setState(() => _adet = math.max(1, _adet - 1))),
        SizedBox(width: 40, child: Text('$_adet', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.yazi))),
        _kutuDugme(Icons.add_rounded, 'Artır', () => setState(() => _adet = math.min(99, _adet + 1))),
        const SizedBox(width: 12),
        Expanded(
          child: SizedBox(
            height: 48,
            child: Material(
              color: eksik != null ? Renk.soluk : Renk.marka,
              borderRadius: BorderRadius.circular(15),
              child: InkWell(
                key: const ValueKey('tz-secim-ekle'),
                borderRadius: BorderRadius.circular(15),
                onTap: eksik != null ? null : _onayla,
                child: Center(
                  child: eksik != null
                      ? Text('${eksik.ad} seçin', style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, color: Colors.white))
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.add_rounded, size: 22, color: Colors.white),
                          const SizedBox(width: 8),
                          Text(widget.duzenle ? 'Güncelle' : 'Sepete ekle', style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, color: Colors.white)),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(9)),
                            child: Text(para(_birim * _adet), style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

IconData _grupIkon(String ad) {
  final a = ad.toLowerCase();
  if (a.contains('süt')) return Icons.local_drink_outlined;
  if (a.contains('shot') || a.contains('espresso')) return Icons.coffee_outlined;
  if (a.contains('şurup')) return Icons.liquor_outlined;
  if (a.contains('sos') || a.contains('krema')) return Icons.water_drop_outlined;
  if (a.contains('buz')) return Icons.ac_unit_rounded;
  if (a.contains('şeker')) return Icons.view_in_ar_outlined;
  if (a.contains('ısıt') || a.contains('sıcak')) return Icons.local_fire_department_outlined;
  return Icons.star_outline_rounded;
}

/// Web IK.boy: kapaklı bardak (M6 7h12l-1.4 13a2 2 0 0 1-2 1.8H9.4a2 2 0 0 1-2-1.8Z + M5 4h14v3H5z).
class _BoyIkon extends StatelessWidget {
  const _BoyIkon({required this.boyut, required this.renk});
  final double boyut;
  final Color renk;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(boyut), painter: _BardakCizer(renk));
}

class _BardakCizer extends CustomPainter {
  _BardakCizer(this.renk);
  final Color renk;

  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 24;
    final p = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * k
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final govde = Path()
      ..moveTo(6 * k, 7 * k)
      ..lineTo(18 * k, 7 * k)
      ..lineTo(16.6 * k, 20 * k)
      ..quadraticBezierTo(16.4 * k, 21.8 * k, 14.6 * k, 21.8 * k)
      ..lineTo(9.4 * k, 21.8 * k)
      ..quadraticBezierTo(7.6 * k, 21.8 * k, 7.4 * k, 20 * k)
      ..close();
    c.drawPath(govde, p);
    c.drawRect(Rect.fromLTWH(5 * k, 4 * k, 14 * k, 3 * k), p);
  }

  @override
  bool shouldRepaint(_BardakCizer o) => o.renk != renk;
}
