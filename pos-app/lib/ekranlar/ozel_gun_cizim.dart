// ÖZEL GÜN ÇİZİM MOTORU v3 (2026-12-25) — yılbaşı dışındaki görünümler.
//
// Onaylı tasarım: ozel-gunler.html + motor.js (SVG/tuval). Buradaki her şekil motor.js'deki
// SVG yolunun birebir Canvas karşılığıdır (yol dizgeleri aynen [SvgYol] ile çözülür);
// varlık resmi yok. Animasyonlar CSS anahtar karelerinin aynısı (ease-in-out, aynı süre ve
// gecikmeler) — [OzAn] üzerinden; durgunken hepsi animasyonsuz (CSS taban) pozdadır.
//
// Roller (sunucu `ogeler`): zincir (üst süs zinciri), tane (düşen/yükselen tanecik), rozet (logo
// kenarı), kose (köşe figürü), gezen (gökyüzünden geçen öge). Görünüm → çizim: [OzelGunTakimi.tablo].
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/pin_temasi.dart';
import 'yilbasi_cizim.dart';

/* ═══════════════════════ GÖRÜNÜM TABLOSU (motor.js T) ═══════════════════════ */

@immutable
class OzelGunTakimi {
  const OzelGunTakimi(this.zincir, this.tane, this.rozet, this.kose, this.gezen, this.marka);
  final String zincir, tane, rozet, kose, gezen;

  /// Ton gelmezse alt şerit yazısının rengi (temanın kendi `marka` rengi).
  final Color marka;

  static const tablo = <String, OzelGunTakimi>{
    'ramazan': OzelGunTakimi('fener', 'yildiz', 'hilal', 'cami', 'kayan', Color(0xFF1E3A8A)),
    'ramazan_bayrami': OzelGunTakimi('fener', 'seker', 'hilal', 'cami', 'kayan', Color(0xFF0F7A55)),
    'kurban': OzelGunTakimi('fener', 'yildiz', 'hilal', 'cami', 'kayan', Color(0xFF0D7360)),
    'nisan23': OzelGunTakimi('flama', 'konfeti', 'bayrakcik', 'balon', 'ucurtma', Color(0xFFD10A16)),
    'milli': OzelGunTakimi('bayrak', 'konfeti2', 'bayrakcik', 'direk', 'jet', Color(0xFFD10A16)),
    'kasim10': OzelGunTakimi('yok', 'yok', 'kurdele', 'yok', 'yok', Color(0xFF2F3440)),
    'sevgililer': OzelGunTakimi('kalp', 'kalp', 'kalp', 'kalpbalon', 'yok', Color(0xFFD2306A)),
    'kadinlar8': OzelGunTakimi('cicek', 'yaprak', 'mimoza', 'buket', 'yok', Color(0xFF7A3FCB)),
    'kahve1': OzelGunTakimi('cekirdek', 'cekirdek', 'fincan', 'fincan', 'yok', Color(0xFF8A5230)),
    'ogretmen24': OzelGunTakimi('kalem', 'yildiz2', 'kalem', 'tahta', 'ucak', Color(0xFF2A7047)),
  };

  /// Temanın görünümü + kapalı roller ('yok'); yılbaşı / bilinmeyen → null.
  static OzelGunTakimi? icin(PinTemasi t) {
    final b = tablo[t.gorunum];
    if (b == null || !t.etkin) return null;
    String r(String rol, String v) => t.oge(rol) ? v : 'yok';
    return OzelGunTakimi(r('zincir', b.zincir), r('tane', b.tane), r('rozet', b.rozet), r('kose', b.kose), r('gezen', b.gezen), t.ton?.marka ?? b.marka);
  }

  bool get yildizli => tane == 'yildiz' || tane == 'yildiz2';
}

/* ═══════════════════════ ANİMASYON ZAMANI ═══════════════════════ */

class OzAn {
  const OzAn(this.t, this.durgun);
  static const sabit = OzAn(0, true);

  /// Saniye.
  final double t;
  final bool durgun;

  /// CSS 0%=a · 50%=b · 100%=a döngüsü (ease-in-out); durgun / gecikme öncesi [animsiz].
  double dongu(double sure, double gecikme, double a, double b, double animsiz) => durgun ? animsiz : YilbasiCizim.dongu(t, sure, gecikme, a, b, animsiz);
}

/* ═══════════════════════ SVG YOL ÇÖZÜCÜ ═══════════════════════ */

/// motor.js yol dizgelerini (M L H V Q T C S A Z, göreli/mutlak) Path'e çevirir; önbellekli.
abstract final class SvgYol {
  static final _onbellek = <String, Path>{};
  static final _jeton = RegExp(r'[MmLlHhVvQqTtCcSsAaZz]|[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?');
  static final _harf = RegExp(r'^[A-Za-z]$');

  static Path al(String d) => _onbellek.putIfAbsent(d, () => _coz(d));

  static Path _coz(String d) {
    final tk = [for (final m in _jeton.allMatches(d)) m.group(0)!];
    final p = Path();
    var i = 0;
    var cmd = 'M';
    double cx = 0, cy = 0, bx = 0, by = 0, kx = 0, ky = 0;
    var son = '';
    double n() => double.parse(tk[i++]);
    while (i < tk.length) {
      if (_harf.hasMatch(tk[i])) cmd = tk[i++];
      final rel = cmd == cmd.toLowerCase();
      final ox = rel ? cx : 0.0, oy = rel ? cy : 0.0;
      final u = cmd.toUpperCase();
      switch (u) {
        case 'M':
          cx = ox + n();
          cy = oy + n();
          p.moveTo(cx, cy);
          bx = cx;
          by = cy;
          cmd = rel ? 'l' : 'L';
        case 'L':
          cx = ox + n();
          cy = oy + n();
          p.lineTo(cx, cy);
        case 'H':
          cx = ox + n();
          p.lineTo(cx, cy);
        case 'V':
          cy = oy + n();
          p.lineTo(cx, cy);
        case 'Q':
          kx = ox + n();
          ky = oy + n();
          cx = ox + n();
          cy = oy + n();
          p.quadraticBezierTo(kx, ky, cx, cy);
        case 'T':
          if (son == 'Q' || son == 'T') {
            kx = 2 * cx - kx;
            ky = 2 * cy - ky;
          } else {
            kx = cx;
            ky = cy;
          }
          cx = ox + n();
          cy = oy + n();
          p.quadraticBezierTo(kx, ky, cx, cy);
        case 'C':
          final x1 = ox + n(), y1 = oy + n();
          kx = ox + n();
          ky = oy + n();
          cx = ox + n();
          cy = oy + n();
          p.cubicTo(x1, y1, kx, ky, cx, cy);
        case 'S':
          final x1 = (son == 'C' || son == 'S') ? 2 * cx - kx : cx;
          final y1 = (son == 'C' || son == 'S') ? 2 * cy - ky : cy;
          kx = ox + n();
          ky = oy + n();
          cx = ox + n();
          cy = oy + n();
          p.cubicTo(x1, y1, kx, ky, cx, cy);
        case 'A':
          final rx = n(), ry = n(), rot = n(), buyuk = n() != 0, yon = n() != 0;
          cx = ox + n();
          cy = oy + n();
          p.arcToPoint(Offset(cx, cy), radius: Radius.elliptical(rx, ry), rotation: rot, largeArc: buyuk, clockwise: yon);
        case 'Z':
          p.close();
          cx = bx;
          cy = by;
        default:
          i++; // bilinmeyen jeton: atla
      }
      son = u;
    }
    return p;
  }
}

