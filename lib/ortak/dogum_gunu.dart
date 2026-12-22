import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/durum.dart';
import '../core/tema.dart';

/// DOĞUM GÜNÜ KUTLAMASI (2026-12-22, onaylı görsel /root/work/dogum-gunu/onizleme.html).
///
///  • Açılışta / öne gelişte (oturumluyken) GET /api/v1/dogum-gunu/bugun?kanal=personel;
///    kutla:true → kart + 5 sn konfeti, sonra POST goruldu {kanal:'personel'}. Günde bir kez.
///  • 12:00 bildirimi (url /dogum-gunu ya da data.tur=dogum_gunu) dokununca aynı kart:
///    sunucu o gün zaten gösterildiyse kutla:false döner → cihazda saklı bugünkü nesne açılır.
class Kutlama {
  const Kutlama({
    required this.ad,
    required this.yas,
    required this.baslik,
    required this.mesaj,
    required this.imza,
    required this.ustYazi,
    this.tarih,
  });

  final String ad;
  final int? yas;
  final String baslik;
  final String mesaj;
  final String imza;
  final String ustYazi;
  /// YYYY-AA-GG (Europe/Istanbul, sunucudan). Yoksa null.
  final String? tarih;

  /// Sunucu yanıtı → kutlama; kutla değilse ya da biçim bozuksa null.
  static Kutlama? oku(Object? v) {
    if (v is! Map) return null;
    final k = v['kutla'];
    final kutla = k == true || k == 1 || k == '1' || k == 'true';
    if (!kutla) return null;
    String metin(String a) {
      final x = v[a];
      return x == null ? '' : x.toString().trim();
    }

    final ad = metin('ad');
    final yasHam = v['yas'];
    final yas = yasHam is num ? yasHam.toInt() : int.tryParse(yasHam?.toString() ?? '');
    final baslik = metin('baslik');
    final tarih = metin('tarih');
    return Kutlama(
      ad: ad,
      yas: yas != null && yas > 0 && yas < 130 ? yas : null,
      baslik: baslik.isNotEmpty ? baslik : (ad.isNotEmpty ? 'İyi ki doğdun, $ad!' : 'İyi ki doğdun!'),
      mesaj: metin('mesaj'),
      imza: metin('imza'),
      ustYazi: metin('ust_yazi').isNotEmpty ? metin('ust_yazi') : 'Doğum günün kutlu olsun',
      tarih: RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(tarih) ? tarih : null,
    );
  }

  Map<String, dynamic> json() => {
        'kutla': true,
        'ad': ad,
        'yas': yas,
        'baslik': baslik,
        'mesaj': mesaj,
        'imza': imza,
        'ust_yazi': ustYazi,
        'tarih': tarih,
      };
}

/// Bildirim mi? (`url` = /dogum-gunu ya da `data.tur` = dogum_gunu)
bool dogumGunuBildirimi(Map n) {
  final d = n['data'];
  if (n['tur'] == 'dogum_gunu' || (d is Map && d['tur'] == 'dogum_gunu')) return true;
  final u = (n['url'] ?? (d is Map ? d['url'] : null))?.toString();
  return u != null && dogumGunuAdresi(u);
}

bool dogumGunuAdresi(String url) {
  final yol = Uri.tryParse(url)?.path ?? url;
  return yol == '/dogum-gunu' || yol == '/dogum_gunu';
}

class DogumGunu {
  DogumGunu._();

  static const _gosterildi = 'dogum_gunu_gosterildi';
  static const _nesne = 'dogum_gunu_nesne';
  static const kanal = 'personel';
  static DateTime _sonSoru = DateTime.fromMillisecondsSinceEpoch(0);
  static bool _acik = false;
  static Future<void>? _calisiyor;

