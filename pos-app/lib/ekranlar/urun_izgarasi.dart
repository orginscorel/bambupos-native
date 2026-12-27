// ORTAK ÜRÜN SEÇİCİ — restoran/kafe masa sipariş ekranının (adisyon) kategori /
// alt kategori şeritleri, ürün ızgarası ve ürün kartı. Adisyon ekranı ve self kafe
// tezgâhının "Üstte kategori" biçimi (ayarlar.tezgah_kategori_bicimi = "ust") AYNI
// bileşenleri kullanır (2026-12-23).
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../app/dokun.dart';
import '../app/tema.dart';
import '../core/modeller.dart';
import 'ortak.dart';
import 'urun_gorseli.dart';
import '../core/gorsel_onbellek.dart';

/// Kategori simgesi (web AppIcon adları; bilinmeyende simge yok).
IconData? kategoriIkonu(String? ad) => switch (ad) {
      'coffee' => Icons.coffee_outlined,
      'utensils' => Icons.restaurant_rounded,
      'pizza' => Icons.local_pizza_outlined,
      'cake' => Icons.cake_outlined,
      'wine' || 'glass' => Icons.wine_bar_outlined,
      'beer' => Icons.sports_bar_outlined,
      'ice-cream' => Icons.icecream_outlined,
      'soup' => Icons.soup_kitchen_outlined,
      'burger' => Icons.lunch_dining_outlined,
      'salad' => Icons.eco_outlined,
      'tea' || 'cup' => Icons.emoji_food_beverage_outlined,
      'nargile' => Icons.local_fire_department_outlined,
      'star' => Icons.star_outline_rounded,
      'tag' => Icons.sell_outlined,
      _ => null,
    };

/// Üst kategori şeridi (Tümü + ana kategoriler) ve seçili ananın alt kategori şeridi.
/// [ana]/[alt] 0 = Tümü.
class KategoriSeritleri extends StatelessWidget {
  const KategoriSeritleri({
    super.key,
    required this.anaKategoriler,
    required this.altKategoriler,
    required this.ana,
    required this.alt,
    required this.anaSec,
    required this.altSec,
    this.simge,
    this.tumuEtiketi = 'Tümü',
    this.yatay = 12,
    this.tekSatir = false,
  });

  final List<Kategori> anaKategoriler;
  final List<Kategori> altKategoriler;
  final int ana;
  final int alt;
  final ValueChanged<int> anaSec;
  final ValueChanged<int> altSec;

  /// Ana kategori simgesi (verilmezse [kategoriIkonu] ile `icon` alanından; null = simgesiz).
  final Widget? Function(Kategori c, Color renk)? simge;
  final String tumuEtiketi;

  /// Yatay iç boşluk (adisyon 12; zaten boşluklu kapta 0).
  final double yatay;

  /// Tek satır, yatay kaydırmalı (fare ile de sürüklenir); satıra kırılmaz (tezgâh "ust").
  final bool tekSatir;

