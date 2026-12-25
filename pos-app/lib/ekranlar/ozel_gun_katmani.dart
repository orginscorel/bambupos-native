// ÖZEL GÜN TEMASI — MÜŞTERİ EKRANI + ÜST BÖLÜM / ALT ŞERİT (2026-12-24).
//
// Onaylı önizleme: yilbasi-ekranlar.html (müşteri ekranı) + yb-katman.js (üst/alt bölüm,
// gerçek öğeleri ölçen katman). Kurallar:
//  • Katmanlar dokunma almaz (IgnorePointer), varlık resmi yok (yilbasi_cizim.dart).
//  • Tema standartken hiçbir şey eklenmez ([OzelGunSerit] çocuğu aynen döndürür).
//  • Üst bölüm: ince ışık zinciri; panel üst çubuğunun alt kenarında ince kar; tezgâhta arama
//    kutusu üstünde kar; logoda Noel şapkası. Alt şerit: üst kenarda kar. Kardan adam YALNIZ
//    boş yer varsa (ana bloklar arası boşluk; menü sayısı değişince yeniden ölçülür):
//    boşluk ≥ 92 → çobanpüskülü, ≥ 170 ve geniş ekran (≥ 700) → "İyi yıllar". Alt şerit iki
//    satırsa (yükseklik > 64, telefon) kardan adam yok. Çalışma alanında süs yok.
//  • Durağan (işletme "animasyonsuz", sistem hareketi azalt, zayıf Windows çizimi): Ticker durur.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../core/animasyonsuz.dart';
import '../core/cizim_modu.dart';
import '../core/ozel_gun_temasi.dart';
import '../core/pin_temasi.dart';
import 'ozel_gun_cizim.dart';
import 'yilbasi_cizim.dart';

/// Bu sürümde çizicisi olan temalar (yılbaşı + özel gün v3 görünümleri).
bool ozelGunCizilebilir(PinTemasi t) => t.etkin && (t.gorunum == 'yilbasi' || OzelGunTakimi.tablo.containsKey(t.gorunum));

/* ═══════════════════════ ORTAK: ÖLÇÜM ═══════════════════════ */

abstract final class TemaOlcum {
  /// [b]'nin [hedef]'e göre dikdörtgeni; bağlı/boyutlu değilse null.
  static Rect? rect(RenderObject? b, RenderObject hedef) {
    if (b is! RenderBox || !b.attached || !b.hasSize || !hedef.attached) return null;
    try {
      return MatrixUtils.transformRect(b.getTransformTo(hedef), Offset.zero & b.size);
    } catch (_) {
      return null;
    }
  }

  /// [kok] altındaki görünür kutuları gezer (Offstage / tam saydam alt ağaçlar atlanır).
  static void gez(RenderObject kok, void Function(RenderBox b) f) {
    void ic(RenderObject o) {
      if (o is RenderOffstage && o.offstage) return;
      if (o is RenderOpacity && o.opacity == 0) return;
      if (o is RenderAnimatedOpacity && o.opacity.value == 0) return;
      if (o is RenderBox && o.hasSize) f(o);
      o.visitChildren(ic);
    }

    kok.visitChildren(ic);
  }

  /// Yazı / simge / resim / küçük kutu dikdörtgenleri ([hedef] koordinatında).
  /// [azamiGen]'den geniş süs kutuları (çubuğun kendi zemini) sayılmaz.
  static List<Rect> dolular(RenderObject kok, RenderObject hedef, {required double azamiGen, bool kutular = true}) {
    final l = <Rect>[];
    gez(kok, (b) {
      final yazi = b is RenderParagraph || b is RenderEditable || b is RenderImage;
      final kutu = kutular && (b is RenderDecoratedBox || b is RenderPhysicalModel || b is RenderPhysicalShape || b is RenderClipRRect);
      if (!yazi && !kutu) return;
      if (kutu && b.size.width >= azamiGen) return;
      final r = rect(b, hedef);
      if (r != null && r.width > 0 && r.height > 0) l.add(r);
    });
    return l;
  }

  /// [x1]..[x2] aralığında [dolu] dikdörtgenlerinin bıraktığı yatay boşluklar (geniş olan önce).
  static List<(double, double)> bosluklar(List<Rect> dolu, double x1, double x2, {double pay = 10}) {
    final a = [for (final r in dolu) (math.max(x1, r.left - pay), math.min(x2, r.right + pay))]..sort((p, q) => p.$1.compareTo(q.$1));
    final bos = <(double, double)>[];
    var x = x1;
    for (final (s, e) in a) {
      if (e <= s) continue;
      if (s > x) bos.add((x, s));
      x = math.max(x, e);
    }
    if (x2 > x) bos.add((x, x2));
    bos.sort((p, q) => (q.$2 - q.$1).compareTo(p.$2 - p.$1));
    return bos;
  }
}

/* ═══════════════════════ ORTAK: CANLI ÇİZİM KATMANI ═══════════════════════ */

class TemaKare {
  TemaKare(this.t, this.durgun, this.ben);

  /// Saniye (durgunken 0).
  final double t;
  final bool durgun;
  final RenderBox ben;
}

typedef TemaCizici = void Function(Canvas c, Size boyut, TemaKare k);

/// Ticker'lı, dokunma almayan çizim katmanı. [imza] değişince (öğeler yer değiştirdi,
/// menü sayısı değişti) durgunken de yeniden boyar (en çok 4 kez/sn ölçülür).
class TemaCizimKatmani extends StatefulWidget {
  const TemaCizimKatmani({super.key, required this.tema, required this.ciz, this.imza, this.hareketli = true, this.durgunZorla = false, this.ayardanBagimsiz = false});
  final PinTemasi tema;
  final TemaCizici ciz;
  final String Function(RenderBox ben)? imza;
  final bool hareketli;

