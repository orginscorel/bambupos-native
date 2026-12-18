import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/hareket.dart';
import '../core/bicim.dart';
import '../core/tema.dart';

/// Grafik noktası: kısa etiket (eksen), uzun etiket (seçilince), değer.
class Nokta {
  const Nokta(this.etiket, this.deger, {String? uzun}) : uzun = uzun ?? etiket;
  final String etiket;
  final String uzun;
  final double deger;
}

/// İlk çizimde 0→1 ilerleyen, "animasyonları azalt"ta doğrudan 1 olan değer.
class _Giris extends StatefulWidget {
  const _Giris({required this.anahtar, required this.builder});
  final Object anahtar;
  final Widget Function(double t) builder;
  static const sure = Duration(milliseconds: 250);
  @override
  State<_Giris> createState() => _GirisState();
}

class _GirisState extends State<_Giris> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: _Giris.sure);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Hareket.kapali(context)) {
      _c.value = 1;
    } else if (_c.value == 0) {
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(_Giris o) {
    super.didUpdateWidget(o);
    if (o.anahtar != widget.anahtar && !Hareket.kapali(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (_, _) => widget.builder(Curves.easeOutCubic.transform(_c.value)));
}

/* ───────────────────────── Sütun grafiği ───────────────────────── */

/// Dikey sütunlar (saatlik satış, haftanın günleri …). Sütuna dokununca
/// üstte etiket + değer görünür. [yaz] değeri metne çevirir.
class SutunGrafik extends StatefulWidget {
  const SutunGrafik({super.key, required this.noktalar, required this.yaz, this.yukseklik = 170, this.vurgu, this.renk, this.ozet});
  final List<Nokta> noktalar;
  final String Function(double) yaz;
  final double yukseklik;

  /// Öne çıkarılan sütun (en yoğun saat gibi).
  final int? vurgu;
  final Color? renk;

  /// Ekran okuyucu için grafik özeti.
  final String? ozet;

  @override
  State<SutunGrafik> createState() => _SutunGrafikState();
}

class _SutunGrafikState extends State<SutunGrafik> {
  int? _secili;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final n = widget.noktalar;
    if (n.isEmpty) return SizedBox(height: widget.yukseklik);
    final enBuyuk = n.map((e) => e.deger).fold<double>(0, math.max);
    final sec = _secili ?? widget.vurgu;
    final secNokta = sec != null && sec < n.length ? n[sec] : null;
    return Semantics(
      label: widget.ozet,
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 22,
            child: secNokta == null
                ? null
                : Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${secNokta.uzun}  ',
                          style: TextStyle(color: r.silik, fontSize: 12.5),
                        ),
                        TextSpan(
                          text: widget.yaz(secNokta.deger),
                          style: TextStyle(color: r.metin, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
          ),
          _Giris(
            anahtar: Object.hashAll(n.map((e) => e.deger)),
            builder: (t) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _dokun(d.localPosition.dx, context),
              onHorizontalDragUpdate: (d) => _dokun(d.localPosition.dx, context),
              child: CustomPaint(
                size: Size(double.infinity, widget.yukseklik),
                painter: _SutunCizer(
                  n: n,
                  enBuyuk: enBuyuk,
                  t: t,
                  secili: sec,
                  renk: widget.renk ?? r.birincil,
                  soluk: r.koyu ? const Color(0xFF3A3870) : const Color(0xFFD9DBF2),
                  eksen: r.silik,
                  cizgi: r.kenar,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _dokun(double x, BuildContext context) {
    final w = (context.size?.width ?? 1);
    final i = (x / w * widget.noktalar.length).floor().clamp(0, widget.noktalar.length - 1);
    if (i != _secili) setState(() => _secili = i);
  }
}

class _SutunCizer extends CustomPainter {
  _SutunCizer({
    required this.n,
    required this.enBuyuk,
    required this.t,
    required this.secili,
    required this.renk,
    required this.soluk,
    required this.eksen,
    required this.cizgi,
  });
  final List<Nokta> n;
  final double enBuyuk;
  final double t;
  final int? secili;
  final Color renk;
  final Color soluk;
  final Color eksen;
  final Color cizgi;

  @override
  void paint(Canvas c, Size s) {
    const altPay = 18.0;
    final h = s.height - altPay;
    final w = s.width / n.length;
    final bosluk = math.min(6.0, w * .28);
    final kalem = Paint()
      ..color = cizgi
      ..strokeWidth = 1;
    for (var k = 1; k <= 3; k++) {
      final y = h - h * k / 3;
      c.drawLine(Offset(0, y), Offset(s.width, y), kalem);
    }
    c.drawLine(Offset(0, h), Offset(s.width, h), kalem);

    // Etiket sıklığı: dar ekranda her N'de bir.
    final adim = math.max(1, (n.length * 30 / s.width).ceil());
    for (var i = 0; i < n.length; i++) {
      final oran = enBuyuk <= 0 ? 0.0 : n[i].deger / enBuyuk;
      // Kademeli yükselme: soldan sağa gecikmeli.
      final gec = (t * 1.4 - i / n.length * .4).clamp(0.0, 1.0);
      final boy = math.max(oran > 0 ? 2.0 : 0.0, h * oran * Curves.easeOutBack.transform(gec).clamp(0.0, 1.08));
      final x = i * w + bosluk / 2;
      final rect = Rect.fromLTWH(x, h - boy, w - bosluk, boy);
      final aktif = secili == null || secili == i;
      final p = Paint();
      if (aktif) {
        p.shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [renk, Color.lerp(renk, Marka.mavi, .55)!],
        ).createShader(rect);
      } else {
        p.color = soluk;
      }
      c.drawRRect(RRect.fromRectAndCorners(rect, topLeft: const Radius.circular(4), topRight: const Radius.circular(4)), p);
      if (i % adim == 0) {
        final tp = TextPainter(
          text: TextSpan(
            text: n[i].etiket,
            style: TextStyle(fontSize: 10, color: eksen, fontFamily: 'Poppins'),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(c, Offset(i * w + w / 2 - tp.width / 2, h + 4));
      }
    }
  }

  @override
  bool shouldRepaint(_SutunCizer o) => o.t != t || o.secili != secili || o.n != n || o.renk != renk;
}

/* ───────────────────────── Çizgi / alan grafiği ───────────────────────── */

class CizgiGrafik extends StatefulWidget {
  const CizgiGrafik({super.key, required this.noktalar, required this.yaz, this.yukseklik = 170, this.ozet});
  final List<Nokta> noktalar;
  final String Function(double) yaz;
  final double yukseklik;
  final String? ozet;
  @override
  State<CizgiGrafik> createState() => _CizgiGrafikState();
}

class _CizgiGrafikState extends State<CizgiGrafik> {
  int? _secili;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final n = widget.noktalar;
    if (n.length < 2) return SizedBox(height: widget.yukseklik);
    final sec = _secili ?? n.length - 1;
    return Semantics(
      label: widget.ozet,
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 22,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${n[sec].uzun}  ',
                    style: TextStyle(color: r.silik, fontSize: 12.5),
                  ),
                  TextSpan(
                    text: widget.yaz(n[sec].deger),
                    style: TextStyle(color: r.metin, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
          _Giris(
            anahtar: Object.hashAll(n.map((e) => e.deger)),
            builder: (t) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _dokun(d.localPosition.dx, context),
              onHorizontalDragUpdate: (d) => _dokun(d.localPosition.dx, context),
              child: CustomPaint(
                size: Size(double.infinity, widget.yukseklik),
                painter: _CizgiCizer(n: n, t: t, secili: sec, renk: r.birincil, eksen: r.silik, cizgi: r.kenar, zemin: r.kart),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _dokun(double x, BuildContext context) {
    final w = context.size?.width ?? 1;
    final i = (x / w * (widget.noktalar.length - 1)).round().clamp(0, widget.noktalar.length - 1);
    if (i != _secili) setState(() => _secili = i);
  }
}

class _CizgiCizer extends CustomPainter {
  _CizgiCizer({
    required this.n,
    required this.t,
    required this.secili,
    required this.renk,
    required this.eksen,
    required this.cizgi,
    required this.zemin,
  });
  final List<Nokta> n;
  final double t;
  final int secili;
  final Color renk;
  final Color eksen;
  final Color cizgi;
  final Color zemin;

  @override
  void paint(Canvas c, Size s) {
    const altPay = 18.0;
    const ustPay = 8.0;
    final h = s.height - altPay;
    final enBuyuk = math.max(1.0, n.map((e) => e.deger).fold<double>(0, math.max));
    final kalem = Paint()
      ..color = cizgi
      ..strokeWidth = 1;
    for (var k = 0; k <= 3; k++) {
      final y = ustPay + (h - ustPay) * k / 3;
      c.drawLine(Offset(0, y), Offset(s.width, y), kalem);
    }
    Offset nokta(int i) => Offset(s.width * i / (n.length - 1), ustPay + (h - ustPay) * (1 - n[i].deger / enBuyuk));
    // Yumuşak eğri (monoton kübik yaklaşımı).
    final yol = Path()..moveTo(nokta(0).dx, nokta(0).dy);
    for (var i = 1; i < n.length; i++) {
      final a = nokta(i - 1), b = nokta(i);
      final dx = (b.dx - a.dx) / 2;
      yol.cubicTo(a.dx + dx, a.dy, b.dx - dx, b.dy, b.dx, b.dy);
    }
    final metrik = yol.computeMetrics().first;
    final kismi = metrik.extractPath(0, metrik.length * t);
    // Alan dolgusu (çizginin ilerlediği yere kadar kırpılı)
    final alan = Path.from(yol)
      ..lineTo(s.width, h)
      ..lineTo(0, h)
      ..close();
    c.save();
    c.clipRect(Rect.fromLTWH(0, 0, s.width * t, s.height));
    c.drawPath(
      alan,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [renk.withValues(alpha: .28), renk.withValues(alpha: 0)],
        ).createShader(Rect.fromLTWH(0, 0, s.width, h)),
    );
    c.restore();
    c.drawPath(
      kismi,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(colors: [renk, Marka.mavi]).createShader(Offset.zero & s),
    );
    if (t >= .98) {
      final p = nokta(secili);
      c.drawLine(
        Offset(p.dx, ustPay),
        Offset(p.dx, h),
        Paint()
          ..color = renk.withValues(alpha: .35)
          ..strokeWidth = 1,
      );
      c.drawCircle(p, 6.5, Paint()..color = zemin);
      c.drawCircle(p, 4.5, Paint()..color = renk);
    }
    final adim = math.max(1, (n.length * 46 / s.width).ceil());
    for (var i = 0; i < n.length; i += adim) {
      final tp = TextPainter(
        text: TextSpan(
          text: n[i].etiket,
          style: TextStyle(fontSize: 10, color: eksen, fontFamily: 'Poppins'),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (s.width * i / (n.length - 1) - tp.width / 2).clamp(0.0, s.width - tp.width);
      tp.paint(c, Offset(x, h + 4));
    }
  }

  @override
  bool shouldRepaint(_CizgiCizer o) => o.t != t || o.secili != secili || o.n != n || o.renk != renk;
}

/* ───────────────────────── Halka (donut) ───────────────────────── */

class Dilim {
  const Dilim(this.etiket, this.deger, {this.alt});
  final String etiket;
  final double deger;
  final String? alt;
}

/// Halka grafik + yanında açıklama listesi. Ortada toplam yazar.
class HalkaGrafik extends StatelessWidget {
  const HalkaGrafik({super.key, required this.dilimler, required this.yaz, this.ortaBaslik = 'Toplam', this.renkler});
  final List<Dilim> dilimler;
  final String Function(double) yaz;
  final String ortaBaslik;

  /// Dilim renkleri (sırayla); yoksa Marka.dizi.
  final List<Color>? renkler;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final d = dilimler.where((e) => e.deger > 0).toList();
    final toplam = d.fold<double>(0, (a, b) => a + b.deger);
    final rk = renkler;
    final renk = [for (var i = 0; i < dilimler.length; i++) if (dilimler[i].deger > 0) (rk != null && i < rk.length ? rk[i] : Marka.dizi[i % Marka.dizi.length])];
    final halka = SizedBox.square(
      dimension: 132,
      child: _Giris(
        anahtar: Object.hashAll(d.map((e) => e.deger)),
        builder: (t) => CustomPaint(
          painter: _HalkaCizer(d.map((e) => e.deger).toList(), t, r.ic, renk),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(ortaBaslik, style: TextStyle(fontSize: 11, color: r.silik)),
                FittedBox(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Text(yaz(toplam), style: gosterim(15, renk: r.metin)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final aciklama = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < d.length; i++)
          Semantics(
            label: '${d[i].etiket}: ${yaz(d[i].deger)}, yüzde ${(d[i].deger * 100 / (toplam == 0 ? 1 : toplam)).round()}',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: renk[i], borderRadius: BorderRadius.circular(2)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      d[i].etiket,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: r.metin),
                    ),
                  ),
                  Text('%${(d[i].deger * 100 / (toplam == 0 ? 1 : toplam)).round()}', style: TextStyle(fontSize: 12, color: r.silik)),
                  const SizedBox(width: 8),
                  Text(
                    yaz(d[i].deger),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: r.metin),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (_, k) {
        if (k.maxWidth < 360) {
          return Column(children: [halka, const SizedBox(height: 14), aciklama]);
        }
        return Row(
          children: [
            halka,
            const SizedBox(width: 18),
            Expanded(child: aciklama),
          ],
        );
      },
    );
  }
}

class _HalkaCizer extends CustomPainter {
  _HalkaCizer(this.degerler, this.t, this.zemin, this.renkler);
  final List<double> degerler;
  final double t;
  final Color zemin;
  final List<Color> renkler;
  @override
  void paint(Canvas c, Size s) {
    final m = s.center(Offset.zero);
    final r = s.width / 2 - 9;
    final kutu = Rect.fromCircle(center: m, radius: r);
    c.drawCircle(
      m,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 16
        ..color = zemin,
    );
    final toplam = degerler.fold<double>(0, (a, b) => a + b);
    if (toplam <= 0) return;
    var bas = -math.pi / 2;
    final tamTur = math.pi * 2 * t;
    for (var i = 0; i < degerler.length; i++) {
      final yay = degerler[i] / toplam * math.pi * 2;
      final ciz = math.min(yay, math.max(0.0, tamTur - (bas + math.pi / 2)));
      if (ciz > 0) {
        c.drawArc(
          kutu,
          bas + .015,
          math.max(0, ciz - .03),
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 16
            ..color = renkler[i],
        );
      }
      bas += yay;
    }
  }

  @override
  bool shouldRepaint(_HalkaCizer o) => o.t != t || o.degerler != degerler;
}

/* ───────────────────────── Yatay çubuklu liste ───────────────────────── */

/// Sıralı liste satırı: ad + değer + altta orantılı çubuk (en çok satanlar).
class CubukSatir extends StatelessWidget {
  const CubukSatir({super.key, required this.sira, required this.ad, required this.deger, required this.oran, this.alt, this.renk});
  final int sira;
  final String ad;
  final String deger;
  final double oran;
  final String? alt;
  final Color? renk;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Semantics(
      label: '$sira. $ad, $deger${alt != null ? ', $alt' : ''}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '$sira',
                    style: TextStyle(color: r.silik, fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ),
                Expanded(
                  child: Text(
                    ad,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: r.metin, fontWeight: FontWeight.w600, fontSize: 13.5),
                  ),
                ),
                if (alt != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text(alt!, style: TextStyle(color: r.silik, fontSize: 12)),
                  ),
                Text(
                  deger,
                  style: TextStyle(color: r.metin, fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 22),
              child: _Giris(
                anahtar: oran,
                builder: (t) => ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: Stack(
                    children: [
                      Container(height: 6, color: r.ic),
                      FractionallySizedBox(
                        widthFactor: (oran * t).clamp(0.0, 1.0),
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(gradient: LinearGradient(colors: [renk ?? Marka.mor, Marka.mavi])),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ───────────────────────── Karşılaştırmalı çizgi ───────────────────────── */

/// İki dizi: [noktalar] (bu dönem, dolu alan + degrade çizgi) ve [kiyas]
/// (önceki dönem, kesikli soluk çizgi). Dokununca ikisini birden yazar.
class KarsilastirmaGrafik extends StatefulWidget {
  const KarsilastirmaGrafik({
    super.key,
    required this.noktalar,
    required this.kiyas,
    required this.yaz,
    this.yukseklik = 180,
    this.ad = 'Bugün',
    this.kiyasAdi = 'Dün',
    this.ozet,
    this.sonIndeks,
  });
  final List<Nokta> noktalar;
  final List<double> kiyas;
  final String Function(double) yaz;
  final double yukseklik;
  final String ad;
  final String kiyasAdi;
  final String? ozet;

  /// Bu dönemin çizgisi bu indekste biter (ör. şu anki saat).
  final int? sonIndeks;
  @override
  State<KarsilastirmaGrafik> createState() => _KarsilastirmaGrafikState();
}

class _KarsilastirmaGrafikState extends State<KarsilastirmaGrafik> {
  int? _secili;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final n = widget.noktalar;
    if (n.length < 2) return SizedBox(height: widget.yukseklik);
    final son = (widget.sonIndeks ?? n.length - 1).clamp(1, n.length - 1);
    final sec = (_secili ?? son).clamp(0, n.length - 1);
    final k = sec < widget.kiyas.length ? widget.kiyas[sec] : null;
    Widget lejant(Color c, String ad, {bool kesik = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 3,
          decoration: BoxDecoration(color: kesik ? c.withValues(alpha: .6) : c, borderRadius: BorderRadius.circular(1)),
        ),
        const SizedBox(width: 5),
        Text(ad, style: TextStyle(fontSize: 11.5, color: r.silik)),
      ],
    );
    return Semantics(
      label: widget.ozet,
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        n[sec].uzun,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: r.silik, fontSize: 12),
                      ),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: sec <= son ? widget.yaz(n[sec].deger) : '—',
                              style: TextStyle(color: r.metin, fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                            if (k != null)
                              TextSpan(
                                text: '   ${widget.kiyasAdi} ${widget.yaz(k)}',
                                style: TextStyle(color: r.silik, fontSize: 12.5),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [lejant(r.birincil, widget.ad), const SizedBox(height: 4), lejant(r.silik, widget.kiyasAdi, kesik: true)],
                ),
              ],
            ),
          ),
          _Giris(
            anahtar: Object.hashAll([...n.map((e) => e.deger), ...widget.kiyas]),
            builder: (t) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _dokun(d.localPosition.dx, context),
              onHorizontalDragUpdate: (d) => _dokun(d.localPosition.dx, context),
              child: CustomPaint(
                size: Size(double.infinity, widget.yukseklik),
                painter: _KiyasCizer(
                  n: n,
                  k: widget.kiyas,
                  son: son,
                  t: t,
                  secili: sec,
                  renk: r.birincil,
                  kiyasRenk: r.silik,
                  cizgi: r.kenar,
                  eksen: r.silik,
                  zemin: r.kart,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _dokun(double x, BuildContext context) {
    final w = context.size?.width ?? 1;
    final i = (x / w * (widget.noktalar.length - 1)).round().clamp(0, widget.noktalar.length - 1);
    if (i != _secili) setState(() => _secili = i);
  }
}

class _KiyasCizer extends CustomPainter {
  _KiyasCizer({
    required this.n,
    required this.k,
    required this.son,
    required this.t,
    required this.secili,
    required this.renk,
    required this.kiyasRenk,
    required this.cizgi,
    required this.eksen,
    required this.zemin,
  });
  final List<Nokta> n;
  final List<double> k;
  final int son;
  final double t;
  final int secili;
  final Color renk;
  final Color kiyasRenk;
  final Color cizgi;
  final Color eksen;
  final Color zemin;

  @override
  void paint(Canvas c, Size s) {
    const altPay = 18.0, ustPay = 6.0;
    final h = s.height - altPay;
    final enBuyuk = math.max(1.0, [...n.take(son + 1).map((e) => e.deger), ...k].fold<double>(0, math.max)) * 1.08;
    final kalem = Paint()
      ..color = cizgi
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = ustPay + (h - ustPay) * i / 3;
      c.drawLine(Offset(0, y), Offset(s.width, y), kalem);
    }
    double x(int i) => s.width * i / (n.length - 1);
    double y(double v) => ustPay + (h - ustPay) * (1 - v / enBuyuk);
    Path yol(List<double> d) {
      final p = Path()..moveTo(x(0), y(d[0]));
      for (var i = 1; i < d.length; i++) {
        final dx = (x(i) - x(i - 1)) / 2;
        p.cubicTo(x(i - 1) + dx, y(d[i - 1]), x(i) - dx, y(d[i]), x(i), y(d[i]));
      }
      return p;
    }

    // Kıyas (kesikli)
    if (k.length >= 2) {
      final kp = yol(k.take(n.length).toList());
      final kk = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = kiyasRenk.withValues(alpha: .6);
      for (final m in kp.computeMetrics()) {
        var d = 0.0;
        while (d < m.length * t) {
          c.drawPath(m.extractPath(d, math.min(d + 5, m.length * t)), kk);
          d += 9;
        }
      }
    }
    // Bu dönem (dolgu + çizgi) — yalnız [son]'a kadar
    final dd = n.take(son + 1).map((e) => e.deger).toList();
    if (dd.length >= 2) {
      final p = yol(dd);
      final alan = Path.from(p)
        ..lineTo(x(dd.length - 1), h)
        ..lineTo(0, h)
        ..close();
      c.save();
      c.clipRect(Rect.fromLTWH(0, 0, s.width * t, s.height));
      c.drawPath(
        alan,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [renk.withValues(alpha: .30), renk.withValues(alpha: 0)],
          ).createShader(Rect.fromLTWH(0, 0, s.width, h)),
      );
      c.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(colors: [renk, Marka.mavi]).createShader(Offset.zero & s),
      );
      c.restore();
      if (t >= .98 && secili <= son) {
        final o = Offset(x(secili), y(dd[secili]));
        c.drawLine(
          Offset(o.dx, ustPay),
          Offset(o.dx, h),
          Paint()
            ..color = renk.withValues(alpha: .3)
            ..strokeWidth = 1,
        );
        c.drawCircle(o, 6.5, Paint()..color = zemin);
        c.drawCircle(o, 4.5, Paint()..color = renk);
      }
    }
    // Etiket sıklığı en geniş etikete göre: kenara yaslanan ilk/son etiket komşusuyla çakışmaz.
    final adim = _etiketAdimi(n, s.width, math.max(1, n.length - 1));
    for (var i = 0; i < n.length; i += adim) {
      final tp = TextPainter(
        text: TextSpan(
          text: n[i].etiket,
          style: TextStyle(fontSize: 10, color: eksen, fontFamily: 'Poppins'),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset((x(i) - tp.width / 2).clamp(0.0, s.width - tp.width), h + 4));
    }
  }

  @override
  bool shouldRepaint(_KiyasCizer o) => o.t != t || o.secili != secili || o.n != n || o.k != k || o.renk != renk;
}

/* ───────────────────────── İlerleme halkası ───────────────────────── */

/// Hedefe ilerleme halkası: ortada yüzde, altında etiket.
class IlerlemeHalkasi extends StatelessWidget {
  const IlerlemeHalkasi({super.key, required this.oran, required this.etiket, this.boyut = 120, this.renk, this.kalinlik = 12, this.ortaYazi});
  final double oran;
  final String etiket;
  final double boyut;
  final Color? renk;
  final double kalinlik;
  final String? ortaYazi;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final y = (oran * 100).round();
    return Semantics(
      label: '$etiket: yüzde $y',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: boyut,
        child: _Giris(
          anahtar: oran,
          builder: (t) => CustomPaint(
            painter: _IlerlemeCizer(oran * t, renk ?? r.birincil, r.ic, kalinlik),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(ortaYazi ?? '%$y', style: gosterim(boyut * .2, renk: r.metin)),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: kalinlik + 6),
                    child: Text(
                      etiket,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: TextStyle(color: r.silik, fontSize: 10.5, height: 1.15),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IlerlemeCizer extends CustomPainter {
  _IlerlemeCizer(this.oran, this.renk, this.zemin, this.kalinlik);
  final double oran;
  final Color renk;
  final Color zemin;
  final double kalinlik;
  @override
  void paint(Canvas c, Size s) {
    final m = s.center(Offset.zero);
    final yr = s.width / 2 - kalinlik / 2;
    final kutu = Rect.fromCircle(center: m, radius: yr);
    c.drawCircle(
      m,
      yr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = kalinlik
        ..color = zemin,
    );
    final o = oran.clamp(0.0, 1.0);
    if (o <= 0) return;
    c.drawArc(
      kutu,
      -math.pi / 2,
      math.pi * 2 * o,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = kalinlik
        ..strokeCap = StrokeCap.butt
        ..shader = SweepGradient(
          startAngle: -math.pi / 2,
          endAngle: math.pi * 1.5,
          colors: [renk, Marka.mavi, Marka.gok, renk],
          stops: const [0, .5, .85, 1],
        ).createShader(kutu),
    );
    // Aşan kısım (oran > 1): ikinci tur ince şerit
    if (oran > 1) {
      c.drawArc(
        kutu.deflate(kalinlik * .3),
        -math.pi / 2,
        math.pi * 2 * (oran - 1).clamp(0.0, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = kalinlik * .35
          ..color = Marka.zumrutAcik,
      );
    }
  }

  @override
  bool shouldRepaint(_IlerlemeCizer o) => o.oran != oran || o.renk != renk || o.zemin != zemin;
}

/* ───────────────────────── Mini çizgi (koyu zemin) ───────────────────────── */

/// Kapak kartındaki küçük çizgi: bu dönem beyaz-gök dolgulu, kıyas kesikli.
class MiniCizgi extends StatelessWidget {
  const MiniCizgi({super.key, required this.degerler, this.kiyas = const [], this.yukseklik = 56, this.son});
  final List<double> degerler;
  final List<double> kiyas;
  final double yukseklik;
  final int? son;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: _Giris(
      anahtar: Object.hashAll([...degerler, ...kiyas]),
      builder: (t) => CustomPaint(size: Size(double.infinity, yukseklik), painter: _MiniCizer(degerler, kiyas, t, son)),
    ),
  );
}

class _MiniCizer extends CustomPainter {
  _MiniCizer(this.d, this.k, this.t, this.son);
  final List<double> d;
  final List<double> k;
  final double t;
  final int? son;
  @override
  void paint(Canvas c, Size s) {
    final adet = math.max(d.length, k.length);
    if (adet < 2) return;
    final sonI = (son ?? d.length - 1).clamp(0, d.length - 1);
    final enBuyuk = math.max(1.0, [...d.take(sonI + 1), ...k].fold<double>(0, math.max)) * 1.1;
    double x(int i) => s.width * i / (adet - 1);
    double y(double v) => s.height - 2 - (s.height - 6) * v / enBuyuk;
    Path yol(List<double> v) {
      final p = Path()..moveTo(x(0), y(v[0]));
      for (var i = 1; i < v.length; i++) {
        final dx = (x(i) - x(i - 1)) / 2;
        p.cubicTo(x(i - 1) + dx, y(v[i - 1]), x(i) - dx, y(v[i]), x(i), y(v[i]));
      }
      return p;
    }

    c.save();
    c.clipRect(Rect.fromLTWH(0, 0, s.width * t, s.height));
    if (k.length >= 2) {
      final kk = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: .38);
      for (final m in yol(k).computeMetrics()) {
        for (var q = 0.0; q < m.length; q += 8) {
          c.drawPath(m.extractPath(q, math.min(q + 4, m.length)), kk);
        }
      }
    }
    final dd = d.take(sonI + 1).toList();
    if (dd.length >= 2) {
      final p = yol(dd);
      final alan = Path.from(p)
        ..lineTo(x(dd.length - 1), s.height)
        ..lineTo(0, s.height)
        ..close();
      c.drawPath(
        alan,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Marka.gok.withValues(alpha: .45), Marka.gok.withValues(alpha: 0)],
          ).createShader(Offset.zero & s),
      );
      c.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..color = Colors.white,
      );
      final o = Offset(x(dd.length - 1), y(dd.last));
      c.drawCircle(o, 5.5, Paint()..color = Marka.gok.withValues(alpha: .35));
      c.drawCircle(o, 3, Paint()..color = Colors.white);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_MiniCizer o) => o.t != t || o.d != d || o.k != k;
}

/* ───────────────────────── Analiz panosu grafikleri ───────────────────────── */

/// Kategorik grafik renkleri (SABİT sıra, döngü yok). Sıra komşu renkler
/// renk körlüğünde de ayrışsın diye seçildi (mor ↔ mavi yan yana gelmez);
/// 8. renk (arduvaz gri) yalnız "Diğer" içindir.
List<Color> grafikDizisi(PaRenk r) => [
      r.koyu ? const Color(0xFF7C6CF5) : Marka.mor,
      const Color(0xFFF59E0B),
      Marka.gok,
      const Color(0xFFEC4899),
      Marka.mavi,
      const Color(0xFF10B981),
      Marka.lavanta,
    ];

const grafikDigerRengi = Color(0xFF64748B);

/// Ad "Diğer" ise gri, değilse sıradaki kategorik renk.
List<Color> kategoriRenkleri(PaRenk r, List<String> adlar) {
  final d = grafikDizisi(r);
  var i = 0;
  return [for (final a in adlar) a == 'Diğer' ? grafikDigerRengi : d[(i++).clamp(0, d.length - 1)]];
}

/// Veri yokken eksensiz, sakin boş grafik alanı.
class BosGrafik extends StatelessWidget {
  const BosGrafik({super.key, this.yukseklik = 150, this.baslik = 'Bu dönemde veri yok', this.mesaj, this.ikon = Icons.insights_rounded});
  final double yukseklik;
  final String baslik;
  final String? mesaj;
  final IconData ikon;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Container(
      height: yukseklik,
      width: double.infinity,
      decoration: BoxDecoration(color: r.ic.withValues(alpha: .55), borderRadius: Marka.yaricap),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(ikon, size: 28, color: r.silik),
        const SizedBox(height: 6),
        Text(baslik, textAlign: TextAlign.center, style: TextStyle(color: r.soluk, fontWeight: FontWeight.w600, fontSize: 13)),
        if (mesaj != null) Text(mesaj!, textAlign: TextAlign.center, style: TextStyle(color: r.silik, fontSize: 12)),
      ]),
    );
  }
}

/// %100 yığılmış yatay çubuk + altında açıklama (ödeme yöntemi, kanal).
/// Renk tek tanıtıcı değildir: her dilim açıklamada adıyla yazar.
class PayCubugu extends StatelessWidget {
  const PayCubugu({super.key, required this.dilimler, required this.yaz});
  final List<Dilim> dilimler;
  final String Function(double) yaz;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final d = dilimler.where((e) => e.deger > 0).toList();
    final toplam = d.fold<double>(0, (a, b) => a + b.deger);
    if (toplam <= 0) return const BosGrafik(yukseklik: 90, ikon: Icons.donut_large_rounded);
    final renk = kategoriRenkleri(r, [for (final x in d) x.etiket]);
    String yuzde(double v) => Bicim.yuzde((v * 1000 / toplam).round() / 10);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ExcludeSemantics(
        child: _Giris(
          anahtar: Object.hashAll(d.map((e) => e.deger)),
          builder: (t) => SizedBox(
            height: 14,
            child: CustomPaint(painter: _PayCizer([for (final x in d) x.deger / toplam], renk, t, r.kart)),
          ),
        ),
      ),
      const SizedBox(height: 12),
      for (var i = 0; i < d.length; i++)
        Semantics(
          label: '${d[i].etiket}: ${yaz(d[i].deger)}, ${yuzde(d[i].deger)}${d[i].alt != null ? ', ${d[i].alt}' : ''}',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: renk[i], borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: d[i].etiket, style: TextStyle(fontSize: 13, color: r.metin)),
                    if (d[i].alt != null) TextSpan(text: '  ${d[i].alt}', style: TextStyle(fontSize: 11.5, color: r.silik)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(width: 48, child: Text(yuzde(d[i].deger), textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: r.silik))),
              const SizedBox(width: 10),
              Text(yaz(d[i].deger), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: r.metin)),
            ]),
          ),
        ),
    ]);
  }
}

class _PayCizer extends CustomPainter {
  _PayCizer(this.oranlar, this.renkler, this.t, this.zemin);
  final List<double> oranlar;
  final List<Color> renkler;
  final double t;
  final Color zemin;
  @override
  void paint(Canvas c, Size s) {
    final w = s.width * t;
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, s.height), const Radius.circular(4)));
    var x = 0.0;
    for (var i = 0; i < oranlar.length; i++) {
      final g = s.width * oranlar[i];
      c.drawRect(Rect.fromLTWH(x, 0, g, s.height), Paint()..color = renkler[i]);
      x += g;
      // Dilimler arasında 2 px yüzey boşluğu
      if (i < oranlar.length - 1) c.drawRect(Rect.fromLTWH(x - 1, 0, 2, s.height), Paint()..color = zemin);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_PayCizer o) => o.t != t || o.oranlar != oranlar || o.zemin != zemin;
}

/// Şelale adımı: [toplam] = sıfırdan yükselen ara toplam; değilse düşüş.
class SelaleAdim {
  const SelaleAdim(this.etiket, this.deger, {this.toplam = false});
  final String etiket;
  final double deger;
  final bool toplam;
}

/// Kâr-zarar şelalesi: Net satış → −Maliyet → Brüt kâr → −Fire → −Gider → Net kâr.
/// Toplam sütunları birincil renk, düşüşler soluk kırmızı, son sütun
/// kârda yeşil / zararda kırmızı. Değerler sütunun üstünde METİN renginde.
class SelaleGrafik extends StatelessWidget {
  const SelaleGrafik({super.key, required this.adimlar, required this.yaz, this.yukseklik = 190, this.ozet});
  final List<SelaleAdim> adimlar;
  final String Function(double) yaz;
  final double yukseklik;
  final String? ozet;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Semantics(
      label: ozet ?? adimlar.map((a) => '${a.etiket} ${yaz(a.deger)}').join(', '),
      container: true,
      excludeSemantics: true,
      child: _Giris(
        anahtar: Object.hashAll(adimlar.map((e) => e.deger)),
        builder: (t) => CustomPaint(
          size: Size(double.infinity, yukseklik),
          painter: _SelaleCizer(
            adimlar,
            yaz,
            t,
            toplamRenk: r.birincil,
            dusus: r.eksi.withValues(alpha: r.koyu ? .55 : .42),
            arti: r.koyu ? Marka.zumrutAcik : Marka.zumrut,
            eksi: r.eksi,
            metin: r.metin,
            eksen: r.silik,
            cizgi: r.kenar,
          ),
        ),
      ),
    );
  }
}

class _SelaleCizer extends CustomPainter {
  _SelaleCizer(this.a, this.yaz, this.t,
      {required this.toplamRenk, required this.dusus, required this.arti, required this.eksi, required this.metin, required this.eksen, required this.cizgi});
  final List<SelaleAdim> a;
  final String Function(double) yaz;
  final double t;
  final Color toplamRenk, dusus, arti, eksi, metin, eksen, cizgi;

  @override
  void paint(Canvas c, Size s) {
    if (a.isEmpty) return;
    const ust = 20.0, alt = 20.0;
    // Her adımın [alt, üst] aralığı
    final araliklar = <(double, double)>[];
    final sonrasi = <double>[];
    var seviye = 0.0;
    for (final x in a) {
      if (x.toplam) {
        seviye = x.deger;
        araliklar.add((math.min(0, x.deger), math.max(0, x.deger)));
      } else {
        final yeni = seviye - x.deger;
        araliklar.add((math.min(seviye, yeni), math.max(seviye, yeni)));
        seviye = yeni;
      }
      sonrasi.add(seviye);
    }
    final enAz = araliklar.map((e) => e.$1).fold<double>(0, math.min);
    final enCok = math.max(1.0, araliklar.map((e) => e.$2).fold<double>(0, math.max));
    final h = s.height - ust - alt;
    double y(double v) => ust + h * (enCok - v) / (enCok - enAz);
    final w = s.width / a.length;
    final cubuk = math.min(40.0, w * .62);
    // Sıfır çizgisi
    c.drawLine(Offset(0, y(0)), Offset(s.width, y(0)), Paint()
      ..color = cizgi
      ..strokeWidth = 1);
    for (var i = 0; i < a.length; i++) {
      final (lo, hi) = araliklar[i];
      final son = i == a.length - 1;
      final renk = son ? (a[i].deger >= 0 ? arti : eksi) : (a[i].toplam ? toplamRenk : dusus);
      final gec = (t * 1.5 - i / a.length * .5).clamp(0.0, 1.0);
      final cx = w * i + w / 2;
      final yHi = y(hi), yLo = y(lo);
      final boy = math.max(1.5, (yLo - yHi) * Curves.easeOutCubic.transform(gec));
      final rect = a[i].toplam && a[i].deger >= 0
          ? Rect.fromLTWH(cx - cubuk / 2, yLo - boy, cubuk, boy)
          : Rect.fromLTWH(cx - cubuk / 2, yHi, cubuk, boy);
      c.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), Paint()..color = renk);
      // Adımlar arası ince bağlantı
      if (i < a.length - 1) {
        final yy = y(sonrasi[i]);
        final k = Paint()
          ..color = eksen.withValues(alpha: .45)
          ..strokeWidth = 1;
        for (var q = cx + cubuk / 2; q < cx + w - cubuk / 2; q += 5) {
          c.drawLine(Offset(q, yy), Offset(math.min(q + 2.5, cx + w - cubuk / 2), yy), k);
        }
      }
      if (gec >= .99) {
        final yazi = a[i].toplam || son ? yaz(a[i].deger) : '−${yaz(a[i].deger)}';
        final tp = TextPainter(
          text: TextSpan(text: yazi, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: metin, fontFamily: 'Poppins')),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: w + 6);
        final ty = (a[i].toplam && a[i].deger < 0) ? rect.bottom + 2 : rect.top - tp.height - 2;
        tp.paint(c, Offset((cx - tp.width / 2).clamp(0.0, s.width - tp.width), ty.clamp(0.0, s.height - alt - tp.height)));
      }
      final et = TextPainter(
        text: TextSpan(text: a[i].etiket, style: TextStyle(fontSize: 10, color: eksen, fontFamily: 'Poppins')),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: w - 2);
      et.paint(c, Offset(cx - et.width / 2, s.height - alt + 5));
    }
  }

  @override
  bool shouldRepaint(_SelaleCizer o) => o.t != t || o.a != a || o.metin != metin;
}

