// PIN EKRANI TEMA KATMANI (2026-12-24) — onaylı önizleme: pin-yilbasi.html.
//
// İki katman, GirisZemini yığınında içeriğin ARKASINDA ve ÖNÜNDE:
//   • arka: kar yağışı, yıldızlar, zemin kar örtüsü, kardan adam, Noel Baba kızağı
//     (kart, tuşlar, yazılar hep bunların üstünde kalır — kar kartın arkasından yağar);
//   • ön:   üst kenarda ışık zinciri, logo dairesinde Noel şapkası, PIN kartının
//     üst kenarında kar örtüsü (yalnız kartın ilk ~12 px'ine iner, başlığa taşmaz).
// Konumlar sahnedeki gerçek bileşenlerden (yuvarlak logo, beyaz panel, alt çubuk)
// her karede ölçülür; önizlemenin 1366×768 koordinatları yalnız oran içindir.
// Katman dokunma almaz (IgnorePointer). Durağan kipte (animasyonlar kapalı, zayıf
// Windows çizimi, sistem "hareketi azalt", işletme ayarı) kar sabit, ışık sabit,
// kızak gizli. Dar ekranda (< 760) kardan adam ve kızak gizli.
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../core/animasyonsuz.dart';
import '../core/cizim_modu.dart';
import '../core/pin_temasi.dart';
import 'giris_sahnesi.dart';

/// [kok] altında aranan sahne bileşenleri (GirisZemini'nin bağlamı).
class PinTemaKatmani extends StatefulWidget {
  const PinTemaKatmani({super.key, required this.tema, required this.on, required this.kok});
  final PinTemasi tema;

  /// true → ön katman (ışık, şapka, kart örtüsü); false → arka katman.
  final bool on;
  final BuildContext kok;

  /// Bu sürümde çizicisi olan temalar.
  static bool cizilebilir(PinTemasi t) => t.etkin && t.tema == 'yilbasi';

  @override
  State<PinTemaKatmani> createState() => _PinTemaKatmaniState();
}

class _PinTemaKatmaniState extends State<PinTemaKatmani> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((e) => _zaman.value = e.inMicroseconds / 1e6);
  final _zaman = ValueNotifier<double>(0);
  final _hedef = _Hedefler();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ayarla();
  }

  @override
  void didUpdateWidget(PinTemaKatmani eski) {
    super.didUpdateWidget(eski);
    _ayarla();
  }

  bool get _durgun =>
      widget.tema.durgun || Animasyonsuz.of(context) || MediaQuery.disableAnimationsOf(context) || CizimModu.zayif;

  void _ayarla() {
    final d = _durgun;
    if (d && _ticker.isActive) _ticker.stop();
    if (!d && !_ticker.isActive) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _zaman.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Katman(
        tema: widget.tema,
        on: widget.on,
        durgun: _durgun,
        ustBosluk: MediaQuery.paddingOf(context).top,
        zaman: _zaman,
        hedef: _hedef..kok = widget.kok,
      );
}

/// Sahnedeki bileşenlerin RenderBox'ları (öğe ağacında tür ile bulunur; ağaç değişmez).
class _Hedefler {
  BuildContext? kok;
  RenderBox? logo, panel, alt, ust;
  int _sonArama = -1;

  bool get _tamam => [logo, panel, alt].every((b) => b != null && b.attached);

  void ara({bool zorla = false}) {
    final k = kok;
    if (k == null || !k.mounted) return;
    final simdi = DateTime.now().millisecondsSinceEpoch;
    if (!zorla && _tamam) return;
    if (!zorla && simdi - _sonArama < 400) return;
    _sonArama = simdi;
    logo = panel = alt = ust = null;
    void gez(Element e) {
      final w = e.widget;
      if (logo == null && w is YuvarlakIsletmeLogosu) logo = e.findRenderObject() as RenderBox?;
      if (panel == null && w is GirisPaneli) panel = e.findRenderObject() as RenderBox?;
      if (alt == null && w is GirisAltCubuk) alt = e.findRenderObject() as RenderBox?;
      if (ust == null && w is GirisUstCubuk) ust = e.findRenderObject() as RenderBox?;
      if (logo != null && panel != null && alt != null && ust != null) return;
      e.visitChildElements(gez);
    }

    (k as Element).visitChildElements(gez);
  }