  /// Testlerde / durağan istenince.
  final bool durgunZorla;

  /// true: animasyon ayarları (Animasyonsuz, Akıcılık/zayıf çizim, OS "Hareketi azalt") durdurmaz.
  /// Müşteri 2. ekranı süslemesi için (2026-12-25 kullanıcı isteği).
  final bool ayardanBagimsiz;

  @override
  State<TemaCizimKatmani> createState() => _TemaCizimKatmaniState();
}

class _TemaCizimKatmaniState extends State<TemaCizimKatmani> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((e) => _zaman.value = e.inMicroseconds / 1e6);
  final _zaman = ValueNotifier<double>(0);

  bool get _durgun =>
      widget.durgunZorla || widget.tema.durgun ||
      (!widget.ayardanBagimsiz && (Animasyonsuz.of(context) || (MediaQuery.maybeDisableAnimationsOf(context) ?? false) || CizimModu.zayif));

  void _ayarla() {
    // TickerMode kapalıyken (reklam, üstte tam sayfa) Ticker kendiliğinden susar.
    final dur = _durgun || !widget.hareketli;
    if (dur && _ticker.isActive) _ticker.stop();
    if (!dur && !_ticker.isActive) _ticker.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ayarla();
  }

  @override
  void didUpdateWidget(TemaCizimKatmani eski) {
    super.didUpdateWidget(eski);
    _ayarla();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _zaman.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(child: _Katman(ciz: widget.ciz, imza: widget.imza, durgun: _durgun || !widget.hareketli, zaman: _zaman, anahtar: widget.tema)),
      );
}

class _Katman extends LeafRenderObjectWidget {
  const _Katman({required this.ciz, required this.imza, required this.durgun, required this.zaman, required this.anahtar});
  final TemaCizici ciz;
  final String Function(RenderBox ben)? imza;
  final bool durgun;
  final ValueNotifier<double> zaman;
  final Object anahtar;

  @override
  RenderObject createRenderObject(BuildContext context) => _KatmanKutusu(ciz, imza, durgun, zaman, anahtar);

  @override
  void updateRenderObject(BuildContext context, _KatmanKutusu r) => r
    ..ciz = ciz
    ..imza = imza
    ..durgun = durgun
    ..zaman = zaman
    ..anahtar = anahtar;
}

class _KatmanKutusu extends RenderBox {
  _KatmanKutusu(this._ciz, this.imza, this._durgun, this._zaman, this._anahtar);

  TemaCizici _ciz;
  set ciz(TemaCizici v) {
    _ciz = v;
    markNeedsPaint(); // çizici kapanışı yeni durum taşır (ör. müşteri ekranı durumu)
  }

  String Function(RenderBox ben)? imza;

  bool _durgun;
  set durgun(bool v) {
    if (v == _durgun) return;
    _durgun = v;
    markNeedsPaint();
  }

  Object _anahtar;
  set anahtar(Object v) {
    if (v == _anahtar) return;
    _anahtar = v;
    markNeedsPaint();
  }

  ValueNotifier<double> _zaman;
  set zaman(ValueNotifier<double> v) {
    if (identical(v, _zaman)) return;
    if (attached) _zaman.removeListener(markNeedsPaint);
    _zaman = v;
    if (attached) _zaman.addListener(markNeedsPaint);
  }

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
    _gecikme?.cancel();
    super.detach();
  }

  String _sonImza = '';
  bool _kayitli = false;
  int _sonOlcum = 0;
  Timer? _gecikme;

  void _kareSonu() {
    if (_kayitli || imza == null) return;
    _kayitli = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _kayitli = false;
      if (!attached) return;
      _denetle();
      _kareSonu();
    });
  }

  void _denetle() {
    final f = imza;
    if (f == null || !attached) return;
    final simdi = DateTime.now().millisecondsSinceEpoch;
    if (simdi - _sonOlcum < 250) {
      // Seyrek kare: kısıtlamaya takılan son değişiklik de yakalansın.
      _gecikme ??= Timer(Duration(milliseconds: 260 - (simdi - _sonOlcum)), () {
        _gecikme = null;
        _denetle();
      });
      return;
    }
    _sonOlcum = simdi;
    final i = f(this);
    if (i != _sonImza) {
      _sonImza = i;
      markNeedsPaint();
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!hasSize || size.isEmpty) return;
    final c = context.canvas;
    c.save();
    c.translate(offset.dx, offset.dy);
    _ciz(c, size, TemaKare(_durgun ? 0 : _zaman.value, _durgun, this));
    c.restore();
    _kareSonu();
  }
}

/* ═══════════════════════ ÜST BÖLÜM / ALT ŞERİT ═══════════════════════ */

enum SeritTuru {
  /// Panel üst çubuğu (UstCubuk: kasa, masalar, adisyon…): tam genişlik ışık + alt kenarda kar + logoda şapka.
  panelUst,

  /// Ekranın kendi üst sırası (tezgâh, hızlı satış): üstte ışık, arama kutusunda kar.
  ekranUst,

  /// Alt şerit (AltCubuk): üst kenarda kar, boş yerde kardan adam.
  alt,

  /// Tezgâh işletme kartı: üstte kar örtüsü, içinde hafif kar, logoda şapka.
  kart,
}

