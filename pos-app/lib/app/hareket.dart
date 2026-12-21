import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/cizim_modu.dart';
import '../ekranlar/ekran_klavyesi.dart' show KlavyePayi;

/// HAREKET DİLİ (2026-10-27): uygulamanın bütün geçişleri buradan.
/// Kural: hızlı (140–240 ms), tek yönlü, abartısız. Kasada çalışan biri
/// animasyonu BEKLEMEZ — her geçiş dokunuşu hemen kabul eder.
///
/// BAŞARIM (2026-10-27, düşük güçlü Android tablet): geçişler yalnız
/// konum/ölçek + EN ÇOK BİR saydamlık katmanı kullanır. Saydamlık (Opacity /
/// FadeTransition) bütün ekranı ekran dışı bir katmana çizdirir; zayıf GPU'da
/// iki tam ekran katman aynı karede takılmaya yol açıyordu. Çıkan ekran artık
/// sönmez, yenisinin altında olduğu gibi durur; kararma = üstüne yarı saydam
/// siyah dikdörtgen (aynı görüntü, katmansız).
abstract final class Hareket {
  static const kisa = Duration(milliseconds: 140);
  static const orta = Duration(milliseconds: 200);
  static const uzun = Duration(milliseconds: 240);

  /// Material 3 "emphasized" eğrisinin hızlı çıkışlı eşi.
  static const giris = Cubic(0.05, 0.7, 0.1, 1.0);
  static const cikis = Cubic(0.3, 0.0, 0.8, 0.15);

  /// UCUZ GEÇİŞ (2026-12-16, işletme: "açılan modal / siparişler ekranı / tıklama
  /// animasyonları Windows'ta kasıyor — kalıcı çöz, tüm sürümlerde"):
  /// geçişler HAREKETİ korur ama saydamlık katmanı (FadeTransition) açmaz.
  /// Saydamlık bütün pencereyi her karede ekran dışı katmana çizip yeniden
  /// harmanlar; ekran kartı zayıf/sürücüsüz Windows'ta asıl kasma budur.
  /// Pencere/çekmece: yalnız ölçek/kayma (karartma perdesi kendi rengini söndürür,
  /// ucuz). Kartlar: yalnız kayma. Android/iOS/macOS dahil her sürümde aynı.
  static const ucuz = true;

  /// Cihazda "animasyonları azalt" açıksa geçişler kapanır.
  static bool kapali(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// SAYFA GEÇİŞİ: yeni sayfa hafifçe büyüyerek ve yukarı kayarak belirir,
/// alttaki sayfa geri çekilip kararır. Android/Windows/macOS aynı görünür;
/// iOS'ta kenardan kaydırarak geri dönme için Cupertino geçişi korunur.
class PosSayfaGecisi extends PageTransitionsBuilder {
  const PosSayfaGecisi();

  @override
  Duration get transitionDuration => Hareket.uzun;

  @override
  Duration get reverseTransitionDuration => Hareket.orta;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (Hareket.kapali(context)) return child;
    return _SayfaGecisi(animation: animation, arka: secondaryAnimation, child: child);
  }
}

class _SayfaGecisi extends StatefulWidget {
  const _SayfaGecisi({required this.animation, required this.arka, required this.child});
  final Animation<double> animation;
  final Animation<double> arka;
  final Widget child;

  @override
  State<_SayfaGecisi> createState() => _SayfaGecisiState();
}

class _SayfaGecisiState extends State<_SayfaGecisi> {
  late CurvedAnimation _gir;
  late CurvedAnimation _arka;

  void _kur() {
    _gir = CurvedAnimation(parent: widget.animation, curve: Hareket.giris, reverseCurve: Hareket.cikis);
    _arka = CurvedAnimation(parent: widget.arka, curve: Hareket.giris, reverseCurve: Hareket.cikis);
  }

  @override
  void initState() {
    super.initState();
    _kur();
  }