/* ═══════════════════════ ŞEKİLLER (motor.js yerel koordinat) ═══════════════════════ */

abstract final class OzelGunCizim {
  static Paint _d(Color c, [double op = 1]) => YilbasiCizim.dolgu(c, op);
  static Paint _k(Color c, double w, {double op = 1, StrokeCap cap = StrokeCap.butt}) => Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = cap
    ..color = c.withValues(alpha: c.a * op);
  static Path _y(String d) => SvgYol.al(d);
  static const _rad = math.pi / 180;

  static const renkler = [Color(0xFFE30A17), Color(0xFFFFD23F), Color(0xFF1FB5FF), Color(0xFF2ECC71), Color(0xFFFF7A00), Color(0xFFA855F7)];
  static const kirmizi = Color(0xFFE30A17);

  // CSS ease-in-out.
  static double _eio(double x) => Curves.easeInOut.transform(x.clamp(0.0, 1.0));

  /// Hilal + yıldız (renk varsayılan altın). [parla] → ozParla (drop-shadow 2↔9 px).
  static void hilal(Canvas c, double x, double y, double s, {Color renk = const Color(0xFFF5C96B), OzAn? parla}) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    final a = _y('M8 -20 A22 22 0 1 0 8 20 A17 17 0 1 1 8 -20 Z');
    final b = _y('M22 -6 l2.6 5.4 5.9 .9 -4.3 4.1 1 5.9 -5.2 -2.8 -5.2 2.8 1 -5.9 -4.3 -4.1 5.9 -.9 z');
    if (parla != null) {
      final r = parla.dongu(3, 0, 2, 9, 0);
      final op = parla.dongu(3, 0, .5, 1, 0);
      if (r > 0) {
        final g = Paint()
          ..isAntiAlias = true
          ..color = const Color(0xFFF5C96B).withValues(alpha: op)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r / 2 / s);
        c.drawPath(a, g);
        c.drawPath(b, g);
      }
    }
    c.drawPath(a, _d(renk));
    c.drawPath(b, _d(renk));
    c.restore();
  }

  /// Türk bayrağı: sol üst (x, y), genişlik [w]; [dalga] → dalgalı kenar.
  static void bayrak(Canvas c, double x, double y, double w, {bool dalga = false}) {
    final h = w * 2 / 3;
    c.save();
    c.translate(x, y);
    final Path p;
    if (dalga) {
      p = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(w * .25, -h * .08, w * .5, 0)
        ..quadraticBezierTo(w * .75, h * .08, w, 0)
        ..lineTo(w, h)
        ..quadraticBezierTo(w * .75, h + h * .08, w * .5, h)
        ..quadraticBezierTo(w * .25, h - h * .08, 0, h)
        ..close();
    } else {
      p = Path()..addRect(Rect.fromLTWH(0, 0, w, h));
    }
    c.drawPath(p, _d(kirmizi));
    final cx = w * .38, cy = h / 2, rr = h * .25;
    c.drawCircle(Offset(cx, cy), rr, _d(Colors.white));
    c.drawCircle(Offset(cx + rr * .25, cy), rr * .8, _d(kirmizi));
    final ys = rr * .5, sx = cx + rr * 1.05;
    final yi = Path();
    for (var i = 0; i < 10; i++) {
      final a = i * math.pi / 5, r = i.isOdd ? ys * .4 : ys;
      final o = Offset(sx + math.cos(a - math.pi / 2) * r, cy + math.sin(a - math.pi / 2) * r);
      i == 0 ? yi.moveTo(o.dx, o.dy) : yi.lineTo(o.dx, o.dy);
    }
    yi.close();
    c.translate(sx, cy);
    c.rotate(-18 * _rad);
    c.translate(-sx, -cy);
    c.drawPath(yi, _d(Colors.white));
    c.restore();
  }

  /// ozDalga: skewY 0↔3°, scaleX 1↔.96 (2,6 sn), dayanak (0, h/2).
  static void _dalga(Canvas c, OzAn an, double oy) {
    if (an.durgun) return;
    final sk = an.dongu(2.6, 0, 0, 3, 0) * _rad, sc = an.dongu(2.6, 0, 1, .96, 1);
    c.translate(0, oy);
    c.skew(0, math.tan(sk));
    c.scale(sc, 1);
    c.translate(0, -oy);
  }

  static const _kalpYol = 'M0 6 C-14 -4 -10 -16 0 -9 C10 -16 14 -4 0 6 Z';
  static void kalp(Canvas c, double x, double y, double s, Color renk, {OzAn? atis}) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    if (atis != null && !atis.durgun) {
      // ozAtis: 0/30/100 % → 1, 15 % → 1,14, 45 % → 1,1 (1,8 sn), kutu merkezi (0, −4,5).
      final p = (atis.t % 1.8) / 1.8;
      final double k;
      if (p < .15) {
        k = 1 + .14 * _eio(p / .15);
      } else if (p < .30) {
        k = 1.14 - .14 * _eio((p - .15) / .15);
      } else if (p < .45) {
        k = 1 + .1 * _eio((p - .30) / .15);
      } else {
        k = 1.1 - .1 * _eio((p - .45) / .55);
      }
      c.translate(0, -4.5);
      c.scale(k);
      c.translate(0, 4.5);
    }
    c.drawPath(_y(_kalpYol), _d(renk));
    c.restore();
  }

  static void cekirdek(Canvas c, double x, double y, double s, double rot) {
    c.save();
    c.translate(x, y);
    c.rotate(rot * _rad);
    c.scale(s);
    c.drawOval(Rect.fromCenter(center: Offset.zero, width: 14, height: 20), _d(const Color(0xFF5B3417)));
    c.drawPath(_y('M0 -9 Q-3 0 0 9'), _k(const Color(0xFF2B170A), 1.6, cap: StrokeCap.round));
    c.restore();
  }

  static void cicek(Canvas c, double x, double y, double s, Color renk, [Color ic = const Color(0xFFFFE066)]) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    final p = _d(renk);
    for (var i = 0; i < 5; i++) {
      c.save();
      c.rotate(i * 72 * _rad);
      c.drawOval(Rect.fromCenter(center: const Offset(0, -7), width: 9.2, height: 14), p);
      c.restore();
    }
    c.drawCircle(Offset.zero, 3.6, _d(ic));
    c.restore();
  }

  static void mimoza(Canvas c, double x, double y, double s) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    c.drawPath(_y('M0 0 C10 -14 24 -22 40 -26'), _k(const Color(0xFF5B8C3A), 2.4, cap: StrokeCap.round));
    const b = [(10.0, -11.0, 6.0), (18.0, -17.0, 5.0), (26.0, -21.0, 6.0), (34.0, -24.0, 5.0), (40.0, -27.0, 5.0), (14.0, -5.0, 4.0), (24.0, -12.0, 5.0), (31.0, -16.0, 4.0)];
    final sari = _d(const Color(0xFFFFD93B)), acik = _d(const Color(0xFFFFF3A6));
    for (final (bx, by, r) in b) {
      c.drawCircle(Offset(bx, by), r, sari);
      c.drawCircle(Offset(bx - 1.4, by - 1.4), r * .35, acik);
    }
    c.drawPath(_y('M6 -2 q-6 -10 2 -16 q4 8 -2 16z M20 -8 q2 -10 10 -10 q-2 9 -10 10z'), _d(const Color(0xFF6FA84A)));
    c.restore();
  }

  /// Fener: asılma noktası (x, y); [ip] üstteki ip boyu. ozSal (±4°, 3,4 sn) + ozAlev.
  static void fener(Canvas c, double x, double y, double s, Color govde, Color cam, double ip, OzAn an, double gecikme) {
    c.save();
    c.translate(x, y);
    if (ip > 0) c.drawLine(Offset(0, -ip), Offset.zero, _k(const Color(0xFFD9B45C), 1.2));
    c.scale(s);
    final aci = an.dongu(3.4, gecikme, -4, 4, 0);
    if (aci != 0) c.rotate(aci * _rad);
    c.drawPath(_y('M-4 0 h8 l-1 4 h-6z'), _d(govde));
    c.drawPath(_y('M-9 4 h18 l-2 4 h-14z'), _d(govde));
    final g = _y('M-8 8 Q-12 20 -7 32 H7 Q12 20 8 8 Z');
    c.drawPath(g, _d(cam, .95));
    c.drawPath(g, _k(govde, 1.6));
    c.drawPath(_y('M0 8 V32 M-4.5 8 Q-7 20 -3.5 32 M4.5 8 Q7 20 3.5 32'), _k(govde, 1, op: .8));
    c.drawOval(Rect.fromCenter(center: const Offset(0, 20), width: 7.2, height: 12), _d(const Color(0xFFFFF6C9), an.dongu(1.6, 0, .75, 1, 1)));
    c.drawPath(_y('M-8 32 h16 l-3 4 h-10z'), _d(govde));
    c.drawPath(_y('M0 36 v5'), _k(govde, 1.6));
    c.restore();
  }

  static void kalem(Canvas c, double x, double y, double s, Color renk, double rot) {
    c.save();
    c.translate(x, y);
    c.rotate(rot * _rad);
    c.scale(s);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -18, 8, 26), const Radius.circular(1)), _d(renk));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -22, 8, 5), const Radius.circular(1.5)), _d(const Color(0xFFF4A6B0)));
    c.drawRect(const Rect.fromLTWH(-4, -18, 8, 2), _d(const Color(0xFFC9CED6)));
    c.drawPath(_y('M-4 8 L0 18 L4 8 Z'), _d(const Color(0xFFF3D9A7)));
    c.drawPath(_y('M-1.4 14.6 L0 18 L1.4 14.6 Z'), _d(const Color(0xFF333333)));
    c.restore();
  }

  /// Fincan; [buhar] → üç tüten çizgi (ozBuhar 2,7 sn, gecikme −i·0,9).
  static void fincan(Canvas c, double x, double y, double s, {Color renk = const Color(0xFF5B3417), OzAn? buhar}) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    if (buhar != null) {
      for (var i = 0; i < 3; i++) {
        double op = .75, ty = 0;
        if (!buhar.durgun) {
          final p = ((buhar.t + i * .9) % 2.7) / 2.7;
          op = p < .4 ? .8 * _eio(p / .4) : .8 * (1 - _eio((p - .4) / .6));
          ty = 6 - 16 * _eio(p);
        }
        if (op <= .01) continue;
        c.save();
        c.translate(0, ty);
        c.drawPath(_y('M${-10 + i * 10} -14 q-6 -8 0 -16 q6 -8 0 -16'), _k(Colors.white, 3, op: op, cap: StrokeCap.round));
        c.restore();
      }
    }
    c.drawOval(Rect.fromCenter(center: const Offset(0, 26), width: 68, height: 12), _d(Colors.white, .9));
    c.drawPath(_y('M-24 -10 H24 Q24 24 0 24 Q-24 24 -24 -10 Z'), _d(Colors.white));
    c.drawPath(_y('M24 -2 q14 0 12 12 q-2 10 -14 8'), _k(Colors.white, 5));
    c.drawOval(Rect.fromCenter(center: const Offset(0, -10), width: 48, height: 9.2), _d(renk));
    c.drawPath(_y('M-16 4 h32'), _k(renk, 3, op: .35));
    c.restore();
  }

  /// Cami silueti (taban ortası x, y); pencereler ozPen (3,2 sn, gecikme i·0,7).
  static void cami(Canvas c, double x, double y, double s, Color renk, OzAn an) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    final d = _d(renk);
    c.drawPath(_y('M-130 0 V-40 H-112 V-60 Q-100 -92 -88 -60 V-40 H-60 V-56 Q-30 -110 0 -118 Q30 -110 60 -56 V-40 H88 V-60 Q100 -92 112 -60 V-40 H130 V0 Z'), d);
    c.drawRect(const Rect.fromLTWH(-154, -150, 10, 150), d);
    c.drawPath(_y('M-156 -150 L-149 -176 L-142 -150 Z'), d);
    c.drawRect(const Rect.fromLTWH(144, -150, 10, 150), d);
    c.drawPath(_y('M142 -150 L149 -176 L156 -150 Z'), d);
    c.drawRect(const Rect.fromLTWH(-156, -108, 14, 4), d);
    c.drawRect(const Rect.fromLTWH(142, -108, 14, 4), d);
    c.drawPath(_y('M0 -118 V-134'), _k(renk, 3));
    c.drawPath(_y('M4 -146 A8 8 0 1 0 4 -132 A6 6 0 1 1 4 -146 Z'), d);
    for (var i = -2; i <= 2; i++) {
      final op = an.dongu(3.2, i * .7, .35, .75, .55);
      c.drawPath(_y('M${i * 22 - 6} -6 V-24 Q${i * 22} -34 ${i * 22 + 6} -24 V-6 Z'), _d(const Color(0xFFFFD98A), op));
    }
    c.restore();
  }

  /// Balon demeti (düğüm x, y); ozSalb ±3° (4 sn, gecikme −i·0,6), dayanak balon altı.
  static void balon(Canvas c, double x, double y, double s, List<Color> rk, OzAn an) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    final b = [(-34.0, -150.0, rk[0]), (0.0, -178.0, rk[1]), (34.0, -150.0, rk[2]), (-16.0, -120.0, rk[3]), (18.0, -118.0, rk.length > 4 ? rk[4] : rk[0])];
    for (var i = 0; i < b.length; i++) {
      final (bx, by, renk) = b[i];
      c.drawPath(_y('M0 0 Q${bx * .3} ${by * .5} $bx ${by + 30}'), _k(const Color(0xAAFFFFFF), 1.2));
      c.save();
      final aci = an.dongu(4, -i * .6, -3, 3, 0);
      if (aci != 0) {
        c.translate(bx, by + 30);
        c.rotate(aci * _rad);
        c.translate(-bx, -(by + 30));
      }
      c.drawOval(Rect.fromCenter(center: Offset(bx, by), width: 44, height: 54), _d(renk));
      c.drawPath(Path()
        ..moveTo(bx - 4, by + 27)
        ..relativeLineTo(4, 6)
        ..relativeLineTo(4, -6)
        ..close(), _d(renk));
      c.drawOval(Rect.fromCenter(center: Offset(bx - 8, by - 10), width: 10, height: 16), _d(Colors.white, .45));
      c.restore();
    }
    c.drawPath(_y('M-6 0 h12 l-3 8 h-6z'), _d(Colors.white, .8));
    c.restore();
  }

  static void kalpBalon(Canvas c, double x, double y, double s, OzAn an) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    const b = [(-26.0, -150.0, Color(0xFFFF3D6E)), (10.0, -176.0, Color(0xFFFF9AB5)), (30.0, -128.0, Color(0xFFFFFFFF))];
    for (var i = 0; i < b.length; i++) {
      final (bx, by, renk) = b[i];
      c.drawPath(_y('M0 0 Q${bx * .4} ${by * .5} $bx ${by + 22}'), _k(const Color(0xAAFFFFFF), 1.2));
      c.save();
      final aci = an.dongu(4, -i * .7, -3, 3, 0);
      if (aci != 0) {
        c.translate(bx, by + 22);
        c.rotate(aci * _rad);
        c.translate(-bx, -(by + 22));
      }
      kalp(c, bx, by, 3.2, renk);
      c.restore();
    }
    c.restore();
  }

  static void kurdele(Canvas c, double x, double y, double s) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    final p = _y('M0 0 C-14 -22 -26 -6 -12 6 L-22 34 L-12 30 L-6 40 L0 12 L6 40 L12 30 L22 34 L12 6 C26 -6 14 -22 0 0 Z');
    c.drawPath(p, _d(const Color(0xFF111214)));
    c.drawPath(p, _k(Colors.white, 1.4, op: .5));
    c.restore();
  }

  static TextPainter? _t1, _t2;
  static TextPainter _tebesir(String s) => TextPainter(
        text: TextSpan(text: s, style: const TextStyle(fontFamily: 'Poppins', fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFFF8F5E9), height: 1)),
        textDirection: TextDirection.ltr,
      )..layout();

  static void tahta(Canvas c, double x, double y, double s) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    const ahsap = Color(0xFF8B5A2B);
    c.drawPath(_y('M-50 0 L-62 46 M50 0 L62 46 M0 0 V44'), _k(ahsap, 5, cap: StrokeCap.round));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-78, -96, 156, 96), const Radius.circular(6)), _d(ahsap));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-71, -89, 142, 82), const Radius.circular(3)), _d(const Color(0xFF24513A)));
    final t1 = _t1 ??= _tebesir('Öğretmenim,');
    final t2 = _t2 ??= _tebesir('iyi ki varsınız');
    for (final (tp, taban) in [(t1, -60.0), (t2, -38.0)]) {
      final b = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      tp.paint(c, Offset(-tp.width / 2, taban - b));
    }
    kalp(c, 0, -20, .7, const Color(0xFFFF8FA3));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-40, -8, 22, 4), const Radius.circular(2)), _d(Colors.white));
    c.restore();
  }

  static void direk(Canvas c, double x, double y, double s, OzAn an) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    c.drawRect(const Rect.fromLTWH(-2.5, -210, 5, 210), _d(const Color(0xFFE8E8E8)));
    c.drawCircle(const Offset(0, -213), 5, _d(const Color(0xFFF2C94C)));
    c.save();
    c.translate(3, -206);
    _dalga(c, an, 32);
    bayrak(c, 0, 0, 96, dalga: true);
    c.restore();
    c.drawOval(Rect.fromCenter(center: const Offset(0, 2), width: 68, height: 12), _d(Colors.black, .18));
    c.restore();
  }

  static void buket(Canvas c, double x, double y, double s) {
    c.save();
    c.translate(x, y);
    c.scale(s);
    c.drawPath(_y('M-8 0 L-30 -70 M0 0 L0 -86 M8 0 L30 -70 M-4 0 L-14 -92 M4 0 L16 -96'), _k(const Color(0xFF5B8C3A), 3, cap: StrokeCap.round));
    mimoza(c, -40, -64, 1.1);
    mimoza(c, 6, -92, 1);
    for (final (cx, cy, renk) in const [(-30.0, -74.0, Color(0xFFF0A6FF)), (0.0, -90.0, Color(0xFFFFFFFF)), (30.0, -74.0, Color(0xFFC9A3FF)), (-14.0, -96.0, Color(0xFFFF9EC4)), (16.0, -100.0, Color(0xFFF0A6FF))]) {
      cicek(c, cx, cy, 1.5, renk, const Color(0xFFFFB703));
    }
    c.drawPath(_y('M-22 -24 L22 -24 L12 8 L-12 8 Z'), _d(Colors.white, .92));
    c.drawPath(_y('M-22 -24 L22 -24'), _k(const Color(0xFF9A5EE6), 4));
    c.restore();
  }

  /* ───────────── zincir (üst) ───────────── */

  /// [engel] dikdörtgenlerine binen öğe çizilmez (ip yine boydan boya). [mini]: POS üst bölüm.
  static void zincir(Canvas c, String tur, double x0, double x1, double y, double s, List<Rect> engel, OzAn an, {bool mini = false}) {
    if (tur == 'yok' || x1 <= x0) return;
    final sag = x1 - x0;
    bool bos(double cx, double yar, double alt) {
      for (final b in engel) {
        if (cx + yar + 6 > b.left && cx - yar - 6 < b.right && alt + 4 > b.top) return false;
      }
      return true;
    }

    final segs = math.max(1, (sag / (220 * s)).ceil());
    final sark = mini ? 5.0 : 22 * s;
    final sw = sag / segs;
    double ipY(double xx) {
      final u = (xx - x0) / sw, k = u - u.floorToDouble();
      return y + 2 * k * (1 - k) * sark;
    }

    final ip = Path()..moveTo(x0, y);
    for (var i = 0; i < segs; i++) {
      final a = x0 + sw * i, b = x0 + sw * (i + 1);
      ip.quadraticBezierTo((a + b) / 2, y + sark, b, y);
    }
    final ipRenk = switch (tur) {
      'fener' => const Color(0xFFD9B45C),
      'bayrak' || 'flama' => const Color(0xCCFFFFFF),
      'kalp' || 'kalem' => const Color(0xAAFFFFFF),
      'cicek' => const Color(0xFF6FA84A),
      'cekirdek' => const Color(0xFFD9B48C),
      _ => const Color(0x88FFFFFF),
    };
    c.drawPath(ip, _k(ipRenk, 1.4 * s));
    double adim;
    int n;
    switch (tur) {
      case 'fener':
        adim = 92 * s;
        n = (sag / adim).floor();
        const fr = [
          (Color(0xFFC9A24A), Color(0xFFFFCF6B)),
          (Color(0xFFB8863A), Color(0xFFFF9D5C)),
          (Color(0xFFC9A24A), Color(0xFF7FE0C6)),
          (Color(0xFFB8863A), Color(0xFFFFD86B)),
          (Color(0xFFC9A24A), Color(0xFFFF8A9A)),
        ];
        for (var i = 0; i < n; i++) {
          final x = x0 + adim * (i + .5);
          var ipb = mini ? 2.0 : (i.isOdd ? 26 : 12) * s;
          if (!bos(x, 10 * s, ipY(x) + ipb + 34 * s)) {
            if (mini || !bos(x, 10 * s, ipY(x) + 12 * s + 34 * s)) continue;
            ipb = 12 * s;
          }
          final (g, cm) = fr[i % fr.length];
          fener(c, x, ipY(x) + ipb, .8 * s, g, cm, ipb, an, -i * .37);
        }
      case 'bayrak':
        adim = 46 * s;
        n = (sag / adim).floor();
        for (var i = 0; i < n; i++) {
          final x = x0 + adim * (i + .5);
          if (!bos(x, 15 * s, ipY(x) + 20 * s)) continue;
          c.save();
          c.translate(x - 15 * s, ipY(x));
          c.rotate((i.isOdd ? 3 : -3) * _rad);
          bayrak(c, 0, 0, 30 * s);
          c.restore();
        }
      case 'flama':
        adim = 34 * s;
        n = (sag / adim).floor();
        for (var i = 0; i < n; i++) {
          final x = x0 + adim * (i + .5), yy = ipY(x);
          if (!bos(x, 13 * s, yy + 26 * s)) continue;
          c.drawPath(Path()
            ..moveTo(x - 13 * s, yy)
            ..lineTo(x + 13 * s, yy)
            ..lineTo(x, yy + 26 * s)
            ..close(), _d(renkler[i % renkler.length]));
        }
      case 'kalp':
        adim = 44 * s;
        n = (sag / adim).floor();
        const kr = [Color(0xFFFF4D7D), Color(0xFFFFFFFF), Color(0xFFFF9AB5)];
        for (var i = 0; i < n; i++) {
          final x = x0 + adim * (i + .5), yk = ipY(x);
          if (!bos(x, 12 * s, yk + 24 * s)) continue;
          c.drawLine(Offset(x, yk), Offset(x, yk + 8 * s), _k(const Color(0xAAFFFFFF), 1));
          kalp(c, x, yk + 16 * s, 1.15 * s, kr[i % 3]);
        }
      case 'cicek':
        adim = 30 * s;
        n = (sag / adim).floor();
        const cr = [Color(0xFFFFFFFF), Color(0xFFFFD93B), Color(0xFFF0A6FF), Color(0xFFFF9EC4)];
        for (var i = 0; i < n; i++) {
          final x = x0 + adim * (i + .5), yc = ipY(x);
          if (!bos(x, 9 * s, yc + 20 * s)) continue;
          if (i.isOdd) {
            c.save();
            c.translate(x, yc);
            c.rotate((i % 4 != 0 ? 25 : -25) * _rad);
            c.drawOval(Rect.fromCenter(center: Offset(0, 3 * s), width: 12 * s, height: 6 * s), _d(const Color(0xFF6FA84A)));
            c.restore();
          } else {
            cicek(c, x, yc + 4 * s, .95 * s, cr[(i ~/ 2) % 4], const Color(0xFFFFB703));
          }
        }
      case 'cekirdek':
        adim = 26 * s;
        n = (sag / adim).floor();
        for (var i = 0; i < n; i++) {
          final x = x0 + adim * (i + .5);
          if (!bos(x, 8 * s, ipY(x) + 14 * s)) continue;
          cekirdek(c, x, ipY(x) + 4 * s, .85 * s, (i * 37 % 60 - 30).toDouble());
        }
      case 'kalem':
        adim = 40 * s;
        n = (sag / adim).floor();
        for (var i = 0; i < n; i++) {
          final x = x0 + adim * (i + .5);
          if (!bos(x, 8 * s, ipY(x) + 40 * s)) continue;
          kalem(c, x, ipY(x) + 20 * s, .9 * s, renkler[i % renkler.length], i.isOdd ? 6 : -6);
        }
    }
  }

  /* ───────────── gezen (gökyüzü) ───────────── */

  /// [x0]→[x1] arasında, [y] kuşağında geçen öge. Durgunken çizilmez.
  static void gezen(Canvas c, String tur, double x0, double x1, double y, double s, OzAn an) {
    if (tur == 'yok' || x1 - x0 < 160 || an.durgun) return;
    final t = an.t;
    switch (tur) {
      case 'kayan':
        final p = (t % 9) / 9;
        if (p >= .24) return;
        final op = p < .04 ? p / .04 : (p < .18 ? 1.0 : 1 - (p - .18) / .06);
        final q = p / .24;
        final px = x0 + (x1 - x0) * .7 * q, py = y + ui.lerpDouble(-30, 40, q)!;
        c.save();
        c.translate(px, py);
        c.drawLine(
            Offset.zero,
            const Offset(-120, -34),
            Paint()
              ..isAntiAlias = true
              ..strokeWidth = 3
              ..strokeCap = StrokeCap.round
              ..shader = ui.Gradient.linear(const Offset(-120, 0), Offset.zero, [const Color(0x00FFFFFF), const Color(0xFFFFF6C9).withValues(alpha: op)]));
        c.drawCircle(Offset.zero, 3.4, _d(const Color(0xFFFFF6C9), op));
        c.restore();
      case 'jet':
        final p = (t % 16) / 16;
        if (p >= .46) return;
        final op = p < .05 ? p / .05 : (p < .40 ? 1.0 : 1 - (p - .40) / .06);
        final q = p / .46;
        final px = ui.lerpDouble(x0 - 40, x1 + 60, q)!, py = y + ui.lerpDouble(26, -10, q)!;
        c.save();
        c.translate(px, py);
        c.saveLayer(Rect.fromLTRB(-480 * s - 40, -40 * s - 20, 40 * s + 10, 40 * s + 20), Paint()..color = Color.fromRGBO(0, 0, 0, op.clamp(0.0, 1.0)));
        for (var i = 0; i < 3; i++) {
          final (ox, oy) = const [(0.0, 0.0), (-34.0, -14.0), (-34.0, 14.0)][i];
          c.save();
          c.translate(ox, oy);
          c.scale(s);
          c.drawPath(_y('M-420 0 H-14'), _k(i == 0 ? Colors.white : const Color(0xFFFF4D55), 6, op: .55, cap: StrokeCap.round));
          final g = _y('M18 0 L-6 -3 L-14 -14 L-18 -14 L-14 -3 L-22 -2 L-26 -7 L-29 -7 L-27 0 L-29 7 L-26 7 L-22 2 L-14 3 L-18 14 L-14 14 L-6 3 Z');
          c.drawPath(g, _d(const Color(0xFFF4F6F8)));
          c.drawPath(g, _k(const Color(0xFF9AA4B1), .8));
          c.drawPath(_y('M6 -1.5 Q11 0 6 1.5 Z'), _d(const Color(0xFF4A5A6A)));
          c.restore();
        }
        c.restore();
        c.restore();
      case 'ucurtma':
        final p = (t % 22) / 22;
        final e = p < .5 ? _eio(p / .5) : 1 - _eio((p - .5) / .5);
        final px = ui.lerpDouble(x0, x1, e)!, py = y + ui.lerpDouble(30, -6, e)!;
        c.save();
        c.translate(px, py);
        c.scale(s);
        // ozUcr ±8° (2,4 sn); dayanak: dolgu kutusunun %50 / %20'si (ip dahil) ≈ (−119, 60).
        final aci = an.dongu(2.4, 0, -8, 8, 0);
        c.translate(-119, 60);
        c.rotate(aci * _rad);
        c.translate(119, -60);
        c.drawPath(_y('M0 -30 L22 0 L0 34 L-22 0 Z'), _d(const Color(0xFFFFD23F)));
        c.drawPath(_y('M0 -30 L0 34 M-22 0 H22'), _k(const Color(0xFFC0392B), 1.6));
        c.drawPath(_y('M0 -30 L22 0 L0 0 Z'), _d(kirmizi));
        c.drawPath(_y('M0 0 L-22 0 L0 34 Z'), _d(const Color(0xFF1FB5FF)));
        c.drawPath(_y('M0 34 q8 14 0 26 q-8 12 0 24'), _k(Colors.white, 1.4));
        for (final (bx, by, renk) in const [(4.0, 46.0, Color(0xFFE30A17)), (-4.0, 62.0, Color(0xFF2ECC71)), (4.0, 78.0, Color(0xFFFFD23F))]) {
          c.drawPath(_y('M$bx $by l-6 -4 v8 z M$bx $by l6 -4 v8 z'), _d(renk));
        }
        c.drawPath(_y('M0 34 Q-120 160 -260 420'), _k(const Color(0x88FFFFFF), 1));
        c.restore();
      case 'ucak':
        final p = (t % 16) / 16;
        if (p >= .5) return;
        final op = p < .06 ? p / .06 : (p < .44 ? 1.0 : 1 - (p - .44) / .06);
        final q = p / .5;
        final px = ui.lerpDouble(x0, x1, q)!, py = y + ui.lerpDouble(30, -6, q)!;
        c.save();
        c.translate(px, py);
        c.rotate(ui.lerpDouble(-6, 4, q)! * _rad);
        c.scale(s);
        _kesikli(c, _y('M-260 6 q60 -30 120 0 t120 0'), _k(const Color(0x66FFFFFF), 1.4, op: op), 4, 6);
        c.drawPath(_y('M24 0 L-22 -14 L-12 0 L-22 14 Z'), _d(Colors.white, op));
        c.drawPath(_y('M24 0 L-12 0 L-22 14 Z'), _d(const Color(0xFFDFE6EE), op));
        c.restore();
    }
  }

  static void _kesikli(Canvas c, Path p, Paint boya, double dolu, double bos) {
    for (final m in p.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += dolu + bos) {
        c.drawPath(m.extractPath(d, math.min(d + dolu, m.length)), boya);
      }
    }
  }

  /* ───────────── rozet (logo kenarı) ───────────── */

  /// [lg] logo dairesi; rozet sağ üstte (cx + r·.62, cy − r·.9).
  static void rozet(Canvas c, String tur, Rect lg, double s, OzAn an) {
    final r = lg.width / 2, cx = lg.left + r, cy = lg.top + lg.height / 2;
    final x = cx + r * .62, y = cy - r * .9;
    switch (tur) {
      case 'hilal':
        hilal(c, x, y, s * 1.05, parla: an);
      case 'bayrakcik':
        c.save();
        c.translate(x - 6, y - 26 * s);
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-2, 0, 3, 62 * s), const Radius.circular(1.5)), _d(const Color(0xFFF1F1F1)));
        c.translate(1, 2);
        final w = 44 * s;
        _dalga(c, an, w / 3);
        bayrak(c, 0, 0, w, dalga: true);
        c.restore();
      case 'kalp':
        kalp(c, x, y, 2.2 * s, const Color(0xFFFF3D6E), atis: an);
      case 'mimoza':
        mimoza(c, x - 20 * s, y + 10 * s, 1.4 * s);
      case 'fincan':
        fincan(c, x + 4, y - 2, .62 * s, buhar: an);
      case 'kalem':
        kalem(c, x, y, 1.6 * s, const Color(0xFFFFCC33), 32);
      case 'kurdele':
        kurdele(c, x - 2, y - 6, .95 * s);
    }
  }

  /* ───────────── köşe figürü ───────────── */

  static void kose(Canvas c, String tur, double x, double yAlt, double s, OzAn an) {
    switch (tur) {
      case 'cami':
        cami(c, x + 70 * s, yAlt, .62 * s, const Color(0x52000000), an);
      case 'balon':
        balon(c, x, yAlt, .95 * s, const [Color(0xFFE30A17), Color(0xFFFFD23F), Color(0xFF1FB5FF), Color(0xFF2ECC71), Color(0xFFFF7A00)], an);
      case 'kalpbalon':
        kalpBalon(c, x, yAlt, .95 * s, an);
      case 'buket':
        buket(c, x, yAlt, 1.1 * s);
      case 'fincan':
        fincan(c, x, yAlt - 30 * s, 1.5 * s, buhar: an);
      case 'tahta':
        tahta(c, x, yAlt - 44 * s, .95 * s);
      case 'direk':
        direk(c, x, yAlt, .95 * s, an);
    }
  }

  /* ───────────── POS alt şerit: üst kenarda ince bant ───────────── */

  static void bant(Canvas c, String tane, double x0, double x1, double y) {
    final w = x1 - x0;
    if (w <= 0) return;
    final r = math.Random(5);
    double rnd(double a, double b) => a + r.nextDouble() * (b - a);
    int say(int n) => math.max(4, (n * w / 1366).round());
    switch (tane) {
      case 'konfeti' || 'konfeti2':
        const kr = [Color(0xFFE30A17), Color(0xFFFFD23F), Color(0xFF1FB5FF), Color(0xFF2ECC71), Color(0xFFFF7A00)];
        for (var i = 0; i < say(90); i++) {
          final rx = x0 + rnd(0, w), ry = y - rnd(1, 5), aci = rnd(-40, 40);
          final renk = tane == 'konfeti2' ? (i % 3 != 0 ? kirmizi : Colors.white) : kr[i % 5];
          c.save();
          c.translate(rx + 2, ry + 1);
          c.rotate(aci * _rad);
          c.drawRect(const Rect.fromLTWH(-2, -1, 4, 2), _d(renk, .9));
          c.restore();
        }
      case 'yildiz' || 'yildiz2':
        for (var j = 0; j < say(22); j++) {
          final cx = x0 + rnd(0, w), cy = y - rnd(1, 4);
          c.drawCircle(Offset(cx, cy), rnd(.8, 1.8), _d(const Color(0xFFF5C96B), .9));
        }
      case 'kalp':
        for (var k = 0; k < say(26); k++) {
          kalp(c, x0 + rnd(0, w), y - 3, .35, const Color(0xFFFF4D7D));
        }
      case 'yaprak':
        for (var k = 0; k < say(34); k++) {
          final cx = x0 + rnd(0, w), cy = y - rnd(1, 4);
          c.drawCircle(Offset(cx, cy), rnd(1.4, 2.6), _d(const Color(0xFFFFD93B)));
        }
      case 'cekirdek':
        for (var k = 0; k < say(30); k++) {
          final cx = x0 + rnd(0, w);
          cekirdek(c, cx, y - 3, .3, rnd(-40, 40));
        }
      case 'seker':
        const sr = [Color(0xFFFF6FA5), Color(0xFFFFD23F), Color(0xFF7EE0C3), Color(0xFF8FB8FF)];
        for (var k = 0; k < say(30); k++) {
          c.drawOval(Rect.fromCenter(center: Offset(x0 + rnd(0, w), y - 3), width: 6, height: 4), _d(sr[k % 4]));
        }
    }
  }

  /// Alt şerit selam yazısının solundaki küçük simge; [solX] yazının sol kenarı, [orta] dikey orta.
  /// Kapladığı genişlik (yazıdan önce bırakılacak pay) döner.
  static double seritSimge(Canvas c, String rozet, double solX, double orta, Color marka) {
    switch (rozet) {
      case 'hilal':
        hilal(c, solX - 18, orta, .32, renk: marka);
        return 22;
      case 'bayrakcik':
        bayrak(c, solX - 30, orta - 7, 21);
        return 32;
      case 'kalp':
        kalp(c, solX - 14, orta, .7, const Color(0xFFFF3D6E));
        return 24;
      case 'kurdele':
        kurdele(c, solX - 14, orta - 9, .38);
        return 24;
      case 'fincan':
        fincan(c, solX - 16, orta, .26);
        return 28;
      case 'mimoza':
        mimoza(c, solX - 34, orta + 6, .6);
        return 36;
      case 'kalem':
        kalem(c, solX - 14, orta, .5, const Color(0xFFFFCC33), 30);
        return 22;
    }
    return 0;
  }
}