/// Tema (alan `ust_alt`) açıksa [child]'ın üstüne süs katmanı koyar; kapalıyken [child] aynen.
class OzelGunSerit extends StatelessWidget {
  const OzelGunSerit({super.key, required this.tur, required this.child, this.ustBosluk = 10});
  final SeritTuru tur;
  final Widget child;

  /// [SeritTuru.ekranUst]: üst sıranın üstündeki boşluk (ışık zinciri bu boşlukta asılı).
  final double ustBosluk;

  /// Testler için: verilirse bildirimi dinlemek yerine bu tema kullanılır.
  @visibleForTesting
  static PinTemasi? testTema;

  /// Son çizimin kararları (testler): tür → {bosluk, kardan, cobanpuskulu, yazi}.
  @visibleForTesting
  static final rapor = <SeritTuru, Map<String, Object?>>{};

  /// Üst/alt bölüm teması (test geçersiz kılması dahil) — POS işletme kartı selamı ([PinTemasi.metinKisa]) için.
  static Widget temaIle({required Widget Function(BuildContext c, PinTemasi t) builder}) {
    final t = testTema;
    if (t != null) return Builder(builder: (c) => builder(c, t));
    return ValueListenableBuilder<PinTemasi>(valueListenable: OzelGunTemasi.ustAlt, builder: (c, t, _) => builder(c, ozelGunCizilebilir(t) ? t : PinTemasi.standart));
  }

  Widget _sar(PinTemasi t, Widget ch) {
    if (!ozelGunCizilebilir(t)) return ch;
    // 2026-12-25: yılbaşında alt şerit süsü kaldırıldı (küçük ekranda menüyle çakışıyordu); yalnız üst bölüm.
    // Özel gün v3: alt şeritte yalnız üst kenarda ince bant + boşluk yeterse selam (menüye binmez).
    if (tur == SeritTuru.alt && t.gorunum == 'yilbasi') return ch;
    return _SeritSarici(tur: tur, tema: t, ustBosluk: ustBosluk, child: ch);
  }

  @override
  Widget build(BuildContext context) {
    final t = testTema;
    if (t != null) return _sar(t, child);
    return ValueListenableBuilder<PinTemasi>(
      valueListenable: OzelGunTemasi.ustAlt,
      builder: (_, t, ch) => _sar(t, ch!),
      child: child,
    );
  }
}

class _SeritSarici extends StatefulWidget {
  const _SeritSarici({required this.tur, required this.tema, required this.ustBosluk, required this.child});
  final SeritTuru tur;
  final PinTemasi tema;
  final double ustBosluk;
  final Widget child;

  @override
  State<_SeritSarici> createState() => _SeritSariciState();
}

class _SeritSariciState extends State<_SeritSarici> {
  final _hedef = GlobalKey();
  final _kar = <KarTanesi>[];
  Size _karBoyut = Size.zero;
  double _sonT = -1;

