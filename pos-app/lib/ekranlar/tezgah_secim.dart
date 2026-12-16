// TEZGÂH SEÇİM PENCERESİ — web Panel/Tezgah/Index.vue "secim" (tzp) birebir.
//
// v4.2 (2026-12-16, Cofil "ekstralar karışık / aşağı kaydırma"): başlıkta görsel + ad +
// seçim özeti; gövde tek akış kartlar (Boy, gruplar, Özel istek) çip seçimli,
// kaydırmasız sütun yerleşimi; altta adet − n + ve "Sepete ekle ₺…".
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../app/hareket.dart';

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
      final icerik = _TezgahSecim(urun: urun, varyantId: varyantId, secili: secili, adet: adet, not: not, duzenle: duzenle, dar: dar, genislik: math.min(1240, g.width - 32));
      final kutu = Material(
        color: Renk.yuzey,
        borderRadius: dar ? null : BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(top: dar, bottom: dar, child: icerik),
      );
      if (dar) return kutu;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          // SABİT BOYUT (2026-12-05): pencere en çok seçenekli ürünün boyunda sabit —
          // az seçenekli üründe de aynı büyüklük, iç içe/dengesiz alt kısım yok.
          child: SizedBox(
            width: math.min(1240, g.width - 48),
            height: math.min(820, g.height - 48),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                boxShadow: const [BoxShadow(color: Color(0x8C0F172A), blurRadius: 90, spreadRadius: -30, offset: Offset(0, 40))],
              ),
              child: kutu,
            ),
          ),
        ),
      );
    },
    transitionBuilder: (_, a, _, c) => pencereGecisi(a, c, (a, c) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .98, end: 1.0).animate(a), child: c),
    )),
  );
}

