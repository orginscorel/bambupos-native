import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/dogum_gunu.dart';

/// DOĞUM GÜNÜ PENCERESİ — onaylı görsel /root/work/dogum-gunu/onizleme.html:
/// karartma + bulanıklık, 5 sn konfeti, ortada kart (sallanan mor pasta rozeti,
/// üst yazı, başlık, yaş hapı, mesaj, imza, "Teşekkürler"). 12 sn sonra kendiliğinden
/// kapanır. "Animasyonları azalt" açıksa konfeti ve sallanma yok.
Future<void> kutlamaAc(BuildContext context, Kutlama k) {
  return Navigator.of(context, rootNavigator: true).push<void>(PageRouteBuilder<void>(
    opaque: false,
    barrierDismissible: false,
    fullscreenDialog: true,
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => DogumGunuSahnesi(kutlama: k),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ));
}

abstract final class DogumRenk {
  static const mor = Color(0xFF6D64E8);
  static const mor2 = Color(0xFF4238B4);
  static const altin = Color(0xFFF5B942);
  static const grad = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [mor, mor2]);
  static const konfeti = [mor, mor2, altin, Color(0xFFFF6B8B), Color(0xFF34D399), Color(0xFF38BDF8), Colors.white];
}

/// Tam ekran sahne: karartma, konfeti, kart.
class DogumGunuSahnesi extends StatefulWidget {
  const DogumGunuSahnesi({super.key, required this.kutlama, this.kendiliginden = const Duration(seconds: 12), this.tohum});
  final Kutlama kutlama;
  final Duration kendiliginden;

  /// Konfeti rastgeleliği (ekran görüntüsü için sabitlenebilir).
  final int? tohum;

  @override
  State<DogumGunuSahnesi> createState() => _DogumGunuSahnesiState();
}

class _DogumGunuSahnesiState extends State<DogumGunuSahnesi> with TickerProviderStateMixin {
  late final _konfeti = AnimationController(vsync: this, duration: const Duration(seconds: 5));
  late final _giris = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  late final _salla = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  Timer? _kapat;
  Timer? _sallaBasla;
  bool _kapandi = false;
  late final List<_Parca> _parcalar = _Parca.uret(widget.tohum ?? DateTime.now().microsecondsSinceEpoch);

  @override
  void initState() {
    super.initState();
    _kapat = Timer(widget.kendiliginden, _bitir);
    HapticFeedback.mediumImpact();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_giris.isAnimating || _giris.isCompleted) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _giris.value = 1;
      _konfeti.value = 1;
    } else {
      _giris.forward();
      _konfeti.forward();
      _sallaBasla = Timer(const Duration(milliseconds: 600), () {
        if (mounted) _salla.repeat();
      });
    }
  }

  void _bitir() {
    if (_kapandi || !mounted) return;
    _kapandi = true;
    Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _kapat?.cancel();
    _sallaBasla?.cancel();
    _konfeti.dispose();
    _giris.dispose();
    _salla.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final azalt = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final mq = MediaQuery.of(context);
    return Material(
      type: MaterialType.transparency,
      child: Stack(fit: StackFit.expand, children: [
        // Karartma + bulanıklık; boşluğa dokununca kapanır.
        GestureDetector(
          onTap: _bitir,
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3),
            child: const ColoredBox(color: Color(0x6B0F172A)),
          ),
        ),
        if (!azalt)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: _KonfetiBoyaci(_parcalar, _konfeti)),
            ),
          ),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 56, 16, 16 + mq.viewInsets.bottom),
              child: AnimatedBuilder(
                animation: _giris,
                builder: (_, child) {
                  final t = const Cubic(.2, 1.4, .4, 1).transform(_giris.value);
                  return Opacity(
                    opacity: _giris.value.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, 20 * (1 - t)),
                      child: Transform.scale(scale: .7 + .3 * t, child: child),
                    ),
                  );
                },
                child: DogumGunuKarti(kutlama: widget.kutlama, salla: azalt ? null : _salla, onTamam: _bitir),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Kart: telefon (<600) ve geniş ekran (tablet / Mac) ölçüleri onaylı önizlemeden.
class DogumGunuKarti extends StatelessWidget {
  const DogumGunuKarti({super.key, required this.kutlama, this.salla, this.onTamam});
  final Kutlama kutlama;
  final Animation<double>? salla;
  final VoidCallback? onTamam;

