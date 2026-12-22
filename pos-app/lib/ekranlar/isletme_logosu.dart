// İşletme logosu — tezgâh üst kartı ve müşteri ekranı ortak (2026-12-16).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../core/api.dart';

/// İŞLETME LOGOSU (2026-12-15): uygulamanın kendi HTTP bağlantısıyla (Api.indir)
/// indirilir — macOS'ta görsel önbellek katmanı logoyu yükleyemiyor, yerine harf
/// çıkıyordu. Bayt süreç boyunca bellekte tutulur (her yeniden çizimde inmez).
/// [api] yoksa (müşteri ekranı ayrı pencere/motor) düz HTTPS ile indirilir.
class IsletmeLogosu extends StatefulWidget {
  const IsletmeLogosu({super.key, this.api, required this.yol, required this.yedek, this.onbellekGenislik = 256});
  final Api? api;
  final String yol;
  final Widget yedek;

  /// Çözme genişliği (piksel). Müşteri ekranı gerçek boy × DPR verir (4K'da bulanık olmasın).
  final int onbellekGenislik;

  static final Map<String, Uint8List?> _bellek = {};

  /// AÇILIŞTA ÖNCEDEN ISIT (2026-12-22, 1.2.185): disk önbelleğindeki logo belleğe alınır;
  /// ilk karede logo hazır olur ("önce harf, sonra logo" sıçraması yok). Müşteri ekranı
  /// süreci runApp'ten önce çağırır.
  static Future<void> onIsit(String? yol) async {
    if (yol == null || yol.isEmpty || _bellek[yol] != null) return;
    try {
      final f = await _diskDosyasi(yol);
      if (f != null && await f.exists()) {
        final b = await f.readAsBytes();
        if (b.isNotEmpty) _bellek[yol] = b;
      }
    } catch (_) {}
  }

  static Future<File?> _diskDosyasi(String y) async {
    try {
      final d = await getApplicationSupportDirectory();
      return File('${d.path}${Platform.pathSeparator}isletme_logo_${y.hashCode.toUnsigned(32)}.bin');
    } catch (_) {
      return null;
    }
  }

  @override
  State<IsletmeLogosu> createState() => _IsletmeLogosuState();
}

class _IsletmeLogosuState extends State<IsletmeLogosu> {
  Uint8List? _b;
  bool _hata = false;
  // Disk önbelleğine bakılana dek (birkaç ms) yedek (baş harf) GÖRÜNMEZ çizilir: önbellekte
  // logo varsa ekranda önce harf belirip sonra logoya dönmez (1.2.185).
  bool _diskBakildi = false;

  @override
  void initState() {
    super.initState();
    _b = IsletmeLogosu._bellek[widget.yol];
    _yukle();
  }

  @override
  void didUpdateWidget(covariant IsletmeLogosu eski) {
    super.didUpdateWidget(eski);
    if (eski.yol != widget.yol) {
      _b = IsletmeLogosu._bellek[widget.yol];
      _hata = false;
      _diskBakildi = false;
      _yukle();
    }
  }

  /// Disk önbelleği: uygulama açılır açılmaz logo hazır (ağ beklenmez, harf→logo sıçraması yok).
  Future<File?> _dosya(String y) => IsletmeLogosu._diskDosyasi(y);

  Future<void> _yukle([int deneme = 0]) async {
    final y = widget.yol;
    final bel = IsletmeLogosu._bellek[y];
    if (bel != null) {
      _diskBakildi = true;
      if (!identical(_b, bel) || _hata) {
        setState(() {
          _b = bel;
          _hata = false;
        });
      }
      return;
    }
    final f = await _dosya(y);
    if (deneme == 0 && f != null) {
      try {
        if (await f.exists()) {
          final b = await f.readAsBytes();
          if (b.isNotEmpty && mounted && widget.yol == y) setState(() => _b = b);
        }
      } catch (_) {}
    }
    if (mounted && widget.yol == y && !_diskBakildi) setState(() => _diskBakildi = true);
    Uint8List? b;
    try {
      b = await widget.api?.indir(y);
    } catch (_) {
      b = null;
    }
    // Yedek yol: oturum çerezi/başlıklarından bağımsız düz HTTPS (macOS'ta bazı ağlarda gerekebiliyor).
    if (b == null || b.isEmpty) {
      try {
        final api = widget.api;
        if (!y.startsWith('http') && api == null) throw const FormatException('göreli yol');
        final u = y.startsWith('http') ? Uri.parse(y) : api!.taban.resolve(y);
        final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
        final rq = await c.getUrl(u);
        final rs = await rq.close();
        if (rs.statusCode == 200) {
          final bb = BytesBuilder(copy: false);
          await for (final p in rs) {
            bb.add(p);
          }
          b = bb.takeBytes();
        }
        c.close();
      } catch (_) {}
    }
    if (b != null && b.isNotEmpty) {
      IsletmeLogosu._bellek[y] = b;
      if (f != null) unawaited(f.writeAsBytes(b, flush: true).then((_) {}, onError: (_) {}));
    }
    if (!mounted || widget.yol != y) return;
    if (b == null || b.isEmpty) {
      // Açılışta ağ/oturum henüz hazır değilse: 3 / 10 / 30 sn sonra yeniden dene.
      if (_b == null) setState(() => _hata = true);
      if (deneme < 3) Future.delayed(Duration(seconds: const [3, 10, 30][deneme]), () => mounted && widget.yol == y ? _yukle(deneme + 1) : null);
      return;
    }
    setState(() {
      _b = b;
      _hata = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    if (b == null && !_diskBakildi) return Opacity(opacity: 0, child: widget.yedek);
    if (b == null || _hata) return widget.yedek;
    return Image.memory(b, fit: BoxFit.cover, cacheWidth: widget.onbellekGenislik, gaplessPlayback: true, errorBuilder: (_, _, _) => widget.yedek);
  }
}