/* ═══════════════════════ TANECİK MOTORU (motor.js taneMotoru) ═══════════════════════ */

class _OzTane {
  double x = 0, y = 0, r = 0, v = 0, a = 0, al = 1, f = 0, fv = 0;
  Color renk = Colors.white;
}

/// Düşen / yükselen tanecikler. Önizleme kare başına ilerler (60 kare/sn); burada gerçek süreyle.
class OzTaneler {
  final _l = <_OzTane>[];
  Size _boyut = Size.zero;
  String _tur = '';
  int _n = -1;
  double _sonT = -1;
  math.Random _r = math.Random(7);

  static const _kRenk = [Color(0xFFE30A17), Color(0xFFFFFFFF), Color(0xFFFFD23F), Color(0xFF1FB5FF), Color(0xFF2ECC71), Color(0xFFFF7A00), Color(0xFFA855F7)];
  static const _sekerR = [Color(0xFFFF6FA5), Color(0xFFFFD23F), Color(0xFF7EE0C3), Color(0xFF8FB8FF), Color(0xFFFFFFFF), Color(0xFFFFA35C)];

  double _rnd(double a, double b) => a + _r.nextDouble() * (b - a);

  void _yeni(_OzTane o, String tur, double w, double h, bool ilk) {
    o
      ..x = _rnd(0, w)
      ..y = ilk ? _rnd(0, h) : -20
      ..r = _rnd(2, 5)
      ..v = _rnd(.35, 1.1)
      ..a = _rnd(0, 6.28)
      ..al = _rnd(.55, 1);
    switch (tur) {
      case 'kalp':
        o
          ..y = ilk ? _rnd(0, h) : h + 20
          ..v = -_rnd(.3, .8)
          ..r = _rnd(5, 10)
          ..renk = const [Color(0xFFFF4D7D), Color(0xFFFF9AB5), Color(0xFFFFFFFF)][_rnd(0, 3).floor().clamp(0, 2)];
      case 'konfeti':
        o.renk = _kRenk[_rnd(0, _kRenk.length.toDouble()).floor().clamp(0, _kRenk.length - 1)];
      case 'konfeti2':
        o.renk = _r.nextDouble() < .6 ? const Color(0xFFE30A17) : Colors.white;
      case 'seker':
        o
          ..renk = _sekerR[_rnd(0, _sekerR.length.toDouble()).floor().clamp(0, _sekerR.length - 1)]
          ..r = _rnd(5, 8)
          ..v = _rnd(.3, .7);
      case 'yaprak':
        o
          ..renk = _r.nextDouble() < .55 ? const Color(0xFFFFD93B) : const [Color(0xFFF0A6FF), Color(0xFFFFFFFF), Color(0xFFC9A3FF)][_rnd(0, 3).floor().clamp(0, 2)]
          ..r = _rnd(3, 6);
      case 'cekirdek':
        o
          ..r = _rnd(4, 7)
          ..v = _rnd(.35, .8);
      case 'yildiz' || 'yildiz2':
        o
          ..y = _rnd(0, h * .7)
          ..v = 0
          ..r = _rnd(1, 2.6)
          ..f = _rnd(0, 6.28)
          ..fv = _rnd(.01, .04);
    }
  }

