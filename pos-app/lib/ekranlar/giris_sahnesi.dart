// GİRİŞ SAHNESİ (1.2.180, onaylı tasarım "POS giriş ekranı · öneri 15"):
// PIN ekranı ve cihaz tanımlama ekranının ortak iskeleti — mor çapraz zemin,
// üst çubuk (BamBumPOS + cihaz künyesi + servis şeridi), solda işletme / saat,
// sağda tek beyaz panel, üstünde bakım duyurusu; altta ince künye satırı.
//
// BAŞARIM (bkz. akıcılık 1.2.148): bulanıklık (backdrop blur) YOK; zemin tek
// sefer boyanan bir CustomPaint (RepaintBoundary), yarı saydam dolgular düz renk.
// Zayıf Windows'ta (CizimModu.zayif) panel gölgesi küçülür.
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart' show Api, sunucuBagli;
import '../app/hareket.dart' show Hareket, pencereAc;
import '../core/cizim_modu.dart';
import '../core/giris_bildirim.dart';
import '../core/musteri_ekrani.dart';
import '../core/online_merkezi.dart';
import '../core/pin_temasi.dart';
import '../core/sistem_duyuru.dart';
import 'acilis.dart' show OzelGunLogosu, lisansIbaresi;
import 'cerceve.dart' show SaatTarih;
import 'isletme_logosu.dart';
import 'ortak.dart';
import 'pin_temasi_katmani.dart';
import '../app/dokun.dart';

/// Giriş sahnesinin sabit paleti (açık/koyu temadan bağımsız: zemin hep mor, panel hep beyaz).
abstract final class GirisRenk {
  /// RENK TONU (2026-12-25): PIN / kilit ekranında özel gün tonu seçiliyse marka renkleri ona geçer.
  /// [GirisZemini] çizilirken ayarlanır (tema kapalı ekranlarda — cihaz tanımlama — null).
  static PinTonu? ton;

  static Color get marka => ton?.marka ?? const Color(0xFF4F46E5);
  static Color get marka2 => ton?.marka2 ?? const Color(0xFF6366F1);
  static Color get markaKoyu => ton?.koyu ?? const Color(0xFF3730A3);
  static Color get markaAcik => ton?.acik ?? const Color(0xFFEEF0FF);
  static Color get pasif => ton?.soluk ?? const Color(0xFFA5B4FC);
  static const cizgi = Color(0xFFE4E6F0);
  static const cizgi2 = Color(0xFFD6D9E6);
  static const tusKenar = Color(0xFFE7E9F2);
  static const alan = Color(0xFFF1F3F9);
  static const ikinciYuzey = Color(0xFFFAFBFE);
  static const yazi = Color(0xFF111827);
  static const yazi2 = Color(0xFF4B5563);
  static const yazi3 = Color(0xFF6B7280);
  static const kirmizi = Color(0xFFDC2626);
  static const yesil = Color(0xFF16A34A);
  static const ovalBos = Color(0xFFCFD3E2);
}

/* ═══════════════════════ ZEMİN ═══════════════════════ */

class GirisZemini extends StatelessWidget {
  const GirisZemini({super.key, required this.child, this.tema});
  final Widget child;

  /// PIN ekranı teması (2026-12-24): standart / null iken yığın bugünküyle aynı.
  /// Süs katmanları içeriğin arkasında (kar, kardan adam…) ve önünde (ışık, şapka, kart örtüsü);
  /// içerik anahtarlı → tema açılıp kapanınca ekran durumu (yazılan PIN, QR) korunur.
  final PinTemasi? tema;

  @override
  Widget build(BuildContext context) {
    final t = tema;
    final katman = t != null && PinTemaKatmani.cizilebilir(t);
    // Ton yalnız tema yayındayken (sunucu zaten yalnız o zaman gönderir); alt ağaç bundan sonra kurulur.
    final ton = katman ? t.ton : null;
    GirisRenk.ton = ton;
    Widget kat(bool on) => Positioned.fill(
          key: ValueKey(on ? 'pin-tema-on' : 'pin-tema-arka'),
          child: IgnorePointer(child: RepaintBoundary(child: PinTemaKatmani(tema: t!, on: on, kok: context))),
        );
    return Stack(children: [
      Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _ZeminBoyaci(ton)))),
      if (katman) kat(false),
      Positioned.fill(key: const ValueKey('giris-icerik'), child: child),
      if (katman) kat(true),
    ]);
  }
}