  static String _bugun() {
    // Sunucu Europe/Istanbul (UTC+3, yaz saati yok) — cihaz saat dilimi ne olursa olsun.
    final d = DateTime.now().toUtc().add(const Duration(hours: 3));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// Açılış / öne geliş: sunucuya sor (en sık 10 dk'da bir), bugün gösterilmediyse aç.
  static Future<void> denetle() => _calisiyor ??= _denetle().whenComplete(() => _calisiyor = null);

  static Future<void> _denetle() async {
    final bugun = _bugun();
    if (_acik || Uyg.tercih.getString(_gosterildi) == bugun) return;
    if (DateTime.now().difference(_sonSoru) < const Duration(minutes: 10)) return;
    _sonSoru = DateTime.now();
    Kutlama? k;
    try {
      k = Kutlama.oku(await Uyg.api.get('/api/v1/dogum-gunu/bugun', sorgu: {'kanal': kanal}));
    } on ApiHata {
      return; // eski sunucu (404) / ağ yok: sessiz
    } catch (_) {
      return;
    }
    if (k == null) return;
    await _sakla(k, bugun);
    await _ac(k);
  }

  /// Bildirime dokunuldu: sunucudan iste; o gün zaten gösterildiyse saklı nesneyle aç.
  static Future<void> bildirimdenAc() async {
    if (_acik) return;
    final bugun = _bugun();
    Kutlama? k;
    try {
      k = Kutlama.oku(await Uyg.api.get('/api/v1/dogum-gunu/bugun', sorgu: {'kanal': kanal}));
    } catch (_) {}
    if (k != null) {
      await _sakla(k, bugun);
    } else {
      try {
        final s = Uyg.tercih.getString(_nesne);
        final o = s == null ? null : Kutlama.oku(jsonDecode(s));
        if (o != null && (o.tarih ?? '') == bugun) k = o;
      } catch (_) {}
    }
    if (k != null) await _ac(k);
  }

  static Future<void> _sakla(Kutlama k, String bugun) async {
    try {
      await Uyg.tercih.setString(_nesne, jsonEncode({...k.json(), 'tarih': k.tarih ?? bugun}));
    } catch (_) {}
  }

  static Future<void> _ac(Kutlama k) async {
    final ctx = Uyg.navigator.currentContext;
    if (ctx == null || _acik) return;
    _acik = true;
    unawaited(Uyg.tercih.setString(_gosterildi, _bugun()).then((_) {}, onError: (_) {}));
    unawaited(Uyg.api.post('/api/v1/dogum-gunu/goruldu', {'kanal': kanal}).then((_) {}, onError: (_) {}));
    // Pencere kapanana dek beklenmez (çağıran akış takılmasın).
    unawaited(kutlamaGoster(ctx, k).whenComplete(() => _acik = false));
  }
}

/// Kartı karartma + konfeti ile açar; "Teşekkürler" ya da 12 sn sonra kapanır.
Future<void> kutlamaGoster(BuildContext context, Kutlama k, {Duration otomatikKapan = const Duration(seconds: 12)}) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'Kapat',
    barrierColor: Colors.transparent, // karartma + bulanıklık katmanın kendisinde
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => KutlamaKatmani(kutlama: k, otomatikKapan: otomatikKapan),
    transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  );
}

class KutlamaKatmani extends StatefulWidget {
  const KutlamaKatmani({super.key, required this.kutlama, this.otomatikKapan = const Duration(seconds: 12), this.tohum});
  final Kutlama kutlama;
  final Duration? otomatikKapan;
  /// Test: konfeti dağılımı sabit.
  final int? tohum;

  @override
  State<KutlamaKatmani> createState() => _KutlamaKatmaniState();
}

class _KutlamaKatmaniState extends State<KutlamaKatmani> with TickerProviderStateMixin {
  late final AnimationController _konfeti = AnimationController(vsync: this, duration: const Duration(seconds: 5));
  late final AnimationController _gel = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  late final AnimationController _salla = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  Timer? _kapan;
  late final List<_Parca> _parcalar = _Parca.uret(math.Random(widget.tohum ?? DateTime.now().microsecond));
  bool _kapandi = false;

  @override
  void initState() {
    super.initState();
    final s = widget.otomatikKapan;
    if (s != null) _kapan = Timer(s, _kapat);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final azHareket = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (azHareket) {
      _gel.value = 1;
      _konfeti.value = 1;
      _salla.stop();
    } else if (!_gel.isAnimating && _gel.value == 0) {
      // Kart yerine oturunca pasta sallanmaya başlar (zamanlayıcısız).
      _gel.forward().whenCompleteOrCancel(() {
        if (mounted) _salla.repeat(reverse: true);
      });
      _konfeti.forward();
    }
  }