  RenderBox? get _kutu => _hedef.currentContext?.findRenderObject() as RenderBox?;

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        KeyedSubtree(key: _hedef, child: widget.child),
        Positioned.fill(
          child: TemaCizimKatmani(
            tema: widget.tema,
            // Alt şeritte yalnız kardan adam sallanır; ışık zinciri olan üst sırada ampuller yanıp söner.
            // Özel gün v3 alt şeridi (bant + yazı) durağan: kare istemez.
            hareketli: !(widget.tur == SeritTuru.alt && widget.tema.gorunum != 'yilbasi'),
            ciz: _ciz,
            imza: _imza,
          ),
        ),
      ]);

  String _imza(RenderBox ben) {
    final h = _kutu;
    if (h == null) return '';
    final b = StringBuffer('${h.size}');
    TemaOlcum.gez(h, (x) {
      if (x is RenderParagraph || x is RenderEditable || x is RenderDecoratedBox) {
        final r = TemaOlcum.rect(x, h);
        if (r != null) b.write('${r.left.round()},${r.right.round()};');
      }
    });
    return b.toString();
  }

  void _ciz(Canvas c, Size boyut, TemaKare k) {
    final h = _kutu;
    if (h == null || !h.hasSize) return;
    final tm = widget.tema;
    final r = TemaOlcum.rect(h, k.ben) ?? Offset.zero & boyut;
    if (tm.gorunum != 'yilbasi') {
      final tk = OzelGunTakimi.icin(tm);
      if (tk != null) _ozel(c, r, h, k, tm, tk);
      return;
    }
    switch (widget.tur) {
      case SeritTuru.panelUst:
        _panelUst(c, r, h, k, tm);
      case SeritTuru.ekranUst:
        _ekranUst(c, r, h, k, tm);
      case SeritTuru.alt:
        _alt(c, r, h, k, tm);
      case SeritTuru.kart:
        _kart(c, r, h, k, tm);
    }
  }

  /* ── ÖZEL GÜN v3 (motor.js posCiz): en üstte ince mini zincir (öğeler ~9 px), logoda rozet,
     alt şerit üst kenarında ince bant + boş aralıkta selam. Çalışma alanında süs yok. ── */
  void _ozel(Canvas c, Rect r, RenderBox h, TemaKare k, PinTemasi tm, OzelGunTakimi tk) {
    final an = OzAn(k.t, k.durgun);
    switch (widget.tur) {
      case SeritTuru.panelUst:
        final ust = math.max(r.top, r.bottom - 55);
        OzelGunCizim.zincir(c, tk.zincir, r.left - 10, r.right + 10, ust - 1, .3, const [], an, mini: true);
        final dolu = TemaOlcum.dolular(h, k.ben, azamiGen: r.width * .6);
        final logo = dolu.where((q) => q.width >= 18 && q.width <= 60 && (q.width - q.height).abs() < 4 && q.left < r.left + 80).toList();
        if (logo.isNotEmpty) _rozet(c, tk, logo.first, an);
      case SeritTuru.ekranUst:
        OzelGunCizim.zincir(c, tk.zincir, r.left - 14, r.right + 12, r.top - widget.ustBosluk - 1, .3, const [], an, mini: true);
      case SeritTuru.kart:
        Rect? logo;
        TemaOlcum.gez(h, (x) {
          if (logo != null || x is! RenderClipRRect) return;
          final q = TemaOlcum.rect(x, k.ben);
          if (q != null && q.width >= 30 && q.width <= 96 && (q.width - q.height).abs() < 6) logo = q;
        });
        if (logo != null) _rozet(c, tk, logo!, an);
      case SeritTuru.alt:
        _ozelAlt(c, r, h, k, tm, tk);
    }
  }

  /// Logo karesinde rozet (web: .tz-logo .harf kutusu 4 px büyütülür, ölçek .62 — harf ~56 px).
  static void _rozet(Canvas c, OzelGunTakimi tk, Rect logo, OzAn an) =>
      OzelGunCizim.rozet(c, tk.rozet, logo.inflate(4), .62 * (logo.width / 56).clamp(.55, 1.3).toDouble(), an);

  TextPainter? _yazi;
  String _yaziAnahtar = '';

  void _ozelAlt(Canvas c, Rect r, RenderBox h, TemaKare k, PinTemasi tm, OzelGunTakimi tk) {
    OzelGunCizim.bant(c, tk.tane, r.left, r.right, r.top);
    final rapor = <String, Object?>{'bosluk': 0.0, 'yazi': null};
    OzelGunSerit.rapor[SeritTuru.alt] = rapor;
    if (r.height > 64) return; // telefon: iki satır
    final dolu = TemaOlcum.dolular(h, k.ben, azamiGen: r.width * .6);
    final b = TemaOlcum.bosluklar(dolu, r.left + 8, r.right - 8);
    if (b.isEmpty) return;
    final (b1, b2) = b.first;
    final gen = b2 - b1;
    rapor['bosluk'] = gen;
    rapor['dolu'] = dolu;
    if (gen <= 120) return;
    for (final m in [tm.metinSerit, tm.metinSelam, tm.metinKisa]) {
      if (m == null) continue;
      final a = '$m|${tk.marka.toARGB32()}';
      if (a != _yaziAnahtar) {
        _yaziAnahtar = a;
        _yazi = TextPainter(
          text: TextSpan(text: m, style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w700, color: tk.marka)),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
      }
      final tp = _yazi!;
      const simge = 40.0;
      if (tp.width + simge + 30 > gen) continue;
      final orta = r.top + r.height / 2;
      final x = (b1 + b2) / 2 - tp.width / 2 + simge / 2 - 6;
      tp.paint(c, Offset(x, orta - tp.height / 2));
      OzelGunCizim.seritSimge(c, tk.rozet, x, orta, tk.marka);
      rapor['yazi'] = m;
      rapor['kutu'] = Rect.fromLTWH(x - simge, orta - 12, tp.width + simge, 24);
      break;
    }
  }

  static double _sallan(TemaKare k) => k.durgun ? 0 : YilbasiCizim.dongu(k.t, 5, 0, -4, 4, 0) * math.pi / 180;

  /// Kardan adam: taban ortası ([x], [taban]), toplam boy [boy].
  static void _kardan(Canvas c, double x, double taban, double boy, TemaKare k) {
    c.save();
    c.translate(x, taban);
    c.scale(boy / 210);
    YilbasiCizim.kardanAdam(c, aci: _sallan(k), kenar: true);
    c.restore();
  }

  void _panelUst(Canvas c, Rect r, RenderBox h, TemaKare k, PinTemasi tm) {
    final w = r.width;
    final kucuk = w < 640;
    // SafeArea üst boşluğu: çubuk (55) kutunun altında.
    final ust = math.max(r.top, r.bottom - 55);
    if (tm.oge('isik')) {
      YilbasiCizim.isiklar(c, YilbasiCizim.tel(r.left, r.right, ust, kucuk ? 5 : 7, math.max(2, (w / 240).round())), math.max(6, (w / 30).round()),
          r: kucuk ? 2.6 : 3.2, t: k.t, durgun: k.durgun, telKalin: 1.3);
    }
    if (tm.oge('ortu')) YilbasiCizim.kenarKar(c, r.left, r.right, r.bottom, asagi: true, kalin: 5);
    final dolu = TemaOlcum.dolular(h, k.ben, azamiGen: w * .6);
    if (tm.oge('sapka')) {
      final logo = dolu.where((q) => q.width >= 18 && q.width <= 60 && (q.width - q.height).abs() < 4 && q.left < r.left + 80).toList();
      if (logo.isNotEmpty) YilbasiCizim.sapka(c, logo.first.center.translate(0, 3), logo.first.width * .42);
    }
    if (tm.oge('kardan')) {
      final boy = math.min(r.bottom - ust - 14, 42.0), en = boy * .58;
      final b = TemaOlcum.bosluklar(dolu, r.left + 8, r.right - 8);
      final gen = b.isEmpty ? 0.0 : b.first.$2 - b.first.$1;
      final kardanVar = gen >= en + 20;
      if (kardanVar) _kardan(c, (b.first.$1 + b.first.$2) / 2, r.bottom - 2, boy, k);
      OzelGunSerit.rapor[SeritTuru.panelUst] = {
        'bosluk': gen,
        'kardan': kardanVar,
        'kutular': [if (kardanVar) _kardanKutu((b.first.$1 + b.first.$2) / 2, r.bottom - 2, boy)],
        'dolu': dolu,
      };
    }
  }

  /// Kardan adamın kapladığı alan (kollar dahil ±62, şapka −198 birim).
  static Rect _kardanKutu(double x, double taban, double boy) {
    final s = boy / 210;
    return Rect.fromLTRB(x - 62 * s, taban - 198 * s, x + 62 * s, taban + 6 * s);
  }

  Rect? _aramaKutusu(RenderBox h, RenderBox ben) {
    RenderEditable? e;
    TemaOlcum.gez(h, (x) {
      if (e == null && x is RenderEditable) e = x;
    });
    if (e == null) return null;
    // Arama kutusunun kendisi: üst sıranın (Row) doğrudan çocuğuna dek çık; sıranın tamamını alma.
    RenderBox? en;
    RenderObject? p = e;
    while (p != null && p != h) {
      if (p is RenderBox && p.hasSize) {
        if (p.size.height > 46) break;
        if (p.size.width >= 100) en = p;
      }
      if (p.parent is RenderFlex) break;
      p = p.parent;
    }
    return en == null ? null : TemaOlcum.rect(en, ben);
  }

  void _ekranUst(Canvas c, Rect r, RenderBox h, TemaKare k, PinTemasi tm) {
    if (tm.oge('isik')) {
      final y = r.top - widget.ustBosluk + 1;
      final x2 = r.right + 12;
      YilbasiCizim.isiklar(c, YilbasiCizim.tel(r.left - 14, x2, y, 6, math.max(2, ((x2 - r.left) / 240).round())), math.max(6, ((x2 - r.left) / 30).round()),
          r: 3.6, t: k.t, durgun: k.durgun, telKalin: 1.3);
    }
    if (tm.oge('ortu')) {
      final a = _aramaKutusu(h, k.ben);
      if (a != null) YilbasiCizim.kapakKar(c, a);
    }
    if (tm.oge('kardan') && r.height <= 64) {
      final dolu = TemaOlcum.dolular(h, k.ben, azamiGen: r.width * .6);
      final boy = math.min(r.height - 6, 42.0), en = boy * .58;
      final b = TemaOlcum.bosluklar(dolu, r.left + 8, r.right - 8);
      if (b.isNotEmpty && b.first.$2 - b.first.$1 >= en + 20) _kardan(c, (b.first.$1 + b.first.$2) / 2, r.bottom - 2, boy, k);
    }
  }

  void _alt(Canvas c, Rect r, RenderBox h, TemaKare k, PinTemasi tm) {
    if (tm.oge('ortu')) YilbasiCizim.kenarKar(c, r.left, r.right, r.top, asagi: false, kalin: 6);
    if (!tm.oge('kardan') || r.height > 64) return; // telefon: iki satır
    final dolu = TemaOlcum.dolular(h, k.ben, azamiGen: r.width * .6);
    final b = TemaOlcum.bosluklar(dolu, r.left + 8, r.right - 8);
    final gen = b.isEmpty ? 0.0 : b.first.$2 - b.first.$1;
    OzelGunSerit.rapor[SeritTuru.alt] = {'bosluk': gen, 'kardan': false, 'kutular': const <Rect>[], 'dolu': dolu};
    if (gen < 46) return;
    final boy = math.min(r.height - 8, 40.0), en = boy * .58;
    final yaz = gen >= 170 && r.width >= 700, ces = gen >= 92;
    final parca = (ces ? 30 : 0) + en + (yaz ? 78 : 0);
    var x = (b.first.$1 + b.first.$2) / 2 - parca / 2;
    final orta = r.top + r.height / 2;
    if (ces) {
      YilbasiCizim.cobanpuskulu(c, Offset(x + 16, orta + 4), .9);
      x += 30;
    }
    _kardan(c, x + en / 2, r.bottom - 5, boy, k);
    final kutular = <Rect>[if (ces) Rect.fromLTRB(x - 36, orta - 16, x + 1, orta + 14), _kardanKutu(x + en / 2, r.bottom - 5, boy)];
    x += en + 6;
    if (yaz) {
      final tp = TextPainter(
        text: const TextSpan(text: 'İyi yıllar', style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFB3202F))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset(x, orta - tp.height / 2));
      kutular.add(Offset(x, orta - tp.height / 2) & tp.size);
    }
    OzelGunSerit.rapor[SeritTuru.alt] = {'bosluk': gen, 'kardan': true, 'cobanpuskulu': ces, 'yazi': yaz, 'kutular': kutular, 'dolu': dolu};
  }

  void _kart(Canvas c, Rect r, RenderBox h, TemaKare k, PinTemasi tm) {
    // Kart içinde hafif kar (kartın yuvarlak köşelerine kırpılır).
    if (tm.oge('kar') && r.width > 20 && r.height > 20) {
      final rnd = math.Random(11);
      if (_kar.isEmpty || _karBoyut != r.size) {
        _kar
          ..clear()
          ..addAll(List.generate((r.width / 18).round().clamp(6, 40), (_) => KarTanesi.yeni(rnd, r.width, r.height, kucuk: true)));
        _karBoyut = r.size;
        _sonT = -1;
      }
      if (!k.durgun) {
        final dt = _sonT < 0 ? 0.0 : ((k.t - _sonT) * 60).clamp(0.0, 4.0);
        _sonT = k.t;
        KarTanesi.ilerlet(_kar, dt, r.width, r.height, math.Random(), kucuk: true);
      }
      c.save();
      c.clipRRect(RRect.fromRectAndRadius(r, const Radius.circular(16)));
      final p = Paint()..isAntiAlias = true;
      for (final t in _kar) {
        p.color = Color.fromRGBO(255, 255, 255, t.a * .85);
        c.drawCircle(Offset(r.left + t.x, r.top + t.y), t.r, p);
      }
      c.restore();
    }
    if (tm.oge('ortu')) YilbasiCizim.kapakKar(c, r);
    if (tm.oge('sapka')) {
      // İşletme logosu / harfi: kartın solundaki kare kutu.
      Rect? logo;
      TemaOlcum.gez(h, (x) {
        if (logo != null || x is! RenderClipRRect) return;
        final q = TemaOlcum.rect(x, k.ben);
        if (q != null && q.width >= 30 && q.width <= 96 && (q.width - q.height).abs() < 6) logo = q;
      });
      if (logo != null) YilbasiCizim.sapka(c, logo!.center, logo!.width * .5);
    }
  }
}

