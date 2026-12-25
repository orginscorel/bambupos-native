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
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../core/pin_temasi.dart';
import 'giris_sahnesi.dart';
import 'ozel_gun_cizim.dart';
import 'ozel_gun_katmani.dart' show TemaOlcum;
import 'yilbasi_cizim.dart';

/// [kok] altında aranan sahne bileşenleri (GirisZemini'nin bağlamı).
class PinTemaKatmani extends StatefulWidget {
  const PinTemaKatmani({super.key, required this.tema, required this.on, required this.kok});
  final PinTemasi tema;

  /// true → ön katman (ışık, şapka, kart örtüsü); false → arka katman.
  final bool on;
  final BuildContext kok;

  /// Bu sürümde çizicisi olan temalar.
  static bool cizilebilir(PinTemasi t) => t.etkin && (t.gorunum == 'yilbasi' || OzelGunTakimi.tablo.containsKey(t.gorunum));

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
      // 2026-12-25: PIN / kilit ekranı süslemesi animasyon ayarlarından (işletme "Tüm animasyonlar kapalı",
      // Akıcılık / zayıf çizim, işletim sistemi "Hareketi azalt") etkilenmez — yalnız tema durgunsa durur (kullanıcı isteği).
      widget.tema.durgun;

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
    _taneler = OzTaneler();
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

  // ── yeni temalar: tanecikler ──
  OzTaneler _taneler = OzTaneler();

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
    if (_tema.gorunum != 'yilbasi') {
      // ÖZEL GÜN v3 (2026-12-25): yılbaşı dışındaki görünümler (ozel_gun_cizim.dart).
      final tk = OzelGunTakimi.icin(_tema);
      if (tk != null) _OzelGunKilit.ciz(c, s, tk, _on, _taneler, s.ust == null ? const [] : TemaOlcum.dolular(hedef.ust!, this, azamiGen: size.width * .5));
    } else if (_on) {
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
  static double _dongu(double t, double sure, double gecikme, double a, double b, double animsiz) => YilbasiCizim.dongu(t, sure, gecikme, a, b, animsiz);
  static Paint _dolgu(Color c, [double op = 1]) => YilbasiCizim.dolgu(c, op);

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
    YilbasiCizim.kardanAdam(c, aci: s.durgun ? 0 : _dongu(s.t, 5, 0, -3, 3, 0) * math.pi / 180);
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
    YilbasiCizim.kizak(c, op);
    c.restore();
  }

  static void _kartOrtusu(Canvas c, Rect kart) => YilbasiCizim.kartOrtusu(c, kart);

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
    YilbasiCizim.isiklar(c, tel, math.max(12, (34 * sx).round()), r: 7, t: s.t, durgun: s.durgun);
  }

  static void _sapka(Canvas c, Rect logo) => YilbasiCizim.sapka(c, logo.center, logo.width / 2 * .95, kenar: true);
}

/* ═══════════════════════ ÖZEL GÜN v3 (yılbaşı dışı) ═══════════════════════ */

/// motor.js kilitCiz: zincir en üstte (üst çubuk öğelerinin arasındaki boşluklara), tanecikler
/// arkada, gezen çubuk ile kart arasındaki kuşakta, rozet logo dairesinin sağ üstünde, köşe figürü
/// sol altta (cami: kartın altında, arkasında). Dar ekranda (< 760) gezen ve köşe figürü yok.
abstract final class _OzelGunKilit {
  static void ciz(Canvas c, _Sahne s, OzelGunTakimi tk, bool on, OzTaneler taneler, List<Rect> barDolu) {
    final an = OzAn(s.t, s.durgun);
    final k = s.k;
    if (on) {
      if (s.logo != null) OzelGunCizim.rozet(c, tk.rozet, s.logo!, k, an);
      return;
    }
    taneler.guncelle(tk.tane, s.boyut, (tk.yildizli ? 70 : 60) * s.tema.karTaban / 90, an);
    taneler.ciz(c, delik: [if (s.alt != null) s.alt!]);
    final engel = ozBloklar(barDolu);
    OzelGunCizim.zincir(c, tk.zincir, -10, s.w + 10, s.ustBosluk + 2, k, engel, an);
    if (s.dar) return;
    final barAlt = s.ust?.bottom ?? 70;
    final panel = s.panel;
    if (panel != null) {
      var sag = s.w - 16;
      for (final b in barDolu) {
        if (b.left > s.w * .55 && b.left < sag) sag = b.left;
      }
      OzelGunCizim.gezen(c, tk.gezen, panel.left - 160 * k, sag - 230 * k, barAlt + (panel.top - barAlt) / 2 - 2, .9 * k, an);
    }
    final alt = s.alt;
    if (alt == null) return;
    if (tk.kose == 'cami' && panel != null) {
      OzelGunCizim.kose(c, 'cami', panel.center.dx - 70 * .62 * k, alt.top - 2, .95 * k, an);
    } else {
      OzelGunCizim.kose(c, tk.kose, 88 * k, alt.top - 6, k, an);
    }
  }
}