  Rect? rect(RenderBox? b, RenderBox hedef) {
    if (b == null || !b.attached || !b.hasSize) return null;
    try {
      return MatrixUtils.transformRect(b.getTransformTo(hedef), Offset.zero & b.size);
    } catch (_) {
      return null;
    }
  }
}

class _Katman extends LeafRenderObjectWidget {
  const _Katman({required this.tema, required this.on, required this.durgun, required this.ustBosluk, required this.zaman, required this.hedef});
  final PinTemasi tema;
  final bool on, durgun;
  final double ustBosluk;
  final ValueNotifier<double> zaman;
  final _Hedefler hedef;

  @override
  RenderObject createRenderObject(BuildContext context) => _KatmanKutusu(tema, on, durgun, ustBosluk, zaman, hedef);

  @override
  void updateRenderObject(BuildContext context, _KatmanKutusu r) => r
    ..tema = tema
    ..on = on
    ..durgun = durgun
    ..ustBosluk = ustBosluk
    ..zaman = zaman
    ..hedef = hedef;
}

class _KatmanKutusu extends RenderBox {
  _KatmanKutusu(this._tema, this._on, this._durgun, this._ustBosluk, this._zaman, this.hedef);

  PinTemasi _tema;
  set tema(PinTemasi v) {
    if (v == _tema) return;
    _tema = v;
    _kar = null;
    markNeedsPaint();
  }

  bool _on;
  set on(bool v) {
    if (v == _on) return;
    _on = v;
    markNeedsPaint();
  }

  bool _durgun;
  set durgun(bool v) {
    if (v == _durgun) return;
    _durgun = v;
    markNeedsPaint();
  }

  double _ustBosluk;
  set ustBosluk(double v) {
    if (v == _ustBosluk) return;
    _ustBosluk = v;
    markNeedsPaint();
  }

  ValueNotifier<double> _zaman;
  set zaman(ValueNotifier<double> v) {
    if (identical(v, _zaman)) return;
    if (attached) _zaman.removeListener(markNeedsPaint);
    _zaman = v;
    if (attached) _zaman.addListener(markNeedsPaint);
  }

