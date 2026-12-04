import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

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

  @override
  Widget build(BuildContext context) {
    final alt = yedek ?? const SizedBox.shrink();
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
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      width: genislik,
      height: yukseklik,
      memCacheWidth: onbellekGenislik,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (_, _) => alt,
      errorWidget: (_, _, _) => alt,
    );
  }
}
