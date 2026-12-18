import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/durum.dart';
import '../core/tedarik.dart';
import '../core/tema.dart';
import 'ortak.dart';

/* ───────────────────────── Durum renkleri ───────────────────────── */

/// Fatura durumu → (etiket, renk).
(String, Color) faturaDurumu(Map f) {
  if (f['irsaliye'] == true && kurus(f['toplam_minor']) == 0) return ('İrsaliye', const Color(0xFF7C3AED));
  return switch (f['durum']?.toString()) {
    'odendi' => ('Ödendi', const Color(0xFF059669)),
    'gecikti' => ('Gecikti', Marka.gul),
    'kismi' => ('Kısmi', const Color(0xFFD97706)),
    _ => ('Açık', Marka.mavi),
  };
}

/// Stok durumu → (etiket, renk).
(String, Color) stokDurumu(String? d) => switch (d) {
      'tukendi' => ('Tükendi', Marka.gul),
      'kritik' => ('Kritik', const Color(0xFFEA580C)),
      'dusuk' => ('Düşük', const Color(0xFFD97706)),
      _ => ('Yeterli', const Color(0xFF059669)),
    };

/// Koyu temada doygun renkler biraz açılır (okunurluk).
Color tonla(BuildContext context, Color c) => context.pa.koyu ? Color.lerp(c, Colors.white, .28)! : c;

/* ───────────────────────── Rozet ───────────────────────── */

/// Durum hapı — ana sayfadaki "Sürüyor" hapıyla aynı ölçü (9×4, r20, 11/w700).
class Rozet extends StatelessWidget {
  const Rozet(this.yazi, this.renk, {super.key, this.ikon, this.dolu = false});
  final String yazi;
  final Color renk;
  final IconData? ikon;
  final bool dolu;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final on = dolu ? Colors.white : tonla(context, renk);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: dolu ? Colors.white.withValues(alpha: .16) : renk.withValues(alpha: r.koyu ? .2 : .12),
        borderRadius: BorderRadius.circular(20),
        border: dolu ? Border.all(color: Colors.white.withValues(alpha: .22)) : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (dolu) ...[Container(width: 7, height: 7, decoration: BoxDecoration(color: renk, shape: BoxShape.circle)), const SizedBox(width: 5)],
        if (ikon != null) ...[Icon(ikon, size: 12, color: on), const SizedBox(width: 3)],
        Text(yazi, style: TextStyle(color: on, fontWeight: FontWeight.w700, fontSize: 11, height: 1.2)),
      ]),
    );
  }
}

/* ───────────────────────── Hero kartı ───────────────────────── */

/// Lacivert gradyanlı özet kartı — Primler/Hedefler/Puantaj tutar kartıyla
/// aynı dil: PaKart(gradient: Marka.kart, 20), arkada silik büyük simge,
/// gök tonlu harf aralıklı etiket.
class HeroKart extends StatelessWidget {
  const HeroKart({super.key, required this.etiket, required this.arkaIkon, required this.child, this.sag});
  final String etiket;
  final IconData arkaIkon;
  final Widget child;
  final Widget? sag;
  @override
  Widget build(BuildContext context) => PaKart(
        gradient: Marka.kart,
        padding: const EdgeInsets.all(20),
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(right: -18, top: -18, child: Icon(arkaIkon, size: 140, color: Colors.white.withValues(alpha: .08))),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(etiket.toUpperCase(),
                    style: TextStyle(color: const Color(0xFFC7D2FE).withValues(alpha: .85), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
              ),
              ?sag,
            ]),
            const SizedBox(height: 8),
            child,
          ]),
        ]),
      );
}

/// Hero içindeki cam alt kutu (ana sayfa üst alanındaki Cam ile aynı yüzey).
class HeroAltKutu extends StatelessWidget {
  const HeroAltKutu({super.key, required this.etiket, required this.deger, this.nokta, this.onTap});
  final String etiket;
  final String deger;
  final Color? nokta;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final kutu = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: .12)),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white.withValues(alpha: .13), Colors.white.withValues(alpha: .05)]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (nokta != null) ...[Container(width: 8, height: 8, decoration: BoxDecoration(color: nokta, shape: BoxShape.circle)), const SizedBox(width: 6)],
          Expanded(child: Text(etiket, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 12))),
          if (onTap != null) Icon(Icons.chevron_right_rounded, size: 16, color: Colors.white.withValues(alpha: .5)),
        ]),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(deger, style: gosterim(18, renk: Colors.white))),
      ]),
    );
    return onTap == null ? kutu : Basilir(onTap: onTap, child: kutu);
  }
}