  /// Yatay kaydırmalı tek satır; fare ile de sürüklenir.
  Widget _kayan(BuildContext context, double boy, double aralik, List<Widget> l) => SizedBox(
        height: boy,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet(), scrollbars: false),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: yatay),
            itemCount: l.length,
            separatorBuilder: (_, _) => SizedBox(width: aralik),
            itemBuilder: (_, i) => l[i],
          ),
        ),
      );

  /// Tezgâh "ust" (web ile aynı ölçü): 38 px haplar (14 px kalın, ara 6, seçili marka dolu +
  /// beyaz yazı), zemin paneli yok; alt satır 30 px (13.5 px soluk, ara 18, seçili altında
  /// 2 px marka çizgisi); şeritler arası 4 px.
  Widget _tekSatirCiz(BuildContext context) {
    final sm = simge;
    Widget hap(String ad, bool on, VoidCallback bas, Widget? Function(Color)? sim) {
      final sekil = StadiumBorder(side: BorderSide(color: on ? Renk.marka : Renk.cizgi));
      final renk = on ? Colors.white : Renk.yazi;
      final w = sim?.call(renk);
      return Material(
        color: on ? Renk.marka : Renk.yuzey,
        shape: sekil,
        child: Dokun(
          customBorder: sekil,
          onTap: bas,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (w != null) ...[w, const SizedBox(width: 7)],
              Text(ad, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: renk)),
            ]),
          ),
        ),
      );
    }

    Widget altSekme(String ad, bool on, VoidCallback bas) => Dokun(
          onTap: bas,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? Renk.marka : Colors.transparent, width: 2))),
            child: Text(ad, style: TextStyle(fontSize: 13.5, fontWeight: on ? FontWeight.w700 : FontWeight.w600, color: on ? Renk.marka : Renk.soluk)),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _kayan(context, 38, 6, [
        hap(tumuEtiketi, ana == 0, () => anaSec(0), (r) => Icon(Icons.format_list_bulleted_rounded, size: 17, color: r)),
        for (final c in anaKategoriler)
          hap(c.ad, ana == c.id, () => anaSec(c.id), sm == null ? (r) {
            final i = kategoriIkonu(c.ham['icon']?.toString());
            return i == null ? null : Icon(i, size: 17, color: r);
          } : (r) => sm(c, r)),
      ]),
      if (altKategoriler.isNotEmpty) ...[
        const SizedBox(height: 4),
        _kayan(context, 30, 18, [
          altSekme('Tümü', alt == 0, () => altSec(0)),
          for (final c in altKategoriler) altSekme(c.ad, alt == c.id, () => altSec(c.id)),
        ]),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (tekSatir) return _tekSatirCiz(context);
    Widget sekme(String ad, bool secili, VoidCallback bas, {IconData? ikon, Widget? Function(Color)? sim, bool alt = false}) => Dokun(
          onTap: bas,
          child: Container(
            padding: EdgeInsets.symmetric(vertical: alt ? 4 : 6),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: secili ? Renk.marka : Colors.transparent, width: 2))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (ikon != null) ...[Icon(ikon, size: 17, color: secili ? Renk.marka : (alt ? Renk.ikinci : Renk.yazi)), const SizedBox(width: 6)]
              else if (sim?.call(secili ? Renk.marka : Renk.yazi) case final w?) ...[w, const SizedBox(width: 6)],
              Text(ad,
                  style: TextStyle(
                    fontSize: alt ? 15 : 17,
                    fontWeight: alt ? FontWeight.w600 : FontWeight.w800,
                    color: secili ? Renk.marka : (alt ? Renk.ikinci : Renk.yazi),
                  )),
            ]),
          ),
        );
    final sm = simge;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: EdgeInsets.fromLTRB(yatay, 8, yatay, 0),
        child: Wrap(spacing: 24, runSpacing: 6, children: [
          sekme(tumuEtiketi, ana == 0, () => anaSec(0), ikon: Icons.format_list_bulleted_rounded),
          for (final c in anaKategoriler)
            sm == null
                ? sekme(c.ad, ana == c.id, () => anaSec(c.id), ikon: kategoriIkonu(c.ham['icon']?.toString()))
                : sekme(c.ad, ana == c.id, () => anaSec(c.id), sim: (r) => sm(c, r)),
        ]),
      ),
      if (altKategoriler.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: EdgeInsets.symmetric(horizontal: yatay, vertical: 6),
          decoration: BoxDecoration(color: Renk.ic, border: Border(top: BorderSide(color: Renk.cizgi))),
          child: Wrap(spacing: 20, runSpacing: 4, children: [
            sekme('Tümü', alt == 0, () => altSec(0), alt: true),
            for (final c in altKategoriler) sekme(c.ad, alt == c.id, () => altSec(c.id), alt: true),
          ]),
        ),
    ]);
  }
}

/// Ürün ızgarası (adisyon ekranı ölçüleri): sütun sayısı ekran genişliğinden
/// ([ekranGenisligi]) ya da Ekran yönetimi ayarından ([sutun] > 0).
class UrunIzgarasi extends StatelessWidget {
  const UrunIzgarasi({
    super.key,
    required this.urunler,
    required this.ekranGenisligi,
    required this.kanal,
    required this.gorselli,
    required this.bas,
    this.katalogVar = true,
    this.sutun = 0,
    this.boyut,
    this.bekleyen,
    this.renkler = const {},
    this.hepEtkin = false,
    this.ust = const [],
    this.denetim,
    this.yatay = 12,
  });

