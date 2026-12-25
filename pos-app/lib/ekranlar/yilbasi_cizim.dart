// YILBAŞI ÇİZİM PARÇALARI (2026-12-24) — PIN ekranı, müşteri ekranı ve üst/alt bölüm ortak.
//
// Onaylı önizlemelerin (pin-yilbasi.html, yilbasi-ekranlar.html, yb-katman.js) SVG
// yollarının birebir Canvas karşılığı. Varlık resmi yok; yalnız Path/Paint.
// Flutter 3.19 (Win7 dalı) uyumu: Matrix4.*ByDouble gibi yeni API yok; degrade matrisi ham dizi.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

abstract final class YilbasiCizim {
  static const kb1 = Color(0xFFFFFFFF), kb2 = Color(0xFFDFE6F7);
  static const isikRenk = [Color(0xFFFF4D5E), Color(0xFFFFD34D), Color(0xFF3DDC84), Color(0xFF4DB8FF), Color(0xFFFF8A3D)];

  // CSS ease-in-out (cubic-bezier(.42,0,.58,1)).
  static double _eio(double x) => Curves.easeInOut.transform(x.clamp(0.0, 1.0));

  /// İki karelik döngü (0%=a, 50%=b, 100%=a), her yarıda ease-in-out; gecikmeden önce animasyonsuz değer.
  static double dongu(double t, double sure, double gecikme, double a, double b, double animsiz) {
    if (t < gecikme) return animsiz;
    final p = ((t - gecikme) % sure) / sure;
    return p < .5 ? ui.lerpDouble(a, b, _eio(p / .5))! : ui.lerpDouble(b, a, _eio((p - .5) / .5))!;
  }

  static Paint dolgu(Color c, [double op = 1]) => Paint()
    ..isAntiAlias = true
    ..color = c.withValues(alpha: c.a * op);

  /// SVG radialGradient (objectBoundingBox cx .35 cy .3 r .8) — kardan adam topları ve kar örtüsü.
  static Paint kbBoya(Rect b) {
    // translate(c) · scale(1, s) · translate(-c) — sütun öncelikli; eski Flutter (Win7 3.19) ile uyumlu.
    final s = b.width == 0 ? 1.0 : b.height / b.width;
    final cy = b.top + b.height * .3;
    final m = Float64List.fromList(<double>[1, 0, 0, 0, 0, s, 0, 0, 0, 0, 1, 0, 0, cy - s * cy, 0, 1]);
    return Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.radial(Offset(b.left + b.width * .35, b.top + b.height * .3), b.width * .8, const [kb1, kb2], null, TileMode.clamp, m);
  }