/// Tasarımdaki SVG (viewBox 1600×1000, preserveAspectRatio=none) birebir.
class _ZeminBoyaci extends CustomPainter {
  const _ZeminBoyaci([this.ton]);
  final PinTonu? ton;

  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    c.drawRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: ton == null ? const [Color(0xFF2E2A8F), Color(0xFF3B30C4), Color(0xFF2A2378)] : [ton!.arka1, ton!.arka2, ton!.arka3],
          stops: const [0, .45, 1],
        ).createShader(r),
    );
    final sx = s.width / 1600, sy = s.height / 1000;
    Offset p(double x, double y) => Offset(x * sx, y * sy);
    Path egri(double dx) => Path()
      ..moveTo(p(700 + dx, 0).dx, 0)
      ..cubicTo(p(640 + dx, 170).dx, p(0, 170).dy, p(600 + dx, 330).dx, p(0, 330).dy, p(620 + dx, 500).dx, p(0, 500).dy)
      ..cubicTo(p(640 + dx, 700).dx, p(0, 700).dy, p(740 + dx, 850).dx, p(0, 850).dy, p(860 + dx, 1000).dx, s.height);
    final sol = Path()
      ..moveTo(0, 0)
      ..extendWithPath(egri(0), Offset.zero)
      ..lineTo(0, s.height)
      ..close();
    final solKutu = Rect.fromLTWH(0, 0, 860 * sx, s.height);
    c.drawPath(
      sol,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: ton == null ? const [Color(0xFF6366F1), Color(0xFF7C3AED), Color(0xFF4F46E5)] : [ton!.z1, ton!.z2, ton!.z3],
          stops: const [0, .55, 1],
        ).createShader(solKutu),
    );
    c.drawPath(
      sol,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.8, -.9),
          radius: .7,
          colors: [(ton?.parlak ?? const Color(0xFFA5B4FC)).withValues(alpha: .55), (ton?.parlak ?? const Color(0xFFA5B4FC)).withValues(alpha: 0)],
        ).createShader(solKutu),
    );
    c.drawPath(egri(0), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0x40FFFFFF));
    c.drawPath(
      egri(80),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = (ton?.soluk ?? const Color(0xFFC7D2FE)).withValues(alpha: .12),
    );
    final alt = Path()
      ..moveTo(s.width, p(0, 780).dy)
      ..cubicTo(p(1360, 0).dx, p(0, 840).dy, p(1130, 0).dx, p(0, 890).dy, p(940, 0).dx, s.height)
      ..lineTo(s.width, s.height)
      ..close();
    c.drawPath(alt, Paint()..color = (ton?.koyuAlt ?? const Color(0xFF1E1B4B)).withValues(alpha: .35));
  }

  @override
  bool shouldRepaint(covariant _ZeminBoyaci old) => old.ton?.ad != ton?.ad;
}

/* ═══════════════════════ ÜST ÇUBUK ═══════════════════════ */

/// Uygulama logosu beyaz karoda: mor zemin → beyaz, beyaz simge → marka moru
/// (aynı logo dosyası, renk matrisiyle; ayrı görsel yok).
class BeyazLogo extends StatelessWidget {
  const BeyazLogo({super.key, this.boyut = 36});
  final double boyut;

  // Kanal haritası yeşil kanaldan: mor (G=67) → 255, beyaz (G=255) → marka (#5443D2).
  static const _matris = <double>[
    0, -0.9096, 0, 0, 315.9, //
    0, -1, 0, 0, 322, //
    0, -0.2394, 0, 0, 271, //
    0, 0, 0, 1, 0,
  ];

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(boyut * .28),
          boxShadow: const [BoxShadow(color: Color(0x400F0A3C), blurRadius: 14, offset: Offset(0, 5))],
        ),
        // Özel gün açılış logosu (yönetim + cihaz ayarı açık): tema simgesi, renk matrissiz.
        child: OzelGunLogosu(
          boyut: boyut,
          yaricap: .28,
          varsayilan: ColorFiltered(colorFilter: const ColorFilter.matrix(_matris), child: Logo(boyut: boyut)),
        ),
      );
}

enum ServisDurumu { iyi, uyari, kapali }

class GirisServisi {
  const GirisServisi({required this.ikon, required this.ad, this.durum = ServisDurumu.iyi, this.sayi, this.aciklama});
  final IconData ikon;
  final String ad;
  final ServisDurumu durum;

  /// Bekleyen iş sayısı (Online): nokta yerine kırmızı rozet.
  final int? sayi;
  final String? aciklama;
}

class GirisUstCubuk extends StatelessWidget {
  const GirisUstCubuk({super.key, required this.baslik, required this.altSatir, required this.servisler, this.dinle, this.kilit});

  final String baslik;
  final String altSatir;

  /// Canlı servis listesi (her çizimde yeniden hesaplanır).
  final List<GirisServisi> Function() servisler;

  /// Servis durumları değişince şerit yeniden çizilsin.
  final Listenable? dinle;

  /// Kilit düğmesi (yalnız personel girişliyken; null → yok).
  final VoidCallback? kilit;

  @override
  Widget build(BuildContext context) {
    final g = MediaQuery.sizeOf(context).width;
    final dar = g < 720;
    final serit = ListenableBuilder(
      listenable: dinle ?? Listenable.merge(const []),
      builder: (_, _) => _ServisSeridi(servisler: servisler(), dar: dar),
    );
    final kunye = Row(children: [
      const BeyazLogo(boyut: 34),
      const SizedBox(width: 10),
      if (g >= 480) ...[
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'BamBum', style: TextStyle(color: Colors.white)),
            TextSpan(text: 'POS', style: TextStyle(color: GirisRenk.ton?.soluk ?? const Color(0xFFC7D2FE))),
          ]),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -.2),
        ),
        Container(width: 1, height: 30, margin: const EdgeInsets.symmetric(horizontal: 14), color: const Color(0x40FFFFFF)),
      ],
      Flexible(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
          if (altSatir.isNotEmpty)
            Text(buyukHarf(altSatir),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xA6FFFFFF), fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: .8)),
        ]),
      ),
    ]);
    final kilitD = kilit == null ? null : _KilitDugmesi(bas: kilit!);
    return Padding(
      padding: EdgeInsets.fromLTRB(dar ? 14 : 28, dar ? 10 : 16, dar ? 14 : 28, 6),
      child: dar
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Expanded(child: kunye), ?kilitD]),
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerLeft, child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: serit)),
            ])
          : Row(children: [
              Expanded(child: kunye),
              const SizedBox(width: 12),
              serit,
              if (kilitD != null) ...[const SizedBox(width: 14), kilitD],
            ]),
    );
  }
}