/// Hero ilerleme çubuğu (Primler hedef çubuğu: 10 px, r99, gök→lavanta).
class HeroCubuk extends StatelessWidget {
  const HeroCubuk({super.key, required this.oran, this.renkler = const [Color(0xFF7DD3FC), Color(0xFFC4B5FD)]});
  final double oran;
  final List<Color> renkler;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: Container(
          height: 10,
          color: Colors.white.withValues(alpha: .15),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: oran.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 1100),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: v,
              child: Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: LinearGradient(colors: renkler))),
            ),
          ),
        ),
      );
}

/* ───────────────────────── Sayaç kutuları ───────────────────────── */

/// Ekibim sayaç kutusu dili: tonlu r16 kutu, Sayac gosterim(20) + 11/w600 etiket.
class TonKutu extends StatelessWidget {
  const TonKutu({super.key, required this.etiket, required this.renk, this.sayi, this.metin, this.onTap, this.secili = false});
  final String etiket;
  final Color renk;
  final num? sayi;
  final String? metin;
  final VoidCallback? onTap;
  final bool secili;
  @override
  Widget build(BuildContext context) {
    final yazi = tonla(context, renk);
    final kutu = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(
        color: renk.withValues(alpha: secili ? .2 : .1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: secili ? renk : Colors.transparent, width: 1.5),
      ),
      child: Column(children: [
        if (sayi != null)
          Sayac(deger: sayi!, yaz: (v) => v.round().toString(), stil: gosterim(20, renk: yazi))
        else
          FittedBox(fit: BoxFit.scaleDown, child: Text(metin ?? '—', maxLines: 1, style: gosterim(16.5, renk: yazi))),
        Text(etiket, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: yazi)),
      ]),
    );
    return onTap == null ? kutu : Basilir(onTap: onTap, child: kutu);
  }
}

/// Sayaç kutularını PaKart(12) içinde yan yana dizer (Ekibim üst satırı).
class TonKutuSatiri extends StatelessWidget {
  const TonKutuSatiri(this.kutular, {super.key});
  final List<Widget> kutular;
  @override
  Widget build(BuildContext context) => PaKart(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          for (var i = 0; i < kutular.length; i++) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: kutular[i])],
        ]),
      );
}

/* ───────────────────────── Fatura satırı ───────────────────────── */

IconData faturaIkonu(Map f) => f['irsaliye'] == true
    ? Icons.local_shipping_rounded
    : switch (f['durum']?.toString()) {
        'odendi' => Icons.task_alt_rounded,
        'gecikti' => Icons.event_busy_rounded,
        'kismi' => Icons.timelapse_rounded,
        _ => Icons.receipt_long_rounded,
      };

/// Satir (profil/bildirim listesi) ölçüsünde: PaIkon 42 + 15/w600 başlık.
class FaturaSatiri extends StatelessWidget {
  const FaturaSatiri({super.key, required this.f, this.onTap, this.vadeVurgu = false});
  final Map<String, dynamic> f;
  final VoidCallback? onTap;
  /// Vade metnini öne çıkar (hub › vade listesi).
  final bool vadeVurgu;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final (etiket, renk) = faturaDurumu(f);
    final ad = f['tedarikci']?.toString() ?? 'Tedarikçi';
    final no = f['no']?.toString() ?? '';
    final kalan = kurus(f['kalan_minor']);
    final toplam = kurus(f['toplam_minor']);
    final vade = vadeYaz(f['vade']);
    final odendi = f['durum'] == 'odendi';
    final alt = vadeVurgu && vade != null
        ? 'Vade ${tarihYaz(f['vade'])} · $vade'
        : [if (no.isNotEmpty) no, tarihYaz(f['tarih'])].join(' · ');
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              titret();
              onTap!();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          PaIkon(faturaIkonu(f), boyut: 42, zemin: renk.withValues(alpha: .12), renk: renk),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: r.metin)),
              Text(alt,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: vadeVurgu && f['durum'] == 'gecikti' ? tonla(context, Marka.gul) : r.soluk,
                    fontWeight: vadeVurgu ? FontWeight.w600 : FontWeight.w400,
                  )),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(paraYaz(odendi || kalan == 0 ? toplam : kalan), style: gosterim(15.5, renk: r.metin)),
            const SizedBox(height: 3),
            Rozet(etiket, renk),
          ]),
        ]),
      ),
    );
  }
}

