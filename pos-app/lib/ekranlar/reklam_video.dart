// MÜŞTERİ EKRANI REKLAM VİDEOSU (2026-12-14).
//
// Android/iOS/macOS: video_player; Windows 10+: video_player_win (Media Foundation).
// Windows 7 derlemesi bu dosyanın yerine overlay'deki kapak-görseli taslağını kullanır.
// Video açılamazsa (codec yok, ağ yok) kapak görseli gösterilir ve süre dolunca
// sıradaki öğeye geçilir — ekran hiçbir durumda takılı kalmaz.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Bu derlemede video oynatılabilir mi (Win7 taslağında false).
const bool reklamVideoDestekli = true;

class ReklamVideo extends StatefulWidget {
  const ReklamVideo({super.key, required this.url, this.poster, this.ses = false, required this.bitti, this.yedekSureMs = 15000, this.oynuyor});
  final String url;
  final String? poster;
  final bool ses;
  final VoidCallback bitti;

  /// Video oynamaya başladı (alanı tamamen örtüyor); arkadaki kapak çizilmeyebilir.
  final VoidCallback? oynuyor;

  /// Video açılamazsa kapağın ekranda kalacağı süre.
  final int yedekSureMs;

  @override
  State<ReklamVideo> createState() => _ReklamVideoState();
}

class _ReklamVideoState extends State<ReklamVideo> {
  VideoPlayerController? _v;
  Timer? _yedek;
  Timer? _bekci;
  bool _bitti = false;
  bool _hata = false;

  @override
  void initState() {
    super.initState();
    _baslat();
  }

  Future<void> _baslat() async {
    try {
      final v = VideoPlayerController.networkUrl(Uri.parse(widget.url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      _v = v;
      await v.initialize().timeout(const Duration(seconds: 20));
      if (!mounted) return;
      await v.setVolume(widget.ses ? 1 : 0);
      v.addListener(_izle);
      await v.play();
      // Güvenlik: video süresi + 5 sn içinde bitmediyse (takılma) yine de geç.
      final sure = v.value.duration;
      _bekci = Timer(sure > Duration.zero ? sure + const Duration(seconds: 5) : const Duration(minutes: 3), _son);
      setState(() {});
      widget.oynuyor?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() => _hata = true);
      _yedek = Timer(Duration(milliseconds: widget.yedekSureMs), _son);
    }
  }

  void _izle() {
    final v = _v;
    if (v == null) return;
    final d = v.value;
    if (d.hasError) {
      _son();
      return;
    }
    if (d.isInitialized && d.duration > Duration.zero && d.position >= d.duration - const Duration(milliseconds: 250) && !d.isPlaying) _son();
  }

  void _son() {
    if (_bitti) return;
    _bitti = true;
    widget.bitti();
  }

  @override
  void dispose() {
    _yedek?.cancel();
    _bekci?.cancel();
    _v?.removeListener(_izle);
    _v?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    if (_hata || v == null || !v.value.isInitialized) {
      final p = widget.poster;
      return p == null || p.isEmpty
          ? const SizedBox.expand()
          : Image.network(p, fit: BoxFit.cover, width: double.infinity, height: double.infinity, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => const SizedBox.expand());
    }
    return ReklamVideoKaplama(boyut: v.value.size, child: VideoPlayer(v));
  }
}

/// Videoyu doğal boyutunda çizip alanı oran korunarak TAM doldurur (CSS object-fit: cover).
/// Önceki `Center(AspectRatio(...))` bazı Windows/Android sürücülerinde `size` geç/0
/// geldiğinde 16:9 varsayımıyla basık görünüyor, farklı oranlı ekranda siyah şerit bırakıyordu.
/// Doku fiziksel piksellerde örneklendiği için devicePixelRatio ayrıca ölçeklenmez.
class ReklamVideoKaplama extends StatelessWidget {
  const ReklamVideoKaplama({super.key, required this.boyut, required this.child});
  final Size boyut;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final b = boyut.width > 0 && boyut.height > 0 ? boyut : const Size(1920, 1080);
    return SizedBox.expand(
      child: ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(width: b.width, height: b.height, child: child),
        ),
      ),
    );
  }
}