  static String _buyuk(String s) => s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

  @override
  Widget build(BuildContext context) {
    final koyu = Theme.of(context).brightness == Brightness.dark;
    final genis = MediaQuery.sizeOf(context).width >= 600;
    final zemin = koyu ? const Color(0xFF15142E) : Colors.white;
    final metin = koyu ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final govde = koyu ? const Color(0xFFC0C7D8) : const Color(0xFF334155);
    final soluk = koyu ? const Color(0xFF9AA2B8) : const Color(0xFF64748B);
    final ustRenk = koyu ? const Color(0xFFA59CF7) : DogumRenk.mor;
    final hapZemin = koyu ? const Color(0x425443D2) : const Color(0xFFF1F0FF);
    final hapYazi = koyu ? const Color(0xFFC9C3FF) : DogumRenk.mor2;
    final k = kutlama;

    final rozet = Container(
      width: 84,
      height: 84,
      decoration: BoxDecoration(
        gradient: DogumRenk.grad,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [BoxShadow(color: Color(0xB34238B4), blurRadius: 30, spreadRadius: -10, offset: Offset(0, 14))],
      ),
      alignment: Alignment.center,
      child: const CustomPaint(size: Size(46, 46), painter: PastaBoyaci()),
    );

    return Semantics(
      container: true,
      scopesRoute: true,
      explicitChildNodes: true,
      namesRoute: true,
      label: 'Doğum günü kutlaması',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
          Container(
            padding: genis ? const EdgeInsets.fromLTRB(26, 28 + 22, 26, 22) : const EdgeInsets.fromLTRB(18, 24 + 22, 18, 18),
            decoration: BoxDecoration(
              color: zemin,
              borderRadius: BorderRadius.circular(24),
              border: koyu ? Border.all(color: const Color(0xFF2A284F)) : null,
              boxShadow: const [BoxShadow(color: Color(0x8C4238B4), blurRadius: 70, spreadRadius: -20, offset: Offset(0, 30))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                _buyuk(k.ustYazi),
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Poppins', fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 11 * .14, color: ustRenk),
              ),
              const SizedBox(height: 6),
              Text(
                k.baslik,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Poppins', fontSize: genis ? 26 : 22, fontWeight: FontWeight.w700, height: 1.2, color: metin),
              ),
              if (k.yas > 0) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(color: hapZemin, borderRadius: BorderRadius.circular(999)),
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: '${k.yas}', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, height: 1)),
                      const TextSpan(text: '  yaşın kutlu olsun', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ]),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: 'Poppins', color: hapYazi),
                  ),
                ),
              ],
              if (k.mesaj.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: Text(
                      k.mesaj,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'Poppins', fontSize: genis ? 15 : 14, height: 1.6, color: govde),
                    ),
                  ),
                ),
              SizedBox(height: k.imza.isNotEmpty ? 14 : 18),
              if (k.imza.isNotEmpty) ...[
                Text(k.imza, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Poppins', fontSize: 12, color: soluk)),
                const SizedBox(height: 16),
              ],
              _TesekkurDugmesi(onTap: onTamam),
            ]),
          ),
          Positioned(
            // Önizlemede rozet kart dolgusundan 70 px yukarı taşar (dolgu 28 / telefonda 24).
            top: genis ? 28 - 70 : 24 - 70,
            child: ExcludeSemantics(
              child: salla == null
                  ? rozet
                  : AnimatedBuilder(
                      animation: salla!,
                      builder: (_, c) {
                        // -4° → +4° → -4°, yumuşak gidiş-dönüş.
                        final v = math.sin(salla!.value * 2 * math.pi - math.pi / 2);
                        return Transform.rotate(angle: v * 4 * math.pi / 180, child: c);
                      },
                      child: rozet,
                    ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _TesekkurDugmesi extends StatelessWidget {
  const _TesekkurDugmesi({this.onTap});
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: Material(
        borderRadius: BorderRadius.circular(13),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          height: 46,
          decoration: const BoxDecoration(gradient: DogumRenk.grad),
          child: InkWell(
            onTap: onTap,
            child: const Center(
              child: Text('Teşekkürler', style: TextStyle(fontFamily: 'Poppins', fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pasta simgesi (önizlemedeki 48×48 SVG'nin birebir yolu).
class PastaBoyaci extends CustomPainter {
  const PastaBoyaci();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    final cizgi = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final p = Path()
      ..moveTo(8, 40)
      ..lineTo(40, 40)
      ..moveTo(10, 40)
      ..lineTo(10, 28)
      ..arcToPoint(const Offset(14, 24), radius: const Radius.circular(4))
      ..lineTo(34, 24)
      ..arcToPoint(const Offset(38, 28), radius: const Radius.circular(4))
      ..lineTo(38, 40)
      // Krema dalgası
      ..moveTo(10, 31)
      ..cubicTo(13, 33.5, 15, 33.5, 17, 31)
      ..cubicTo(19, 28.5, 21, 28.5, 24, 31)
      ..cubicTo(27, 33.5, 29, 33.5, 31, 31)
      ..cubicTo(33, 28.5, 35, 28.5, 38, 31);
    for (final x in [17.0, 24.0, 31.0]) {
      p
        ..moveTo(x, 24)
        ..lineTo(x, 18);
    }
    canvas.drawPath(p, cizgi);
    final alev = Path();
    for (final x in [17.0, 24.0, 31.0]) {
      alev
        ..moveTo(x, 14)
        ..cubicTo(x - 1.2, 12.6, x - 1.2, 11.2, x, 10)
        ..cubicTo(x + 1.2, 11.2, x + 1.2, 12.6, x, 14)
        ..close();
    }
    canvas.drawPath(alev, Paint()..color = DogumRenk.altin);
    canvas.drawPath(alev, cizgi..color = DogumRenk.altin);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Konfeti parçası. Önizlemedeki kare başı (60 fps) fizik kapalı biçimde:
/// vx her karede ×0,992, vy her karede +g → konum doğrudan süreden hesaplanır.
class _Parca {
  _Parca(this.x0, this.vx, this.vy, this.s, this.r0, this.vr, this.renk, this.yuvarlak);
  final double x0, vx, vy, s, r0, vr; // oransal (genişlik/yükseklik çarpanı)
  final Color renk;
  final bool yuvarlak;

  static List<_Parca> uret(int tohum) {
    final r = math.Random(tohum);
    return List.generate(170, (i) => _Parca(
          .5 + (r.nextDouble() - .5) * .2,
          (r.nextDouble() - .5) * .022,
          -(r.nextDouble() * .022 + .008),
          r.nextDouble() * 10 + 6,
          r.nextDouble() * 6,
          (r.nextDouble() - .5) * .3,
          DogumRenk.konfeti[i % DogumRenk.konfeti.length],
          r.nextDouble() < .3,
        ));
  }
}

class _KonfetiBoyaci extends CustomPainter {
  _KonfetiBoyaci(this.parcalar, this.a) : super(repaint: a);
  final List<_Parca> parcalar;
  final Animation<double> a;

  static const _surtunme = .992;
  static const _g = .00045;

  @override
  void paint(Canvas canvas, Size size) {
    final t = a.value * 5; // saniye
    if (t <= 0 || t >= 5) return;
    final n = t * 60; // kare
    final w = size.width, h = size.height;
    final xCarpan = _surtunme * (1 - math.pow(_surtunme, n)) / (1 - _surtunme);
    // Önizleme 2× tuvalde çiziyordu; parça boyu mantıksal piksele yarıya iner,
    // geniş ekranda biraz büyür.
    final olcek = (math.min(w, h) / 400).clamp(1.0, 1.6) / 2;
    final opaklik = (1 - t / 5).clamp(0.0, 1.0);
    final boya = Paint();
    for (final p in parcalar) {
      final x = p.x0 * w + p.vx * w * xCarpan;
      final y = .55 * h + n * p.vy * h + _g * h * n * (n + 1) / 2;
      if (y > h + 20) continue;
      final s = p.s * olcek;
      boya.color = p.renk.withValues(alpha: opaklik);
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(p.r0 + p.vr * n);
      if (p.yuvarlak) {
        canvas.drawCircle(Offset.zero, s / 2.4, boya);
      } else {
        canvas.drawRect(Rect.fromLTWH(-s / 2, -s / 4, s, s / 2), boya);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _KonfetiBoyaci old) => old.parcalar != parcalar;
}