class _KilitDugmesi extends StatelessWidget {
  const _KilitDugmesi({required this.bas});
  final VoidCallback bas;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Ekranı kilitle — geri dönmek için PIN gerekir',
        child: Material(
          color: const Color(0xFFFEF2F2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFFECACA))),
          child: Dokun(
            borderRadius: BorderRadius.circular(10),
            onTap: bas,
            child: const SizedBox(width: 38, height: 38, child: Icon(Icons.lock_rounded, size: 19, color: GirisRenk.kirmizi)),
          ),
        ),
      );
}

class _ServisSeridi extends StatelessWidget {
  const _ServisSeridi({required this.servisler, required this.dar});
  final List<GirisServisi> servisler;
  final bool dar;

  @override
  Widget build(BuildContext context) {
    if (servisler.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x29FFFFFF)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [for (final s in servisler) _ServisOgesi(s: s)]),
    );
  }
}

class _ServisOgesi extends StatelessWidget {
  const _ServisOgesi({required this.s});
  final GirisServisi s;

  @override
  Widget build(BuildContext context) {
    final renk = switch (s.durum) {
      ServisDurumu.iyi => const Color(0xFF4ADE80),
      ServisDurumu.uyari => const Color(0xFFFBBF24),
      ServisDurumu.kapali => const Color(0xFF94A3B8),
    };
    final durumAd = switch (s.durum) {
      ServisDurumu.iyi => 'çalışıyor',
      ServisDurumu.uyari => 'dikkat',
      ServisDurumu.kapali => 'kapalı',
    };
    const halka = Color(0xFF2E268C);
    final sayi = s.sayi ?? 0;
    return Tooltip(
      message: '${s.ad}: ${s.aciklama ?? durumAd}',
      child: SizedBox(
        width: 48,
        height: 44,
        child: Stack(clipBehavior: Clip.none, children: [
          Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(s.ikon, size: 20, color: Colors.white),
              const SizedBox(height: 2),
              Text(s.ad, maxLines: 1, style: const TextStyle(color: Color(0xD9FFFFFF), fontSize: 8.5, fontWeight: FontWeight.w700, height: 1.1)),
            ]),
          ),
          if (sayi > 0)
            Positioned(
              top: 1,
              right: 3,
              child: Container(
                constraints: const BoxConstraints(minWidth: 16),
                height: 16,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFF43F5E),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: halka, width: 2),
                ),
                child: Text(sayi > 99 ? '99+' : '$sayi', style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800, height: 1)),
              ),
            )
          else
            Positioned(
              top: 5,
              right: 8,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: renk, shape: BoxShape.circle, border: Border.all(color: halka, width: 2)),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Türkçe büyük harf (i → İ, ı → I).
String buyukHarf(String s) => s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

/* ═══════════════════════ SERVİSLER ═══════════════════════ */