  void _kapat() {
    if (_kapandi || !mounted) return;
    _kapandi = true;
    Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _kapan?.cancel();
    _konfeti.dispose();
    _gel.dispose();
    _salla.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final azHareket = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Material(
      type: MaterialType.transparency,
      child: Stack(fit: StackFit.expand, children: [
        GestureDetector(
          onTap: _kapat,
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3),
            child: const ColoredBox(color: Color(0x6B0F172A)),
          ),
        ),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 64, 20, 24),
              child: AnimatedBuilder(
                animation: _gel,
                builder: (_, child) {
                  final t = Curves.easeOutBack.transform(_gel.value.clamp(0.0, 1.0));
                  return Opacity(
                    opacity: _gel.value.clamp(0.0, 1.0),
                    child: Transform.translate(offset: Offset(0, 20 * (1 - t)), child: Transform.scale(scale: .7 + .3 * t, child: child)),
                  );
                },
                child: _Kart(kutlama: widget.kutlama, salla: _salla, onTamam: _kapat),
              ),
            ),
          ),
        ),
        if (!azHareket)
          IgnorePointer(
            key: const ValueKey('konfeti'),
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _konfeti,
                builder: (_, _) => _konfeti.value >= 1 ? const SizedBox.shrink() : CustomPaint(painter: _KonfetiCizici(_parcalar, _konfeti.value)),
              ),
            ),
          ),
      ]),
    );
  }
}

class _Kart extends StatelessWidget {
  const _Kart({required this.kutlama, required this.salla, required this.onTamam});
  final Kutlama kutlama;
  final Animation<double> salla;
  final VoidCallback onTamam;