  _Hedefler hedef;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints c) => c.biggest;

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _zaman.addListener(markNeedsPaint);
    _kareSonu();
  }

  @override
  void detach() {
    _zaman.removeListener(markNeedsPaint);
    super.detach();
  }

  /// Her kare sonunda hedef konumları değiştiyse (kaydırma, yeniden düzen, logo
  /// yüklendi) yeniden boyar; değişmediyse kare istemez.
  String _imza = '';
  bool _kayitli = false;
  void _kareSonu() {
    if (_kayitli) return;
    _kayitli = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _kayitli = false;
      if (!attached) return;
      hedef.ara();
      final i = _imzaHesapla();
      if (i != _imza) markNeedsPaint();
      _kareSonu();
    });
  }

  String _imzaHesapla() => [hedef.rect(hedef.logo, this), hedef.rect(hedef.panel, this), hedef.rect(hedef.alt, this), hedef.rect(hedef.ust, this), size]
      .map((r) => r.toString())
      .join('|');

  // ── kar ──
  List<_Tane>? _kar;
  Size _karBoyut = Size.zero;
  double _sonZaman = -1;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!hasSize || size.isEmpty) return;
    _imza = _imzaHesapla();
    final c = context.canvas;
    c.save();
    c.translate(offset.dx, offset.dy);
    c.clipRect(Offset.zero & size);
    final s = _Sahne(
      boyut: size,
      t: _durgun ? 0 : _zaman.value,
      durgun: _durgun,
      tema: _tema,
      ustBosluk: _ustBosluk,
      logo: hedef.rect(hedef.logo, this),
      panel: hedef.rect(hedef.panel, this),
      alt: hedef.rect(hedef.alt, this),
      ust: hedef.rect(hedef.ust, this),
    );
    if (_on) {
      _YilbasiCizici.on(c, s);
    } else {
      _karGuncelle(s);
      _YilbasiCizici.arka(c, s, _kar ?? const []);
    }
    c.restore();
    _kareSonu();
  }

  void _karGuncelle(_Sahne s) {
    if (!_tema.oge('kar')) {
      _kar = null;
      return;
    }
    final w = size.width, h = size.height;
    final hedefSayi = (_tema.karTaban * (w * h) / (1366 * 768)).round().clamp(12, 220);
    if (_kar == null || _karBoyut != size) {
      final eski = _kar;
      final ox = _karBoyut.width, oy = _karBoyut.height;
      final r = math.Random(7);
      _kar = eski != null && ox > 0 && oy > 0
          ? [for (final t in eski) t..x = t.x * w / ox..y = t.y * h / oy]
          : [for (var i = 0; i < hedefSayi; i++) _Tane.yeni(r, w, h)];
      _karBoyut = size;
    }
    final k = _kar!;
    final r = math.Random();
    while (k.length < hedefSayi) {
      k.add(_Tane.yeni(r, w, h));
    }
    if (k.length > hedefSayi) k.length = hedefSayi;
    if (_durgun) {
      _sonZaman = -1;
      return;
    }
    // Önizleme kare başına ilerler (60 kare/sn); burada gerçek süreyle.
    final dt = _sonZaman < 0 ? 0.0 : ((s.t - _sonZaman) * 60).clamp(0.0, 4.0);
    _sonZaman = s.t;
    for (final t in k) {
      t.y += t.v * dt;
      t.s += .012 * dt;
      t.x += math.sin(t.s) * .45 * dt;
      if (t.y > h + 2) {
        final y = _Tane.yeni(r, w, h);
        t
          ..x = y.x
          ..y = -6
          ..r = y.r
          ..v = y.v
          ..s = y.s
          ..a = y.a;
      }
    }
  }
}

class _Tane {
  _Tane(this.x, this.y, this.r, this.v, this.s, this.a);
  double x, y, r, v, s, a;

  static _Tane yeni(math.Random r, double w, double h) =>
      _Tane(r.nextDouble() * w, r.nextDouble() * h, 1.2 + r.nextDouble() * 3.2, .35 + r.nextDouble() * 1.1, r.nextDouble() * 6.28, .55 + r.nextDouble() * .45);
}

class _Sahne {
  _Sahne({required this.boyut, required this.t, required this.durgun, required this.tema, required this.ustBosluk, this.logo, this.panel, this.alt, this.ust});
  final Size boyut;
  final double t;
  final bool durgun;
  final PinTemasi tema;
  final double ustBosluk;
  final Rect? logo, panel, alt, ust;

  double get w => boyut.width;
  double get h => boyut.height;
  bool get dar => w < 760;

  /// Öğe ölçeği (önizleme 1366×768'de 1).
  double get k => math.min(w / 1366, h / 768).clamp(.62, 1.3).toDouble();
}

/* ═══════════════════════ YILBAŞI ═══════════════════════ */

abstract final class _YilbasiCizici {
  static const _kb1 = Color(0xFFFFFFFF), _kb2 = Color(0xFFDFE6F7);
  static const _isikRenk = [Color(0xFFFF4D5E), Color(0xFFFFD34D), Color(0xFF3DDC84), Color(0xFF4DB8FF), Color(0xFFFF8A3D)];

  // CSS ease-in-out (cubic-bezier(.42,0,.58,1)).
  static double _eio(double x) => Curves.easeInOut.transform(x.clamp(0.0, 1.0));