  /// Kar örtüsünün ince kenar çizgisi + hafif gölge (#c9d3ee, yb-katman ybGolge).
  static void _ortuCiz(Canvas c, Path p, {bool golge = false, double cizgi = 1}) {
    if (golge) {
      c.drawPath(
          p.shift(const Offset(0, 1)),
          Paint()
            ..isAntiAlias = true
            ..color = const Color(0x404B5A8A)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1));
    }
    c.drawPath(p, kbBoya(p.getBounds()));
    c.drawPath(
        p,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = cizgi
          ..color = const Color(0xFFC9D3EE));
  }

  /// Kardan adam: tabanı (0,0), boyu ~200 birim; çağıran translate/scale eder.
  static void kardanAdam(Canvas c, {double aci = 0, bool kenar = false}) {
    if (aci != 0) {
      c.translate(0, 7);
      c.rotate(aci);
      c.translate(0, -7);
    }
    c.drawOval(Rect.fromCenter(center: const Offset(0, -2), width: 112, height: 18), dolgu(Colors.white, .9));
    final kenarBoya = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFFCFD8EE);
    for (final (y, r) in const [(-40.0, 40.0), (-104.0, 29.0), (-151.0, 21.0)]) {
      c.drawCircle(Offset(0, y), r, kbBoya(Rect.fromCircle(center: Offset(0, y), radius: r)));
      if (kenar) c.drawCircle(Offset(0, y), r, kenarBoya);
    }
    c.drawPath(
        Path()
          ..moveTo(-22, -124)
          ..quadraticBezierTo(0, -114, 22, -124)
          ..lineTo(24, -116)
          ..quadraticBezierTo(0, -106, -24, -116)
          ..close(),
        dolgu(const Color(0xFFE8394A)));
    c.drawPath(
        Path()
          ..moveTo(14, -120)
          ..lineTo(24, -94)
          ..lineTo(12, -92)
          ..close(),
        dolgu(const Color(0xFFC22A3A)));
    const koyu = Color(0xFF1D1F2E);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-24, -170, 48, 6), const Radius.circular(2)), dolgu(koyu));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-15, -198, 30, 30), const Radius.circular(3)), dolgu(koyu));
    c.drawRect(const Rect.fromLTWH(-15, -178, 30, 5), dolgu(const Color(0xFFE8394A)));
    c.drawCircle(const Offset(-7, -155), 2.6, dolgu(koyu));
    c.drawCircle(const Offset(7, -155), 2.6, dolgu(koyu));
    c.drawPath(
        Path()
          ..moveTo(0, -150)
          ..lineTo(20, -146)
          ..lineTo(0, -144)
          ..close(),
        dolgu(const Color(0xFFFF8A2B)));
    for (final y in const [-96.0, -108.0, -84.0]) {
      c.drawCircle(Offset(0, y), 2.8, dolgu(koyu));
    }
    final kol = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xFF6B4A2E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    c.drawPath(
        Path()
          ..moveTo(-26, -104)
          ..lineTo(-62, -128)
          ..moveTo(-50, -120)
          ..lineTo(-58, -134)
          ..moveTo(26, -104)
          ..lineTo(62, -126)
          ..moveTo(50, -118)
          ..lineTo(62, -112),
        kol);
  }

  /// Noel Baba kızağı + iki ren geyiği; (0,0) kızağın sol üst hizası; [op] saydamlık.
  static void kizak(Canvas c, double op) {
    const renk = Color(0xFFFFF3D6);
    Paint cizgi(double gen, [double o = 1]) => Paint()
      ..isAntiAlias = true
      ..color = renk.withValues(alpha: o * op)
      ..style = PaintingStyle.stroke
      ..strokeWidth = gen
      ..strokeCap = StrokeCap.round;
    for (final (x, yy) in const [(120.0, 0.0), (182.0, -6.0)]) {
      c.save();
      c.translate(x, yy);
      c.drawPath(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(14, -10, 30, -4)
            ..lineTo(40, -12)
            ..lineTo(44, -6)
            ..lineTo(36, 2)
            ..quadraticBezierTo(30, 10, 18, 10)
            ..lineTo(14, 22)
            ..moveTo(8, 10)
            ..lineTo(2, 22)
            ..moveTo(24, 10)
            ..lineTo(26, 22),
          cizgi(3));
      c.drawPath(
          Path()
            ..moveTo(38, -12)
            ..lineTo(34, -24)
            ..moveTo(40, -12)
            ..lineTo(46, -22),
          cizgi(2));
      c.restore();
    }
    c.drawPath(
        Path()
          ..moveTo(58, 4)
          ..lineTo(120, 0)
          ..moveTo(120, 0)
          ..lineTo(182, -6),
        cizgi(1.2, .8)..strokeCap = StrokeCap.butt);
    c.drawPath(
        Path()
          ..moveTo(0, 14)
          ..lineTo(54, 14)
          ..quadraticBezierTo(64, 14, 62, 4)
          ..lineTo(58, -8)
          ..lineTo(14, -8)
          ..lineTo(8, 6)
          ..close(),
        dolgu(const Color(0xFFE8394A), op));
    c.drawPath(
        Path()
          ..moveTo(-6, 20)
          ..lineTo(58, 20)
          ..quadraticBezierTo(68, 20, 70, 12),
        Paint()
          ..isAntiAlias = true
          ..color = const Color(0xFFFFD34D).withValues(alpha: op)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round);
    c.drawCircle(const Offset(30, -18), 10, dolgu(const Color(0xFFF2C9A6), op));
    c.drawPath(
        Path()
          ..moveTo(20, -22)
          ..quadraticBezierTo(30, -40, 44, -24)
          ..close(),
        dolgu(const Color(0xFFE8394A), op));
    c.drawCircle(const Offset(46, -26), 3.5, dolgu(Colors.white, op));
    c.drawPath(
        Path()
          ..moveTo(21, -14)
          ..quadraticBezierTo(30, 0, 39, -14)
          ..close(),
        dolgu(Colors.white, op));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4, -20, 16, 14), const Radius.circular(3)), dolgu(const Color(0xFF3DDC84), op));
  }

  /// Büyük kartın üst kenarında kar örtüsü (PIN kartı / müşteri ekranı kartı).
  static void kartOrtusu(Canvas c, Rect kart) {
    final k = (kart.width / 640).clamp(.6, 1.3).toDouble();
    final x1 = kart.left, y1 = kart.top, x2 = kart.right;
    final u = y1 - 9 * k;
    final p = Path()
      ..moveTo(x1 + 6 * k, y1 + 14 * k)
      ..quadraticBezierTo(x1 - 2 * k, u, x1 + 22 * k, u)
      ..lineTo(x2 - 22 * k, u)
      ..quadraticBezierTo(x2 + 2 * k, u, x2 - 6 * k, y1 + 14 * k);
    const dr = [(0.97, 13.0), (0.9, 6.0), (0.82, 15.0), (0.7, 7.0), (0.6, 11.0), (0.47, 6.0), (0.36, 14.0), (0.24, 7.0), (0.12, 12.0), (0.04, 8.0)];
    var px = x2 - 6 * k;
    for (final (f, h) in dr) {
      final nx = x1 + (x2 - x1) * f;
      p.quadraticBezierTo((px + nx) / 2, y1 + (4 + h) * k, nx, y1 + 5 * k);
      px = nx;
    }
    p
      ..quadraticBezierTo((px + x1 + 6 * k) / 2, y1 + 12 * k, x1 + 6 * k, y1 + 14 * k)
      ..close();
    _ortuCiz(c, p);
  }

  /// Küçük kutunun (arama kutusu, işletme kartı) üst kenarında ince kar (yb-katman kapakKar).
  static void kapakKar(Canvas c, Rect r) {
    final u = r.top - 5;
    final p = Path()
      ..moveTo(r.left + 3, r.top + 5)
      ..quadraticBezierTo(r.left - 1, u, r.left + 10, u)
      ..lineTo(r.right - 10, u)
      ..quadraticBezierTo(r.right + 1, u, r.right - 3, r.top + 5);
    final n = math.max(3, (r.width / 60).round());
    for (var i = 1; i <= n; i++) {
      final px = r.right - 3 - (r.width - 6) * (i - 1) / n;
      final nx = r.right - 3 - (r.width - 6) * i / n;
      p.quadraticBezierTo((px + nx) / 2, r.top + 2 + (i.isOdd ? 7 : 3), nx, r.top + 2);
    }
    p.close();
    _ortuCiz(c, p, golge: true, cizgi: .8);
  }

  /// Yatay kenarda kar şeridi (yb-katman kenarKar): [asagi] = kenarın altına sarkar
  /// (üst bölümün alt kenarı), değilse yukarıdan oturur (alt şeridin üst kenarı).
  static void kenarKar(Canvas c, double x1, double x2, double y, {required bool asagi, double kalin = 6}) {
    final ust = y - (asagi ? 1 : 3);
    final p = Path()
      ..moveTo(x1, ust)
      ..lineTo(x2, ust)
      ..lineTo(x2, y + 1);
    var i = 0;
    for (var x = x2; x > x1; x -= 34, i++) {
      final nx = math.max(x1, x - 34);
      p.quadraticBezierTo((x + nx) / 2, y + 1 + (i.isOdd ? kalin : kalin * .45), nx, y + 1);
    }
    p.close();
    _ortuCiz(c, p, golge: true, cizgi: .8);
  }

  /// Işık zinciri: [tel] boyunca [n] ampul; [r] parıltı yarıçapı (7 = PIN/müşteri ekranı boyu).
  static void isiklar(Canvas c, Path tel, int n, {required double r, required double t, required bool durgun, double telKalin = 2.2}) {
    c.drawPath(
        tel,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = telKalin
          ..color = const Color(0xFF1F5137));
    final metrik = tel.computeMetrics().toList();
    final toplam = metrik.fold<double>(0, (a, m) => a + m.length);
    final f = r / 7;
    final parla = Paint()
      ..isAntiAlias = true
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3.2 * f);
    final govde = Paint()..isAntiAlias = true;
    for (var i = 0; i < n; i++) {
      var d = toplam * (i + .5) / n;
      Offset? nokta;
      for (final m in metrik) {
        if (d <= m.length) {
          nokta = m.getTangentForOffset(d)?.position;
          break;
        }
        d -= m.length;
      }
      if (nokta == null) continue;
      final renk = isikRenk[i % 5];
      final op = durgun ? 1.0 : dongu(t, 1.6, (i * .37) % 1.6, 1, .25, 1);
      final x = nokta.dx, y = nokta.dy;
      c.drawCircle(Offset(x, y + 8 * f), r, parla..color = renk.withValues(alpha: .85 * op));
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 2.5 * f, y, 5 * f, 4 * f), Radius.circular(f)), govde..color = const Color(0xFF2B3B30).withValues(alpha: op));
      c.drawOval(Rect.fromCenter(center: Offset(x, y + 8 * f), width: 7.2 * f, height: 10 * f), govde..color = renk.withValues(alpha: op));
      c.drawOval(Rect.fromCenter(center: Offset(x - 1.1 * f, y + 6.2 * f), width: 2 * f, height: 3.2 * f), govde..color = Colors.white.withValues(alpha: .7 * op));
    }
  }

  /// [x1]..[x2] arasında [y]'den sarkan, [seg] kavisli tel.
  static Path tel(double x1, double x2, double y, double sark, int seg) {
    final adim = (x2 - x1) / seg;
    final p = Path()..moveTo(x1, y);
    for (var i = 0; i < seg; i++) {
      p.quadraticBezierTo(x1 + adim * i + adim / 2, y + sark, x1 + adim * (i + 1), y);
    }
    return p;
  }

  /// Noel şapkası: [m] daire merkezi, [r] daire yarıçapı (önizleme: translate(cx+r·.12, cy−r·.9) rotate(16) scale(r/68)).
  /// [kenar] (PIN ekranı, 2026-12-25): şapka dairenin sağ üst kenarına, dışarı doğru
  /// oturur; logoyu tepeden tabana dolduran işletme logolarının (ör. Cofil) içeriğini kapatmaz.
  static void sapka(Canvas c, Offset m, double r, {bool kenar = false}) {
    c.save();
    if (kenar) {
      c.translate(m.dx + r * .5, m.dy - r * 1.2);
      c.rotate(26 * math.pi / 180);
      c.scale(r / 68 * .82);
    } else {
      c.translate(m.dx + r * .12, m.dy - r * .9);
      c.rotate(16 * math.pi / 180);
      c.scale(r / 68);
    }
    final p = Path()
      ..moveTo(-46, 8)
      ..cubicTo(-38, -38, 4, -62, 40, -52)
      ..cubicTo(58, -47, 66, -30, 70, -12)
      ..cubicTo(52, -30, 36, -30, 22, -22)
      ..cubicTo(30, -12, 40, 0, 44, 8)
      ..close();
    final b = p.getBounds();
    c.drawPath(
        p,
        Paint()
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(b.topLeft, b.bottomRight, const [Color(0xFFEF3B4A), Color(0xFFA5121F)]));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-54, 2, 104, 18), const Radius.circular(9)), dolgu(Colors.white));
    c.drawCircle(const Offset(70, -10), 11, dolgu(Colors.white));
    c.restore();
  }

  /// Çobanpüskülü (iki yaprak + iki kırmızı meyve); [ayna] yatay çevirir.
  static void cobanpuskulu(Canvas c, Offset m, double s, {bool ayna = false}) {
    c.save();
    c.translate(m.dx, m.dy);
    c.scale(ayna ? -s : s, s);
    c.drawPath(
        Path()
          ..moveTo(0, 0)
          ..cubicTo(-8, -10, -20, -8, -24, 2)
          ..cubicTo(-16, 0, -10, 4, -8, 10)
          ..cubicTo(-4, 4, -2, 2, 0, 0)
          ..close(),
        dolgu(const Color(0xFF1F7A4A)));
    c.drawPath(
        Path()
          ..moveTo(0, 0)
          ..cubicTo(-4, -12, 4, -22, 14, -22)
          ..cubicTo(10, -14, 12, -8, 16, -4)
          ..cubicTo(8, -6, 4, -4, 0, 0)
          ..close(),
        dolgu(const Color(0xFF2A9A5E)));
    c.drawCircle(const Offset(-2, 2), 3.6, dolgu(const Color(0xFFE8394A)));
    c.drawCircle(const Offset(3, -1), 3.2, dolgu(const Color(0xFFC22A3A)));
    c.restore();
  }

  /// Dört köşeli parıltı yıldızı.
  static void yildiz(Canvas c, Offset m, double r, double op) {
    final ic = r * 1.6 / 7;
    final p = Path()
      ..moveTo(m.dx, m.dy - r)
      ..lineTo(m.dx + ic, m.dy - ic)
      ..lineTo(m.dx + r, m.dy)
      ..lineTo(m.dx + ic, m.dy + ic)
      ..lineTo(m.dx, m.dy + r)
      ..lineTo(m.dx - ic, m.dy + ic)
      ..lineTo(m.dx - r, m.dy)
      ..lineTo(m.dx - ic, m.dy - ic)
      ..close();
    c.drawPath(p, Paint()
      ..isAntiAlias = true
      ..color = Color.fromRGBO(255, 246, 207, op));
  }

  /// Zemin kar örtüsü (alt kenar), [o] kalınlık oranı (1 = 19 px tepe).
  static void zemin(Canvas c, double w, double h, [double o = 1]) {
    final p = Path()
      ..moveTo(0, h)
      ..lineTo(0, h - 11 * o);
    var i = 0;
    for (double x = 0; x <= w; x += 46, i++) {
      p.quadraticBezierTo(x + 23, h - (19 - (i % 3) * 2) * o, x + 46, h - 11 * o);
    }
    p
      ..lineTo(w, h)
      ..close();
    c.drawPath(p, dolgu(Colors.white, .92));
  }
}

