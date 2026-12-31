import 'package:flutter/material.dart';

import '../app/tema.dart';

/// ALERJEN GÖSTERİMİ (2026-12-30): katalog `allergens` [{code,name,kind,color}] (küresel sözlük,
/// 14 AB alerjeni + diyet). Kısa ad + renkli nokta; diyet etiketi (Glutensiz, Vegan) yeşil çerçeve.
class Alerjen {
  const Alerjen({required this.kod, required this.ad, required this.renk, this.diyet = false});
  final String kod;
  final String ad;
  final Color renk;
  final bool diyet;

  static const _kisa = {
    'gluten': 'Gluten',
    'sut': 'Süt',
    'yumurta': 'Yumurta',
    'sert-kabuklu': 'Kuruyemiş',
    'yer-fistigi': 'Yer fıstığı',
    'soya': 'Soya',
    'susam': 'Susam',
    'balik': 'Balık',
    'kabuklular': 'Kabuklu deniz',
    'yumusakcalar': 'Yumuşakça',
    'kereviz': 'Kereviz',
    'hardal': 'Hardal',
    'sulfit': 'Sülfit',
    'aci-bakla': 'Lupin',
    'vegan': 'Vegan',
    'vejetaryen': 'Vejetaryen',
    'glutensiz': 'Glutensiz',
    'laktozsuz': 'Laktozsuz',
    'helal': 'Helal',
    'sekersiz': 'Şekersiz',
    'keto': 'Keto',
  };

  static List<Alerjen> listesi(Object? ham) {
    if (ham is! List) return const [];
    final out = <Alerjen>[];
    for (final x in ham) {
      if (x is! Map) continue;
      final kod = '${x['code'] ?? ''}';
      final diyet = x['kind'] == 'diet';
      final ad = _kisa[kod] ?? '${x['name'] ?? kod}';
      out.add(Alerjen(kod: kod, ad: ad, renk: _renk('${x['color'] ?? ''}'), diyet: diyet));
    }
    // Önce alerjenler, sonra diyet etiketleri.
    out.sort((a, b) => (a.diyet ? 1 : 0) - (b.diyet ? 1 : 0));
    return out;
  }

  static Color _renk(String hex) {
    final h = hex.replaceFirst('#', '');
    final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
    return v == null ? Renk.uyari : Color(v);
  }
}

/// Satır içi alerjen hapları: [● Süt] [● Gluten]. [baslik] doluysa önde "İçerir" yazısı.
class AlerjenSeridi extends StatelessWidget {
  const AlerjenSeridi(this.liste, {super.key, this.boyut = 12, this.baslik, this.koyu = false, this.tekSatir = false, this.kalori, this.gram, this.birim});
  final List<Alerjen> liste;

  /// Ortalama kalori (2026-12-30, katalog `calories` / müşteri ekranı `kalori`): şeridin başında "~105 kcal".
  final int? kalori;

  /// Gramaj (2026-12-31, katalog `weight_grams` + `weight_unit`): "~105 kcal · 260 ml".
  final int? gram;
  final String? birim;

  static int? kaloriOku(Object? v) {
    final n = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    return n == null || n < 0 ? null : n;
  }

  /// Ham kayıttan (katalog ürünü ya da müşteri ekranı satırı) şerit; gösterecek bir şey yoksa null.
  static Widget? ham(Map? m, {double boyut = 12, String? baslik, bool koyu = false, bool tekSatir = false, EdgeInsets? dolgu, bool gramsiz = false}) {
    if (m == null) return null;
    final al = Alerjen.listesi(m['allergens']);
    final k = kaloriOku(m['calories'] ?? m['kalori']);
    final g = gramsiz ? null : kaloriOku(m['weight_grams'] ?? m['gram']);
    final b = '${m['weight_unit'] ?? m['gram_birim'] ?? 'g'}';
    if (al.isEmpty && k == null && (g == null || g == 0)) return null;
    final w = AlerjenSeridi(al, boyut: boyut, baslik: al.isEmpty ? null : baslik, koyu: koyu, tekSatir: tekSatir, kalori: k, gram: g == 0 ? null : g, birim: b);
    return dolgu == null ? w : Padding(padding: dolgu, child: w);
  }
  final double boyut;
  final String? baslik;

  /// Koyu zemin (müşteri ekranı karanlık tema).
  final bool koyu;

  /// Tek satır: sığmayan haplar "+n" olur.
  final bool tekSatir;