/// "Servis · sıcak / soğuk" (ambalaj grubu) seçim penceresinde "Bardak tipi" görünür (2026-12-16 işletme).
String tezgahGrupAdi(String ad) => ad.startsWith('Servis · ') ? 'Bardak tipi' : ad;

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

  /* ───────── görünüm: v4.2 (web .ak birebir, 2026-12-16) ─────────
     Tek akış: Boy · zorunlu gruplar · isteğe bağlılar · Özel istek. Her biri yumuşak
     gri bir kart, seçenekler çip. Kaydırmasız: rahat 2 sütun → sıkı 2 → sıkı 3 → en
     sıkı 3 denenir, ilk sığan alınır; kartlar sütunlara en uzun sütun en kısa olacak
     biçimde dağıtılır (ilk kart hep ilk sütunda). Dar ekranda tek sütun + kaydırma. */

  List<SecenekGrubu> get _akisGruplari => [...u.gruplar.where((g) => g.zorunlu), ...u.gruplar.where((g) => !g.zorunlu)];

  /// Öğeler: 'boy', grup (SecenekGrubu), 'not'.
  List<Object> get _ogeler => [
        if (u.varyantlar.length > 1) 'boy',
        ..._akisGruplari,
        'not',
      ];

  @override
  Widget build(BuildContext context) {
    final dar = widget.dar;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _ust(dar),
      Expanded(child: LayoutBuilder(builder: (ctx, k) => _akis(ctx, k, dar))),
      _alt(dar),
    ]);
  }

  Widget _akis(BuildContext ctx, BoxConstraints k, bool dar) {
    final ogeler = _ogeler;
    final adaylar = dar ? const [(_Olcu.rahat, 1)] : const [(_Olcu.rahat, 2), (_Olcu.sik, 2), (_Olcu.sik, 3), (_Olcu.enSik, 3)];
    final temel = DefaultTextStyle.of(ctx).style;
    final olcek = MediaQuery.textScalerOf(ctx);
    const ustBos = 4.0, altBos = 12.0, yanBos = 16.0;
    final yuk = k.maxHeight - ustBos - altBos;
    var secilen = adaylar.last.$1;
    var kolonlar = <List<int>>[List.generate(ogeler.length, (i) => i)];
    for (final (o, c) in adaylar) {
      final kolW = (k.maxWidth - yanBos * 2 - o.izgara * (c - 1)) / c;
      final h = [for (final x in ogeler) _kartBoyu(x, o, kolW, temel, olcek) + o.kartArasi];
      final bol = c > 1 ? _akBol(h, c) : [List.generate(ogeler.length, (i) => i)];
      secilen = o;
      kolonlar = bol;
      final enUzun = bol.map((p) => p.fold<double>(0, (t, i) => t + h[i])).reduce(math.max) - o.kartArasi;
      if (enUzun <= yuk + 1) break;
    }
    final o = secilen;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(yanBos, ustBos, yanBos, altBos),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var j = 0; j < kolonlar.length; j++) ...[
          if (j > 0) SizedBox(width: o.izgara),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < kolonlar[j].length; i++) ...[
                if (i > 0) SizedBox(height: o.kartArasi),
                _kart(ogeler[kolonlar[j][i]], o),
              ],
            ]),
          ),
        ],
      ]),
    );
  }

  /// Web akBol: öğeleri c sütuna dağıt, en uzun sütunu en kısa yap. Az öğede tam arama,
  /// çokta büyükten küçüğe açgözlü. Sütun içinde ürün sırası korunur.
  static List<List<int>> _akBol(List<double> h, int c) {
    final n = h.length;
    var enIyi = List.filled(n, 0);
    var enIyiH = double.infinity;
    if (math.pow(c, n - 1) <= 60000) {
      final atama = List.filled(n, 0);
      final top = List.filled(c, 0.0);
      void dene(int i) {
        if (i == n) {
          final m = top.reduce(math.max);
          if (m < enIyiH - .5) {
            enIyiH = m;
            enIyi = [...atama];
          }
          return;
        }
        for (var k = 0; k < c; k++) {
          if (i == 0 && k > 0) break;
          if (top[k] + h[i] >= enIyiH) continue;
          atama[i] = k;
          top[k] += h[i];
          dene(i + 1);
          top[k] -= h[i];
        }
      }

      dene(0);
    } else {
      final top = List.filled(c, 0.0);
      top[0] = h[0];
      final sira = [for (var i = 1; i < n; i++) i]..sort((x, y) => h[y].compareTo(h[x]));
      for (final i in sira) {
        var k = 0;
        for (var j = 1; j < c; j++) {
          if (top[j] < top[k]) k = j;
        }
        enIyi[i] = k;
        top[k] += h[i];
      }
    }
    final kol = List.generate(c, (_) => <int>[]);
    for (var i = 0; i < n; i++) {
      kol[enIyi[i]].add(i);
    }
    return kol.where((p) => p.isNotEmpty).toList();
  }

  double _yaziW(String t, double fs, FontWeight w, TextStyle temel, TextScaler olcek) {
    final tp = TextPainter(text: TextSpan(text: t, style: temel.copyWith(fontSize: fs, fontWeight: w)), textDirection: TextDirection.ltr, textScaler: olcek, maxLines: 1)..layout();
    final g = tp.width;
    tp.dispose();
    return g;
  }

  double _cipW(String ad, int fiyat, bool kutu, _Olcu o, TextStyle temel, TextScaler olcek, {bool hap = false}) {
    var w = o.cipYan * 2 + _yaziW(ad, hap ? o.notYazi : o.yazi, FontWeight.w700, temel, olcek);
    if (kutu) w += 18 + o.cipIc;
    if (fiyat > 0) w += o.cipIc + 14 + _yaziW('+${para(fiyat)}', o.fiyatYazi, FontWeight.w800, temel, olcek);
    return w + 2;
  }

  /// Satırlara sarma benzetimi → toplam yükseklik.
  static double _sarH(List<double> wler, double genislik, double satirH) {
    if (wler.isEmpty) return 0;
    var satir = 1;
    var x = 0.0;
    for (final w in wler) {
      final ww = math.min(w, genislik);
      if (x > 0 && x + _cipAra + ww > genislik) {
        satir++;
        x = ww;
      } else {
        x += (x > 0 ? _cipAra : 0) + ww;
      }
    }
    return satir * satirH + (satir - 1) * _cipAra;
  }

  static const _cipAra = 7.0;

  double _kartBoyu(Object x, _Olcu o, double kolW, TextStyle temel, TextScaler olcek) {
    final ic = kolW - o.kartYan * 2 - 2;
    double govde;
    if (x == 'boy') {
      govde = _sarH([for (final v in u.varyantlar) _cipW(v.ad, v.fiyat, false, o, temel, olcek)], ic, o.cipH);
    } else if (x is SecenekGrubu) {
      final kutu = !_tekli(x);
      govde = _sarH([for (final s in x.secenekler) _cipW(s.ad, s.fiyat, kutu, o, temel, olcek)], ic, o.cipH);
    } else {
      govde = _sarH([for (final n in tezgahNotlari) _cipW(n, 0, false, o, temel, olcek, hap: true)], ic, o.notH) + _cipAra + o.notH;
    }
    return o.kartUst + o.baslikH + o.kartIc + govde + o.kartAlt + 2;
  }

  Widget _kart(Object x, _Olcu o) {
    if (x == 'boy') {
      return _bolum(
        o,
        ikon: _BoyIkon(boyut: o.baslikH * .55, renk: Colors.white),
        ad: 'Boy',
        sag: 'birini seçin',
        dolu: true,
        cipler: [
          for (final v in u.varyantlar)
            _cip(o, ValueKey('tz-boy-${v.id}'), v.ad, v.fiyat, arti: false, on: _varyant == v.id, bas: () => setState(() => _varyant = v.id)),
        ],
      );
    }
    if (x is SecenekGrubu) {
      final sec = _secim[x.id]!;
      final tek = _tekli(x);
      return _bolum(
        o,
        ikon: Icon(_grupIkon(x.ad), size: o.baslikH * .58),
        ad: tezgahGrupAdi(x.ad),
        sag: !tek && sec.isNotEmpty ? '${sec.length}${(x.enCok ?? 0) > 0 ? ' / ${x.enCok}' : ''} seçili' : _kural(x),
        sayac: !tek && sec.isNotEmpty,
        dolu: sec.isNotEmpty,
        eksik: _eksik?.id == x.id,
        cipler: [
          for (final s in x.secenekler)
            _cip(o, ValueKey('tz-sec-${s.id}'), s.ad, s.fiyat, on: sec.contains(s.id), kutu: !tek, bas: () => _dokun(x, s)),
        ],
      );
    }
    final secili = _not.text.trim();
    return _bolum(
      o,
      ikon: Icon(Icons.chat_outlined, size: o.baslikH * .55),
      ad: 'Özel istek',
      sag: 'bardağa yazılır',
      dolu: secili.isNotEmpty,
      cipler: [
        for (final n in tezgahNotlari) _cip(o, ValueKey('tz-not-$n'), n, 0, on: secili == n, hap: true, bas: () => setState(() => _not.text = secili == n ? '' : n)),
      ],
      alt: SizedBox(
        height: o.notH,
        child: TextField(
          controller: _not,
          maxLength: 160,
          style: TextStyle(fontSize: o.notYazi + .5, color: Renk.yazi),
          decoration: InputDecoration(
            counterText: '',
            isDense: true,
            filled: true,
            fillColor: Renk.yuzey,
            hintText: 'Ya da yazın…',
            hintStyle: TextStyle(fontSize: o.notYazi + .5, color: Renk.soluk),
            contentPadding: EdgeInsets.symmetric(horizontal: 15, vertical: (o.notH - 18) / 2),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: Renk.cizgi)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: Renk.cizgi)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: Renk.marka, width: 2)),
          ),
        ),
      ),
    );
  }

  Widget _bolum(_Olcu o, {required Widget ikon, required String ad, required String sag, required List<Widget> cipler, Widget? alt, bool dolu = false, bool eksik = false, bool sayac = false}) {
    final ikonZemin = eksik ? Renk.uyari : (dolu ? Renk.marka : Renk.yuzey);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.fromLTRB(o.kartYan, o.kartUst, o.kartYan, o.kartAlt),
      decoration: BoxDecoration(
        color: eksik ? Color.alphaBlend(Renk.uyari.withValues(alpha: .06), Renk.ic) : Renk.ic,
        borderRadius: BorderRadius.circular(o.kartR),
        border: Border.all(color: eksik ? Renk.uyari.withValues(alpha: .55) : Colors.transparent),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: o.baslikH,
          child: Row(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: o.baslikH,
              height: o.baslikH,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ikonZemin,
                borderRadius: BorderRadius.circular(o.baslikH * .32),
                boxShadow: const [BoxShadow(color: Color(0x140F172A), blurRadius: 2, offset: Offset(0, 1))],
              ),
              child: IconTheme(data: IconThemeData(color: dolu || eksik ? Colors.white : Renk.soluk), child: ikon),
            ),
            const SizedBox(width: 9),
            Expanded(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, height: 1.2, color: Renk.yazi))),
            const SizedBox(width: 8),
            sayac
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(999)),
                    child: Text(sag, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.marka)),
                  )
                : Text(sag, style: TextStyle(fontSize: 11.5, fontWeight: eksik ? FontWeight.w800 : FontWeight.w700, color: eksik ? Renk.uyari : Renk.soluk)),
          ]),
        ),
        SizedBox(height: o.kartIc),
        Wrap(spacing: _cipAra, runSpacing: _cipAra, children: cipler),
        if (alt != null) ...[const SizedBox(height: _cipAra), alt],
      ]),
    );
  }

  Widget _cip(_Olcu o, Key key, String ad, int fiyat, {required bool on, required VoidCallback bas, bool kutu = false, bool hap = false, bool arti = true}) {
    final h = hap ? o.notH : o.cipH;
    final r = hap ? h / 2 : o.cipR;
    final marka2 = Color.lerp(Renk.marka, const Color(0xFF8B5CF6), .22)!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(r),
        onTap: bas,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: h,
          padding: EdgeInsets.symmetric(horizontal: o.cipYan),
          decoration: BoxDecoration(
            color: on ? null : Renk.yuzey,
            gradient: on ? LinearGradient(colors: [Renk.marka, marka2], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
            borderRadius: BorderRadius.circular(r),
            border: on ? null : Border.all(color: const Color(0x0F0F172A)),
            boxShadow: on
                ? [BoxShadow(color: Renk.marka.withValues(alpha: .45), blurRadius: 18, spreadRadius: -8, offset: const Offset(0, 8))]
                : const [BoxShadow(color: Color(0x120F172A), blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (kutu) ...[
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: on ? Colors.white : null,
                  borderRadius: BorderRadius.circular(6),
                  border: on ? null : Border.all(color: const Color(0x8C64748B), width: 1.5),
                ),
                child: on ? Icon(Icons.check_rounded, size: 13, color: Renk.marka) : null,
              ),
              SizedBox(width: o.cipIc),
            ],
            Text(ad, maxLines: 1, style: TextStyle(fontSize: hap ? o.notYazi : o.yazi, fontWeight: FontWeight.w700, color: on ? Colors.white : Renk.yazi)),
            if (fiyat > 0) ...[
              SizedBox(width: o.cipIc),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: on ? Colors.white.withValues(alpha: .2) : Renk.basari.withValues(alpha: .11),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('${arti ? '+' : ''}${para(fiyat)}',
                    style: TextStyle(fontSize: o.fiyatYazi, fontWeight: FontWeight.w800, color: on ? Colors.white : Renk.basari, fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _ust(bool dar) {
    final gs = dar ? 44.0 : 58.0;
    final gorsel = u.gorsel;
    final yedek = Container(color: Renk.ic, child: Icon(Icons.local_cafe_outlined, size: 26, color: Renk.soluk));
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.alphaBlend(Renk.marka.withValues(alpha: .07), Renk.yuzey), Renk.yuzey],
        ),
      ),
      child: Row(children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [BoxShadow(color: Color(0x590F172A), blurRadius: 16, spreadRadius: -8, offset: Offset(0, 6))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(width: gs, height: gs, child: gorsel == null ? yedek : UrunGorseli(gorsel, yedek: yedek, onbellekGenislik: 160)),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(u.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: dar ? 18 : 21, fontWeight: FontWeight.w800, letterSpacing: -.2, color: Renk.yazi)),
            const SizedBox(height: 3),
            Text(_ozet, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.marka)),
          ]),
        ),
        const SizedBox(width: 8),
        _kutuDugme(Icons.close_rounded, 'Kapat', () => Navigator.pop(context), boyut: 46, zemin: Renk.ic, kenarsiz: true, r: 14),
      ]),
    );
  }

  Widget _kutuDugme(IconData ikon, String ipucu, VoidCallback? bas, {double boyut = 50, Color? zemin, bool kenarsiz = false, double r = 12}) => Tooltip(
        message: ipucu,
        child: Material(
          color: zemin ?? Renk.yuzey,
          elevation: kenarsiz && zemin == null ? 1 : 0,
          shadowColor: const Color(0x330F172A),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: kenarsiz ? BorderSide.none : BorderSide(color: Renk.cizgi)),
          child: InkWell(
            borderRadius: BorderRadius.circular(r),
            onTap: bas,
            child: SizedBox(width: boyut, height: boyut, child: Icon(ikon, size: 22, color: Renk.yazi)),
          ),
        ),
      );

  Widget _alt(bool dar) {
    final eksik = _eksik;
    final marka2 = Color.lerp(Renk.marka, const Color(0xFF8B5CF6), .25)!;
    return Container(
      padding: EdgeInsets.fromLTRB(18, 12, 18, dar ? 10 : 14),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        boxShadow: const [BoxShadow(color: Color(0x590F172A), blurRadius: 24, spreadRadius: -18, offset: Offset(0, -10))],
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(16)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _kutuDugme(Icons.remove_rounded, 'Azalt', () => setState(() => _adet = math.max(1, _adet - 1)), boyut: 46, kenarsiz: true),
            SizedBox(width: 44, child: Text('$_adet', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.yazi))),
            _kutuDugme(Icons.add_rounded, 'Artır', () => setState(() => _adet = math.min(99, _adet + 1)), boyut: 46, kenarsiz: true),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 54,
            decoration: BoxDecoration(
              color: eksik != null ? const Color(0xFF94A3B8) : null,
              gradient: eksik != null ? null : LinearGradient(colors: [Renk.marka, marka2], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(16),
              boxShadow: eksik != null ? null : [BoxShadow(color: Renk.marka.withValues(alpha: .5), blurRadius: 24, spreadRadius: -12, offset: const Offset(0, 12))],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('tz-secim-ekle'),
                borderRadius: BorderRadius.circular(16),
                onTap: eksik != null ? null : _onayla,
                child: Center(
                  child: eksik != null
                      ? Text('${tezgahGrupAdi(eksik.ad)} seçin', style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, color: Colors.white))
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          // Dar telefonda (fiyat geniş) taşmasın: gerekirse orantılı küçülür.
                          child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.add_rounded, size: 22, color: Colors.white),
                          const SizedBox(width: 8),
                          Text(widget.duzenle ? 'Güncelle' : 'Sepete ekle', style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, letterSpacing: -.2, color: Colors.white)),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(9)),
                            child: Text(para(_birim * _adet), style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ])),
                        ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Seçenek penceresi ölçü kademeleri (web .ak / .ak.sik / .ak.sik.dar).