/* ═══════════════════════ MÜŞTERİ EKRANI ═══════════════════════ */

/// Müşteri ekranı v5 (kavis) düzeninin ölçülen parçaları.
class MusteriTemaAnahtarlari {
  final sol = GlobalKey(debugLabel: 'mt-sol');
  final logo = GlobalKey(debugLabel: 'mt-logo');
  final kart = GlobalKey(debugLabel: 'mt-kart');
  final uye = GlobalKey(debugLabel: 'mt-uye');
  final alt = GlobalKey(debugLabel: 'mt-alt');
}

/// Müşteri ekranı süs katmanı. [on] = ışık/şapka/kart örtüsü/dilek; değilse kar/yıldız/zemin/
/// kardan adam/kızak (kartın ve sadakat kutusunun ARKASINDA). [kavis] false → v4 düzeni:
/// yalnız kar + zemin (arka) ve ışık (ön).
class MusteriTemaKatmani extends StatefulWidget {
  const MusteriTemaKatmani({super.key, required this.tema, required this.on, required this.anahtarlar, required this.durum, this.kavis = true, this.dikey = false});
  final PinTemasi tema;
  final bool on;
  final MusteriTemaAnahtarlari anahtarlar;

  /// karsilama | siparis | odendi
  final String durum;
  final bool kavis, dikey;