/// Servis şeridi: YALNIZ bu işletmede tanımlı/açık olanlar (uygulamanın zaten
/// bildiği durumdan; ek istek yok). İnternet ve Sunucu her zaman.
List<GirisServisi> girisServisleri(BuildContext context, {bool yalnizBaglanti = false}) {
  final b = sunucuBagli.value;
  final l = <GirisServisi>[
    GirisServisi(
      ikon: b ? Icons.wifi_rounded : Icons.wifi_off_rounded,
      ad: 'İnternet',
      durum: b ? ServisDurumu.iyi : ServisDurumu.kapali,
      aciklama: b ? 'bağlı' : 'bağlantı yok',
    ),
    GirisServisi(
      ikon: Icons.cloud_sync_rounded,
      ad: 'Sunucu',
      durum: b ? ServisDurumu.iyi : ServisDurumu.uyari,
      aciklama: b ? 'BamBumPOS sunucusuna bağlı' : 'sunucuya ulaşılamıyor',
    ),
  ];
  final d = context.durum;
  final o = d.oturum;
  if (yalnizBaglanti || o == null) return l;

  // Fiş yazıcısı: sunucunun şerit verisi (İşletme Yönetimi › Yazıcılar) ya da bu cihaza takılı USB yazıcı.
  final sunucu = o.seritCihaz;
  bool tur(Map<String, dynamic> c, Set<String> t) => t.contains('${c['ikon'] ?? ''}') || t.contains('${c['panelIkon'] ?? ''}');
  // Sunucunun giriş ekranı servis listesi (1.2.181, GirisEkrani::servisler): fiş ile etiket
  // yazıcısı (TSPL) ayrı; varsa yazıcı/etiket/mutfak için asıl kaynak budur.
  final giris = {for (final c in o.girisServis) '${c['k'] ?? ''}': c};
  ServisDurumu gd(Map<String, dynamic> c) => c['durum'] == 'uyari' ? ServisDurumu.uyari : (c['durum'] == 'kapali' ? ServisDurumu.kapali : ServisDurumu.iyi);
  final yazici = sunucu.where((c) => tur(c, const {'yazici', 'printer'})).firstOrNull;
  final gYazici = giris['yazici'];
  final usbYazici = d.ajan?.usbCihazlar.where((c) => c.tur == 'yazici').length ?? 0;
  if (gYazici != null) {
    l.add(GirisServisi(ikon: Icons.receipt_long_rounded, ad: 'Fiş', durum: gd(gYazici), aciklama: '${gYazici['balon'] ?? 'fiş yazıcısı'}'));
  } else if ((o.girisServis.isEmpty && yazici != null) || usbYazici > 0) {
    final iyi = yazici == null || yazici['iyi'] != false;
    l.add(GirisServisi(
      ikon: Icons.receipt_long_rounded,
      ad: 'Fiş',
      durum: iyi ? ServisDurumu.iyi : ServisDurumu.uyari,
      aciklama: '${yazici?['balon'] ?? '$usbYazici USB yazıcı'}',
    ));
  }
  // Etiket yazıcısı (TSPL): sunucunun giriş servis listesinden (eski şerit kaydı da kabul).
  final etiket = giris['etiket'] ?? sunucu.where((c) => tur(c, const {'etiket', 'label', 'etiket_yazici'})).firstOrNull;
  if (etiket != null) {
    l.add(GirisServisi(
      ikon: Icons.label_rounded,
      ad: 'Etiket',
      durum: etiket.containsKey('durum') ? gd(etiket) : (etiket['iyi'] == false ? ServisDurumu.uyari : ServisDurumu.iyi),
      aciklama: '${etiket['balon'] ?? 'etiket yazıcısı'}',
    ));
  }
  // ÖKC (İnPOS GMP3): mali cihaz bu işletmede etkinse.
  final md = d.maliDurum;
  final yerel = d.ajan?.mali;
  if ((md?.aktif ?? false) || (yerel?.aktif ?? false)) {
    final hazir = (md?.hazir ?? false) || (yerel?.hazir ?? false);
    final gonderim = md?.gonderim ?? true;
    l.add(GirisServisi(
      ikon: Icons.point_of_sale_rounded,
      ad: 'ÖKC',
      durum: !gonderim ? ServisDurumu.kapali : (hazir ? ServisDurumu.iyi : ServisDurumu.uyari),
      aciklama: !gonderim ? 'satış gönderimi kapalı' : (hazir ? 'mali cihaz bağlı' : 'mali cihaz bağlı değil'),
    ));
  }
  // Mutfak: hazırlık takibi (mutfak / bar ekranı) eklentisi açıksa.
  // Mutfak: sunucu aktif KDS istasyonu bildiriyorsa; eski sunucuda hazırlık takibi eklentisi.
  final mutfak = giris['mutfak'];
  if (mutfak != null) {
    l.add(GirisServisi(ikon: Icons.soup_kitchen_rounded, ad: 'Mutfak', durum: gd(mutfak), aciklama: '${mutfak['balon'] ?? 'mutfak ekranı'}'));
  } else if (o.girisServis.isEmpty && o.eklenti('hazirlik_takibi', varsayilan: false)) {
    l.add(const GirisServisi(ikon: Icons.soup_kitchen_rounded, ad: 'Mutfak', aciklama: 'mutfak ekranı açık'));
  }
  // Müşteri ekranı: açık (ikinci ekranda) ya da işletmede otomatik açılış tanımlı.
  final me = MusteriEkrani.ornek.acik.value;
  if (me || o.musteriEkrani['otomatik'] == true) {
    l.add(GirisServisi(
      ikon: Icons.tv_rounded,
      ad: 'Müşteri',
      durum: me ? ServisDurumu.iyi : ServisDurumu.kapali,
      aciklama: me ? 'müşteri ekranı açık' : 'müşteri ekranı kapalı',
    ));
  }
  // Online sipariş / çağrı / kurye eklentisi.
  if (OnlineMerkezi.eklentiler.any((k) => o.eklenti(k, varsayilan: false))) {
    final yeni = d.online.veri == null ? 0 : d.online.yeniler.length;
    l.add(GirisServisi(
      ikon: Icons.delivery_dining_rounded,
      ad: 'Online',
      sayi: yeni,
      aciklama: yeni > 0 ? '$yeni yeni sipariş' : 'online sipariş açık',
    ));
  }
  return l;
}

/// Servis şeridinin dinlediği canlı kaynaklar.
Listenable girisServisDinleyici(BuildContext context) {
  final d = context.durum;
  return Listenable.merge([sunucuBagli, d.ajan, d.maliDurum, d.ajan?.mali, d.online, MusteriEkrani.ornek.acik]);
}

/* ═══════════════════════ SOL SÜTUN ═══════════════════════ */

/// Yuvarlak işletme logosu (önbellekli IsletmeLogosu; yoksa baş harfler).
class YuvarlakIsletmeLogosu extends StatelessWidget {
  const YuvarlakIsletmeLogosu({super.key, required this.isim, this.yol, this.api, this.boyut = 96});
  final String isim;
  final String? yol;
  final Api? api;
  final double boyut;

  static String basHarfler(String isim) {
    final p = isim.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (p.isEmpty) return 'B';
    final h = p.length == 1 ? p.first.substring(0, p.first.length >= 2 ? 2 : 1) : p.first[0] + p[1][0];
    return buyukHarf(h);
  }

  @override
  Widget build(BuildContext context) {
    final harf = Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: GirisRenk.ton == null ? const [Color(0xFF4F46E5), Color(0xFF312E81)] : [GirisRenk.ton!.marka2, GirisRenk.ton!.koyu]),
      ),
      child: Text(basHarfler(isim), style: TextStyle(color: Colors.white, fontSize: boyut * .34, fontWeight: FontWeight.w800, letterSpacing: -.5)),
    );
    final y = yol;
    final ic = y == null || y.isEmpty ? harf : IsletmeLogosu(api: api, yol: y, yedek: harf);
    final halka = boyut * .045;
    return Container(
      width: boyut + halka * 2 + boyut * .1,
      height: boyut + halka * 2 + boyut * .1,
      padding: EdgeInsets.all(boyut * .05),
      decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x2EFFFFFF)),
      child: Container(
        padding: EdgeInsets.all(halka),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xE6FFFFFF),
          boxShadow: [BoxShadow(color: const Color(0x660F0A3C), blurRadius: boyut * .3, offset: Offset(0, boyut * .14))],
        ),
        child: ClipOval(child: SizedBox(width: boyut, height: boyut, child: ColoredBox(color: Colors.white, child: ic))),
      ),
    );
  }
}