/// Kar tanesi (önizleme ile aynı dağılım).
class KarTanesi {
  KarTanesi(this.x, this.y, this.r, this.v, this.s, this.a);
  double x, y, r, v, s, a;

  static KarTanesi yeni(math.Random r, double w, double h, {bool kucuk = false}) => kucuk
      ? KarTanesi(r.nextDouble() * w, r.nextDouble() * h, .8 + r.nextDouble() * 1.8, .15 + r.nextDouble() * .4, r.nextDouble() * 6.28, .8)
      : KarTanesi(r.nextDouble() * w, r.nextDouble() * h, 1.2 + r.nextDouble() * 3.2, .35 + r.nextDouble() * 1.1, r.nextDouble() * 6.28, .55 + r.nextDouble() * .45);

  /// [dt] kare cinsinden (60/sn) ilerletir; alttan çıkan tane yukarıdan yeniden doğar.
  static void ilerlet(List<KarTanesi> l, double dt, double w, double h, math.Random r, {bool kucuk = false}) {
    final sal = kucuk ? .2 : .45;
    for (final t in l) {
      t.y += t.v * dt;
      t.s += .012 * dt;
      t.x += math.sin(t.s) * sal * dt;
      if (t.y > h + 3) {
        final y = yeni(r, w, h, kucuk: kucuk);
        t
          ..x = y.x
          ..y = -4
          ..r = y.r
          ..v = y.v
          ..s = y.s
          ..a = y.a;
      }
    }
  }
}