  @override
  State<MusteriTemaKatmani> createState() => _MusteriTemaKatmaniState();
}

class _MusteriTemaKatmaniState extends State<MusteriTemaKatmani> {
  final _taneler = OzTaneler();
  List<KarTanesi>? _kar;
  Size _karBoyut = Size.zero;
  double _sonT = -1;

  /// Logo dairesi (AnimatedContainer'ın üst boşluğu hariç: kare, alta yaslı).
  Rect? _logo(RenderBox ben) {
    final r = _r(widget.anahtarlar.logo, ben);
    return r == null ? null : Rect.fromLTWH(r.left, r.bottom - r.width, r.width, r.width);
  }

  Rect? _r(GlobalKey a, RenderBox ben) => TemaOlcum.rect(a.currentContext?.findRenderObject(), ben);

  String _imza(RenderBox ben) {
    final a = widget.anahtarlar;
    return [_r(a.sol, ben), _r(a.logo, ben), _r(a.kart, ben), _r(a.uye, ben), _r(a.alt, ben), ben.size].join('|');
  }

  @override
  Widget build(BuildContext context) => TemaCizimKatmani(
        tema: widget.tema,
        ayardanBagimsiz: true,
        // Kardan adam / kızak / kar sallanır; durgunken hepsi sabit.
        ciz: widget.on ? _on : _arka,
        imza: _imza,
      );

  double _k(Size s) => math.min(s.width / 1366, s.height / 768).clamp(.62, 1.6).toDouble();