/// Büyük ince saat + altında beyaz gün rozeti ("SALI") ve tarih ("22 Aralık 2026").
/// Türkiye saati (UTC+3, üst çubuktaki saatle aynı kaynak); dakika başında yenilenir.
class GirisSaati extends StatefulWidget {
  const GirisSaati({super.key, this.boyut = 84});
  final double boyut;

  @override
  State<GirisSaati> createState() => _GirisSaatiState();
}

class _GirisSaatiState extends State<GirisSaati> {
  Timer? _t;
  DateTime _an = SaatTarih.simdiTr();

  @override
  void initState() {
    super.initState();
    _planla();
  }

  void _planla() {
    final n = SaatTarih.simdiTr();
    _t = Timer(Duration(milliseconds: 60000 - (n.second * 1000 + n.millisecond) + 50), () {
      if (!mounted) return;
      setState(() => _an = SaatTarih.simdiTr());
      _planla();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String iki(int x) => x.toString().padLeft(2, '0');
    final b = widget.boyut;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(
        '${iki(_an.hour)}:${iki(_an.minute)}',
        maxLines: 1,
        style: TextStyle(
          color: Colors.white,
          fontSize: b,
          fontWeight: FontWeight.w400,
          letterSpacing: -b * .035,
          height: 1,
          fontFeatures: const [FontFeature.tabularFigures()],
          shadows: const [Shadow(color: Color(0x400F0A3C), blurRadius: 24, offset: Offset(0, 8))],
        ),
      ),
      SizedBox(height: b * .14),
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: EdgeInsets.symmetric(horizontal: b * .13, vertical: b * .035),
          decoration: BoxDecoration(color: const Color(0xF2FFFFFF), borderRadius: BorderRadius.circular(99)),
          child: Text(
            buyukHarf(SaatTarih.gunler[_an.weekday - 1]),
            style: TextStyle(color: GirisRenk.markaKoyu, fontSize: (b * .145).clamp(10, 13), fontWeight: FontWeight.w800, letterSpacing: 1, height: 1.2),
          ),
        ),
        SizedBox(width: b * .1),
        Text(
          '${_an.day} ${SaatTarih.aylar[_an.month - 1]} ${_an.year}',
          style: TextStyle(color: const Color(0xEBFFFFFF), fontSize: (b * .18).clamp(12, 16), fontWeight: FontWeight.w600),
        ),
      ]),
    ]);
  }
}

/// İnce ortalı ayraç (sol sütunda saat ile alt bölüm arası).
class GirisAyrac extends StatelessWidget {
  const GirisAyrac({super.key, this.genislik = 220});
  final double genislik;

  @override
  Widget build(BuildContext context) => Container(
        width: genislik,
        height: 1,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0x00FFFFFF), Color(0x59FFFFFF), Color(0x00FFFFFF)]),
        ),
      );
}

/* ═══════════════════════ BİLDİRİMLER ═══════════════════════ */

IconData _bildirimSimgesi(String ikon) => switch (ikon) {
      'qr' => Icons.qr_code_2_rounded,
      'bell' => Icons.room_service_rounded,
      'bike' => Icons.delivery_dining_rounded,
      'box' => Icons.inventory_2_rounded,
      _ => Icons.notifications_rounded,
    };

/// Sol sütundaki "BİLDİRİMLER" bölümü (1.2.181): gerçek bekleyen işler, en çok 3
/// satır; fazlası "Tüm bildirimleri göster" penceresinde. Liste boşsa hiç çizilmez
/// (ayraç dahil). Yalnız bu bölüm ekrandayken sunucu yoklanır.
class GirisBildirimleri extends StatefulWidget {
  const GirisBildirimleri({super.key, this.kompakt = false});
  final bool kompakt;

  @override
  State<GirisBildirimleri> createState() => _GirisBildirimleriState();
}