  @override
  void didUpdateWidget(_SayfaGecisi eski) {
    super.didUpdateWidget(eski);
    if (eski.animation != widget.animation || eski.arka != widget.arka) {
      _gir.dispose();
      _arka.dispose();
      _kur();
    }
  }

  @override
  void dispose() {
    _gir.dispose();
    _arka.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gecis = AnimatedBuilder(
        animation: Listenable.merge([_gir, _arka]),
        // Alttaki sayfa %35 kararır: saydamlık katmanı yerine üstüne siyah örtü.
        // AKICILIK (2026-12-16): sayfa kendi katmanında bir kez boyanır; geçiş
        // boyunca yalnız konum/ölçek/saydamlık değişir, sayfa her karede yeniden boyanmaz.
        child: CustomPaint(foregroundPainter: _Karartma(_arka), child: RepaintBoundary(child: widget.child)),
        builder: (context, child) {
          final t = _gir.value;
          final g = _arka.value;
          // Ucuz: ölçek yok (tam ekran yeniden örnekleme), yalnız kısa kayma.
          if (Hareket.ucuz) return Transform.translate(offset: Offset(0, 18 * (1 - t)), child: child);
          return Transform.translate(
            offset: Offset(0, 24 * (1 - t)),
            child: Transform.scale(scale: (0.97 + .03 * t) * (1 - .03 * g), child: child),
          );
        },
      );
    return Hareket.ucuz ? gecis : FadeTransition(opacity: _gir, child: gecis);
  }
}

/// Opacity(.65) siyah zemin üstünde = %35 siyah örtü; ekran dışı katman yok.
class _Karartma extends CustomPainter {
  _Karartma(this.a) : super(repaint: a);
  final Animation<double> a;

  @override
  void paint(Canvas canvas, Size size) {
    final v = a.value.clamp(0.0, 1.0);
    if (v <= 0) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = Color.fromRGBO(0, 0, 0, .35 * v));
  }

  @override
  bool shouldRepaint(_Karartma eski) => eski.a != a;
}

PageTransitionsTheme posSayfaGecisleri() => const PageTransitionsTheme(builders: {
      TargetPlatform.android: PosSayfaGecisi(),
      TargetPlatform.windows: PosSayfaGecisi(),
      TargetPlatform.macOS: PosSayfaGecisi(),
      TargetPlatform.linux: PosSayfaGecisi(),
      TargetPlatform.fuchsia: PosSayfaGecisi(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    });

/// PENCERE: showDialog'un yerine. Pencere ortadan hafifçe büyüyerek ve
/// yumuşak bir yaylanmayla açılır, kapanırken hızla söner.
Future<T?> pencereAc<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(_PencereRotasi<T>(
    context: context,
    builder: builder,
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor ?? Colors.black54,
    themes: InheritedTheme.capture(from: context, to: Navigator.of(context, rootNavigator: true).context),
  ));
}

class _PencereRotasi<T> extends DialogRoute<T> {
  _PencereRotasi({
    required super.context,
    required super.builder,
    super.barrierDismissible,
    super.barrierColor,
    super.themes,
  }) : super(barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel);

  /// Ekran klavyesi açılınca pencere klavyenin üstüne kalkar (KlavyePayi).
  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      KlavyePayi(child: super.buildPage(context, animation, secondaryAnimation));

  @override
  Duration get transitionDuration => Hareket.ucuz ? const Duration(milliseconds: 160) : Hareket.orta;

  @override
  Duration get reverseTransitionDuration => Hareket.ucuz ? const Duration(milliseconds: 80) : Hareket.kisa;

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    if (Hareket.kapali(context)) return child;
    if (Hareket.ucuz) {
      // Saydamlıksız: pencere kısa bir kaymayla yerine oturur, kapanırken anında kalkar.
      final k = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return AnimatedBuilder(
        animation: k,
        child: RepaintBoundary(child: child),
        builder: (_, c) => animation.status == AnimationStatus.reverse
            ? Offstage(child: c)
            : Transform.translate(offset: Offset(0, 14 * (1 - k.value)), child: c),
      );
    }
    final buyu = CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
    final son = CurvedAnimation(parent: animation, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
    return FadeTransition(
      opacity: son,
      child: ScaleTransition(scale: Tween(begin: .92, end: 1.0).animate(buyu), child: RepaintBoundary(child: child)),
    );
  }
}

