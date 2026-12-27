import 'dart:async';

import 'durum.dart';
import 'gorsel_onbellek.dart';
import 'modeller.dart';

/// Sipariş kataloğu: bellekte tek kopya + diskte kalıcı + ETag.
///
/// Sunucu katalog sürümünden ETag üretir; menü değişmediyse 304 döner ve
/// gövde inmez. Adisyon ekranı bu yüzden ANINDA açılır, fiyat değişince
/// ilk açılışta tazelenir.
class KatalogDeposu {
  KatalogDeposu._();
  static final KatalogDeposu ornek = KatalogDeposu._();

  Katalog? katalog;
  String? _etag;
  int? _sube;
  Future<Katalog?>? _suren;

  Future<Katalog?> yukle(UygulamaDurumu durum) => _suren ??= _yukle(durum).whenComplete(() => _suren = null);

  /// HIZLI AÇILIŞ (2026-12-16): ağı BEKLEMEDEN bellekteki ya da diskteki son katalog.
  /// Ekran önce bununla çizilir, ardından [yukle] sunucudan tazeler (ETag/304).
  Future<Katalog?> yerel(UygulamaDurumu durum) async {
    final sube = durum.oturum?.subeId ?? 0;
    if (_sube == sube && katalog != null) return katalog;
    final ad = 'katalog_$sube';
    try {
      final ham = await durum.onbellekOku(ad);
      if (ham == null) return null;
      if (_sube != sube || katalog == null) {
        _sube = sube;
        katalog = Katalog(ham);
        _etag = durum.tercihOku('${ad}_etag');
      }
      return katalog;
    } catch (_) {
      return null;
    }
  }

  Future<Katalog?> _yukle(UygulamaDurumu durum) async {
    final sube = durum.oturum?.subeId ?? 0;
    final ad = 'katalog_$sube';

    if (_sube != sube) {
      katalog = null;
      _etag = null;
      _sube = sube;
    }

    if (katalog == null) {
      final ham = await durum.onbellekOku(ad);
      if (ham != null) {
        katalog = Katalog(ham);
        _etag = durum.tercihOku('${ad}_etag');
      }
    }

    try {
      final r = await durum.api.getEtagli('/api/v1/orders/catalog', _etag, sorgu: {'branch_id': sube});
      if (r != null) {
        final ham = (r.veri as Map).cast<String, dynamic>();
        katalog = Katalog(ham);
        _etag = r.etag;
        await durum.onbellekYaz(ad, ham);
        await durum.tercihYaz('${ad}_etag', r.etag);
      }
      // KALICI GÖRSEL ÖNBELLEĞİ (1.2.208): menü değişince ya da oturumda ilk kez —
      // kalkan görseller cihazdan silinir, yeniler arka planda bir kez iner.
      if (r != null || !_gorselEsitlendi) {
        _gorselEsitlendi = true;
        final k = katalog;
        if (k != null) unawaited(GorselOnbellek.esitle(gorselAdresleri(k)));
      }
    } catch (_) {
      // Ağ yoksa elimizdeki katalogla devam.
      if (katalog == null) rethrow;
    }
    return katalog;
  }

  bool _gorselEsitlendi = false;

  /// Katalogdaki tüm ürün görselleri (kartın küçük boyu + büyütme/KDS için asıl boy).
  static Iterable<String?> gorselAdresleri(Katalog k) sync* {
    for (final u in k.urunler) {
      yield u.ham['image_thumb_url'] as String?;
      yield u.ham['image_url'] as String?;
    }
  }
}