class _GirisBildirimleriState extends State<GirisBildirimleri> with WidgetsBindingObserver {
  late final GirisBildirimMerkezi _m = context.durum.girisBildirim;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _m.abone();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _m.oneGeldi();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _m.birak();
    super.dispose();
  }

  void _tumu() {
    pencereAc<void>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
          child: ListenableBuilder(
            listenable: _m,
            builder: (c, _) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
                child: Row(children: [
                  Icon(Icons.notifications_rounded, size: 20, color: GirisRenk.marka),
                  const SizedBox(width: 8),
                  Text('Bildirimler · ${_m.toplam}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: GirisRenk.yazi)),
                  const Spacer(),
                  IconButton(onPressed: () => Navigator.pop(c), tooltip: 'Kapat', icon: const Icon(Icons.close_rounded, color: GirisRenk.yazi3)),
                ]),
              ),
              const Divider(height: 1, color: GirisRenk.cizgi),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(14),
                  itemCount: _m.liste.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _BildirimSatiri(b: _m.liste[i], acik: true),
                ),
              ),
              if (_m.toplam > _m.liste.length)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                  child: Text('Son ${_m.liste.length} bildirim gösteriliyor', style: const TextStyle(fontSize: 12, color: GirisRenk.yazi3)),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _m,
        builder: (context, _) {
          final l = _m.liste;
          if (l.isEmpty) return const SizedBox.shrink();
          final k = widget.kompakt;
          final baslik = Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.notifications_rounded, size: 16, color: Colors.white),
            const SizedBox(width: 7),
            const Text('BİLDİRİMLER', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 2)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(color: const Color(0xFFFBBF24), borderRadius: BorderRadius.circular(99)),
              child: Text('${_m.toplam}', style: const TextStyle(color: Color(0xFF422006), fontSize: 11, fontWeight: FontWeight.w800)),
            ),
          ]);
          final satirlar = [for (final b in l.take(3)) _BildirimSatiri(b: b, kompakt: k)];
          final fazla = _m.toplam > 3 || l.length > 3;
          final govde = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(alignment: Alignment.centerLeft, child: baslik),
            SizedBox(height: k ? 8 : 10),
            for (final (i, s) in satirlar.indexed) ...[if (i > 0) SizedBox(height: k ? 6 : 8), s],
            if (fazla) ...[
              SizedBox(height: k ? 6 : 8),
              _TumuDugmesi(bas: _tumu, kompakt: k),
            ],
          ]);
          if (k) return Padding(padding: const EdgeInsets.only(top: 14), child: govde);
          return Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 26),
            const GirisAyrac(),
            const SizedBox(height: 20),
            SizedBox(width: 340, child: govde),
          ]);
        },
      );
}

class _BildirimSatiri extends StatelessWidget {
  const _BildirimSatiri({required this.b, this.kompakt = false, this.acik = false});
  final GirisBildirimi b;
  final bool kompakt;

  /// Beyaz pencere içinde (koyu yazı).
  final bool acik;

  @override
  Widget build(BuildContext context) {
    final yazi = acik ? GirisRenk.yazi : Colors.white;
    final ikinci = acik ? GirisRenk.yazi3 : const Color(0xBFFFFFFF);
    final d = kompakt ? 32.0 : 34.0;
    return Container(
      height: kompakt ? 46 : 52,
      padding: const EdgeInsets.fromLTRB(9, 0, 14, 0),
      decoration: BoxDecoration(
        color: acik ? GirisRenk.alan : const Color(0x1FFFFFFF),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: acik ? GirisRenk.cizgi : const Color(0x24FFFFFF)),
      ),
      child: Row(children: [
        Container(
          width: d,
          height: d,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: acik ? null : const [BoxShadow(color: Color(0x330F0A3C), blurRadius: 8, offset: Offset(0, 3))],
          ),
          child: Icon(_bildirimSimgesi(b.ikon), size: d * .55, color: b.uyari ? const Color(0xFFD97706) : GirisRenk.marka),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: yazi, fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.25)),
            if (b.alt.isNotEmpty)
              Text(b.alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ikinci, fontSize: 11.5, height: 1.25)),
          ]),
        ),
        if (b.saat.isNotEmpty) ...[
          const SizedBox(width: 8),
          Text(b.saat, style: TextStyle(color: ikinci, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ]),
    );
  }
}

class _TumuDugmesi extends StatelessWidget {
  const _TumuDugmesi({required this.bas, required this.kompakt});
  final VoidCallback bas;
  final bool kompakt;

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0x24FFFFFF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0x47FFFFFF))),
        child: Dokun(
          borderRadius: BorderRadius.circular(12),
          onTap: bas,
          child: SizedBox(
            height: kompakt ? 38 : 42,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                Expanded(child: Text('Tüm bildirimleri göster', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600))),
                Icon(Icons.arrow_forward_rounded, size: 17, color: Colors.white),
              ]),
            ),
          ),
        ),
      );
}

/* ═══════════════════════ PANEL ═══════════════════════ */

/// Tek beyaz panel: iki bölmeyi (PIN + QR / kod + adımlar) yan yana ya da alt alta birleştirir.
class GirisPaneli extends StatelessWidget {
  const GirisPaneli({super.key, required this.sol, required this.sag, required this.dar, this.solGenislik = 356});
  final Widget sol;
  final Widget sag;
  final bool dar;
  final double solGenislik;

  @override
  Widget build(BuildContext context) {
    final zayif = CizimModu.zayif;
    final ikinci = Container(
      color: GirisRenk.ikinciYuzey,
      padding: const EdgeInsets.all(22),
      child: sag,
    );
    final birinci = Padding(padding: const EdgeInsets.all(22), child: sol);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          zayif
              ? const BoxShadow(color: Color(0x400F0A3C), blurRadius: 14, offset: Offset(0, 8))
              : const BoxShadow(color: Color(0x590F0A3C), blurRadius: 52, offset: Offset(0, 24)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        // Panel içi (tuşlar, ovaller, geri sayım) değişince gölge yeniden boyanmasın.
        child: RepaintBoundary(
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: GirisRenk.yazi),
            child: dar
                ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    birinci,
                    Container(height: 1, color: GirisRenk.cizgi),
                    ikinci,
                  ])
                : IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      SizedBox(width: solGenislik, child: birinci),
                      Container(width: 1, color: GirisRenk.cizgi),
                      Expanded(child: ikinci),
                    ]),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Panel bölmesi başlığı: açık mor karoda simge + başlık (+ alt yazı) + sağda küçük not.
class PanelBasligi extends StatelessWidget {
  const PanelBasligi({super.key, required this.ikon, required this.baslik, this.alt, this.not, this.notRenk, this.ortali = false});
  final IconData ikon;
  final String baslik;
  final String? alt;
  final String? not;
  final Color? notRenk;
  final bool ortali;