class _Olcu {
  const _Olcu({
    required this.cipH,
    required this.cipYan,
    required this.cipIc,
    required this.cipR,
    required this.yazi,
    required this.fiyatYazi,
    required this.notH,
    required this.notYazi,
    required this.kartUst,
    required this.kartAlt,
    required this.kartYan,
    required this.kartIc,
    required this.kartR,
    required this.kartArasi,
    required this.izgara,
    required this.baslikH,
  });
  final double cipH, cipYan, cipIc, cipR, yazi, fiyatYazi, notH, notYazi;
  final double kartUst, kartAlt, kartYan, kartIc, kartR, kartArasi, izgara, baslikH;

  static const rahat = _Olcu(cipH: 44, cipYan: 15, cipIc: 7, cipR: 13, yazi: 14, fiyatYazi: 12, notH: 38, notYazi: 13, kartUst: 12, kartAlt: 14, kartYan: 14, kartIc: 10, kartR: 18, kartArasi: 10, izgara: 12, baslikH: 28);
  static const sik = _Olcu(cipH: 36, cipYan: 11, cipIc: 7, cipR: 11, yazi: 13, fiyatYazi: 11, notH: 34, notYazi: 13, kartUst: 9, kartAlt: 10, kartYan: 11, kartIc: 7, kartR: 18, kartArasi: 8, izgara: 10, baslikH: 28);
  static const enSik = _Olcu(cipH: 32, cipYan: 9, cipIc: 5, cipR: 9, yazi: 12.5, fiyatYazi: 10.5, notH: 34, notYazi: 12.5, kartUst: 7, kartAlt: 8, kartYan: 9, kartIc: 6, kartR: 14, kartArasi: 6, izgara: 10, baslikH: 24);
}

IconData _grupIkon(String ad) {
  if (ad.startsWith('Servis · ')) return Icons.local_cafe_outlined; // Bardak tipi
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
