import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/cizim_modu.dart';
import '../core/durum.dart';
import '../core/modeller.dart';
import '../app/dokun.dart';

/// DOĞUM GÜNÜ KUTLAMASI (1.2.178, onaylı görsel /root/work/dogum-gunu/onizleme.html).
/// PIN ekranı girişi kabul edince — o gün ilk girişte sunucu `dogum_gunu.kutla:true`
/// döner — bütün uygulamanın üstünde karartma + kart + 5 sn konfeti.
/// "Teşekkürler" ile ya da 12 sn sonra kendiliğinden kapanır.
///
/// Akıcılık (1.2.148): konfeti tek CustomPainter; zayıf Windows'ta az parça ve
/// OrtamDongusu kare sınırı (20/30 kare); 'hafif' çizim modunda ya da cihazda
/// "animasyonları azalt" açıkken konfeti ve sallanma YOK, kart doğrudan belirir.
/// Saydamlık katmanı (FadeTransition) yok: kart yalnız ölçek/kayma.
class DogumGunuKatmani extends StatelessWidget {
  const DogumGunuKatmani({super.key, required this.durum});
  final UygulamaDurumu durum;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DogumGunu?>(
        valueListenable: durum.dogumGunu,
        builder: (context, k, _) => k == null
            ? const SizedBox.shrink()
            : Positioned.fill(
                child: DogumGunuKutlamasi(key: ObjectKey(k), kutlama: k, kapat: () => durum.dogumGunu.value = null),
              ),
      );
}

/// Tam ekran kutlama (karartma + kart + konfeti). Kendi başına da çizilebilir.
class DogumGunuKutlamasi extends StatefulWidget {
  const DogumGunuKutlamasi({super.key, required this.kutlama, required this.kapat, this.konfetiCiz = true});
  final DogumGunu kutlama;
  final VoidCallback kapat;

  /// Testler/görüntüler: konfetiyi kapatabilir.
  final bool konfetiCiz;

  static const otomatikKapanis = Duration(seconds: 12);
  static const konfetiSuresi = Duration(seconds: 5);

  @override
  State<DogumGunuKutlamasi> createState() => _DogumGunuKutlamasiState();
}

class _DogumGunuKutlamasiState extends State<DogumGunuKutlamasi> with TickerProviderStateMixin {
  late final AnimationController _giris = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  late final AnimationController _salla = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  late final AnimationController _konfeti = AnimationController(vsync: this, duration: DogumGunuKutlamasi.konfetiSuresi);
  late final OrtamDongusu _sallaDongu = OrtamDongusu(_salla, gidisDonus: true);
  Timer? _otomatik;
  Timer? _konfetiKare;
  Timer? _sallaBasla;
  List<_Parca> _parcalar = const [];
  bool _konfetiBitti = false;
  bool _kapaniyor = false;
  bool _basladi = false;

  @override
  void initState() {
    super.initState();
    _otomatik = Timer(DogumGunuKutlamasi.otomatikKapanis, _kapat);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_basladi) return;
    _basladi = true;
    final sakin = Hareket.kapali(context);
    if (sakin) {
      _giris.value = 1;
      _konfetiBitti = true;
      return;
    }
    _giris.forward();
    _sallaBasla = Timer(const Duration(milliseconds: 600), () {
      if (mounted && !_kapaniyor) _sallaDongu.baslat();
    });
    if (!widget.konfetiCiz) {
      _konfetiBitti = true;
      return;
    }
    // Zayıf cihazda az parça; Windows'ta orta.
    final adet = CizimModu.zayif ? 70 : (OrtamDongusu.kare != null ? 120 : 170);
    final r = math.Random();
    _parcalar = List.generate(adet, (i) => _Parca.rastgele(r, i));
    final kare = OrtamDongusu.kare;
    if (kare == null) {
      _konfeti.forward().whenComplete(_konfetiSon);
    } else {
      // Kare sınırlı: her karede tüm pencere rasterlanır (zayıf Windows).
      final sw = Stopwatch()..start();
      final toplam = DogumGunuKutlamasi.konfetiSuresi.inMicroseconds;
      _konfetiKare = Timer.periodic(Duration(milliseconds: 1000 ~/ kare), (t) {
        final v = sw.elapsedMicroseconds / toplam;
        if (v >= 1) {
          t.cancel();
          _konfetiSon();
        } else {
          _konfeti.value = v;
        }
      });
    }
  }

  void _konfetiSon() {
    if (mounted) setState(() => _konfetiBitti = true);
  }

  Future<void> _kapat() async {
    if (_kapaniyor || !mounted) return;
    _kapaniyor = true;
    _otomatik?.cancel();
    _sallaDongu.durdur();
    if (!Hareket.kapali(context)) {
      await _giris.animateBack(0, duration: const Duration(milliseconds: 220), curve: Curves.easeIn);
    }
    widget.kapat();
  }

  @override
  void dispose() {
    _otomatik?.cancel();
    _konfetiKare?.cancel();
    _sallaBasla?.cancel();
    _sallaDongu.durdur();
    _giris.dispose();
    _salla.dispose();
    _konfeti.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bulaniklik = !CizimModu.zayif && OrtamDongusu.kare == null;
    final perde = AnimatedBuilder(
      animation: _giris,
      builder: (_, _) => ColoredBox(
        color: const Color(0xFF0F172A).withValues(alpha: .42 * Curves.easeOut.transform(_giris.value.clamp(0.0, 1.0))),
        child: const SizedBox.expand(),
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: Stack(fit: StackFit.expand, children: [
        // Arkadaki ekrana dokunma geçmez (pencere açıkken kasa işlemi yapılmasın).
        GestureDetector(behavior: HitTestBehavior.opaque, onTap: () {}, child: perde),
        if (bulaniklik)
          IgnorePointer(
            child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3), child: const SizedBox.expand()),
          ),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 58, 16, 16),
              child: AnimatedBuilder(
                animation: _giris,
                builder: (_, child) {
                  final v = _kapaniyor
                      ? Curves.easeIn.transform(_giris.value)
                      : const Cubic(.2, 1.4, .4, 1).transform(_giris.value);
                  final olcek = _kapaniyor ? .85 + .15 * v : .7 + .3 * v;
                  return Transform.translate(
                    offset: Offset(0, 20 * (1 - v)),
                    child: Transform.scale(scale: olcek, child: _kapaniyor && _giris.value < .05 ? const SizedBox.shrink() : child),
                  );
                },
                child: RepaintBoundary(child: _Kart(kutlama: widget.kutlama, salla: _salla, tamam: _kapat)),
              ),
            ),
          ),
        ),
        if (!_konfetiBitti && _parcalar.isNotEmpty)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: KonfetiBoyaci(_parcalar, _konfeti), size: Size.infinite),
            ),
          ),
      ]),
    );
  }
}

