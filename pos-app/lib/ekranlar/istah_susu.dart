// İŞTAH SÜSLERİ (2026-12-27, web .pk-deko / .pk-tur birebir): "Yanında bu da gider" kartında
// ürün adına göre tür → sıcak (buhar), soğuk (kabarcık), tatlı (parıltı), yemek (buhar + sıcak ışıltı).
// Süsler görselin kenarlarında ve yarı saydam; ürünü örtmez.
import 'dart:math' as math;

import 'package:flutter/material.dart';

enum IstahTuru { sicak, soguk, tatli, yemek }

final _soguk = RegExp(r'(ice|iced|buzlu|so[gğ]uk|frappe|frapp|frozen|limonata|smoothie|milkshake|shake|(^|\s)kola|(^|\s)cola|soda|gazoz|maden suyu|(^|\s)su($|\s)|ayran|meyve suyu|cool|mojito|cold|bubble|boba|şerbet|serbet|portakal suyu|sıkma|churchill)');
final _tatli = RegExp(r'(tatl|pasta|kek|cheesecake|brownie|kurabiye|cookie|tiramisu|sufle|souffle|baklava|dondurma|waffle|cupcake|muffin|profiterol|lokum|cake|magnolia|trile[cç]e|s[uü]tla[cç]|kazandibi|makaron|macaron|tart|ekler|donut|çikolatalı|cikolatali|san sebastian|lotus|künefe|kunefe|revani|puding|helva)');
final _sicak = RegExp(r'(kahve|[cç]ay|latte|espresso|americano|mocha|mokka|sahlep|salep|s[iı]cak|cappuccino|macchiato|flat white|chai|cortado|filtre|türk|turk|menengi[cç]|dibek|bitki|ihlamur|ada[cç]ay|kakao|chocolate)');

// Hem Türkçe (I→ı) hem İngilizce (I→i) küçültme denenir: "Iced Latte" ve "IHLAMUR" ikisi de tutar.
String _kucuk(String s) => '${s.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase()} | ${s.replaceAll('İ', 'i').toLowerCase()}';

IstahTuru istahTuru(String ad) {
  final a = _kucuk(ad);
  if (_soguk.hasMatch(a)) return IstahTuru.soguk;
  if (_tatli.hasMatch(a)) return IstahTuru.tatli;
  if (_sicak.hasMatch(a)) return IstahTuru.sicak;
  return IstahTuru.yemek;
}

class IstahCipi extends StatelessWidget {
  const IstahCipi({super.key, required this.tur, required this.em});
  final IstahTuru tur;
  final double em;

  @override
  Widget build(BuildContext context) {
    final (String yazi, IconData ikon, Color zemin, Color renk) = switch (tur) {
      IstahTuru.sicak => ('Sıcacık', Icons.local_cafe_rounded, const Color(0xFFFFF1E6), const Color(0xFFC2410C)),
      IstahTuru.soguk => ('Buz gibi', Icons.ac_unit_rounded, const Color(0xFFE0F2FE), const Color(0xFF0369A1)),
      IstahTuru.tatli => ('Tatlı mola', Icons.favorite_rounded, const Color(0xFFFDE7F3), const Color(0xFFBE185D)),
      IstahTuru.yemek => ('Taze hazırlanır', Icons.local_fire_department_rounded, const Color(0xFFFEF3C7), const Color(0xFFB45309)),
    };
    return Container(
      padding: EdgeInsets.fromLTRB(.5 * em, .22 * em, .65 * em, .22 * em),
      decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(ikon, size: 1.1 * em, color: renk),
        SizedBox(width: .3 * em),
        Text(yazi, style: TextStyle(fontSize: .88 * em, fontWeight: FontWeight.w800, color: renk)),
      ]),
    );
  }
}

/// Görselin üstüne serilen hareketli süs katmanı (Stack içinde, tam alan).
class IstahSusu extends StatelessWidget {
  const IstahSusu({super.key, required this.tur, required this.animasyon, this.kayma = 0});
  final IstahTuru tur;
  final Animation<double> animasyon;
  final double kayma;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(painter: _SusBoya(tur, animasyon, kayma), size: Size.infinite),
        ),
      );
}