/// Kendi showGeneralDialog'unu açan pencereler (tezgâh seçimi, tezgâh/hızlı
/// satış pencereleri, bildirim kutusu) için ortak geçiş: Hareket.ucuz'da
/// saydamlıksız kısa kayma, kapanırken anında gizlenir; değilse eski görünüm [eski].
Widget pencereGecisi(Animation<double> a, Widget child, Widget Function(Animation<double> a, Widget c) eski) {
  if (!Hareket.ucuz) return eski(a, child);
  final k = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
  return AnimatedBuilder(
    animation: k,
    child: RepaintBoundary(child: child),
    builder: (_, c) => a.status == AnimationStatus.reverse ? Offstage(child: c) : Transform.translate(offset: Offset(0, 14 * (1 - k.value)), child: c),
  );
}

/// BELİRME: ızgaradaki kartlar (masalar, paket siparişler) ilk çizimde sırayla
/// aşağıdan yukarı süzülerek gelir. Yalnız İLK çizimde çalışır: pano her
/// yenilendiğinde kartlar yeniden zıplamaz.
class Belirme extends StatefulWidget {
  const Belirme({super.key, required this.sira, required this.child});
  final int sira;
  final Widget child;

  @override
  State<Belirme> createState() => _BelirmeState();
}

class _BelirmeState extends State<Belirme> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  late final CurvedAnimation _t = CurvedAnimation(parent: _c, curve: Hareket.giris);

  /// İlk ekranı dolduran kartlardan sonrası (kaydırınca gelenler) anında
  /// görünür: kaydırma sırasında kart başına saydamlık katmanı açılmaz.
  static const _enCokKademe = 24;

  @override
  void initState() {
    super.initState();
    if (widget.sira >= _enCokKademe) {
      _c.value = 1;
      return;
    }
    // İlk 16 kart kademeli, sonrası birlikte: uzun listede bekleme olmasın.
    final gecikme = Duration(milliseconds: 22 * math.min(widget.sira, 16));
    Future.delayed(gecikme, () {
      if (mounted && !_c.isCompleted) _c.forward();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Hareket.kapali(context)) _c.value = 1;
  }

  @override
  void dispose() {
    _t.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Hareket.ucuz) {
      // Kart başına saydamlık katmanı yok (siparişler / masalar ızgarası 24 kart birden).
      return AnimatedBuilder(
        animation: _t,
        child: RepaintBoundary(child: widget.child),
        builder: (_, child) => _c.isCompleted ? child! : Transform.translate(offset: Offset(0, 10 * (1 - _t.value)), child: child),
      );
    }
    return FadeTransition(
      opacity: _t,
      child: AnimatedBuilder(
        animation: _t,
        child: widget.child,
        builder: (_, child) => Transform.translate(
          offset: Offset(0, 14 * (1 - _t.value)),
          child: Transform.scale(scale: .96 + .04 * _t.value, child: child),
        ),
      ),
    );
  }
}

/// EKRAN GEÇİŞİ (alt şeritte sekme değişimi): yeni ekran seçilen yönden
/// kısa bir kaymayla gelir, eskisi aynı anda söner.
class EkranGecisi extends StatelessWidget {
  const EkranGecisi({super.key, required this.anahtar, required this.yon, required this.child});
  final Object anahtar;