/* ───────────────────────── Stok satırı ───────────────────────── */

class StokSatiri extends StatelessWidget {
  const StokSatiri({super.key, required this.s, this.onTap});
  final Map<String, dynamic> s;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final durum = s['durum']?.toString();
    final (etiket, renk) = stokDurumu(durum);
    final miktar = sayiOku(s['miktar']?.toString() ?? '') ?? 0;
    final asgari = sayiOku(s['asgari']?.toString() ?? '') ?? sayiOku(s['kritik']?.toString() ?? '');
    final oran = asgari == null || asgari <= 0 ? (miktar > 0 ? 1.0 : 0.0) : (miktar / (asgari * 2)).clamp(0.0, 1.0);
    final birim = s['birim']?.toString() ?? '';
    final esik = [
      if (s['kritik'] != null) 'Kritik ${s['kritik']}',
      if (s['asgari'] != null) 'Asgari ${s['asgari']}',
      if (kurus(s['deger_minor']) > 0) paraYaz(kurus(s['deger_minor'])),
    ].join(' · ');
    final ikon = switch (durum) {
      'tukendi' => Icons.remove_shopping_cart_rounded,
      'kritik' => Icons.warning_amber_rounded,
      'dusuk' => Icons.trending_down_rounded,
      _ => Icons.inventory_2_rounded,
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          PaIkon(ikon, boyut: 42, zemin: renk.withValues(alpha: .12), renk: renk),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(s['ad']?.toString() ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: r.metin)),
                ),
                const SizedBox(width: 8),
                Text.rich(TextSpan(children: [
                  TextSpan(text: s['miktar']?.toString() ?? '0', style: gosterim(16, renk: durum == 'iyi' ? r.metin : tonla(context, renk))),
                  TextSpan(text: ' $birim', style: TextStyle(fontSize: 12, color: r.soluk, fontWeight: FontWeight.w500)),
                ])),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      height: 6,
                      color: r.ic,
                      alignment: Alignment.centerLeft,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: math.max(.04, oran)),
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => FractionallySizedBox(
                          widthFactor: v,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              gradient: durum == 'iyi'
                                  ? const LinearGradient(colors: [Color(0xFF6EE7B7), Color(0xFF0D9488)])
                                  : LinearGradient(colors: [Color.lerp(renk, Colors.white, .35)!, renk]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Rozet(etiket, renk),
              ]),
              if (esik.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(esik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: r.silik)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/* ───────────────────────── Kart başlığı ───────────────────────── */

/// Ana sayfa "Yaklaşan görevlerim" başlığıyla aynı: PaIkon 40 + gosterim(16.5)
/// + soluk 12 alt satır + sağda YumusakDugme "Tümü ›".
class KartBasligi extends StatelessWidget {
  const KartBasligi({super.key, required this.ikon, required this.baslik, this.alt, this.onTumu, this.zemin, this.renk, this.grad = false, this.sag, this.padding});
  final IconData ikon;
  final String baslik;
  final String? alt;
  final VoidCallback? onTumu;
  final Color? zemin;
  final Color? renk;
  final bool grad;
  final Widget? sag;
  final EdgeInsetsGeometry? padding;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(14, 14, 12, 6),
      child: Row(children: [
        PaIkon(ikon, boyut: 40, grad: grad, zemin: r.koyu ? null : zemin, renk: r.koyu ? null : renk),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: gosterim(16.5, renk: r.metin)),
            if (alt != null) Text(alt!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.soluk, fontSize: 12)),
          ]),
        ),
        ?sag,
        if (onTumu != null) YumusakDugme(yazi: 'Tümü ›', yukseklik: 40, onTap: onTumu),
      ]),
    );
  }
}

/// Başlıklı kart (form bölümleri, detay blokları): KartBasligi + gövde.
class BolumKarti extends StatelessWidget {
  const BolumKarti({super.key, required this.baslik, required this.child, this.govdePadding = const EdgeInsets.fromLTRB(16, 6, 16, 16)});
  final KartBasligi baslik;
  final Widget child;
  final EdgeInsetsGeometry govdePadding;
  @override
  Widget build(BuildContext context) => PaKart(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          baslik,
          Padding(padding: govdePadding, child: child),
        ]),
      );
}

