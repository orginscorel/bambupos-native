import 'package:flutter/material.dart';

import '../app/tema.dart';
import '../core/bicim.dart';
import '../core/modeller.dart';
import 'alerjen.dart';
import 'urun_gorseli.dart';
import '../app/dokun.dart';

/// ÇAPRAZ SATIŞ (2026-12-20, eklenti capraz_satis — web 0.38.81 birebir).
/// Seçenek penceresindeki "Çapraz satış önerileri" bölümü ile sepet altındaki öneri
/// şeridinin ortak parçaları: başlık satırı ve küçük ürün kartı (web .cs-b / .cs-k).

/// En ucuz fiyat (boylu üründe en küçük boy).
int caprazFiyat(Urun u) => u.varyantlar.isNotEmpty ? u.varyantlar.map((v) => v.fiyat).reduce((a, b) => a < b ? a : b) : u.fiyat;

/// Öneri kartı teklifi (web caprazTeklif birebir): rozet, metin; [eski]/[yeni] yalnız
/// öneriye uygulanan fiyat teklifinde. Tetik ikram/fiyatında rozet "Tetik adı + İKRAM".
class CaprazTeklif {
  const CaprazTeklif({required this.rozet, this.metin, this.eski, this.yeni, this.ikram = false});
  final String rozet;
  final String? metin;
  final int? eski;
  final int? yeni;
  final bool ikram;

  /// Müşteri ekranına giden biçim (web caprazTeklifMe).
  Map<String, dynamic> me() => {'rozet': rozet, 'metin': metin, 'eski_fiyat_minor': eski, 'yeni_fiyat_minor': yeni, 'tur': ikram ? 'ikram' : 'indirim'};
}

CaprazTeklif? caprazTeklif(Urun? tetik, Urun o) {
  final t = tetik?.caprazTeklif(o.id);
  if (t == null || tetik == null) return null;
  int? n(Object? x) => x is num ? x.toInt() : null;
  final metin = (t['metin'] as String?)?.trim();
  final tur = '${t['tur'] ?? ''}';
  if (t['hedef'] == 'tetik' || tur == 'tetik_ikram' || tur == 'tetik_fiyat') {
    final ikram = tur == 'tetik_ikram' || n(t['yeni_fiyat_minor']) == 0;
    return CaprazTeklif(rozet: ikram ? '${tetik.ad} İKRAM' : '${tetik.ad} ${para(n(t['yeni_fiyat_minor']) ?? 0)}', metin: metin, ikram: ikram);
  }
  final eski = n(t['eski_fiyat_minor']) ?? caprazFiyat(o);
  final yeni = n(t['yeni_fiyat_minor']) ?? eski;
  return CaprazTeklif(rozet: yeni == 0 ? 'İKRAM' : 'FIRSAT', metin: metin, eski: eski > yeni ? eski : null, yeni: yeni, ikram: yeni == 0);
}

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
  const CaprazKarti({super.key, required this.urun, required this.bas, this.secili = false, this.ek, this.ilk = false, this.adres, this.teklif});

  /// Teklif (eski fiyat üstü çizili + yeni fiyat + turuncu rozet).
  final CaprazTeklif? teklif;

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
    final tk = teklif;
    final kenar = ek ? basari : (ilk ? Renk.marka : (tk != null ? Color.lerp(Renk.cizgi, const Color(0xFFF97316), .45)! : Renk.cizgi));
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
        child: Dokun(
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
                        if (tk?.eski != null) ...[
                          TextSpan(text: para(tk!.eski!), style: TextStyle(fontWeight: FontWeight.w600, color: Renk.soluk, decoration: TextDecoration.lineThrough)),
                          const TextSpan(text: ' '),
                        ],
                        TextSpan(text: tk?.yeni != null ? (tk!.ikram ? 'İkram' : para(tk.yeni!)) : '${para(caprazFiyat(urun))}${urun.varyantlar.length > 1 && tk == null ? '’den' : ''}'),
                        if (this.ek != null) TextSpan(text: ' · ${this.ek}', style: TextStyle(fontWeight: FontWeight.w600, color: Renk.soluk)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.marka),
                    ),
                    if (Alerjen.listesi(urun.ham['allergens']) case final al when al.isNotEmpty)
                      Padding(padding: const EdgeInsets.only(top: 3), child: SizedBox(width: 160, child: AlerjenSeridi(al, boyut: 10))),
                    if (tk != null)
                      Tooltip(
                        message: tk.metin ?? '',
                        child: Container(
                          margin: const EdgeInsets.only(top: 3),
                          constraints: const BoxConstraints(maxWidth: 170),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xFFF97316), borderRadius: BorderRadius.circular(6)),
                          child: Text(tk.rozet, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: .3, color: Colors.white)),
                        ),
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
