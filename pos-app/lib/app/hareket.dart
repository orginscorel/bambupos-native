import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/animasyonsuz.dart';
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

  /// Animasyonsuz mod (Akıcılık › Tüm animasyonlar kapalı) ya da elle 'Hafif'.
  static bool get yok => Animasyonsuz.acik || CizimModu.hafif.value;

  /// Merkezi süre: animasyonsuz modda 0 (geçiş aynı karede biter).
  static Duration sure(Duration d) => yok ? Duration.zero : d;

  /// Programatik kaydırma: animasyonsuz modda jumpTo.
  static Future<void> kaydir(ScrollController c, double hedef, {Duration sure = const Duration(milliseconds: 320), Curve egri = Curves.easeOutCubic}) {
    if (!c.hasClients) return Future.value();
    if (yok) {
      c.jumpTo(hedef);
      return Future.value();
    }
    return c.animateTo(hedef, duration: sure, curve: egri);
  }

  /// showModalBottomSheet(transitionAnimationController:) — animasyonsuz modda
  /// 0 ms denetleyici (alt pencere aynı karede açılır/kapanır); değilse null (varsayılan).
  static AnimationController? altPencere(BuildContext context) {
    if (!yok) return null;
    final c = AnimationController(vsync: Navigator.of(context), duration: Duration.zero, reverseDuration: Duration.zero);
    // Rota denetleyiciyi kendisi bırakmaz: kapanınca (dismissed) bir süre sonra bırak.
    var acildi = false;
    void durum(AnimationStatus s) {
      if (s == AnimationStatus.completed) acildi = true;
      if (s == AnimationStatus.dismissed && acildi) {
        c.removeStatusListener(durum);
        Future.delayed(const Duration(seconds: 2), c.dispose);
      }
    }

    c.addStatusListener(durum);
    return c;
  }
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
    // Animasyonsuz: aynı ağaç, bitmiş animasyonla (çalışırken açılıp kapanınca sayfa korunur).
    if (Hareket.kapali(context)) return _SayfaGecisi(animation: kAlwaysCompleteAnimation, arka: kAlwaysDismissedAnimation, child: child);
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

/// ANİMASYONSUZ (2026-12-23): sayfa aynı karede (süre 0); ağaç PosSayfaGecisi ile aynı
/// (_SayfaGecisi, bitmiş animasyon) — mod çalışırken değişince açık sayfalar korunur.
class AnindaSayfaGecisi extends PosSayfaGecisi {
  const AnindaSayfaGecisi();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      _SayfaGecisi(animation: kAlwaysCompleteAnimation, arka: kAlwaysDismissedAnimation, child: child);
}