/// Kart: başlık + ayraçlı satırlar.
class ListeKarti extends StatelessWidget {
  const ListeKarti({super.key, required this.baslik, required this.satirlar, this.bos});
  final Widget baslik;
  final List<Widget> satirlar;
  final Widget? bos;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return PaKart(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          baslik,
          if (satirlar.isEmpty && bos != null)
            Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 14), child: bos!)
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < satirlar.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, indent: 69, endIndent: 14, color: r.kenar),
                  satirlar[i],
                ],
              ]),
            ),
        ]),
      ),
    );
  }
}

/// Kart içinde küçük, sakin boş durum (ana sayfa "Şu an görevin yok" kutusu).
class IcBos extends StatelessWidget {
  const IcBos(this.yazi, {super.key, this.ikon = Icons.check_rounded, this.renk = Marka.zumrut});
  final String yazi;
  final IconData ikon;
  final Color renk;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: r.ic, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        Container(width: 38, height: 38, decoration: BoxDecoration(color: renk, shape: BoxShape.circle), child: Icon(ikon, color: Colors.white)),
        const SizedBox(width: 12),
        Expanded(child: Text(yazi, style: TextStyle(color: r.soluk, fontWeight: FontWeight.w600, fontSize: 13))),
      ]),
    );
  }
}

/* ───────────────────────── Süzgeç çipleri ───────────────────────── */

class SuzgecCipleri extends StatelessWidget {
  const SuzgecCipleri({super.key, required this.ogeler, required this.secili, required this.onSec, this.sayilar});
  final List<String> ogeler;
  final int secili;
  final ValueChanged<int> onSec;
  final List<int?>? sayilar;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: ogeler.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final s = i == secili;
          final n = sayilar != null && i < sayilar!.length ? sayilar![i] : null;
          return Basilir(
            onTap: () => onSec(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: s ? Marka.grad : null,
                color: s ? null : r.kart,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: s ? Colors.white.withValues(alpha: .18) : r.kenar),
                boxShadow: s ? [BoxShadow(color: Marka.mor.withValues(alpha: .4), blurRadius: 12, offset: const Offset(0, 5), spreadRadius: -6)] : null,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(ogeler[i], style: TextStyle(fontWeight: s ? FontWeight.w700 : FontWeight.w600, fontSize: 13, color: s ? Colors.white : r.soluk)),
                if (n != null && n > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: s ? Colors.white.withValues(alpha: .22) : r.ic, borderRadius: BorderRadius.circular(7)),
                    child: Text('$n', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: s ? Colors.white : r.soluk)),
                  ),
                ],
              ]),
            ),
          );
        },
      ),
    );
  }
}

/// Arama kutusu (temanın dolgulu alanı + temizle düğmesi).
class AramaKutusu extends StatefulWidget {
  const AramaKutusu({super.key, required this.ipucu, required this.onDegis, this.sag});
  final String ipucu;
  final ValueChanged<String> onDegis;
  final Widget? sag;
  @override
  State<AramaKutusu> createState() => _AramaKutusuState();
}

class _AramaKutusuState extends State<AramaKutusu> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Row(children: [
      Expanded(
        child: TextField(
          controller: _c,
          textInputAction: TextInputAction.search,
          onChanged: (v) {
            setState(() {});
            widget.onDegis(v);
          },
          decoration: InputDecoration(
            hintText: widget.ipucu,
            hintStyle: TextStyle(color: r.silik, fontSize: 14),
            fillColor: r.kart,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: r.kenar)),
            prefixIcon: Icon(Icons.search_rounded, color: r.silik),
            suffixIcon: _c.text.isEmpty
                ? null
                : IconButton(
                    icon: Icon(Icons.close_rounded, color: r.silik, size: 20),
                    onPressed: () {
                      _c.clear();
                      setState(() {});
                      widget.onDegis('');
                    },
                  ),
          ),
        ),
      ),
      if (widget.sag != null) ...[const SizedBox(width: 8), widget.sag!],
    ]);
  }
}

/* ───────────────────────── 6 aylık alış çubukları ───────────────────────── */

class AlisCubuklari extends StatelessWidget {
  const AlisCubuklari({super.key, required this.aylar, this.yukseklik = 150});
  final List<Map<String, dynamic>> aylar;
  final double yukseklik;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1100),
      curve: const Cubic(.22, 1, .36, 1),
      builder: (_, v, _) => CustomPaint(
        size: Size(double.infinity, yukseklik),
        painter: _CubukCizer(
          aylar: aylar,
          ilerleme: hareketAzalt(context) ? 1 : v,
          zemin: r.ic,
          soluk: r.birincilYumusak,
          yazi: r.soluk,
          vurguYazi: r.birincil,
          izgara: r.kenar,
        ),
      ),
    );
  }
}