class _Kart extends StatelessWidget {
  const _Kart({required this.kutlama, required this.salla, required this.tamam});
  final DogumGunu kutlama;
  final Animation<double> salla;
  final VoidCallback tamam;

  static const _mor = Color(0xFF6D64E8);
  static const _morKoyu = Color(0xFF4238B4);
  static const _degrade = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_mor, _morKoyu]);

  @override
  Widget build(BuildContext context) {
    final koyu = koyuTema.value;
    final dar = MediaQuery.sizeOf(context).width < 600;
    final k = kutlama;
    const yazi = 'Poppins';
    return Semantics(
      container: true,
      label: 'Doğum günü kutlaması',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
          Container(
            key: const ValueKey('dogum-gunu-kart'),
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(dar ? 18 : 26, 50, dar ? 18 : 26, dar ? 18 : 22),
            decoration: BoxDecoration(
              color: koyu ? Renk.yuzey : Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: koyu ? Border.all(color: Renk.cizgi) : null,
              boxShadow: const [BoxShadow(color: Color(0x8C4238B4), offset: Offset(0, 30), blurRadius: 70, spreadRadius: -20)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                k.ustYazi.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase(),
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: yazi, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.5, color: koyu ? const Color(0xFF9B92FF) : _mor),
              ),
              const SizedBox(height: 6),
              Text(
                k.baslik,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: yazi, fontSize: dar ? 22 : 26, height: 1.2, fontWeight: FontWeight.w700, color: koyu ? Renk.yazi : const Color(0xFF0F172A)),
              ),
              if (k.yas != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('dogum-gunu-yas'),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(color: koyu ? Renk.markaAcik : const Color(0xFFF1F0FF), borderRadius: BorderRadius.circular(999)),
                  child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                    Text('${k.yas}',
                        style: TextStyle(fontFamily: yazi, fontSize: 30, height: 1, fontWeight: FontWeight.w700, color: koyu ? const Color(0xFFB0A9FF) : _morKoyu)),
                    const SizedBox(width: 6),
                    Text('yaşın kutlu olsun',
                        style: TextStyle(fontFamily: yazi, fontSize: 13, fontWeight: FontWeight.w600, color: koyu ? const Color(0xFFB0A9FF) : _morKoyu)),
                  ]),
                ),
              ],
              if (k.mesaj.isNotEmpty) ...[
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: Text(
                    k.mesaj,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: yazi, fontSize: dar ? 14 : 15, height: 1.6, color: koyu ? Renk.ikinci : const Color(0xFF334155)),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              if (k.imza.isNotEmpty) ...[
                Text(k.imza, textAlign: TextAlign.center, style: TextStyle(fontFamily: yazi, fontSize: 12, color: koyu ? Renk.soluk : const Color(0xFF64748B))),
                const SizedBox(height: 16),
              ],
              SizedBox(
                width: double.infinity,
                height: 46,
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: _degrade, borderRadius: BorderRadius.circular(13)),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Dokun(
                      key: const ValueKey('dogum-gunu-tamam'),
                      borderRadius: BorderRadius.circular(13),
                      onTap: tamam,
                      child: const Center(
                        child: Text('Teşekkürler', style: TextStyle(fontFamily: yazi, fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          // Pasta rozeti kartın üstünden taşar (web: margin -70px).
          Positioned(
            top: -42,
            child: AnimatedBuilder(
              animation: salla,
              builder: (_, child) => Transform.rotate(angle: (-4 + 8 * Curves.easeInOut.transform(salla.value)) * math.pi / 180, child: child),
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  gradient: _degrade,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const [BoxShadow(color: Color(0xB34238B4), offset: Offset(0, 14), blurRadius: 30, spreadRadius: -10)],
                ),
                alignment: Alignment.center,
                child: const CustomPaint(size: Size(46, 46), painter: PastaBoyaci()),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Pasta simgesi (onaylı SVG, 48×48 görünüm kutusu): beyaz çizgi, altın alevler.
class PastaBoyaci extends CustomPainter {
  const PastaBoyaci();

  @override
  void paint(Canvas canvas, Size size) {
    final o = size.width / 48;
    canvas.save();
    canvas.scale(o);
    final cizgi = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.white;
    final govde = Path()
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
    for (final x in const [17.0, 24.0, 31.0]) {
      govde
        ..moveTo(x, 24)
        ..lineTo(x, 18);
    }
    canvas.drawPath(govde, cizgi);
    final alev = Path();
    for (final x in const [17.0, 24.0, 31.0]) {
      alev
        ..moveTo(x, 14)
        ..cubicTo(x - 1.2, 12.6, x - 1.2, 11.2, x, 10)
        ..cubicTo(x + 1.2, 11.2, x + 1.2, 12.6, x, 14)
        ..close();
    }
    const altin = Color(0xFFF5B942);
    canvas.drawPath(alev, Paint()..color = altin);
    canvas.drawPath(alev, cizgi..color = altin);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant PastaBoyaci oldDelegate) => false;
}

/// Tek konfeti parçası; konum kapalı biçimde (kare hızından bağımsız) hesaplanır.
/// Ölçüler ekranın oranı: web'deki 60 kare/sn adım fiziğinin aynısı.
class _Parca {
  _Parca(this.x0, this.vx, this.vy, this.boy, this.aci, this.donus, this.renk, this.yuvarlak);
  final double x0; // genişlik oranı
  final double vx; // genişlik oranı / kare
  final double vy; // yükseklik oranı / kare
  final double boy; // mantıksal piksel
  final double aci;
  final double donus;
  final Color renk;
  final bool yuvarlak;

  static const _renkler = [
    Color(0xFF6D64E8), Color(0xFF4238B4), Color(0xFFF5B942), Color(0xFFFF6B8B), Color(0xFF34D399), Color(0xFF38BDF8), Color(0xFFFFFFFF),
  ];

  factory _Parca.rastgele(math.Random r, int i) => _Parca(
        .5 + (r.nextDouble() - .5) * .2,
        (r.nextDouble() - .5) * .022,
        -(r.nextDouble() * .022 + .008),
        r.nextDouble() * 7 + 5,
        r.nextDouble() * 6,
        (r.nextDouble() - .5) * .3,
        _renkler[i % _renkler.length],
        r.nextDouble() < .3,
      );
}

/// Konfeti boyacısı: tek tuval, parça başına bir dikdörtgen/daire; 5 sn'de söner.
class KonfetiBoyaci extends CustomPainter {
  KonfetiBoyaci(this._parcalar, this._t) : super(repaint: _t);
  final List<_Parca> _parcalar;
  final Animation<double> _t;

  static const _yercekimi = .00045; // yükseklik oranı / kare²
  static const _surtunme = .992;

  @override
  void paint(Canvas canvas, Size size) {
    final sn = _t.value * DogumGunuKutlamasi.konfetiSuresi.inMilliseconds / 1000;
    final n = sn * 60; // web adımı: kare sayısı
    final saydam = (1 - sn / 5).clamp(0.0, 1.0);
    if (saydam <= 0) return;
    final w = size.width, h = size.height;
    final suruklenme = (1 - math.pow(_surtunme, n)) / (1 - _surtunme);
    final dusus = _yercekimi * n * (n + 1) / 2;
    final boya = Paint();
    for (final p in _parcalar) {
      final x = (p.x0 + p.vx * suruklenme) * w;
      final y = (.55 + p.vy * n + dusus) * h;
      if (y > h + 20 || x < -20 || x > w + 20) continue;
      boya.color = p.renk.withValues(alpha: saydam);
      if (p.yuvarlak) {
        canvas.drawCircle(Offset(x, y), p.boy / 2.4, boya);
      } else {
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(p.aci + p.donus * n);
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: p.boy, height: p.boy / 2), boya);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant KonfetiBoyaci oldDelegate) => oldDelegate._parcalar != _parcalar;
}