  /// +1 sağdaki sekmeye, -1 soldakine geçiliyor.
  final int yon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Hareket.kapali(context)) return KeyedSubtree(key: ValueKey(anahtar), child: child);
    // Eski ekran sönmez: yenisi (tek saydamlık katmanı) onun üstünde belirir,
    // giriş bitince eskisi kaldırılır.
    return AnimatedSwitcher(
      duration: Hareket.orta,
      reverseDuration: Hareket.orta,
      switchInCurve: Hareket.giris,
      layoutBuilder: (simdiki, oncekiler) => Stack(fit: StackFit.expand, children: [...oncekiler, ?simdiki]),
      transitionBuilder: (cocuk, a) => _GirenCikan(
        animation: a,
        yeni: (a) => SlideTransition(
          position: Tween(begin: Offset(.035 * yon, 0), end: Offset.zero).animate(a),
          child: IgnorePointer(ignoring: false, child: RepaintBoundary(child: cocuk)),
        ),
        cikan: (a) => SlideTransition(position: const AlwaysStoppedAnimation(Offset.zero), child: IgnorePointer(child: RepaintBoundary(child: cocuk))),
      ),
      child: KeyedSubtree(key: ValueKey(anahtar), child: child),
    );
  }
}

/// AŞAMA GEÇİŞİ (açılış → aktivasyon → PIN → kasa): yeni aşama hafifçe
/// büyüyerek belirir; eskisi altında olduğu gibi durur (tek saydamlık katmanı).
/// AnimatedSwitcher'ın reverseDuration'ı girişle aynı olmalı (main.dart).
Widget asamaGecisi(Widget child, Animation<double> a) => _GirenCikan(
      animation: a,
      yeni: (e) => ScaleTransition(scale: Tween(begin: .97, end: 1.0).animate(e), child: RepaintBoundary(child: child)),
      cikan: (_) => ScaleTransition(scale: const AlwaysStoppedAnimation(1.0), child: RepaintBoundary(child: child)),
    );

/// AnimatedSwitcher geçişi: GİREN ekran eğriyle söner/belirir, ÇIKAN ekran
/// (animasyon geri sararken) saydamlıksız, yerinde durur. İki dal aynı
/// widget türlerini kurar ki ekranın durumu (State) dal değişince kaybolmasın.
class _GirenCikan extends StatefulWidget {
  const _GirenCikan({required this.animation, required this.yeni, required this.cikan});
  final Animation<double> animation;
  final Widget Function(Animation<double> egri) yeni;
  final Widget Function(Animation<double> egri) cikan;

  @override
  State<_GirenCikan> createState() => _GirenCikanState();
}

class _GirenCikanState extends State<_GirenCikan> {
  late CurvedAnimation _e;

  /// Yalnız geri sarma = çıkış (yeni giren ilk karede "dismissed" olabilir).
  bool get _cikiyor => widget.animation.status == AnimationStatus.reverse;

  @override
  void initState() {
    super.initState();
    _e = CurvedAnimation(parent: widget.animation, curve: Hareket.giris);
    widget.animation.addStatusListener(_durum);
  }

  @override
  void didUpdateWidget(_GirenCikan eski) {
    super.didUpdateWidget(eski);
    if (eski.animation != widget.animation) {
      eski.animation.removeStatusListener(_durum);
      _e.dispose();
      _e = CurvedAnimation(parent: widget.animation, curve: Hareket.giris);
      widget.animation.addStatusListener(_durum);
    }
  }

  bool _sonCikis = false;
  void _durum(AnimationStatus s) {
    if ((s == AnimationStatus.reverse) != _sonCikis && mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_durum);
    _e.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cik = _sonCikis = _cikiyor;
    // Ucuz: çıkan ekran hemen gizlenir (iki ekran üst üste çizilmez), giren kayarak gelir.
    if (Hareket.ucuz) return cik ? Offstage(child: widget.cikan(_e)) : widget.yeni(_e);
    return FadeTransition(
      opacity: cik ? kAlwaysCompleteAnimation : _e,
      child: cik ? widget.cikan(_e) : widget.yeni(_e),
    );
  }
}

/// Dokununca hafifçe içe basılan kart/düğme hissi (titreşimle).
class Basilir extends StatefulWidget {
  const Basilir({super.key, required this.child, this.titresim = false});
  final Widget child;
  final bool titresim;

  @override
  State<Basilir> createState() => _BasilirState();
}