class _CubukCizer extends CustomPainter {
  _CubukCizer({required this.aylar, required this.ilerleme, required this.zemin, required this.soluk, required this.yazi, required this.vurguYazi, required this.izgara});
  final List<Map<String, dynamic>> aylar;
  final double ilerleme;
  final Color zemin, soluk, yazi, vurguYazi, izgara;

  void _metin(Canvas c, String s, Offset merkez, TextStyle st) {
    final tp = TextPainter(text: TextSpan(text: s, style: st), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    tp.paint(c, merkez - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas c, Size s) {
    if (aylar.isEmpty) return;
    const altPay = 22.0, ustPay = 18.0;
    final alan = s.height - altPay - ustPay;
    final enCok = aylar.map((a) => kurus(a['tutar_minor'])).fold<int>(0, math.max);
    final n = aylar.length;
    final aralik = s.width / n;
    final gen = math.min(34.0, aralik * .56);

    // ince yatay ızgara
    final ip = Paint()
      ..color = izgara.withValues(alpha: .7)
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final y = ustPay + alan * i / 2;
      for (double x = 0; x < s.width; x += 6) {
        c.drawLine(Offset(x, y), Offset(x + 3, y), ip);
      }
    }

    for (var i = 0; i < n; i++) {
      final t = kurus(aylar[i]['tutar_minor']);
      final son = i == n - 1;
      final oran = enCok <= 0 ? 0.0 : t / enCok;
      final h = math.max(4.0, alan * oran * ilerleme);
      final cx = aralik * i + aralik / 2;
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(cx - gen / 2, ustPay + alan - h, gen, h), const Radius.circular(9));
      if (son) {
        c.drawRRect(
            rect.shift(const Offset(0, 5)),
            Paint()
              ..color = Marka.mor.withValues(alpha: .35)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
        c.drawRRect(
            rect,
            Paint()
              ..shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Marka.mor, Marka.gok]).createShader(rect.outerRect));
      } else {
        c.drawRRect(rect, Paint()..color = t > 0 ? soluk : zemin);
      }
      if (t > 0 && ilerleme > .6) {
        _metin(c, paraKisa(t).replaceFirst('₺', ''), Offset(cx, ustPay + alan - h - 9),
            TextStyle(fontFamily: 'Poppins', fontSize: 9.5, fontWeight: FontWeight.w600, color: (son ? vurguYazi : yazi).withValues(alpha: (ilerleme - .6) / .4)));
      }
      _metin(c, aylar[i]['ay']?.toString() ?? '', Offset(cx, s.height - altPay / 2 + 2),
          TextStyle(fontFamily: 'Poppins', fontSize: 11, fontWeight: FontWeight.w600, color: son ? vurguYazi : yazi));
    }
  }

  @override
  bool shouldRepaint(_CubukCizer o) => o.ilerleme != ilerleme || o.aylar != aylar || o.zemin != zemin;
}

/* ───────────────────────── Bilgi satırı ───────────────────────── */

/// "Etiket ............ Değer" satırı (detay kartları).
class BilgiSatiri extends StatelessWidget {
  const BilgiSatiri(this.etiket, this.deger, {super.key, this.renk, this.onTap, this.ikon});
  final String etiket;
  final String deger;
  final Color? renk;
  final VoidCallback? onTap;
  final IconData? ikon;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final satir = Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 108, child: Text(etiket, style: TextStyle(color: r.soluk, fontSize: 13))),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(deger, maxLines: 1, style: TextStyle(color: renk ?? r.metin, fontWeight: FontWeight.w600, fontSize: 13.5)),
            ),
          ),
        ),
        if (ikon != null) ...[const SizedBox(width: 6), Icon(ikon, size: 16, color: renk ?? r.birincil)],
      ]),
    );
    return onTap == null ? satir : InkWell(onTap: onTap, child: satir);
  }
}

/// Liste yükleniyor iskeleti.
class ListeIskeleti extends StatelessWidget {
  const ListeIskeleti({super.key, this.adet = 5, this.yukseklik = 62});
  final int adet;
  final double yukseklik;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < adet; i++) Padding(padding: const EdgeInsets.only(bottom: 10), child: Iskelet(yukseklik: yukseklik, radius: 20)),
      ]);
}