  /// [yog]: 1366×768 alan için tanecik sayısı (motor.js 60 / yıldızlarda 70).
  void guncelle(String tur, Size boyut, double yog, OzAn an) {
    if (tur == 'yok' || boyut.isEmpty) {
      _l.clear();
      _tur = tur;
      return;
    }
    final w = boyut.width, h = boyut.height;
    final n = (yog * w * h / (1366 * 768)).round().clamp(0, 320);
    if (tur != _tur || boyut != _boyut || n != _n) {
      _r = math.Random(7);
      _l.clear();
      for (var i = 0; i < n; i++) {
        final o = _OzTane();
        _yeni(o, tur, w, h, true);
        _l.add(o);
      }
      _tur = tur;
      _boyut = boyut;
      _n = n;
      _sonT = -1;
    }
    if (an.durgun) {
      _sonT = -1;
      return;
    }
    final dt = _sonT < 0 ? 0.0 : ((an.t - _sonT) * 60).clamp(0.0, 4.0);
    _sonT = an.t;
    if (dt == 0) return;
    final yildiz = tur == 'yildiz' || tur == 'yildiz2';
    for (final o in _l) {
      if (yildiz) {
        o.f += o.fv * dt;
        continue;
      }
      o.y += o.v * dt;
      o.a += .02 * dt;
      o.x += math.sin(o.a) * .4 * dt;
      if (o.y > h + 24 || o.y < -30) _yeni(o, tur, w, h, false);
    }
  }

