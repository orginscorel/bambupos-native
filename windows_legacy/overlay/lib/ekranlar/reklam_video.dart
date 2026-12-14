// WINDOWS 7 TASLAĞI (2026-12-14): Win7'de Media Foundation video oynatıcı yok
// (video_player_win Windows 10 ister). Reklam videosunun KAPAK görseli
// gösterilir, süre dolunca sıradaki öğeye geçilir. Ana derleme gerçek
// oynatıcıyı (pos-app/lib/ekranlar/reklam_video.dart) kullanır.
import 'dart:async';

import 'package:flutter/material.dart';

const bool reklamVideoDestekli = false;

class ReklamVideo extends StatefulWidget {
  const ReklamVideo({super.key, required this.url, this.poster, this.ses = false, required this.bitti, this.yedekSureMs = 15000});
  final String url;
  final String? poster;
  final bool ses;
  final VoidCallback bitti;
  final int yedekSureMs;

  @override
  State<ReklamVideo> createState() => _ReklamVideoState();
}

class _ReklamVideoState extends State<ReklamVideo> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer(Duration(milliseconds: widget.yedekSureMs), widget.bitti);
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.poster;
    return p == null || p.isEmpty ? const SizedBox.expand() : Image.network(p, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.expand());
  }
}
