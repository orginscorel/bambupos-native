import 'package:flutter/material.dart';

import '../app/tema.dart';
import '../core/bicim.dart';
import '../core/modeller.dart';
import 'urun_gorseli.dart';

/// ÇAPRAZ SATIŞ (2026-12-20, eklenti capraz_satis — web 0.38.81 birebir).
/// Seçenek penceresindeki "Çapraz satış önerileri" bölümü ile sepet altındaki öneri
/// şeridinin ortak parçaları: başlık satırı ve küçük ürün kartı (web .cs-b / .cs-k).

/// En ucuz fiyat (boylu üründe en küçük boy).
int caprazFiyat(Urun u) => u.varyantlar.isNotEmpty ? u.varyantlar.map((v) => v.fiyat).reduce((a, b) => a < b ? a : b) : u.fiyat;

/// Başlık: marka kutulu simge + kalın başlık + soluk açıklama (+ isteğe bağlı kapat).
class CaprazBaslik extends StatelessWidget {
  const CaprazBaslik({super.key, required this.baslik, this.vurgu, this.aciklama, this.aciklamaIkon, this.kapat});

  /// [vurgu] verilirse başlığın başına marka renginde yazılır (ör. "Latte" + " yanına önerin").
  final String baslik;
  final String? vurgu;
  final String? aciklama;
  final IconData? aciklamaIkon;
  final VoidCallback? kapat;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(color: Renk.marka, borderRadius: BorderRadius.circular(8)),
        child: const Icon(Icons.auto_awesome_rounded, size: 15, color: Colors.white),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text.rich(
          TextSpan(children: [
            if (vurgu != null) TextSpan(text: vurgu, style: TextStyle(color: Renk.marka)),
            TextSpan(text: baslik),
          ]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi),
        ),
      ),
      if (aciklama != null || aciklamaIkon != null) ...[
        const SizedBox(width: 8),
        if (aciklamaIkon != null) Icon(aciklamaIkon, size: 13, color: Renk.soluk),
        if (aciklama != null) ...[
          if (aciklamaIkon != null) const SizedBox(width: 4),
          Text(aciklama!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.soluk)),
        ],
      ],
      if (kapat != null) ...[
        const Spacer(),
        IconButton(
          onPressed: kapat,
          tooltip: 'Öneriyi kapat',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          padding: EdgeInsets.zero,
          icon: Icon(Icons.close_rounded, size: 17, color: Renk.soluk),
        ),
      ],
    ]);
  }
}

/// Küçük öneri kartı (web .cs-k): görsel 42, ad, fiyat, sağda + / ✓.
/// [secili]: seç/bırak durumu (✓ yeşil); [ek]: fiyatın yanına soluk not (ör. "seçenek sonra").
class CaprazKarti extends StatelessWidget {
  const CaprazKarti({super.key, required this.urun, required this.bas, this.secili = false, this.ek, this.ilk = false, this.adres});

  final Urun urun;
  final VoidCallback bas;
  final bool secili;
  final String? ek;

  /// Müşteri ekranında gösterilen öneri (marka çerçeve + dolu +).
  final bool ilk;

  /// Göreli görsel adresini tam adrese çevirir.
  final String Function(String)? adres;

  @override
  Widget build(BuildContext context) {
    final ek = secili;
    final basari = Renk.basari;
    final kenar = ek ? basari : (ilk ? Renk.marka : Renk.cizgi);
    final g = urun.gorsel;
    final yedek = Center(child: Icon(Icons.local_cafe_outlined, size: 18, color: Renk.soluk));
    final Color arZemin = ek ? basari : (ilk ? Renk.marka : Renk.markaAcik);
    final Color arYazi = ek || ilk ? Colors.white : Renk.marka;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: ilk && !ek ? [BoxShadow(color: Renk.marka.withValues(alpha: .14), spreadRadius: 3)] : null,
      ),
      child: Material(
        color: ek ? Color.alphaBlend(basari.withValues(alpha: .07), Renk.yuzey) : Renk.yuzey,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: kenar)),
        child: InkWell(
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          onTap: bas,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56, maxWidth: 250),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: ColoredBox(
                      color: Renk.ic,
                      child: g == null ? yedek : UrunGorseli(adres == null ? g : adres!(g), yedek: yedek, onbellekGenislik: 120),
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(urun.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w700, color: Renk.yazi)),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '${para(caprazFiyat(urun))}${urun.varyantlar.length > 1 ? '’den' : ''}'),
                        if (this.ek != null) TextSpan(text: ' · ${this.ek}', style: TextStyle(fontWeight: FontWeight.w600, color: Renk.soluk)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.marka),
                    ),
                  ]),
                ),
                const SizedBox(width: 9),
                Container(
                  constraints: const BoxConstraints(minWidth: 30),
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: arZemin, borderRadius: BorderRadius.circular(999)),
                  child: Icon(ek ? Icons.check_rounded : Icons.add_rounded, size: ek ? 15 : 16, color: arYazi),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