class _SusBoya extends CustomPainter {
  _SusBoya(this.tur, this.a, this.kayma) : super(repaint: a);
  final IstahTuru tur;
  final Animation<double> a;
  final double kayma;

  double _t(double hiz, double faz) => ((a.value * hiz) + faz + kayma) % 1;

  @override
  void paint(Canvas c, Size s) {
    switch (tur) {
      case IstahTuru.sicak:
        _buhar(c, s);
      case IstahTuru.yemek:
        _buhar(c, s);
        final p = .55 + .45 * math.sin(a.value * 2 * math.pi * 2);
        final r = Rect.fromLTWH(0, s.height * .65, s.width, s.height * .35);
        c.drawRect(r, Paint()..shader = LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color.fromRGBO(251, 146, 60, .22 * p), const Color(0x00FB923C)]).createShader(r));
      case IstahTuru.soguk:
        _kabarcik(c, s);
      case IstahTuru.tatli:
        _yildiz(c, s);
    }
  }

  void _buhar(Canvas c, Size s) {
    final u = s.shortestSide;
    for (var k = 0; k < 3; k++) {
      final t = _t(1.3, k / 3);
      final x0 = s.width * (.38 + k * .115);
      final y = s.height * .5 - t * u * .45;
      final op = t < .25 ? t / .25 : (1 - t) / .75;
      final yol = Path()..moveTo(x0, y + u * .16);
      for (var j = 1; j <= 4; j++) {
        yol.quadraticBezierTo(x0 + (j.isOdd ? 1 : -1) * u * .035 * (1 + t * 1.5), y + u * .16 - (j - .5) * u * .04, x0, y + u * .16 - j * u * .04);
      }
      c.drawPath(
          yol,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * .028 * (1 + t)
            ..strokeCap = StrokeCap.round
            ..color = Colors.white.withValues(alpha: .7 * op.clamp(0, 1))
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * .015));
    }
  }

  void _kabarcik(Canvas c, Size s) {
    final u = s.shortestSide;
    const xler = [.06, .14, .9, .82, .94];
    const rler = [.035, .022, .035, .025, .05];
    for (var k = 0; k < 5; k++) {
      final t = _t(1.1, k * .21);
      final x = s.width * xler[k] + math.sin(t * math.pi * 2) * u * .02;
      final y = s.height * (1.05 - t * 1.1);
      final op = t < .15 ? t / .15 : (1 - t);
      final r = u * rler[k] * (.6 + .5 * t);
      c.drawCircle(Offset(x, y), r, Paint()..color = const Color(0xFFBAE6FD).withValues(alpha: .3 * op));
      c.drawCircle(
          Offset(x, y),
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * .25
            ..color = Colors.white.withValues(alpha: .9 * op));
    }
  }

  void _yildiz(Canvas c, Size s) {
    final u = s.shortestSide;
    const yer = [Offset(.1, .1), Offset(.88, .16), Offset(.12, .86), Offset(.9, .88), Offset(.94, .48)];
    const boy = [.06, .045, .04, .06, .035];
    for (var k = 0; k < 5; k++) {
      final t = _t(1.7, k * .23);
      final v = math.sin(t * math.pi).clamp(0.0, 1.0);
      if (v < .02) continue;
      final m = Offset(s.width * yer[k].dx, s.height * yer[k].dy);
      final r = u * boy[k] * v;
      final yol = Path();
      for (var j = 0; j < 8; j++) {
        final aci = j * math.pi / 4 + t * math.pi / 2;
        final rr = j.isEven ? r : r * .3;
        final p = m + Offset(math.cos(aci) * rr, math.sin(aci) * rr);
        j == 0 ? yol.moveTo(p.dx, p.dy) : yol.lineTo(p.dx, p.dy);
      }
      yol.close();
      c.drawPath(yol, Paint()..color = const Color(0xFFFFD778).withValues(alpha: .6 * v)..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .5));
      c.drawPath(yol, Paint()..color = Colors.white.withValues(alpha: v));
    }
  }

  @override
  bool shouldRepaint(_SusBoya o) => o.tur != tur || o.kayma != kayma;
}