  final List<Urun> urunler;
  final double ekranGenisligi;
  final String kanal;
  final bool gorselli;
  final void Function(Urun) bas;

  /// false: katalog henüz yok → iskelet kutular.
  final bool katalogVar;
  final int sutun;
  final String? boyut;
  final int Function(Urun)? bekleyen;
  final Map<int, String?> renkler;
  final bool hepEtkin;

  /// Izgaranın üstünde kayan bantlar (ör. Happy Hour).
  final List<Widget> ust;
  final ScrollController? denetim;

  /// Yatay iç boşluk (adisyon 12; zaten boşluklu kapta 0).
  final double yatay;

  @override
  Widget build(BuildContext context) {
    final g = ekranGenisligi;
    return LayoutBuilder(builder: (context, kutu) {
      final n = sutun > 0
          ? sutun
          : gorselli
              ? (g >= 1536 ? 5 : (g >= 640 ? 4 : 3))
              : (g >= 1536 ? 8 : (g >= 1280 ? 6 : (g >= 768 ? 5 : (g >= 640 ? 4 : 3))));
      const bosluk = 8.0;
      final hucre = (kutu.maxWidth - 2 * yatay - bosluk * (n - 1)) / n;
      if (!katalogVar) {
        return GridView.count(
          padding: EdgeInsets.fromLTRB(yatay, 0, yatay, 12),
          crossAxisCount: n,
          mainAxisSpacing: bosluk,
          crossAxisSpacing: bosluk,
          childAspectRatio: gorselli ? .78 : 1,
          children: [for (var i = 0; i < 12; i++) Container(decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)))],
        );
      }
      if (urunler.isEmpty) {
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.search_rounded, size: 32, color: Renk.soluk),
            SizedBox(height: 8),
            Text('Ürün bulunamadı', style: TextStyle(fontWeight: FontWeight.w700)),
            Text('Arama ya da kategori filtresini değiştirin.', style: TextStyle(fontSize: 13, color: Renk.ikinci)),
          ]),
        );
      }
      final izgara = SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: n,
          mainAxisSpacing: bosluk,
          crossAxisSpacing: bosluk,
          mainAxisExtent: UrunKarti.yukseklik(hucre, gorselli: gorselli, boyut: boyut),
        ),
        delegate: SliverChildBuilderDelegate(
          (_, i) {
            final u = urunler[i];
            return UrunKarti(
              urun: u,
              kanal: kanal,
              gorselli: gorselli,
              boyut: boyut,
              bekleyen: bekleyen?.call(u) ?? 0,
              kategoriRengi: renkler[u.kategoriId],
              hepEtkin: hepEtkin,
              bas: () => bas(u),
            );
          },
          childCount: urunler.length,
        ),
      );
      return CustomScrollView(controller: denetim, slivers: [
        for (final w in ust) SliverPadding(padding: EdgeInsets.fromLTRB(yatay, 0, yatay, bosluk), sliver: SliverToBoxAdapter(child: w)),
        SliverPadding(padding: EdgeInsets.fromLTRB(yatay, 0, yatay, 12), sliver: izgara),
      ]);
    });
  }
}

class UrunKarti extends StatelessWidget {
  const UrunKarti({super.key, 
    required this.urun,
    required this.kanal,
    required this.gorselli,
    required this.bekleyen,
    required this.bas,
    this.kategoriRengi,
    this.boyut,
    this.hepEtkin = false,
  });
  final Urun urun;
  final String kanal;
  final bool gorselli;

  /// Ekran yönetimi kart boyutu: null (otomatik) | komp | normal | buyuk.
  final String? boyut;
  final int bekleyen;
  final String? kategoriRengi;
  final VoidCallback bas;

  /// Tükenmiş ürün de dokunulabilir (tezgâh düzenleme modu).
  final bool hepEtkin;