  @override
  Widget build(BuildContext context) {
    final besin = [if (kalori != null) '~$kalori kcal', if (gram != null && gram! > 0) '$gram ${birim ?? 'g'}'].join(' · ');
    if (liste.isEmpty && besin.isEmpty) return const SizedBox.shrink();
    final kh = besin.isEmpty ? null : _kaloriHapi(besin);
    final haplar = [for (final a in liste) AlerjenHapi(a, boyut: boyut, koyu: koyu)];
    final bas = baslik == null
        ? null
        : Padding(
            padding: EdgeInsets.only(right: boyut * .45),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.info_outline_rounded, size: boyut + 2, color: koyu ? Colors.white70 : Renk.soluk),
              SizedBox(width: boyut * .3),
              Text(baslik!, style: TextStyle(fontSize: boyut, fontWeight: FontWeight.w700, color: koyu ? Colors.white70 : Renk.soluk)),
            ]),
          );
    if (tekSatir) {
      return LayoutBuilder(builder: (_, k) {
        // Kaba sığdırma: hap başına ~ (ad uzunluğu × .62 + 2) × boyut.
        double w = (bas == null ? 0 : boyut * 5.2) + (kh == null ? 0 : (besin.length * .58 + 1.8) * boyut + 4);
        final sigan = <Widget>[];
        for (var i = 0; i < liste.length; i++) {
          final hw = (liste[i].ad.length * .56 + 1.9) * boyut + 4;
          if (k.maxWidth.isFinite && w + hw > k.maxWidth && sigan.isNotEmpty) {
            sigan.add(_artiN(liste.length - i));
            break;
          }
          w += hw;
          sigan.add(haplar[i]);
        }
        return Row(mainAxisSize: MainAxisSize.min, children: [
          if (kh != null) Padding(padding: const EdgeInsets.only(right: 6), child: kh),
          ?bas,
          for (final h in sigan) Padding(padding: const EdgeInsets.only(right: 4), child: h),
        ]);
      });
    }
    return Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [?kh, ?bas, ...haplar]);
  }

  Widget _kaloriHapi(String metin) => Container(
        padding: EdgeInsets.fromLTRB(boyut * .38, boyut * .14, boyut * .55, boyut * .14),
        decoration: BoxDecoration(
          color: koyu ? Colors.white12 : const Color(0xFFFFF7ED),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: const Color(0xFFF97316).withValues(alpha: koyu ? .5 : .35)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.local_fire_department_rounded, size: boyut * 1.05, color: const Color(0xFFEA580C)),
          SizedBox(width: boyut * .2),
          Text(metin, style: TextStyle(fontSize: boyut, height: 1.15, fontWeight: FontWeight.w700, color: koyu ? Colors.white : const Color(0xFF9A3412))),
        ]),
      );

  Widget _artiN(int n) => Container(
        padding: EdgeInsets.symmetric(horizontal: boyut * .45, vertical: boyut * .12),
        decoration: BoxDecoration(color: koyu ? Colors.white12 : Renk.ic, borderRadius: BorderRadius.circular(99)),
        child: Text('+$n', style: TextStyle(fontSize: boyut, fontWeight: FontWeight.w800, color: koyu ? Colors.white70 : Renk.soluk)),
      );
}

class AlerjenHapi extends StatelessWidget {
  const AlerjenHapi(this.a, {super.key, this.boyut = 12, this.koyu = false, this.secili = false});
  final Alerjen a;
  final double boyut;
  final bool koyu;

  /// Seçili (renkli) düğmenin içinde: beyaz yarı saydam.
  final bool secili;

  @override
  Widget build(BuildContext context) {
    final zemin = secili
        ? Colors.white.withValues(alpha: .2)
        : a.diyet
            ? (koyu ? const Color(0x2216A34A) : const Color(0xFFECFDF3))
            : Color.alphaBlend(a.renk.withValues(alpha: koyu ? .22 : .11), koyu ? const Color(0xFF111827) : Colors.white);
    final yazi = secili ? Colors.white : (koyu ? Colors.white : Color.lerp(a.renk, Colors.black, .45)!);
    return Container(
      padding: EdgeInsets.fromLTRB(boyut * .42, boyut * .14, boyut * .55, boyut * .14),
      decoration: BoxDecoration(
        color: zemin,
        borderRadius: BorderRadius.circular(99),
        border: a.diyet && !secili ? Border.all(color: const Color(0xFF16A34A).withValues(alpha: .5)) : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (a.diyet)
          Icon(Icons.check_rounded, size: boyut, color: secili ? Colors.white : const Color(0xFF16A34A))
        else
          Container(width: boyut * .5, height: boyut * .5, decoration: BoxDecoration(color: secili ? Colors.white : a.renk, shape: BoxShape.circle)),
        SizedBox(width: boyut * .32),
        Text(a.ad, style: TextStyle(fontSize: boyut, height: 1.15, fontWeight: FontWeight.w700, color: yazi)),
      ]),
    );
  }
}