PageTransitionsTheme posSayfaGecisleri({bool aninda = false}) => aninda
    ? const PageTransitionsTheme(builders: {
        TargetPlatform.android: AnindaSayfaGecisi(),
        TargetPlatform.windows: AnindaSayfaGecisi(),
        TargetPlatform.macOS: AnindaSayfaGecisi(),
        TargetPlatform.linux: AnindaSayfaGecisi(),
        TargetPlatform.fuchsia: AnindaSayfaGecisi(),
        TargetPlatform.iOS: AnindaSayfaGecisi(),
      })
    : const PageTransitionsTheme(builders: {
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
  Duration get transitionDuration => Hareket.sure(Hareket.ucuz ? const Duration(milliseconds: 160) : Hareket.orta);

  @override
  Duration get reverseTransitionDuration => Hareket.sure(Hareket.ucuz ? const Duration(milliseconds: 80) : Hareket.kisa);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final kapali = Hareket.kapali(context);
    if (kapali && !Hareket.ucuz) return child;
    if (Hareket.ucuz) {
      // Saydamlıksız: pencere kısa bir kaymayla yerine oturur, kapanırken anında kalkar.
      // Animasyonsuz: aynı ağaç, kayma yok (çalışırken açılıp kapanınca pencere korunur).
      final Animation<double> k = kapali ? kAlwaysCompleteAnimation : CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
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
    // Animasyonsuz: aynı ağaç, süre 0 (sekme aynı karede gelir; çalışırken açılıp
    // kapanınca açık ekran korunur).
    final sure = Hareket.kapali(context) ? Duration.zero : Hareket.orta;
    // Eski ekran sönmez: yenisi (tek saydamlık katmanı) onun üstünde belirir,
    // giriş bitince eskisi kaldırılır.
    return AnimatedSwitcher(
      duration: sure,
      reverseDuration: sure,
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
          duration: Hareket.sure(const Duration(milliseconds: 110)),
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

  // ── TEK PAYLAŞILAN SAAT (2026-12-22, 1.2.185; işletme: "Windows'ta boşta %40–50 CPU") ──
  // Eskiden her döngü KENDİ Timer.periodic'ini kuruyordu; zamanlayıcılar farklı anlarda
  // tetiklendiği için kareler birleşmiyordu: tezgâh logo kartı 2 döngü × 30 = ~60 kare/sn,
  // müşteri ekranı 3 döngü × 20 = ~60 kare/sn (her kare bütün pencereyi yeniden birleştirir).
  // Artık bütün döngüler TEK zamanlayıcıyla aynı karede ilerler (hız/görünüm aynı: 30 / 20 kare).
  // Zamanlayıcı TickerMode'u bilmediğinden görünmeyen (üstüne tam sayfa açılmış rota,
  // Offstage) ve pencere küçültülmüş/gizliyken döngü bekler; görünür olunca kaldığı yerden sürer.
  static final _kayit = <OrtamDongusu>{};
  static Timer? _saat;
  static int _saatKare = 0;
  static bool _gizli = false;
  static _OrtamYasamGozcusu? _gozcu;

  /// Şu an kare üreten süs döngüsü sayısı (Performans göstergesi; boşta/görünmezken 0).
  static final etkinSayisi = ValueNotifier<int>(0);

  /// Kayıtlı (başlatılmış) döngü sayısı: görünmeyen/bekleyenler dahil.
  static int get kayitliSayisi => _kayit.length;

  /// Paylaşılan saat çalışıyor mu (testler).
  @visibleForTesting
  static bool get saatCalisiyor => _saat != null;

  /// Pencere küçültüldü / gizlendi (yaşam döngüsü; testler de çağırır).
  @visibleForTesting
  static void pencereGizli(bool g) {
    if (_gizli == g) return;
    _gizli = g;
    _yenidenKur();
  }

  bool _istendi = false;
  bool _gorunur = true;
  bool _beklet = false;
  final _sure = Stopwatch();
  double _bas = 0;
  VoidCallback? _tmBirak;

  bool get calisiyor => _istendi;

  /// Sahibi görünür mü (TickerMode; [baglan] çağrılmadıysa hep true).
  bool get gorunur => _gorunur;

  bool get _etkin => _istendi && _gorunur && !_beklet && !_gizli && !_durgun;

  /// ANİMASYONSUZ (2026-12-23): sahibin ağacında "Tüm animasyonlar kapalı" açıksa süs
  /// durağan çizilir (kaldığı karede durur). Kapsam [baglan] ile okunur — müşteri
  /// ekranı ağacında kapsam yoktur, orada süsler her modda döner.
  bool _durgun = false;

  /// .repeat() ile dönen (Windows dışı, sınırsız kare) döngü.
  bool _tekrar = false;

  /// Ekran kendi bilgisiyle bekletir (ör. müşteri ekranında reklam tam ekranı örterken
  /// arkadaki sahne). Görünüm değişmez: döngü görünmeyen yerde durur.
  set beklet(bool b) {
    if (_beklet == b) return;
    _beklet = b;
    _yenidenKur();
  }

  /// Döngüyü sahibinin TickerMode'una bağlar (didChangeDependencies'te çağrılır):
  /// üstünde tam sayfa ekran açıkken / Offstage'deyken kare istenmez.
  void baglan(BuildContext context) {
    final durgun = Animasyonsuz.of(context);
    if (durgun != _durgun) {
      _durgun = durgun;
      if (_tekrar && _istendi) {
        durgun ? c.stop() : c.repeat(reverse: gidisDonus);
      } else {
        _yenidenKur();
      }
    }
    _tmBirak?.call();
    final n = TickerMode.getValuesNotifier(context);
    void degisti() {
      final g = n.value.enabled;
      if (g == _gorunur) return;
      _gorunur = g;
      _yenidenKur();
    }

    n.addListener(degisti);
    _tmBirak = () => n.removeListener(degisti);
    degisti();
  }

  void baslat() {
    if (_istendi) return;
    _istendi = true;
    final k = kare;
    if (k == null) {
      _tekrar = true;
      if (!_durgun) c.repeat(reverse: gidisDonus); // Ticker: TickerMode'u kendisi uygular
      return;
    }
    _bas = c.value;
    _sure.reset();
    _kayit.add(this);
    _gozcu ??= _OrtamYasamGozcusu.kur();
    _yenidenKur();
  }

  void _ilerle() {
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
    _tmBirak?.call();
    _tmBirak = null;
    _istendi = false;
    _tekrar = false;
    _sure.stop();
    c.stop();
    if (_kayit.remove(this)) _yenidenKur();
  }

  /// Etkin döngülerin kronometresi çalışır, diğerleri durur (kaldığı yerden sürer);
  /// en az bir etkin döngü varsa tek zamanlayıcı kurulur.
  static void _yenidenKur() {
    var n = 0;
    for (final o in _kayit) {
      if (o._etkin) {
        n++;
        if (!o._sure.isRunning) o._sure.start();
      } else if (o._sure.isRunning) {
        o._sure.stop();
      }
    }
    final k = kare ?? windowsKare;
    if (n == 0) {
      _saat?.cancel();
      _saat = null;
    } else if (_saat == null || _saatKare != k) {
      _saat?.cancel();
      _saatKare = k;
      _saat = Timer.periodic(Duration(microseconds: 1000000 ~/ k), (_) => _tik());
    }
    // Dinleyiciye (gösterge) kare dışında haber ver: kurulum sırasında çağrılabilir.
    if (etkinSayisi.value != n) scheduleMicrotask(() => etkinSayisi.value = n);
  }

  static void _tik() {
    if (_mesgul && !musteriEkrani) return; // kullanıcı dokunuyor/kaydırıyor: kare isteme
    // Hepsi aynı olay turunda → tek kare.
    for (final o in _kayit.toList(growable: false)) {
      if (o._etkin) o._ilerle();
    }
  }
}

/// Pencere küçültülünce / gizlenince (hidden, paused) süsler durur; odak kaybı
/// (inactive) görünür pencerede animasyonu DURDURMAZ (müşteri ekranı hep odaksız).
class _OrtamYasamGozcusu with WidgetsBindingObserver {
  _OrtamYasamGozcusu._();

  static _OrtamYasamGozcusu kur() {
    final g = _OrtamYasamGozcusu._();
    WidgetsBinding.instance.addObserver(g);
    return g;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    OrtamDongusu.pencereGizli(s == AppLifecycleState.hidden || s == AppLifecycleState.paused || s == AppLifecycleState.detached);
  }
}