  @override
  Widget build(BuildContext context) {
    final yazi = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(baslik, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: GirisRenk.yazi, letterSpacing: -.2, height: 1.2)),
      if (alt != null) ...[
        const SizedBox(height: 2),
        Text(alt!, style: const TextStyle(fontSize: 12, color: GirisRenk.yazi3)),
      ],
    ]);
    return Row(
      mainAxisAlignment: ortali ? MainAxisAlignment.center : MainAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: GirisRenk.markaAcik, borderRadius: BorderRadius.circular(9)),
          child: Icon(ikon, size: 18, color: GirisRenk.marka),
        ),
        const SizedBox(width: 11),
        if (ortali) Flexible(child: yazi) else Expanded(child: yazi),
        if (not != null) ...[
          const SizedBox(width: 8),
          Text(not!, style: TextStyle(fontSize: 12, color: notRenk ?? GirisRenk.yazi3)),
        ],
      ],
    );
  }
}

/// İkincil (beyaz, kenarlı) panel düğmesi: "Yeni kod üret", "Demo anahtarım var".
class PanelDugmesi extends StatelessWidget {
  const PanelDugmesi({super.key, required this.ikon, required this.etiket, required this.bas});
  final IconData ikon;
  final String etiket;
  final VoidCallback? bas;

  @override
  Widget build(BuildContext context) {
    final etkin = bas != null;
    return Opacity(
      opacity: etkin ? 1 : .55,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: GirisRenk.cizgi2, offset: Offset(0, 2))],
        ),
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: GirisRenk.cizgi2)),
          child: Dokun(
            borderRadius: BorderRadius.circular(12),
            onTap: bas,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(ikon, size: 19, color: GirisRenk.marka),
              const SizedBox(width: 8),
              Flexible(
                child: Text(etiket,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: GirisRenk.yazi)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/* ═══════════════════════ BAKIM DUYURUSU ═══════════════════════ */

/// PIN / tanımlama panelinin üstündeki duyuru kartı. Duyuru yoksa hiç yer kaplamaz.
class BakimDuyurusuAlani extends StatefulWidget {
  const BakimDuyurusuAlani({super.key, this.altBosluk = 12});
  final double altBosluk;

  @override
  State<BakimDuyurusuAlani> createState() => _BakimDuyurusuAlaniState();
}

class _BakimDuyurusuAlaniState extends State<BakimDuyurusuAlani> with WidgetsBindingObserver {
  late final SistemDuyuruMerkezi _m = context.durum.sistemDuyuru;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _m.abone();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _m.oneGeldi();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _m.birak();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _m,
        builder: (context, _) {
          final d = _m.duyuru;
          return AnimatedSize(
            duration: Hareket.sure(const Duration(milliseconds: 260)),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: d == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: EdgeInsets.only(bottom: widget.altBosluk),
                    child: BakimDuyuruKarti(duyuru: d, cip: d.cip(_m.simdi)),
                  ),
          );
        },
      );
}

class BakimDuyuruKarti extends StatelessWidget {
  const BakimDuyuruKarti({super.key, required this.duyuru, required this.cip});
  final SistemDuyurusu duyuru;
  final String cip;

  @override
  Widget build(BuildContext context) {
    final k = duyuru.kritik;
    final zemin = k ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB);
    final kenar = k ? const Color(0xFFFCA5A5) : const Color(0xFFFCD34D);
    final karo = k ? GirisRenk.kirmizi : const Color(0xFFF59E0B);
    final baslik = k ? const Color(0xFF7F1D1D) : const Color(0xFF78350F);
    final metin = k ? const Color(0xFF991B1B) : const Color(0xFF92400E);
    final cipZemin = k ? const Color(0xFFFEE2E2) : const Color(0xFFFEF3C7);
    final ikon = switch (duyuru.seviye) {
      'kritik' => Icons.warning_rounded,
      'bakim' => Icons.construction_rounded,
      _ => Icons.campaign_rounded,
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
        decoration: BoxDecoration(
          color: zemin,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kenar),
          boxShadow: const [BoxShadow(color: Color(0x4D0F0A3C), blurRadius: 24, offset: Offset(0, 10))],
        ),
        child: LayoutBuilder(builder: (context, k) {
          // Dar kartta (telefon) çip başlığın altına iner; metin daralmaz.
          final dar = k.maxWidth < 420;
          final cipW = Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(color: cipZemin, borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.schedule_rounded, size: 13, color: metin),
              const SizedBox(width: 4),
              Text(cip, style: TextStyle(color: metin, fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          );
          return Row(crossAxisAlignment: dar ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: karo, borderRadius: BorderRadius.circular(10)),
              child: Icon(ikon, size: 19, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (duyuru.baslik.isNotEmpty)
                  Text(duyuru.baslik, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: baslik, fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.25)),
                if (duyuru.mesaj.isNotEmpty)
                  Text(duyuru.mesaj, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: metin, fontSize: 12, height: 1.35)),
                if (dar) ...[const SizedBox(height: 6), cipW],
              ]),
            ),
            if (!dar) ...[const SizedBox(width: 10), cipW],
          ]);
        }),
      ),
    );
  }
}

/* ═══════════════════════ İSKELET ═══════════════════════ */