  // ── ARKA ──
  void _arka(Canvas c, Size s, TemaKare k) {
    if (widget.tema.gorunum != 'yilbasi') return _ozelArka(c, s, k);
    final tm = widget.tema;
    final a = widget.anahtarlar;
    final kart = widget.kavis ? _r(a.kart, k.ben) : null;
    final uye = widget.kavis ? _r(a.uye, k.ben) : null;
    if (tm.oge('kar')) {
      _karGuncelle(s, k);
      final p = Paint()..isAntiAlias = true;
      // Alt künye satırında tane çizilmez (beyaz yazının yanında nokta gibi durmasın).
      final altSatir = widget.kavis ? _r(a.alt, k.ben) : null;
      final delik = [if (kart != null) kart.inflate(4), if (uye != null) uye.inflate(4), if (altSatir != null) Rect.fromLTRB(0, altSatir.top - 4, altSatir.right + 8, altSatir.bottom + 4)];
      for (final t in _kar!) {
        if (delik.any((d) => d.contains(Offset(t.x, t.y)))) continue;
        p.color = Color.fromRGBO(255, 255, 255, t.a);
        c.drawCircle(Offset(t.x, t.y), t.r, p);
      }
    }
    if (tm.oge('ortu')) YilbasiCizim.zemin(c, s.width, s.height);
    if (!widget.kavis || widget.dikey || s.width < 760) return;
    final sol = _r(a.sol, k.ben);
    final solKok = a.sol.currentContext?.findRenderObject();
    if (sol == null || solKok == null) return;
    final kk = _k(s);
    final logo = _logo(k.ben);
    final alt = _r(a.alt, k.ben);
    final yazilar = TemaOlcum.dolular(solKok, k.ben, azamiGen: 0, kutular: false);
    final engel = [...yazilar.map((r) => r.inflate(6)), if (logo != null) logo.inflate(14), if (uye != null) uye.inflate(6)];
    // Yıldızlar (sol gökyüzü, önizleme konumları).
    const yer = [Offset(120, 330), Offset(420, 250), Offset(90, 560), Offset(400, 520), Offset(300, 90)];
    for (var i = 0; i < yer.length; i++) {
      final m = Offset(yer[i].dx * s.width / 1366, yer[i].dy * s.height / 768);
      if (m.dx > sol.right - 10 || engel.any((r) => r.inflate(8).contains(m))) continue;
      final op = k.durgun ? 1.0 : YilbasiCizim.dongu(k.t, 3.2, i * .55, .15, 1, 1);
      final sc = k.durgun ? 1.0 : YilbasiCizim.dongu(k.t, 3.2, i * .55, .6, 1, 1);
      YilbasiCizim.yildiz(c, m, 7 * kk * sc, op);
    }
    final taban = (uye ?? alt)?.top;
    if (taban == null) return;
    final sinirSag = math.min(sol.right + 24 * kk, (kart?.left ?? s.width) - 10);
    Rect? kardanKutu;
    if (tm.oge('kardan')) {
      for (var sk = .6 * kk; sk >= .34 * kk && kardanKutu == null; sk -= .04 * kk) {
        final by = taban - 8;
        for (var x = sinirSag - 62 * sk; x >= sol.left + 66 * sk; x -= 8) {
          final kutu = Rect.fromLTRB(x - 62 * sk, by - 200 * sk, x + 62 * sk, by);
          if (engel.any((r) => r.overlaps(kutu))) continue;
          kardanKutu = kutu;
          c.save();
          c.translate(x, by);
          c.scale(sk);
          YilbasiCizim.kardanAdam(c, aci: k.durgun ? 0 : YilbasiCizim.dongu(k.t, 5, 0, -3, 3, 0) * math.pi / 180);
          c.restore();
          break;
        }
      }
    }
    if (tm.oge('noel') && !k.durgun) {
      // Yazıların arasındaki en geniş boş yatay kuşak (logonun altı → sadakat kutusu / alt satır).
      final ust = (logo?.bottom ?? sol.top) + 10;
      final aralik = [for (final r in engel) if (r.bottom > ust && r.top < taban) (r.top, r.bottom)]..sort((p, q) => p.$1.compareTo(q.$1));
      var y = ust;
      (double, double)? en;
      for (final (t1, t2) in [...aralik, (taban, taban)]) {
        if (t1 > y && (en == null || t1 - y > en.$2 - en.$1)) en = (y, t1);
        y = math.max(y, t2);
      }
      if (en != null) {
        final sk = math.min(.8 * kk, (en.$2 - en.$1) / 60);
        if (sk >= .42 * kk) {
          final p = (k.t % 18) / 18;
          if (p < .46) {
            final op = p < .06 ? p / .06 : (p > .40 ? (1 - (p - .40) / .06) : 1.0);
            final son = sinirSag - 250 * sk;
            final tx = -300 * sk + (son + 300 * sk) * (p / .46);
            final ty = (en.$1 + en.$2) / 2 + 6 * sk;
            c.save();
            c.clipRect(Rect.fromLTRB(0, 0, sinirSag, s.height));
            c.translate(tx, ty);
            c.scale(sk);
            YilbasiCizim.kizak(c, op.clamp(0.0, 1.0));
            c.restore();
          }
        }
      }
    }
  }

  void _karGuncelle(Size s, TemaKare k) {
    final w = s.width, h = s.height;
    final hedef = (widget.tema.karTaban * (w * h) / (1366 * 768)).round().clamp(12, 260);
    if (_kar == null || _karBoyut != s) {
      final r = math.Random(7);
      final eski = _kar;
      _kar = eski != null && _karBoyut.width > 0 && _karBoyut.height > 0
          ? [for (final t in eski) t..x = t.x * w / _karBoyut.width..y = t.y * h / _karBoyut.height]
          : [for (var i = 0; i < hedef; i++) KarTanesi.yeni(r, w, h)];
      _karBoyut = s;
    }
    final l = _kar!;
    final r = math.Random();
    while (l.length < hedef) {
      l.add(KarTanesi.yeni(r, w, h));
    }
    if (l.length > hedef) l.length = hedef;
    if (k.durgun) {
      _sonT = -1;
      return;
    }
    final dt = _sonT < 0 ? 0.0 : ((k.t - _sonT) * 60).clamp(0.0, 4.0);
    _sonT = k.t;
    KarTanesi.ilerlet(l, dt, w, h, r);
  }

  // ── ÖN ──
  void _on(Canvas c, Size s, TemaKare k) {
    if (widget.tema.gorunum != 'yilbasi') return _ozelOn(c, s, k);
    final tm = widget.tema;
    final a = widget.anahtarlar;
    final kk = _k(s);
    final kart = widget.kavis ? _r(a.kart, k.ben) : null;
    if (tm.oge('ortu') && kart != null) YilbasiCizim.kartOrtusu(c, kart);
    if (tm.oge('isik')) {
      final dar = s.width < 760;
      final r = (dar ? 4.5 : 7) * math.min(kk, 1.3).toDouble();
      YilbasiCizim.isiklar(c, YilbasiCizim.tel(-10, s.width + 10, 3, (dar ? 14 : 26) * math.min(kk, 1.3).toDouble(), 4), math.max(12, (34 * s.width / 1366).round()),
          r: r, t: k.t, durgun: k.durgun, telKalin: r > 5 ? 2.2 : 1.4);
    }
    if (!widget.kavis) return;
    final logo = _logo(k.ben);
    if (tm.oge('sapka') && logo != null) YilbasiCizim.sapka(c, logo.center, logo.width / 2);
    if (widget.durum == 'odendi' && kart != null) _dilek(c, kart, k);
  }