class _BasilirState extends State<Basilir> {
  bool _basili = false;

  void _ayarla(bool b) {
    if (_basili == b) return;
    if (b && widget.titresim) HapticFeedback.selectionClick();
    setState(() => _basili = b);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _ayarla(true),
        onPointerUp: (_) => _ayarla(false),
        onPointerCancel: (_) => _ayarla(false),
        child: AnimatedScale(
          scale: _basili ? .965 : 1,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

/// ORTAM DÖNGÜSÜ (2026-12-16, akıcılık): sürekli dönen SÜS animasyonları
/// (süzülen daireler, nefes alan logo, karşılama sahnesi, nabız noktası).
///
/// Windows masaüstünde her animasyon karesi bütün pencereyi yeniden oluşturur;
/// ekran kartı sürücüsü olmayan / zayıf bilgisayarda (CizimModu.zayif) 60 kare
/// sürekli dönen süs işlemciyi doldurur, dokunuşlar gecikir. Zayıf cihazda bu
/// döngüler aynı hız ve görünümle saniyede [zayifKare] kareyle ilerler (yavaş
/// hareket olduğundan göze fark etmez); diğer cihazlarda AnimationController
/// .repeat() ile aynen 60 kare. Animasyon kaldırılmaz.
///
/// 2026-12-21 (Cofil: kaydırma/dokunma/pencere açılışında takılma): Windows'ta süs
/// döngüleri her cihazda sınırlı karede ([windowsKare]; zayıfta [zayifKare]) ilerler ve
/// kullanıcı dokunur/kaydırırken ([etkilesim]) kısa süre DURAKLAR — kare bütçesi
/// kaydırmaya ve pencere açılışına kalır, dokunuş bitince kaldığı yerden sürer.
class OrtamDongusu {
  OrtamDongusu(this.c, {this.gidisDonus = false});
  final AnimationController c;
  final bool gidisDonus;
  static const zayifKare = 20;
  static const windowsKare = 30;

  /// Müşteri ekranı süreci (ayrı pencere, etkileşimsiz): daha düşük kare.
  static bool musteriEkrani = false;

  /// Testler: platformu Windows say.
  @visibleForTesting
  static bool? testWindows;

  static bool get _windows => testWindows ?? Platform.isWindows;

  /// Kare sınırı: null = sınırsız (.repeat, 60 kare).
  static int? get kare {
    if (CizimModu.zayif) return zayifKare;
    if (_windows) return musteriEkrani ? zayifKare : windowsKare;
    return null;
  }

  static DateTime _sonEtkilesim = DateTime.fromMillisecondsSinceEpoch(0);
  static const etkilesimPayi = Duration(milliseconds: 700);

  /// Kök dinleyici (dokunma/sürükleme/tekerlek) çağırır: süsler kısa süre bekler.
  static void etkilesim() => _sonEtkilesim = DateTime.now();

  static bool get _mesgul => DateTime.now().difference(_sonEtkilesim) < etkilesimPayi;

  Timer? _t;
  final _sure = Stopwatch();
  double _bas = 0;

  bool get calisiyor => _t != null || c.isAnimating;

  void baslat() {
    if (calisiyor) return;
    final k = kare;
    if (k == null) {
      c.repeat(reverse: gidisDonus);
      return;
    }
    _bas = c.value;
    _sure
      ..reset()
      ..start();
    _t = Timer.periodic(Duration(milliseconds: 1000 ~/ k), (_) => _ilerle());
  }

  void _ilerle() {
    if (_mesgul && !musteriEkrani) return; // kullanıcı dokunuyor/kaydırıyor: kare isteme
    final p = c.duration?.inMicroseconds ?? 1;
    final x = _bas + _sure.elapsedMicroseconds / p;
    if (gidisDonus) {
      final m = x % 2;
      c.value = m <= 1 ? m : 2 - m;
    } else {
      c.value = x % 1;
    }
  }

  void durdur() {
    _t?.cancel();
    _t = null;
    _sure.stop();
    c.stop();
  }
}