  /// İki karelik döngü (0%=a, 50%=b, 100%=a), her yarıda ease-in-out; gecikmeden önce animasyonsuz değer.
  static double _dongu(double t, double sure, double gecikme, double a, double b, double animsiz) {
    if (t < gecikme) return animsiz;
    final p = ((t - gecikme) % sure) / sure;
    return p < .5 ? ui.lerpDouble(a, b, _eio(p / .5))! : ui.lerpDouble(b, a, _eio((p - .5) / .5))!;
  }

  static Paint _dolgu(Color c, [double op = 1]) => Paint()
    ..isAntiAlias = true
    ..color = c.withValues(alpha: c.a * op);

  /// SVG radialGradient (objectBoundingBox cx .35 cy .3 r .8) — kardan adam topları ve kart örtüsü.
  static Paint _kbBoya(Rect b) {
    // translate(c) · scale(1, s) · translate(-c) — sütun öncelikli; eski Flutter (Win7 3.19) ile uyumlu.
    final s = b.width == 0 ? 1.0 : b.height / b.width;
    final cy = b.top + b.height * .3;
    final m = Float64List.fromList(<double>[1, 0, 0, 0, 0, s, 0, 0, 0, 0, 1, 0, 0, cy - s * cy, 0, 1]);
    return Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.radial(Offset(b.left + b.width * .35, b.top + b.height * .3), b.width * .8, const [_kb1, _kb2], null, TileMode.clamp, m);
  }

  // ── ARKA ──
  static void arka(Canvas c, _Sahne s, List<_Tane> kar) {
    final tm = s.tema;
    // kar (kartın arkasından)
    if (tm.oge('kar')) {
      final p = Paint()..isAntiAlias = true;
      // Alt künye satırında tane çizilmez (yazının yanında nokta gibi durmasın).
      final alt = s.alt;
      for (final t in kar) {
        if (alt != null && t.y > alt.top && t.y < alt.bottom) continue;
        p.color = Color.fromRGBO(255, 255, 255, t.a);
        c.drawCircle(Offset(t.x, t.y), t.r, p);
      }
    }
    _yildizlar(c, s);
    if (tm.oge('ortu')) _zemin(c, s);
    // Dar ekranda üst çubuk sıkışık: ışıklar yazıların ARKASINDA kalır.
    if (tm.oge('isik') && s.dar) _isiklar(c, s);
    if (tm.oge('kardan') && !s.dar) _kardanAdam(c, s);
    if (tm.oge('noel') && !s.dar && !s.durgun) _kizak(c, s);
  }

  // ── ÖN ──
  static void on(Canvas c, _Sahne s) {
    final tm = s.tema;
    if (tm.oge('ortu') && s.panel != null) _kartOrtusu(c, s.panel!);
    if (tm.oge('isik') && !s.dar) _isiklar(c, s);
    if (tm.oge('sapka') && s.logo != null) _sapka(c, s.logo!);
  }

  static void _yildizlar(Canvas c, _Sahne s) {
    const yer = [Offset(120, 150), Offset(470, 120), Offset(560, 250), Offset(60, 420), Offset(520, 620), Offset(250, 170)];
    final boya = _dolgu(const Color(0xFFFFF6CF));
    final engel = [if (s.panel != null) s.panel!.inflate(14), if (s.logo != null) s.logo!.inflate(10)];
    for (var i = 0; i < yer.length; i++) {
      final m = Offset(yer[i].dx * s.w / 1366, yer[i].dy * s.h / 768);
      if (engel.any((r) => r.contains(m))) continue;
      final op = s.durgun ? 1.0 : _dongu(s.t, 3.2, i * .55, .15, 1, 1);
      final sc = s.durgun ? 1.0 : _dongu(s.t, 3.2, i * .55, .6, 1, 1);
      final r = 7 * s.k * sc;
      final ic = 1.6 * s.k * sc;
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
      c.drawPath(p, boya..color = Color.fromRGBO(255, 246, 207, op));
    }
  }