/// Sıfırdan yukarı (kâr, yeşil) / aşağı (zarar, kırmızı) sütunlar — günlük net.
/// Dokununca/kaydırınca üstte tarih + değer yazar.
class ArtiEksiGrafik extends StatefulWidget {
  const ArtiEksiGrafik({super.key, required this.noktalar, required this.yaz, this.yukseklik = 150, this.ozet});
  final List<Nokta> noktalar;
  final String Function(double) yaz;
  final double yukseklik;
  final String? ozet;
  @override
  State<ArtiEksiGrafik> createState() => _ArtiEksiGrafikState();
}

class _ArtiEksiGrafikState extends State<ArtiEksiGrafik> {
  int? _secili;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final n = widget.noktalar;
    if (n.isEmpty) return SizedBox(height: widget.yukseklik);
    final sec = _secili;
    final sn = sec != null && sec < n.length ? n[sec] : null;
    return Semantics(
      label: widget.ozet,
      container: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 22,
          child: Text.rich(
            sn == null
                ? TextSpan(text: 'Bir güne dokunun', style: TextStyle(color: r.silik, fontSize: 12))
                : TextSpan(children: [
                    TextSpan(text: '${sn.uzun}  ', style: TextStyle(color: r.silik, fontSize: 12.5)),
                    TextSpan(text: widget.yaz(sn.deger), style: TextStyle(color: r.metin, fontWeight: FontWeight.w700, fontSize: 13)),
                    TextSpan(text: sn.deger >= 0 ? '  kâr' : '  zarar', style: TextStyle(color: sn.deger >= 0 ? r.arti : r.eksi, fontWeight: FontWeight.w600, fontSize: 12)),
                  ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        _Giris(
          anahtar: Object.hashAll(n.map((e) => e.deger)),
          builder: (t) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _dokun(d.localPosition.dx, context),
            onHorizontalDragUpdate: (d) => _dokun(d.localPosition.dx, context),
            child: CustomPaint(
              size: Size(double.infinity, widget.yukseklik),
              painter: _ArtiEksiCizer(n, t, sec, r.koyu ? Marka.zumrutAcik : Marka.zumrut, r.eksi, r.kenar, r.silik),
            ),
          ),
        ),
      ]),
    );
  }

  void _dokun(double x, BuildContext context) {
    final w = context.size?.width ?? 1;
    final i = (x / w * widget.noktalar.length).floor().clamp(0, widget.noktalar.length - 1);
    if (i != _secili) setState(() => _secili = i);
  }
}