  /// [delik] içindeki tanecikler çizilmez (ör. alt künye satırı).
  void ciz(Canvas c, {List<Rect> delik = const []}) {
    final tur = _tur;
    if (_l.isEmpty) return;
    final p = Paint()..isAntiAlias = true;
    final yildiz = tur == 'yildiz' || tur == 'yildiz2';
    final konfeti = tur == 'konfeti' || tur == 'konfeti2';
    final kalpYol = SvgYol.al(OzelGunCizim._kalpYol);
    for (final o in _l) {
      if (delik.isNotEmpty && delik.any((d) => d.contains(Offset(o.x, o.y)))) continue;
      if (yildiz) {
        final al = .35 + .65 * (.5 + .5 * math.sin(o.f));
        p.color = (tur == 'yildiz' ? const Color(0xFFFFE7A8) : Colors.white).withValues(alpha: al);
        final rr = o.r * (tur == 'yildiz2' ? 1.6 : 1.3);
        final y = Path();
        for (var k = 0; k < 8; k++) {
          final aa = k * math.pi / 4, r = k.isOdd ? rr * .35 : rr;
          final q = Offset(o.x + math.cos(aa) * r, o.y + math.sin(aa) * r);
          k == 0 ? y.moveTo(q.dx, q.dy) : y.lineTo(q.dx, q.dy);
        }
        y.close();
        c.drawPath(y, p);
        continue;
      }
      c.save();
      c.translate(o.x, o.y);
      c.rotate(o.a * (konfeti ? 3 : 1));
      switch (tur) {
        case 'konfeti' || 'konfeti2':
          p.color = o.renk.withValues(alpha: o.al);
          c.drawRect(Rect.fromLTWH(-o.r, -o.r * .45, o.r * 2, o.r * .9), p);
        case 'kalp':
          p.color = o.renk.withValues(alpha: o.al);
          c.scale(o.r / 10);
          c.drawPath(kalpYol, p);
        case 'seker':
          p.color = o.renk.withValues(alpha: o.al);
          c.drawOval(Rect.fromCenter(center: Offset.zero, width: o.r * 2, height: o.r * 1.24), p);
          c.drawPath(Path()
            ..moveTo(-o.r, 0)
            ..lineTo(-o.r * 1.8, -o.r * .5)
            ..lineTo(-o.r * 1.8, o.r * .5)
            ..close()
            ..moveTo(o.r, 0)
            ..lineTo(o.r * 1.8, -o.r * .5)
            ..lineTo(o.r * 1.8, o.r * .5)
            ..close(), p);
          p.color = Color.fromRGBO(255, 255, 255, .5 * o.al);
          c.drawRect(Rect.fromLTWH(-o.r * .6, -o.r * .2, o.r * 1.2, o.r * .2), p);
        case 'yaprak':
          p.color = o.renk.withValues(alpha: o.al);
          if (o.renk == const Color(0xFFFFD93B)) {
            c.drawCircle(Offset.zero, o.r * .7, p);
          } else {
            c.drawOval(Rect.fromCenter(center: Offset.zero, width: o.r * 2, height: o.r), p);
          }
        case 'cekirdek':
          p.color = Color.fromRGBO(0x6B, 0x3C, 0x1A, o.al);
          c.drawOval(Rect.fromCenter(center: Offset.zero, width: o.r * 1.4, height: o.r * 2), p);
          c.drawPath(
              Path()
                ..moveTo(0, -o.r * .9)
                ..quadraticBezierTo(-o.r * .3, 0, 0, o.r * .9),
              Paint()
                ..isAntiAlias = true
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.2
                ..color = Color.fromRGBO(0x2B, 0x17, 0x0A, o.al));
      }
      c.restore();
    }
  }
}

/* ═══════════════════════ ÖLÇÜM YARDIMCISI ═══════════════════════ */

/// Yakın dikdörtgenleri (yatay aralık < [aralik], dikeyde çakışan) bloklara birleştirir —
/// motor.js'deki `.g2-bar > *` gibi bütün grupları ölçülen tek tek yazılardan üretir.
List<Rect> ozBloklar(List<Rect> l, {double aralik = 36}) {
  final s = [...l]..sort((a, b) => a.left.compareTo(b.left));
  final out = <Rect>[];
  for (final r in s) {
    if (out.isNotEmpty && r.left - out.last.right < aralik && r.top < out.last.bottom + 8 && r.bottom > out.last.top - 8) {
      out[out.length - 1] = out.last.expandToInclude(r);
    } else {
      out.add(r);
    }
  }
  return out;
}