/// Sahne düzeni. Geniş yatay ekranda (tablet / bilgisayar) iki sütun: solda
/// [sol], sağda duyuru + [panel]; ikisi de ekrana sığmazsa orantılı küçülür
/// (Windows küçük ekranlar). Dar / dikey ekranda alt alta, kaydırılabilir.
class GirisIskeleti extends StatelessWidget {
  const GirisIskeleti({super.key, required this.ust, required this.sol, required this.panel, required this.alt, this.panelGenislik = 640, this.ustSerit, this.pinTemasi = false});

  /// Yönetimden açılan PIN ekranı teması bu sahnede çizilsin mi (yalnız PIN ekranı).
  final bool pinTemasi;

  final Widget ust;

  /// kompakt → telefon düzeni (küçük logo + saat yan yana).
  final Widget Function(bool kompakt) sol;

  /// dar → bölmeler alt alta.
  final Widget Function(bool dar) panel;
  final Widget alt;
  final double panelGenislik;

  /// En üstte (güncelleme şeridi).
  final Widget? ustSerit;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF2E2A8F),
      body: _zemin(
        SafeArea(
          child: Column(children: [
            ?ustSerit,
            ust,
            Expanded(
              child: LayoutBuilder(builder: (context, k) {
                final genis = k.maxWidth >= 880 && k.maxWidth >= k.maxHeight * 1.2;
                if (genis) {
                  final sag = (k.maxWidth * .6).clamp(0.0, panelGenislik);
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(28, 8, 34, 8),
                    child: Row(children: [
                      Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.all(8), child: sol(false))))),
                      const SizedBox(width: 24),
                      SizedBox(
                        width: sag,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SizedBox(
                              width: panelGenislik,
                              child: Column(mainAxisSize: MainAxisSize.min, children: [const BakimDuyurusuAlani(), panel(false)]),
                            ),
                          ),
                        ),
                      ),
                    ]),
                  );
                }
                final kompakt = k.maxWidth < 600;
                final yan = k.maxWidth >= panelGenislik + 40;
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(kompakt ? 14 : 24, kompakt ? 6 : 20, kompakt ? 14 : 24, 20),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: k.maxHeight - 40),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      sol(kompakt),
                      SizedBox(height: kompakt ? 14 : 28),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: yan ? panelGenislik : 440),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [const BakimDuyurusuAlani(), panel(!yan)]),
                      ),
                    ]),
                  ),
                );
              }),
            ),
            alt,
          ]),
        ),
      ),
    );
  }

  /// Tema kapalı ekranlarda (cihaz tanımlama) zemin bugünkü gibi; PIN ekranında
  /// sunucudan gelen tema canlı dinlenir (uygulama güncellemesi gerekmez).
  Widget _zemin(Widget icerik) => pinTemasi
      ? ValueListenableBuilder<PinTemasi>(
          valueListenable: PinTemasi.guncel,
          // Ton değişince içerik yeniden kurulur (GirisRenk okuyan sabit alt ağaçlar yeni rengi alsın).
          builder: (_, t, c) => GirisZemini(tema: t, child: KeyedSubtree(key: ValueKey('ton-${t.ton?.ad}'), child: c!)),
          child: icerik,
        )
      : GirisZemini(child: icerik);
}

/// Alt künye satırı (yarı saydam beyaz yazı). [lisans] açıkken kurumsal
/// lisans ibaresi geniş ekranda aynı satırın ortasında, dar ekranda altında.
class GirisAltCubuk extends StatelessWidget {
  const GirisAltCubuk({super.key, this.sol, required this.sag, this.solIkon, this.lisans = false});
  final String? sol;
  final IconData? solIkon;
  final String sag;
  final bool lisans;

  /// Mor zeminde ≥ 4,5:1 karşıtlık için beyaz %86.
  static const _lisansStil = TextStyle(color: Color(0xDBFFFFFF), fontSize: 11, height: 1.3, letterSpacing: .1);

  @override
  Widget build(BuildContext context) {
    final en = MediaQuery.sizeOf(context).width;
    final dar = en < 600;
    final tekSatir = lisans && en >= 1000;
    const st = TextStyle(color: Color(0xBFFFFFFF), fontSize: 12);
    final solKisim = (sol != null && !dar)
        ? Row(mainAxisSize: MainAxisSize.min, children: [
            if (solIkon != null) ...[Icon(solIkon, size: 15, color: Colors.white), const SizedBox(width: 6)],
            Flexible(child: Text(sol!, maxLines: 1, overflow: TextOverflow.ellipsis, style: st.copyWith(color: Colors.white, fontWeight: FontWeight.w600))),
          ])
        : null;
    final sagYazi = Text(sag, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: dar ? TextAlign.center : TextAlign.right, style: st);
    final Widget satir;
    if (tekSatir) {
      satir = Row(children: [
        Expanded(child: Align(alignment: Alignment.centerLeft, child: solKisim ?? const SizedBox.shrink())),
        const SizedBox(width: 16),
        const Text(lisansIbaresi, maxLines: 1, textAlign: TextAlign.center, style: _lisansStil),
        const SizedBox(width: 16),
        Expanded(child: sagYazi),
      ]);
    } else {
      final ust = Row(children: [
        if (solKisim != null) ...[Flexible(child: solKisim), const SizedBox(width: 16)],
        Expanded(child: sagYazi),
      ]);
      satir = lisans
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ust,
              const SizedBox(height: 3),
              const Text(lisansIbaresi, maxLines: 2, textAlign: TextAlign.center, style: _lisansStil),
            ])
          : ust;
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(dar ? 14 : 30, 4, dar ? 14 : 30, dar ? 8 : 14),
      child: satir,
    );
  }
}