class _ArtiEksiCizer extends CustomPainter {
  _ArtiEksiCizer(this.n, this.t, this.secili, this.arti, this.eksi, this.cizgi, this.eksen);
  final List<Nokta> n;
  final double t;
  final int? secili;
  final Color arti, eksi, cizgi, eksen;
  @override
  void paint(Canvas c, Size s) {
    const alt = 18.0;
    final h = s.height - alt;
    final enCok = n.map((e) => e.deger).fold<double>(0, math.max);
    final enAz = n.map((e) => e.deger).fold<double>(0, math.min);
    final aralik = math.max(1.0, enCok - enAz);
    double y(double v) => 4 + (h - 8) * (enCok - v) / aralik;
    final sifir = y(0);
    final w = s.width / n.length;
    final bosluk = math.min(4.0, w * .3);
    c.drawLine(Offset(0, sifir), Offset(s.width, sifir), Paint()
      ..color = cizgi
      ..strokeWidth = 1);
    for (var i = 0; i < n.length; i++) {
      final v = n[i].deger * t;
      if (v == 0) continue;
      final yy = y(v);
      final rect = Rect.fromLTRB(i * w + bosluk / 2, math.min(yy, sifir), (i + 1) * w - bosluk / 2, math.max(yy, sifir));
      final aktif = secili == null || secili == i;
      final renk = (v >= 0 ? arti : eksi).withValues(alpha: aktif ? 1 : .35);
      const rr = Radius.circular(3);
      c.drawRRect(
        v >= 0 ? RRect.fromRectAndCorners(rect, topLeft: rr, topRight: rr) : RRect.fromRectAndCorners(rect, bottomLeft: rr, bottomRight: rr),
        Paint()..color = renk,
      );
    }
    final adim = _etiketAdimi(n, s.width, n.length);
    for (var i = 0; i < n.length; i += adim) {
      final tp = TextPainter(
        text: TextSpan(text: n[i].etiket, style: TextStyle(fontSize: 10, color: eksen, fontFamily: 'Poppins')),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset((i * w + w / 2 - tp.width / 2).clamp(0.0, s.width - tp.width), h + 4));
    }
  }

  @override
  bool shouldRepaint(_ArtiEksiCizer o) => o.t != t || o.secili != secili || o.n != n || o.arti != arti;
}

/// Eksen etiketi adımı: en geniş etiketin 1,5 katı + 6 px aralık.
int _etiketAdimi(List<Nokta> n, double genislik, int aralikSayisi) {
  var enGenis = 0.0;
  for (final x in n) {
    final tp = TextPainter(
      text: TextSpan(text: x.etiket, style: const TextStyle(fontSize: 10, fontFamily: 'Poppins')),
      textDirection: TextDirection.ltr,
    )..layout();
    enGenis = math.max(enGenis, tp.width);
  }
  if (genislik <= 0) return 1;
  return math.max(1, ((enGenis * 1.5 + 6) * aralikSayisi / genislik).ceil());
}