  /* ── ÖZEL GÜN v3 (motor.js meCiz) ── */

  /// Arka: tanecikler, üst zincir (kartın ve sol üst sıranın arkasına inmez), köşe figürü kartın
  /// solunda (cami sol sütunda alt yazının üstünde), gezen logonun hizasında sol gökyüzünde.
  void _ozelArka(Canvas c, Size s, TemaKare k) {
    final tk = OzelGunTakimi.icin(widget.tema);
    if (tk == null) return;
    final an = OzAn(k.t, k.durgun);
    final a = widget.anahtarlar;
    final kk = _k(s);
    _taneler.guncelle(tk.tane, s, (tk.yildizli ? 70 : 60) * widget.tema.karTaban / 90, an);
    final altSatir = widget.kavis ? _r(a.alt, k.ben) : null;
    _taneler.ciz(c, delik: [if (altSatir != null) Rect.fromLTRB(0, altSatir.top - 4, altSatir.right + 8, altSatir.bottom + 4)]);
    final kart = widget.kavis ? _r(a.kart, k.ben) : null;
    final sol = widget.kavis ? _r(a.sol, k.ben) : null;
    final logo = widget.kavis ? _logo(k.ben) : null;
    // Sol üst sıra (BamBum POS · kasa): web .kv-ust gibi tek blok — ölçülen yazı/simge kutularının birleşimi.
    // Kısa öğeler (kalp, bayrakçık, çiçek) sıranın üstünden geçer; uzun fenerler binmez.
    Rect? ustSira;
    final solKok = widget.kavis ? a.sol.currentContext?.findRenderObject() : null;
    if (sol != null && solKok != null) {
      final sinir = logo?.top ?? sol.top + 60 * kk;
      for (final q in TemaOlcum.dolular(solKok, k.ben, azamiGen: 60 * kk)) {
        if (q.bottom <= sinir) ustSira = ustSira?.expandToInclude(q) ?? q;
      }
      if (ustSira != null) ustSira = Rect.fromLTRB(sol.left, ustSira.top, ustSira.right, ustSira.bottom);
    }
    final engel = [?kart, ?ustSira];
    OzelGunCizim.zincir(c, tk.zincir, -10, s.width + 10, 2, math.min(kk, 1.3).toDouble(), engel, an);
    if (!widget.kavis || widget.dikey || s.width < 760 || kart == null) return;
    final alt = altSatir;
    if (alt != null) {
      switch (tk.kose) {
        case 'cami':
          OzelGunCizim.kose(c, 'cami', kart.left - 175 * kk, alt.top - 4, .7 * kk, an);
        case 'direk':
          OzelGunCizim.kose(c, 'direk', kart.left - 125 * kk, alt.top + 4, .85 * kk, an);
        default:
          OzelGunCizim.kose(c, tk.kose, kart.left - 70 * kk, alt.top + 4, .85 * kk, an);
      }
    }
    if (logo != null) OzelGunCizim.gezen(c, tk.gezen, 20 * kk, kart.left - 200 * kk, logo.top - 20 * kk, .7 * kk, an);
  }

  /// Ön: logo dairesinde rozet.
  void _ozelOn(Canvas c, Size s, TemaKare k) {
    final tk = OzelGunTakimi.icin(widget.tema);
    if (tk == null || !widget.kavis) return;
    final logo = _logo(k.ben);
    if (logo != null) OzelGunCizim.rozet(c, tk.rozet, logo, 1.05 * _k(s), OzAn(k.t, k.durgun));
  }

  /// Ödeme alındı: kart içeriğinin altında çobanpüskülü + "Mutlu yıllar dileriz" (yer yoksa çizilmez).
  void _dilek(Canvas c, Rect kart, TemaKare k) {
    final kok = widget.anahtarlar.kart.currentContext?.findRenderObject();
    if (kok == null) return;
    final ic = TemaOlcum.dolular(kok, k.ben, azamiGen: kart.width * .9).where((r) => r.top > kart.top + 2 && r.bottom < kart.bottom - 2);
    final icerikAlt = ic.fold<double>(kart.top, (m, r) => math.max(m, r.bottom));
    final fs = (kart.width * .0245).clamp(13.0, 40.0);
    final orta = kart.bottom - 2.9 * fs;
    if (orta - .7 * fs < icerikAlt + .6 * fs) return;
    final tp = TextPainter(
      text: TextSpan(text: 'Mutlu yıllar dileriz', style: TextStyle(fontFamily: 'Inter', fontSize: fs, fontWeight: FontWeight.w700, color: const Color(0xFFB3202F), letterSpacing: .2)),
      textDirection: TextDirection.ltr,
    )..layout();
    final mx = kart.center.dx;
    tp.paint(c, Offset(mx - tp.width / 2, orta - tp.height / 2));
    final sc = fs / 19;
    YilbasiCizim.cobanpuskulu(c, Offset(mx - tp.width / 2 - 30 * sc, orta - 2 * sc), sc * 1.05);
    YilbasiCizim.cobanpuskulu(c, Offset(mx + tp.width / 2 + 30 * sc, orta - 2 * sc), sc * 1.05, ayna: true);
  }
}