  /// Web ölçüsü: telefonda (dar kart) kare görsel; geniş kartta görsel
  /// bandı yatay (1280 px tablette ≈ 205×76).
  static double bantYuksekligi(double genislik) => genislik < 190 ? genislik : (genislik * .37).clamp(72, 120);

  /// Ekran yönetimi oranları — web (app.css "EKRAN YÖNETİMİ") ile aynı:
  /// kompakt bant 2:1, normal 8:5; görselsiz kart 10:7 / 20:17 / kare.
  static double _bant(double genislik, String? boyut) => switch (boyut) {
        'komp' => (genislik * .5).roundToDouble(),
        'normal' => (genislik * .62).roundToDouble(),
        _ => bantYuksekligi(genislik),
      };

  static double yukseklik(double hucre, {required bool gorselli, String? boyut}) {
    if (!gorselli) {
      return switch (boyut) { 'komp' => hucre * .7, 'normal' => hucre * .85, _ => hucre };
    }
    return switch (boyut) {
      'komp' => _bant(hucre, boyut) + 64,
      'normal' => _bant(hucre, boyut) + 74,
      _ => hucre < 190 ? hucre + 92 : bantYuksekligi(hucre) + 46,
    };
  }

  Color? get _renk {
    final r = kategoriRengi;
    if (r == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(r)) return null;
    return Color(int.parse('FF${r.substring(1)}', radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    final u = urun;
    final secenekli = u.mevcut && u.secimGerekir;
    final oran = MediaQuery.devicePixelRatioOf(context);
    final ilkHarf = u.ad.isEmpty ? '?' : u.ad.characters.first.replaceAll('i', 'İ').toUpperCase();

    Widget monogram(double boy) {
      final r = _renk;
      return Container(
        color: r?.withValues(alpha: .18) ?? Renk.ic,
        alignment: Alignment.center,
        child: Text(ilkHarf, style: TextStyle(fontSize: boy, fontWeight: FontWeight.w900, color: r ?? Renk.soluk)),
      );
    }

    Widget rozetBekleyen(double boy) => Container(
          padding: EdgeInsets.symmetric(horizontal: boy * .6, vertical: 1),
          decoration: BoxDecoration(color: Renk.marka, borderRadius: BorderRadius.circular(999)),
          child: Text('+$bekleyen', style: TextStyle(color: Colors.white, fontSize: boy, fontWeight: FontWeight.w700)),
        );

    Widget rozetSecenek(double boy) => Tooltip(
          message: u.kombo ? 'Menü (kombo) — bileşenler seçilir' : 'Seçenekli ürün — varyant/ek seçim sorulur',
          child: Container(
            width: boy,
            height: boy,
            decoration: BoxDecoration(color: u.kombo ? Renk.marka : Renk.uyari, shape: BoxShape.circle),
            child: Icon(u.kombo ? Icons.lunch_dining_outlined : Icons.dashboard_outlined, size: boy * .54, color: Colors.white),
          ),
        );

    final Widget icerik;
    if (gorselli) {
      final gorsel = u.gorsel;
      Widget resim(BoxFit fit) => UrunGorseli.testCizici?.call(gorsel!, fit) ?? (svgMi(gorsel!)
          ? UrunGorseli(gorsel, fit: fit, yedek: monogram(20))
          : CachedNetworkImage(
            cacheManager: GorselOnbellek.yonetici,
            imageUrl: gorsel,
            fit: fit,
            memCacheWidth: (400 * oran).round().clamp(200, 800),
            fadeInDuration: const Duration(milliseconds: 120),
            errorWidget: (_, _, _) => monogram(20),
          ));
      icerik = LayoutBuilder(builder: (context, kutu) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: _bant(kutu.maxWidth, boyut),
          child: Stack(fit: StackFit.expand, children: [
            Container(color: Renk.ic.withValues(alpha: .7)),
            if (gorsel == null)
              monogram(20)
            else if (boyut == 'komp')
              // Kompakt kartta bulanık zemin kopyası çizilmez: eski cihazda
              // (Windows 7 Posbank) kaydırma hızı için kart başına tek görsel.
              resim(BoxFit.contain)
            else ...[
              // Bulanık zemin: aynı görsel 16 px'e küçük çözülüp gerilir — GPU
              // bulanıklığı (ImageFiltered) ve saydamlık katmanı yok; ürün
              // ızgarası kaydırılırken kart başına iki ekran dışı katman açılıyordu.
              if (svgMi(gorsel)) ColoredBox(color: Renk.ic) else CachedNetworkImage(
                cacheManager: GorselOnbellek.yonetici,
                imageUrl: gorsel,
                fit: BoxFit.cover,
                memCacheWidth: 16,
                filterQuality: FilterQuality.medium,
                fadeInDuration: const Duration(milliseconds: 120),
                color: const Color.fromRGBO(255, 255, 255, .7),
                colorBlendMode: BlendMode.modulate,
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
              resim(BoxFit.contain),
            ],
            if (!u.mevcut)
              Container(
                color: const Color(0x990F172A),
                alignment: Alignment.center,
                child: const Text('TÜKENDİ', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .6)),
              ),
            if (bekleyen > 0) Positioned(left: 6, top: 6, child: rozetBekleyen(11)),
            if (secenekli) Positioned(right: 6, top: 6, child: rozetSecenek(24)),
          ]),
        ),
        Expanded(
          child: Container(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
            padding: boyut == 'komp' ? const EdgeInsets.symmetric(horizontal: 8, vertical: 5) : const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: LayoutBuilder(builder: (context, k) {
              // Ekran yönetimi kompakt / normal: ad üstte, fiyat altta, küçük punto.
              if (boyut == 'komp' || boyut == 'normal') {
                final komp = boyut == 'komp';
                return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(
                    child: UrunAdi(u.ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: komp ? 13 : 14, fontWeight: FontWeight.w700, height: 1.15)),
                  ),
                  SizedBox(height: komp ? 1 : 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(u.fiyatEtiketi(kanal), style: TextStyle(fontSize: komp ? 13.5 : 15, fontWeight: FontWeight.w800, color: Renk.marka)),
                  ),
                ]);
              }
              final dar = k.maxWidth < 170;
              final fiyat = Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.sell_outlined, size: dar ? 15 : 14, color: Renk.marka.withValues(alpha: .7)),
                const SizedBox(width: 3),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(u.fiyatEtiketi(kanal), style: TextStyle(fontSize: dar ? 18 : 13.5, fontWeight: FontWeight.w800, color: Renk.marka)),
                  ),
                ),
              ]);
              // Dar kartta (telefonda 3 sütun) ad üstte (17 px, 2 satır), fiyat altta.
              if (k.maxWidth < 170) {
                return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  UrunAdi(u.ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.2)),
                  const SizedBox(height: 4),
                  fiyat,
                ]);
              }
              return Row(children: [
                Expanded(
                  child: UrunAdi(u.ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.15)),
                ),
                const SizedBox(width: 6),
                fiyat,
              ]);
            }),
          ),
        ),
      ]));
    } else {
      icerik = Stack(children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              UrunAdi(u.ad, maxLines: boyut == 'komp' ? 2 : 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: boyut == 'komp' ? 14 : 16, fontWeight: FontWeight.w700, height: 1.15)),
              const SizedBox(height: 4),
              Text(u.fiyatEtiketi(kanal), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Renk.basari)),
              if (!u.mevcut) Text('TÜKENDİ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Renk.hata)),
            ]),
          ),
        ),
        if (bekleyen > 0) Positioned(left: 5, top: 5, child: rozetBekleyen(10)),
        if (secenekli) Positioned(right: 5, top: 5, child: rozetSecenek(20)),
      ]);
    }

    return Opacity(
      opacity: u.mevcut ? 1 : .5,
      child: Semantics(
        label: u.mevcut ? '${u.ad} ekle' : '${u.ad} tükendi',
        button: true,
        child: Material(
          color: Renk.yuzey,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Renk.cizgi)),
          clipBehavior: Clip.antiAlias,
          shadowColor: const Color(0x140F172A),
          elevation: 1,
          child: Dokun(onTap: u.mevcut || hepEtkin ? bas : null, child: icerik),
        ),
      ),
    );
  }
}