  static void _zemin(Canvas c, _Sahne s) {
    final h = s.h;
    // Örtü alt künye yazısının altında kalır (GirisAltCubuk alt boşluğu: dar 8, geniş 14 px).
    final alt = s.alt;
    final bos = alt == null ? 19.0 : h - (alt.bottom - (s.w < 600 ? 8 : 14));
    final o = ((bos - 1).clamp(6.0, 19.0)) / 19;
    final p = Path()
      ..moveTo(0, h)
      ..lineTo(0, h - 11 * o);
    var i = 0;
    for (double x = 0; x <= s.w; x += 46, i++) {
      p.quadraticBezierTo(x + 23, h - (19 - (i % 3) * 2) * o, x + 46, h - 11 * o);
    }
    p
      ..lineTo(s.w, h)
      ..close();
    c.drawPath(p, _dolgu(Colors.white, .92));
  }

  static void _kardanAdam(Canvas c, _Sahne s) {
    final k = s.k;
    final altUst = s.alt?.top ?? (s.h - 40);
    final by = altUst - 28 * k;
    final bx = math.max(95 * k, 66 * k);
    final ustSinir = (s.ust?.bottom ?? 70) + 10;
    if (by - 198 * k < ustSinir) return;
    c.save();
    c.translate(bx, by);
    c.scale(k);
    if (!s.durgun) {
      final aci = _dongu(s.t, 5, 0, -3, 3, 0) * math.pi / 180;
      c.translate(0, 7);
      c.rotate(aci);
      c.translate(0, -7);
    }
    c.drawOval(Rect.fromCenter(center: const Offset(0, -2), width: 112, height: 18), _dolgu(Colors.white, .9));
    for (final (y, r) in const [(-40.0, 40.0), (-104.0, 29.0), (-151.0, 21.0)]) {
      c.drawCircle(Offset(0, y), r, _kbBoya(Rect.fromCircle(center: Offset(0, y), radius: r)));
    }
    c.drawPath(
        Path()
          ..moveTo(-22, -124)
          ..quadraticBezierTo(0, -114, 22, -124)
          ..lineTo(24, -116)
          ..quadraticBezierTo(0, -106, -24, -116)
          ..close(),
        _dolgu(const Color(0xFFE8394A)));
    c.drawPath(
        Path()
          ..moveTo(14, -120)
          ..lineTo(24, -94)
          ..lineTo(12, -92)
          ..close(),
        _dolgu(const Color(0xFFC22A3A)));
    const koyu = Color(0xFF1D1F2E);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-24, -170, 48, 6), const Radius.circular(2)), _dolgu(koyu));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-15, -198, 30, 30), const Radius.circular(3)), _dolgu(koyu));
    c.drawRect(const Rect.fromLTWH(-15, -178, 30, 5), _dolgu(const Color(0xFFE8394A)));
    c.drawCircle(const Offset(-7, -155), 2.6, _dolgu(koyu));
    c.drawCircle(const Offset(7, -155), 2.6, _dolgu(koyu));
    c.drawPath(
        Path()
          ..moveTo(0, -150)
          ..lineTo(20, -146)
          ..lineTo(0, -144)
          ..close(),
        _dolgu(const Color(0xFFFF8A2B)));
    for (final y in const [-96.0, -108.0, -84.0]) {
      c.drawCircle(Offset(0, y), 2.8, _dolgu(koyu));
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
    c.restore();
  }

  static void _kizak(Canvas c, _Sahne s) {
    // 18 sn döngü: %0–48 soldan sağa geçiş (%6'ya dek belirir, %42'den sonra söner), sonra boş gök.
    final p = (s.t % 18) / 18;
    if (p >= .48) return;
    final op = p < .06 ? p / .06 : (p > .42 ? (1 - (p - .42) / .06) : 1.0);
    final k = s.k;
    final sx = s.w / 1366, sy = s.h / 768;
    final tx = ui.lerpDouble(-260 * k, 640 * sx, p / .48)!;
    final ty = 120 * sy + ui.lerpDouble(40, -10, p / .48)! * k;
    // Logonun üstünde kalsın; yer yoksa çizme.
    final ust = (s.ust?.bottom ?? 60) + 40 * k;
    final altSinir = (s.logo?.top ?? s.h) - 30 * k;
    final y = ty.clamp(ust, math.max(ust, altSinir)).toDouble();
    if (y + 24 * k > altSinir && s.logo != null) return;
    c.save();
    // Yalnız sol gökyüzü: kart hizasının solunda.
    if (s.panel != null) c.clipRect(Rect.fromLTRB(0, 0, s.panel!.left - 12, s.h));
    c.translate(tx, y);
    c.scale(k);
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
        _dolgu(const Color(0xFFE8394A), op));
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
    c.drawCircle(const Offset(30, -18), 10, _dolgu(const Color(0xFFF2C9A6), op));
    c.drawPath(
        Path()
          ..moveTo(20, -22)
          ..quadraticBezierTo(30, -40, 44, -24)
          ..close(),
        _dolgu(const Color(0xFFE8394A), op));
    c.drawCircle(const Offset(46, -26), 3.5, _dolgu(Colors.white, op));
    c.drawPath(
        Path()
          ..moveTo(21, -14)
          ..quadraticBezierTo(30, 0, 39, -14)
          ..close(),
        _dolgu(Colors.white, op));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4, -20, 16, 14), const Radius.circular(3)), _dolgu(const Color(0xFF3DDC84), op));
    c.restore();
  }

  static void _kartOrtusu(Canvas c, Rect kart) {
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
    c.drawPath(p, _kbBoya(p.getBounds()));
    c.drawPath(
        p,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFFC9D3EE));
  }

  static void _isiklar(Canvas c, _Sahne s) {
    final sx = s.w / 1366;
    final oy = s.ustBosluk;
    final sark = s.dar ? 16.0 : 30.0;
    final tel = Path()
      ..moveTo(-10 * sx, oy + 3)
      ..quadraticBezierTo(170 * sx, oy + sark, 341 * sx, oy + 4)
      ..quadraticBezierTo(512 * sx, oy + sark, 683 * sx, oy + 4)
      ..quadraticBezierTo(854 * sx, oy + sark, 1024 * sx, oy + 4)
      ..quadraticBezierTo(1195 * sx, oy + sark, 1376 * sx, oy + 3);
    c.drawPath(
        tel,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = const Color(0xFF1F5137));
    final metrik = tel.computeMetrics().toList();
    final toplam = metrik.fold<double>(0, (a, m) => a + m.length);
    final n = math.max(12, (34 * sx).round());
    final parla = Paint()
      ..isAntiAlias = true
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2);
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
      final renk = _isikRenk[i % 5];
      final op = s.durgun ? 1.0 : _dongu(s.t, 1.6, (i * .37) % 1.6, 1, .25, 1);
      final x = nokta.dx, y = nokta.dy;
      c.drawCircle(Offset(x, y + 8), 7, parla..color = renk.withValues(alpha: .85 * op));
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 2.5, y, 5, 4), const Radius.circular(1)), govde..color = const Color(0xFF2B3B30).withValues(alpha: op));
      c.drawOval(Rect.fromCenter(center: Offset(x, y + 8), width: 7.2, height: 10), govde..color = renk.withValues(alpha: op));
      c.drawOval(Rect.fromCenter(center: Offset(x - 1.1, y + 6.2), width: 2, height: 3.2), govde..color = Colors.white.withValues(alpha: .7 * op));
    }
  }

  static void _sapka(Canvas c, Rect logo) {
    final r = logo.width / 2 * .95;
    final m = logo.center;
    c.save();
    c.translate(m.dx + r * .12, m.dy - r * .9);
    c.rotate(16 * math.pi / 180);
    c.scale(r / 68);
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
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-54, 2, 104, 18), const Radius.circular(9)), _dolgu(Colors.white));
    c.drawCircle(const Offset(70, -10), 11, _dolgu(Colors.white));
    c.restore();
  }
}
