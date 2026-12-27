import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/gorsel_onbellek.dart';

/// Adres SVG mi (demo/otomatik ürün görselleri `/storage/tenants/<id>/demo/*.svg`).
bool svgMi(String url) {
  final yol = (Uri.tryParse(url)?.path ?? url).toLowerCase();
  return yol.endsWith('.svg');
}

/// ÜRÜN GÖRSELİ — web `<img :src="image_thumb_url || image_url">` karşılığı.
/// Web SVG'yi doğrudan çizer; CachedNetworkImage SVG çizemediği için uygulamada
/// bu ürünler boş/ikonlu kalıyordu. SVG → SvgPicture, diğerleri → önbellekli resim.
///
/// [yedek] görsel yüklenirken ve hata durumunda görünür (arkada durur; SVG
/// çizilemezse üstü boş kalır ve yedek görünür — eski flutter_svg'de
/// errorBuilder olmadığından bu yol iki sürümde de çalışır).
class UrunGorseli extends StatelessWidget {
  const UrunGorseli(this.url, {super.key, this.fit = BoxFit.cover, this.yedek, this.genislik, this.yukseklik, this.onbellekGenislik});

  final String url;
  final BoxFit fit;
  final Widget? yedek;
  final double? genislik;
  final double? yukseklik;
  final int? onbellekGenislik;

  /// Yalnız ekran görüntüsü testleri: ağsız ortamda görseli dosyadan çizer (uygulamada hep null).
  static Widget? Function(String url, BoxFit fit)? testCizici;

  @override
  Widget build(BuildContext context) {
    final alt = yedek ?? const SizedBox.shrink();
    final test = testCizici?.call(url, fit);
    if (test != null) return test;
    if (svgMi(url)) {
      return SizedBox(
        width: genislik,
        height: yukseklik,
        child: Stack(fit: StackFit.expand, children: [
          alt,
          SvgPicture.network(url, fit: fit, width: genislik, height: yukseklik, placeholderBuilder: (_) => const SizedBox.shrink()),
        ]),
      );
    }
    Widget resim(int? cozum) => CachedNetworkImage(
          cacheManager: GorselOnbellek.yonetici,
          imageUrl: url,
          fit: fit,
          width: genislik,
          height: yukseklik,
          memCacheWidth: cozum,
          fadeInDuration: const Duration(milliseconds: 120),
          placeholder: (_, _) => alt,
          // Önbellek yolu hata verirse görsel doğrudan ağdan denenir (yer tutucuda takılı kalmasın).
          errorWidget: (_, _, _) => Image.network(url, fit: fit, width: genislik, height: yukseklik, cacheWidth: cozum, errorBuilder: (_, _, _) => alt),
        );
    if (onbellekGenislik != null) return resim(onbellekGenislik);
    /* BELLEK/AKICILIK (2026-12-16): genişlik verilmemişse resim kutunun boyunda
       çözülür (ör. 1200 px fotoğraf 130 px kart için 1200 px açılmaz). Kutunun
       büyük kenarı esas alınır; 16'lık adımlarla yuvarlanır (pencere boyu
       değişince önbellek patlamasın). */
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    if (genislik != null) return resim(_adim(math.max(genislik!, yukseklik ?? 0) * dpr));
    return LayoutBuilder(builder: (_, k) {
      final g = k.maxWidth.isFinite ? k.maxWidth : 0.0;
      final y = k.maxHeight.isFinite ? k.maxHeight : 0.0;
      final kenar = math.max(g, y);
      // Ölçü bilinmiyorsa (sınırsız) ya da tam ekran büyütmede asıl çözünürlük.
      return resim(kenar <= 0 || kenar * dpr > 1400 ? null : _adim(kenar * dpr));
    });
  }

  /// Yalnız genişlik sınırlanır (en-boy korunur); yatay fotoğraf kare kutuyu
  /// kapak olarak doldururken bulanıklaşmasın diye 1,6 kat pay.
  static int _adim(double px) => ((px * 1.6 / 16).ceil() * 16).clamp(64, 1600).toInt();
}