  static const _mor = Color(0xFF6D64E8);
  static const _mor2 = Color(0xFF4238B4);
  static const _grad = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_mor, _mor2]);

  @override
  Widget build(BuildContext context) {
    final pa = context.pa;
    final koyu = pa.koyu;
    final metin = koyu ? pa.metin : const Color(0xFF0F172A);
    final govde = koyu ? pa.soluk : const Color(0xFF334155);
    final imza = koyu ? pa.silik : const Color(0xFF64748B);
    final genis = MediaQuery.sizeOf(context).width >= 600;
    final k = kutlama;
    return Semantics(
      container: true,
      label: 'Doğum günü kutlaması',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 42),
            padding: EdgeInsets.fromLTRB(genis ? 26 : 18, 54, genis ? 26 : 18, genis ? 22 : 18),
            decoration: BoxDecoration(
              color: koyu ? pa.kart : Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: koyu ? Border.all(color: pa.kenar) : null,
              boxShadow: const [BoxShadow(color: Color(0x8C4238B4), blurRadius: 70, offset: Offset(0, 30), spreadRadius: -20)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(k.ustYazi.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.5, color: koyu ? const Color(0xFFA59CF7) : _mor)),
              const SizedBox(height: 6),
              Text(k.baslik,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: genis ? 26 : 22, fontWeight: FontWeight.w700, height: 1.2, color: metin)),
              if (k.yas != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    color: koyu ? const Color(0x405443D2) : const Color(0xFFF1F0FF),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                    Text('${k.yas}', style: TextStyle(fontSize: 30, height: 1, fontWeight: FontWeight.w800, color: koyu ? const Color(0xFFC7C2FF) : _mor2)),
                    const SizedBox(width: 6),
                    Text('yaşın kutlu olsun', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: koyu ? const Color(0xFFC7C2FF) : _mor2)),
                  ]),
                ),
              ],
              if (k.mesaj.isNotEmpty) ...[
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(k.mesaj, textAlign: TextAlign.center, style: TextStyle(fontSize: genis ? 15 : 14, height: 1.6, color: govde)),
                ),
              ],
              const SizedBox(height: 16),
              if (k.imza.isNotEmpty) ...[
                Text(k.imza, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: imza)),
                const SizedBox(height: 16),
              ],
              SizedBox(
                width: double.infinity,
                height: 46,
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: _grad, borderRadius: BorderRadius.circular(13)),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(13),
                      onTap: onTamam,
                      child: const Center(
                        child: Text('Teşekkürler', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          // Pasta rozeti (kartın üst kenarından taşar, hafifçe sallanır)
          AnimatedBuilder(
            animation: salla,
            builder: (_, child) => Transform.rotate(angle: (Curves.easeInOut.transform(salla.value) * 8 - 4) * math.pi / 180, child: child),
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                gradient: _grad,
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [BoxShadow(color: Color(0xB34238B4), blurRadius: 30, offset: Offset(0, 14), spreadRadius: -10)],
              ),
              child: const Center(child: CustomPaint(size: Size(46, 46), painter: PastaCizici())),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Onaylı görseldeki pasta simgesi (48×48 çizim alanı, beyaz çizgi + altın alevler).
class PastaCizici extends CustomPainter {
  const PastaCizici({this.renk = Colors.white, this.alev = const Color(0xFFF5B942)});
  final Color renk;
  final Color alev;

  @override
  void paint(Canvas canvas, Size size) {
    final o = size.width / 48;
    canvas.scale(o);
    final c = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(const Offset(8, 40), const Offset(40, 40), c);
    canvas.drawPath(
        Path()
          ..moveTo(10, 40)
          ..lineTo(10, 28)
          ..arcToPoint(const Offset(14, 24), radius: const Radius.circular(4))
          ..lineTo(34, 24)
          ..arcToPoint(const Offset(38, 28), radius: const Radius.circular(4))
          ..lineTo(38, 40),
        c);
    final krema = Path()..moveTo(10, 31);
    for (final x in [10.0, 17.0, 24.0, 31.0]) {
      krema.cubicTo(x + 3, 33.5, x + 5, 33.5, x + 7, 31);
    }
    canvas.drawPath(krema, c);
    final a = Paint()..color = alev;
    final ac = Paint()
      ..color = alev
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round;
    for (final x in [17.0, 24.0, 31.0]) {
      canvas.drawLine(Offset(x, 24), Offset(x, 18), c);
      final p = Path()
        ..moveTo(x, 14)
        ..cubicTo(x - 1.2, 12.6, x - 1.2, 11.2, x, 10)
        ..cubicTo(x + 1.2, 11.2, x + 1.2, 12.6, x, 14)
        ..close();
      canvas.drawPath(p, a);
      canvas.drawPath(p, ac);
    }
  }

  @override
  bool shouldRepaint(PastaCizici old) => old.renk != renk || old.alev != alev;
}

class _Parca {
  _Parca(this.x, this.vx, this.vy, this.boy, this.aci, this.donus, this.renk, this.yuvarlak);
  final double x, vx, vy, boy, aci, donus;
  final Color renk;
  final bool yuvarlak;

  static const renkler = [
    Color(0xFF6D64E8), Color(0xFF4238B4), Color(0xFFF5B942), Color(0xFFFF6B8B),
    Color(0xFF34D399), Color(0xFF38BDF8), Colors.white,
  ];

  /// Göreli birimler (ekran genişliği/yüksekliği oranı); önizlemedeki fıskiye ile aynı his.
  static List<_Parca> uret(math.Random r) => [
        for (var i = 0; i < 150; i++)
          _Parca(
            .5 + (r.nextDouble() - .5) * .2,
            (r.nextDouble() - .5) * .022,
            -(r.nextDouble() * .022 + .008),
            r.nextDouble() * 5 + 3,
            r.nextDouble() * 6,
            (r.nextDouble() - .5) * .3,
            renkler[i % renkler.length],
            r.nextDouble() < .3,
          ),
      ];
}

/// 5 sn konfeti: merkezden fışkırır, yerçekimiyle düşer, sona doğru solar.
class _KonfetiCizici extends CustomPainter {
  _KonfetiCizici(this.parcalar, this.t);
  final List<_Parca> parcalar;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Önizleme 60 kare/sn adımlarıyla çiziyordu: n kare sonra konum kapalı biçimde.
    final n = t * 5 * 60;
    final alfa = (1 - t).clamp(0.0, 1.0);
    // vx her karede ×0.992 → toplam yer değiştirme geometrik dizi.
    final surtunme = (1 - math.pow(.992, n)) / (1 - .992);
    final p = Paint();
    for (final q in parcalar) {
      final x = q.x * w + q.vx * w * surtunme;
      final y = h * .55 + q.vy * h * n + h * .00045 * n * (n + 1) / 2;
      if (y > h + 20 || x < -20 || x > w + 20) continue;
      p.color = q.renk.withValues(alpha: alfa);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(q.aci + q.donus * n);
      if (q.yuvarlak) {
        canvas.drawCircle(Offset.zero, q.boy / 2.4, p);
      } else {
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: q.boy, height: q.boy / 2), p);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_KonfetiCizici old) => old.t != t;
}
