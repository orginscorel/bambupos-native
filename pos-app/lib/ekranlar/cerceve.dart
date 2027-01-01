import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/hareket.dart' show Hareket, pencereAc, pencereGecisi;
import '../app/tema.dart';
import '../core/bicim.dart';
import '../core/animasyonsuz.dart';
import '../core/cizim_modu.dart';
import '../core/uygulama_simgesi.dart';
import '../core/bildirim_merkezi.dart';
import 'ortak.dart';
import 'performans_gostergesi.dart';
import 'surum_notlari.dart';
import '../app/dokun.dart';
import 'ozel_gun_katmani.dart';

/// WEB POS KABUĞU — resources/css/pos-kabuk.css + PosUst.vue + PanelSerit.vue
/// birebiri. Ölçüler tarayıcıdan okundu (2026-10-26, 390 / 820 / 1280 px):
///   üst çubuk 55 px, alt şerit ≥701 px'te tek satır 49 px, ≤700 px'te iki
///   kat (kısayol satırı + künye/simgeler); kısayol 36 px · köşe 10;
///   cihaz simgesi 36×36 (telefonda 32×32) · yeşil nokta 7 px.

/// Kabuğun kendi belirteçleri (pos-kabuk.css :root kapsamı).
abstract final class Kabuk {
  static bool get _k => koyuTema.value;
  static Color get ink => _k ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
  static Color get brand => _k ? const Color(0xFF9B92FF) : const Color(0xFF5047CE);
  static Color get warning => _k ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
  static Color get success => _k ? const Color(0xFF34D399) : const Color(0xFF15803D);
  static Color get info => _k ? const Color(0xFF22D3EE) : const Color(0xFF0891B2);
  static Color get soft => _k ? const Color(0xFF8A97AC) : const Color(0xFF64748B);
  static Color get line => _k ? const Color(0xFF26314A) : const Color(0xFFE5EAF1);
  static Color get sunken => _k ? const Color(0xFF1C2740) : const Color(0xFFF1F5F9);
  static Color get negative => _k ? const Color(0xFFF87171) : const Color(0xFFDC2626);

  /// Kabuk zemini (--surface): üst çubuk, açılır kutular.
  static Color get surface => _k ? const Color(0xFF0B1120) : const Color(0xFFFFFFFF);

  /// color-mix(in srgb, var(--surface) 92%, #64748b) → şerit zemini.
  static Color get serit => _k ? const Color(0xFF12192A) : const Color(0xFFF2F4F6);
}

String platformAdi() => switch (defaultTargetPlatform) {
  TargetPlatform.android => 'Android',
  TargetPlatform.iOS => 'iOS',
  TargetPlatform.windows => 'Windows',
  TargetPlatform.macOS => 'macOS',
  TargetPlatform.linux => 'Linux',
  _ => 'Cihaz',
};

/// Cihaz türü (2026-12-16, web PanelSerit ile aynı dil): telefon / tablet / bilgisayar.
(String, IconData) cihazTuru(BuildContext context) {
  final mobil = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
  if (!mobil) return ('Bilgisayar', Icons.desktop_windows_outlined);
  return MediaQuery.sizeOf(context).shortestSide >= 600 ? ('Tablet', Icons.tablet_android_outlined) : ('Telefon', Icons.smartphone_outlined);
}

/// Şeritteki cihaz satırı: "Bilgisayar · Kasa PC · Windows · Uygulama" (yinelenen parça yazılmaz).
String cihazKunyesi(BuildContext context, String? ad) {
  final p = platformAdi();
  final l = <String>[cihazTuru(context).$1];
  final a = (ad ?? '').trim();
  if (a.isNotEmpty && a != 'Cihaz' && a != p) l.add(a);
  l.add(p);
  l.add('Uygulama');
  return l.join(' · ');
}

/// Web AppIcon adı → Material simgesi (şerit/çekmece/cihaz için).
IconData webSimge(String? ad) => switch (ad) {
  'orders' => Icons.content_paste_rounded,
  'cart' => Icons.shopping_cart_outlined,
  'history' => Icons.history_rounded,
  'qr-code' => Icons.qr_code_2_rounded,
  'wallet' => Icons.account_balance_wallet_outlined,
  'chef-hat' => Icons.soup_kitchen_outlined,
  'coffee' => Icons.coffee_outlined,
  'nargile' => Icons.local_fire_department_outlined,
  'bell' => Icons.notifications_none_rounded,
  'truck' => Icons.local_shipping_outlined,
  'inbox' => Icons.inbox_outlined,
  'receipt' => Icons.receipt_outlined,
  'clipboard' => Icons.assignment_outlined,
  'calendar' => Icons.calendar_today_outlined,
  'tablet' => Icons.tablet_android_outlined,
  'clock' => Icons.schedule_rounded,
  'printer' || 'yazici' => Icons.print_outlined,
  'terminal' => Icons.tablet_android_outlined,
  'mesaiqr' => Icons.qr_code_scanner_rounded,
  'monitor' => Icons.desktop_windows_outlined,
  'globe' => Icons.public_rounded,
  'users' => Icons.people_outline_rounded,
  // 2026-10-30 alt şerit simgeleri (web AppIcon ile aynı anlam).
  'basket' => Icons.shopping_basket_outlined,
  'bag' => Icons.shopping_bag_outlined,
  'package' => Icons.inventory_2_outlined,
  'list-checks' => Icons.checklist_rounded,
  'calendar-clock' => Icons.calendar_month_outlined,
  // 2026-12-06: perakende / cihaz simgeleri (yuvarlağa düşüyordu).
  'barcode' => Icons.barcode_reader,
  'scale' => Icons.scale_outlined,
  'chart' => Icons.bar_chart_rounded,
  'store' => Icons.storefront_outlined,
  'cake' => Icons.cake_outlined,
  // Eski şerit SVG adları (PosSerit `ikon`).
  'odeme' => Icons.point_of_sale_rounded,
  'adisyon' => Icons.content_paste_rounded,
  'masa' => Icons.table_restaurant_outlined,
  'mutfak' => Icons.soup_kitchen_outlined,
  'bar' => Icons.local_bar_outlined,
  'gorev' => Icons.checklist_rounded,
  'gider' => Icons.receipt_long_outlined,
  'cari' => Icons.account_balance_wallet_outlined,
  'teslimat' => Icons.local_shipping_outlined,
  'vardiya' => Icons.calendar_month_outlined,
  'ozet' => Icons.dashboard_outlined,
  'satilan' => Icons.bar_chart_rounded,
  'stokdurum' => Icons.inventory_2_outlined,
  'rapor-gun' || 'rapor-z' => Icons.summarize_outlined,
  'cihaz' => Icons.devices_other_outlined,
  _ => Icons.circle_outlined,
};

/// webSimge, ama tanınmayan adda verilen yedek simge (yuvarlak yerine).
IconData webSimgeVeya(String? ad, IconData yedek) {
  final s = webSimge(ad);
  return s == Icons.circle_outlined ? yedek : s;
}

/// Kısayol simge rengi — TEK RENK (web pos-kabuk.css 2026-12-19, işletme:
/// "ortadaki menülerin ikonları siyah olsun"): simge yazı rengiyle aynı
/// (--ink: açıkta #0f172a, koyuda açık renk). Sunucunun gönderdiği `renk`
/// (eski beş anlam rengi) web'de olduğu gibi yok sayılır.
Color seritRengi(String? _) => Kabuk.ink;

/// Logo + "BamBum" + mor "POS" (pos-kabuk.css .pg-mrk: 16 px / 800).
class MarkaIsareti extends StatelessWidget {
  const MarkaIsareti({super.key, this.yazi = true, this.boyut = 30});
  final bool yazi;
  final double boyut;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Logo(boyut: boyut),
      ),
      if (yazi) ...[
        const SizedBox(width: 10),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'BamBum',
                style: TextStyle(color: Kabuk.ink),
              ),
              TextSpan(
                text: 'POS',
                style: TextStyle(color: Kabuk.brand),
              ),
            ],
          ),
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -.3),
        ),
      ],
    ],
  );
}

/* ═══════════════════════ ÜST ÇUBUK (.pg-ust) ═══════════════════════ */

/// Başlık bloğu: arama kutusu yoksa kalan genişliği kaplar; varsa en çok
/// 320 px (arama kutusu Expanded'dır).
Widget _baslikAlani({required bool esnek, required Widget child}) =>
    esnek ? Expanded(child: child) : ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320), child: child);

/// Alt şeridin "Tümü" (diğer ekranlar) kutusunu açar; Kabuk her çizimde günceller.
/// Header'sız ekranlar (tezgah) kendi "Menü" düğmesinden çağırır.
VoidCallback? kabukTumuAc;

class UstCubuk extends StatelessWidget implements PreferredSizeWidget {
  const UstCubuk({super.key, required this.baslik, this.altSatir, this.rozet, this.sol, this.orta, this.sag = const [], this.zil = false});

  final String baslik;
  final String? altSatir;
  final String? rozet;
  final Widget? sol;
  final Widget? orta;
  final List<Widget> sag;

  /// Bildirim zili (web: terminal ekranlarında var).
  final bool zil;

  @override
  Size get preferredSize => const Size.fromHeight(55);

  @override
  Widget build(BuildContext context) {
    final g = MediaQuery.sizeOf(context).width;
    final telefon = g <= 700;

    // Özel gün teması (alan ust_alt): ışık zinciri, alt kenarda kar, logoda şapka; kapalıyken aynen.
    return OzelGunSerit(tur: SeritTuru.panelUst, child: Material(
      color: Kabuk.surface,
      child: SafeArea(
        bottom: false,
        child: Container(
          height: 55,
          padding: EdgeInsets.symmetric(horizontal: telefon ? 12 : 18),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: Kabuk.line)),
          ),
          child: Row(
            children: [
              ?sol,
              MarkaIsareti(yazi: !telefon),
              // Başlık + rozet tek esnek blokta: kalan boşluk SAĞA taşmaz,
              // zil ve tema düğmesi her genişlikte sağ uçta durur (web .pg-ust).
              _baslikAlani(
                esnek: orta == null,
                child: Row(
                  mainAxisSize: orta == null ? MainAxisSize.max : MainAxisSize.min,
                  children: [
                    // Telefonda da künye görünür (2026-10-27: "header'da görünmeyen bölüm var"); orta yuva varsa ona yer bırakılır.
                    if (orta == null || g >= 1100) ...[
                      Container(width: 1, height: 30, margin: EdgeInsets.only(left: telefon ? 10 : 16, right: telefon ? 10 : 14), color: Kabuk.line),
                      Flexible(
                        flex: 1,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              baslik,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Kabuk.ink),
                            ),
                            if (altSatir != null && altSatir!.isNotEmpty)
                              Text(
                                altSatir!.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: telefon ? 10 : 11.5, fontWeight: FontWeight.w600, color: Kabuk.soft, letterSpacing: .5),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (rozet != null && g >= 900) ...[
                      const SizedBox(width: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(color: Kabuk.sunken, borderRadius: BorderRadius.circular(6)),
                        child: Text(
                          rozet!.toUpperCase(),
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Kabuk.soft, letterSpacing: .9),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (orta != null) ...[const SizedBox(width: 14), Expanded(child: orta!)],
              ...sag,
              // TARİH / SAAT (2026-12-08): bildirimlerin solunda, Türkiye saati (web PosUst ile aynı).
              if (g >= 380) SaatTarih(tarihli: g > 720),
              if (zil) const BildirimZili(),
              const TemaDugmesi(),
              const KilitDugmesi(),
            ],
          ),
        ),
      ),
    ));
  }
}

/// ÜST ÇUBUK TARİH / SAAT (2026-12-08 sahip isteği: "headerde bildirimler bölümünün solunda
/// Türkiye uyumlu tarih ve saat"). Cihazın saat diliminden BAĞIMSIZ: UTC + 3 (Türkiye 2016'dan
/// beri sabit UTC+3, yaz saati yok). Biçim web ile aynı: "00:01" + "9 Aralık Çarşamba".
/// Dakika başında yenilenir; dar ekranda yalnız saat.
class SaatTarih extends StatefulWidget {
  const SaatTarih({super.key, this.tarihli = true});
  final bool tarihli;

  /// Türkiye saati (UTC+3).
  static DateTime simdiTr() => DateTime.now().toUtc().add(const Duration(hours: 3));

  static const aylar = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
  static const gunler = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];

  @override
  State<SaatTarih> createState() => _SaatTarihState();
}

class _SaatTarihState extends State<SaatTarih> {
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
    final saat = '${iki(_an.hour)}:${iki(_an.minute)}';
    final tarih = '${_an.day} ${SaatTarih.aylar[_an.month - 1]} ${SaatTarih.gunler[_an.weekday - 1]}';
    return Tooltip(
      message: '${_an.day} ${SaatTarih.aylar[_an.month - 1]} ${_an.year} ${SaatTarih.gunler[_an.weekday - 1]} $saat (Türkiye saati)',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(saat, maxLines: 1, style: TextStyle(fontSize: widget.tarihli ? 15 : 14, fontWeight: FontWeight.w700, color: Kabuk.ink, height: 1.1, fontFeatures: const [FontFeature.tabularFigures()])),
            if (widget.tarihli)
              Text(tarih, maxLines: 1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Kabuk.soft, height: 1.15)),
          ],
        ),
      ),
    );
  }
}

/// Web bildirim zili: 20 sn'de bir /api/v1/notifications; açınca hepsi okundu.
class BildirimZili extends StatefulWidget {
  const BildirimZili({super.key});

  @override
  State<BildirimZili> createState() => _BildirimZiliState();
}

class _BildirimZiliState extends State<BildirimZili> {
  // Yoklama BildirimMerkezi'nde (kabuk açıkken); zil yalnız gösterir.
  late final _m = context.durum.bildirim;
  int get _okunmamis => _m.okunmamis;
  List<Map<String, dynamic>> get _liste => _m.liste;

  @override
  void initState() {
    super.initState();
    _m.addListener(_tazele);
  }

  @override
  void dispose() {
    _m.removeListener(_tazele);
    super.dispose();
  }

  void _tazele() {
    if (mounted) setState(() {});
  }

  /* AÇILIR PANEL (2026-10-27): eskiden showMenu ile her bildirim ayrı bir
     menü satırıydı → liste ekran boyu uzuyor, iç içe menü gibi görünüyordu.
     Artık zilin altında sabit genişlik + sınırlı yükseklikte, kendi içinde
     kayan tek bir panel; okunmamışlar vurgulu, metinler kısaltılmış. */
  Future<void> _ac(BuildContext context) async {
    final yeniler = _liste.where((n) => n['read'] != true).map((n) => n['id']).toSet();
    if (_okunmamis > 0) _m.hepsiOkundu();
    final kutu = context.findRenderObject() as RenderBox?;
    final konum = kutu?.localToGlobal(Offset.zero) ?? Offset.zero;
    final boy = kutu?.size ?? const Size(40, 40);
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Kapat',
      barrierColor: Colors.black.withValues(alpha: .12),
      transitionDuration: Hareket.sure(const Duration(milliseconds: 180)),
      transitionBuilder: (_, a, _, child) => pencereGecisi(a, child, (a, child) {
        final e = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: e,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, -.02), end: Offset.zero).animate(e),
            child: child,
          ),
        );
      }),
      pageBuilder: (ctx, _, _) {
        final ekran = MediaQuery.sizeOf(ctx);
        final genislik = math.min(380.0, ekran.width - 24);
        final sag = math.max(12.0, ekran.width - (konum.dx + boy.width) - 4);
        final ust = konum.dy + boy.height + 6;
        final yukseklik = math.min(520.0, ekran.height - ust - 16);
        return Stack(
          children: [
            Positioned(
              top: ust,
              right: sag,
              width: genislik,
              child: _BildirimPaneli(m: _m, yeniler: yeniler, azamiYukseklik: yukseklik),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Builder(
    builder: (ctx) => IconButton(
      tooltip: _okunmamis > 0 ? 'Bildirimler ($_okunmamis yeni)' : 'Bildirimler',
      onPressed: () => _ac(ctx),
      icon: Badge(
        isLabelVisible: _okunmamis > 0,
        label: Text(_okunmamis > 99 ? '99+' : '$_okunmamis'),
        child: Icon(Icons.notifications_none_rounded, color: Kabuk.soft, size: 20),
      ),
    ),
  );
}

class _BildirimPaneli extends StatefulWidget {
  const _BildirimPaneli({required this.m, required this.yeniler, required this.azamiYukseklik});
  final BildirimMerkezi m;
  final Set<dynamic> yeniler;
  final double azamiYukseklik;

  @override
  State<_BildirimPaneli> createState() => _BildirimPaneliState();
}

class _BildirimPaneliState extends State<_BildirimPaneli> {
  @override
  void initState() {
    super.initState();
    widget.m.addListener(_tazele);
  }

  @override
  void dispose() {
    widget.m.removeListener(_tazele);
    super.dispose();
  }

  void _tazele() {
    if (mounted) setState(() {});
  }

  static (IconData, Color) _tur(String t) {
    final k = t.toLowerCase();
    if (k.contains('approval') || k.contains('onay')) return (Icons.pending_actions_rounded, Kabuk.warning);
    if (k.contains('sla') || k.contains('breach') || k.contains('gecik')) return (Icons.timer_off_rounded, Kabuk.negative);
    if (k.contains('task') || k.contains('gorev')) return (Icons.task_alt_rounded, Kabuk.brand);
    if (k.contains('leave') || k.contains('izin')) return (Icons.event_available_rounded, Kabuk.info);
    if (k.contains('shift') || k.contains('vardiya')) return (Icons.schedule_rounded, Kabuk.info);
    if (k.contains('debt') || k.contains('borc')) return (Icons.account_balance_wallet_rounded, Kabuk.warning);
    if (k.contains('iptal') || k.contains('cancel') || k.contains('void')) return (Icons.cancel_rounded, Kabuk.negative);
    if (k.contains('garson') || k.contains('waiter') || k.contains('call') || k.contains('cagri')) return (Icons.room_service_rounded, Kabuk.warning);
    if (k.contains('pay') || k.contains('odeme') || k.contains('kasa')) return (Icons.payments_rounded, Kabuk.success);
    if (k.contains('stok') || k.contains('stock')) return (Icons.inventory_2_rounded, Kabuk.warning);
    if (k.contains('order') || k.contains('siparis') || k.contains('adisyon')) return (Icons.receipt_long_rounded, Kabuk.brand);
    if (k.contains('ready') || k.contains('hazir')) return (Icons.check_circle_rounded, Kabuk.success);
    return (Icons.notifications_rounded, Kabuk.info);
  }

  static String _zaman(String? iso) {
    final t = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    final f = DateTime.now().difference(t);
    if (f.inMinutes < 1) return 'şimdi';
    if (f.inMinutes < 60) return '${f.inMinutes} dk';
    final bugun = DateTime.now();
    if (t.year == bugun.year && t.month == bugun.month && t.day == bugun.day) return saatMetni(iso);
    final dun = bugun.subtract(const Duration(days: 1));
    if (t.year == dun.year && t.month == dun.month && t.day == dun.day) return 'dün ${saatMetni(iso)}';
    return '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')} ${saatMetni(iso)}';
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final liste = m.liste.take(30).toList();
    final yeniSayi = liste.where((n) => widget.yeniler.contains(n['id'])).length;
    return DecoratedBox(
      // Gölge OPAK kutunun dışında çizilir (içeriden görünmez)
      decoration: BoxDecoration(
        color: Kabuk.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: koyuTema.value ? .5 : .16),
            blurRadius: 28,
            offset: const Offset(0, 12),
            spreadRadius: -6,
          ),
        ],
      ),
      child: Material(
        color: Kabuk.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Container(
          constraints: BoxConstraints(maxHeight: widget.azamiYukseklik),
          // Zemin OPAK olmalı: saydam kutuda gölge içeriden görünüp "iç içe kutu" yapıyordu.
          decoration: BoxDecoration(
            color: Kabuk.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Kabuk.line),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Başlık
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
                child: Row(
                  children: [
                    Text(
                      'Bildirimler',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Kabuk.ink),
                    ),
                    const SizedBox(width: 8),
                    if (yeniSayi > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: Kabuk.brand.withValues(alpha: .14), borderRadius: BorderRadius.circular(6)),
                        child: Text(
                          '$yeniSayi yeni',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Kabuk.brand),
                        ),
                      ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: m.sesAcik ? 'Sesi kapat' : 'Sesi aç',
                      onPressed: () => setState(() => m.sesAcik = !m.sesAcik),
                      icon: Icon(m.sesAcik ? Icons.volume_up_rounded : Icons.volume_off_rounded, size: 18, color: Kabuk.soft),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Kapat',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.close_rounded, size: 18, color: Kabuk.soft),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: Kabuk.line),
              if (liste.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 16),
                  child: Column(
                    children: [
                      Icon(Icons.notifications_off_outlined, size: 30, color: Kabuk.soft),
                      const SizedBox(height: 8),
                      Text(
                        'Bildirim yok',
                        style: TextStyle(fontWeight: FontWeight.w700, color: Kabuk.ink),
                      ),
                      const SizedBox(height: 2),
                      Text('Yeni sipariş ve çağrılar burada görünür.', style: TextStyle(fontSize: 12, color: Kabuk.soft)),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: liste.length,
                    separatorBuilder: (_, _) => Divider(height: 1, indent: 60, color: Kabuk.line),
                    itemBuilder: (_, i) {
                      final n = liste[i];
                      final yeni = widget.yeniler.contains(n['id']);
                      final (ikon, renk) = _tur('${n['type'] ?? ''}');
                      final govde = '${n['body'] ?? ''}'.trim();
                      return Container(
                        color: yeni ? Kabuk.brand.withValues(alpha: .06) : null,
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(color: renk.withValues(alpha: .13), borderRadius: BorderRadius.circular(9)),
                              child: Icon(ikon, size: 18, color: renk),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${n['title'] ?? ''}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontWeight: yeni ? FontWeight.w800 : FontWeight.w600, fontSize: 13, color: Kabuk.ink),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(_zaman(n['created_at']?.toString()), style: TextStyle(fontSize: 11, color: Kabuk.soft)),
                                      if (yeni) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          width: 7,
                                          height: 7,
                                          decoration: BoxDecoration(color: Kabuk.brand, shape: BoxShape.circle),
                                        ),
                                      ],
                                    ],
                                  ),
                                  if (govde.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        govde,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 12, height: 1.35, color: Kabuk.soft),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/* ═══════════════════════ ALT ŞERİT (.pg-alt) ═══════════════════════ */

class SeritKisayol {
  const SeritKisayol({required this.ad, required this.kisa, required this.ikon, this.renk, required this.bas, this.secili = false});
  final String ad;
  final String kisa;
  final IconData ikon;
  final String? renk;
  final VoidCallback bas;
  final bool secili;
}

class SeritCihaz {
  const SeritCihaz({
    required this.ad,
    required this.ikon,
    required this.balon,
    this.durum = 'iyi',
    this.aciklama,
    this.ayrintilar = const [],
    this.eylem,
    this.anahtar,
    this.ikincil,
    this.dinle,
    this.canli,
  });
  final String ad;
  final IconData ikon;
  final String balon;

  /// iyi | uyari | kopuk
  final String durum;

  /// Dokununca açılan kutuda "ne işe yarar" metni.
  final String? aciklama;

  /// Kutuda başlık → değer satırları.
  final List<(String, String)> ayrintilar;

  /// Kutunun altındaki düğme (ör. "Şimdi tara", "Ekranı aç").
  final ({String ad, VoidCallback bas, bool kapat})? eylem;

  /// Kutunun altında ikinci, sade düğme (ör. mali cihaz "Bilgisayar ve kasa bağları"); kutuyu kapatıp pencere açar.
  final ({String ad, IconData ikon, void Function(BuildContext ctx) bas})? ikincil;

  /// Kutuda aç/kapa anahtarı (ör. mali cihaz "Satışları mali cihaza gönder").
  final ({String ad, String? alt, bool deger, bool mesgul, ValueChanged<bool> degis})? anahtar;

  /// Canlı durum: değişince simge ve açık kutu yeniden çizilir.
  final Listenable? dinle;
  final SeritCihaz Function()? canli;

  SeritCihaz get guncel => canli?.call() ?? this;
}

class AltCubuk extends StatelessWidget {
  const AltCubuk({
    super.key,
    required this.isletme,
    this.cihaz,
    this.cihazIkon,
    this.kisi,
    this.rol,
    this.kisiMenusu,
    this.kisayollar = const [],
    this.tumu,
    this.cihazlar = const [],
    this.sagMetin,
    this.surum,
    this.ek,
  });

  /// Şeridin sağına eklenen düğme (online siparişler). Null → şerit aynen.
  final Widget? ek;

  final String isletme;
  final String? cihaz;
  final IconData? cihazIkon;
  final String? kisi;
  final String? rol;

  /// İsme dokununca yukarı açılan kişi menüsü.
  final Widget Function(BuildContext)? kisiMenusu;
  final List<SeritKisayol> kisayollar;
  final VoidCallback? tumu;
  final List<SeritCihaz> cihazlar;

  /// PIN ekranı gibi kısayolsuz şeritlerde sağdaki düz metin.
  final String? sagMetin;
  final String? surum;

  @override
  Widget build(BuildContext context) {
    final g = MediaQuery.sizeOf(context).width;
    final telefon = g <= 700;

    final kim = _Kunye(isletme: isletme, cihaz: cihaz, cihazIkon: cihazIkon, kisi: kisi, rol: rol, kisiMenusu: kisiMenusu, genis: !telefon);
    final kisaSatir = Row(
      mainAxisSize: MainAxisSize.min,
      children: [for (final k in kisayollar) _KisayolDugmesi(k: k, g: g)],
    );
    final sag = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?ek,
        if (tumu != null) _TumuDugmesi(bas: tumu!),
        if (sagMetin != null) Text(sagMetin!, style: TextStyle(fontSize: 12.5, color: Kabuk.soft)),
        if (cihazlar.isNotEmpty || tumu != null) ...[const SizedBox(width: 6), for (final c in cihazlar) _CihazSimgesi(c: c, telefon: telefon)],
        if (g > 1100 && surum != null) ...[
          const SizedBox(width: 8),
          // Web: sürüme dokununca sürüm notları açılır.
          Dokun(
            borderRadius: BorderRadius.circular(8),
            onTap: () => surumNotlariAc(context),
            child: Tooltip(
              message: 'Sürüm notlarını aç',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'BamBum',
                          style: TextStyle(color: Kabuk.soft),
                        ),
                        TextSpan(
                          text: 'POS',
                          style: TextStyle(color: Kabuk.ink, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  Text('v$surum', style: TextStyle(fontSize: 11, color: Kabuk.soft)),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    // Özel gün teması (alan ust_alt): üst kenarda kar, boş yer varsa kardan adam; kapalıyken aynen.
    return OzelGunSerit(tur: SeritTuru.alt, child: Material(
      color: Kabuk.serit,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Kabuk.line)),
          ),
          padding: EdgeInsets.symmetric(horizontal: telefon ? 0 : (g <= 560 ? 14 : 18)),
          child: telefon
              ? _TelefonSeridi(
                  kim: kim,
                  kisayollar: kisayollar,
                  tumu: tumu,
                  sagMetin: sagMetin,
                  ek: ek,
                  cihazlar: [for (final c in cihazlar) _CihazSimgesi(c: c, telefon: true)],
                  sorunluCihazlar: [for (final c in cihazlar) _CihazSimgesi(c: c, telefon: true, gizliIyi: true)],
                )
              : SizedBox(
                  height: 49,
                  child: Row(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: g <= 860 ? g * .4 : g * .36),
                        child: kim,
                      ),
                      Expanded(
                        child: Center(
                          child: kisayollar.isEmpty
                              ? const SizedBox()
                              : Container(
                                  height: 49,
                                  padding: const EdgeInsets.symmetric(horizontal: 26),
                                  decoration: BoxDecoration(
                                    border: Border.symmetric(vertical: BorderSide(color: Kabuk.line)),
                                  ),
                                  child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: kisaSatir),
                                ),
                        ),
                      ),
                      sag,
                    ],
                  ),
                ),
        ),
      ),
    ));
  }
}

class _Kunye extends StatelessWidget {
  const _Kunye({required this.isletme, this.cihaz, this.cihazIkon, this.kisi, this.rol, this.kisiMenusu, this.genis = false});
  final String isletme;
  final String? cihaz;
  final IconData? cihazIkon;
  final String? kisi;
  final String? rol;
  final Widget Function(BuildContext)? kisiMenusu;

  /// Masaüstü/tablet şeridi (web ≥701 px): solda mor baş harf yuvarlağı, mor "Yetki:" etiketi.
  final bool genis;

  String get _basHarf {
    final p = (kisi ?? '').trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (p.isEmpty) return '';
    final h = p.first[0] + (p.length > 1 ? p.last[0] : '');
    return h.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final govde = _govde(context);
    if (!genis || _basHarf.isEmpty) return govde;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Builder(
        builder: (ctx) => Dokun(
          customBorder: const CircleBorder(),
          onTap: kisiMenusu == null ? null : () => _kisiMenusuAc(ctx),
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Kabuk.brand, shape: BoxShape.circle),
            child: Text(_basHarf, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: .2)),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Flexible(child: govde),
    ]);
  }

  Widget _govde(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: isletme),
              if (cihaz != null && cihaz!.isNotEmpty) ...[
                TextSpan(text: ' · ', style: TextStyle(fontWeight: FontWeight.w500, color: Kabuk.soft)),
                if (genis && cihazIkon != null)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(padding: const EdgeInsets.only(right: 3), child: Icon(cihazIkon, size: 12, color: Kabuk.soft)),
                  ),
                TextSpan(
                  text: cihaz,
                  style: TextStyle(fontSize: genis ? 11.5 : null, fontWeight: genis ? FontWeight.w500 : FontWeight.w600, color: Kabuk.soft),
                ),
              ],
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: genis ? 13.5 : 13, fontWeight: genis ? FontWeight.w800 : FontWeight.w700, color: Kabuk.ink, height: 1.3),
        ),
        if (kisi != null)
          Builder(
            builder: (ctx) => Dokun(
              borderRadius: BorderRadius.circular(8),
              onTap: kisiMenusu == null ? null : () => _kisiMenusuAc(ctx),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        kisi!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: genis
                            ? TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Kabuk.ink)
                            : TextStyle(fontSize: 11.5, color: Kabuk.soft),
                      ),
                    ),
                    if (rol != null && rol!.isNotEmpty) ...[
                      SizedBox(width: genis ? 7 : 6),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: genis ? 7 : 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: genis ? Kabuk.brand.withValues(alpha: .10) : Kabuk.sunken,
                          borderRadius: BorderRadius.circular(genis ? 6 : 7),
                        ),
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: 'Yetki: ', style: TextStyle(fontWeight: FontWeight.w500, color: genis ? Kabuk.brand.withValues(alpha: .8) : Kabuk.soft)),
                            TextSpan(text: rol!),
                          ]),
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: genis ? Kabuk.brand : Kabuk.ink, height: 1.5),
                        ),
                      ),
                    ],
                    if (kisiMenusu != null)
                      Padding(
                        padding: EdgeInsets.only(left: 2),
                        child: Icon(Icons.keyboard_arrow_up_rounded, size: 15, color: Kabuk.soft),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Kişi menüsü: adın ÜSTÜNDE açılan kutu (.kmenu: köşe 13, gölge, 6 px iç boşluk).
  Future<void> _kisiMenusuAc(BuildContext ctx) async {
    final kutu = ctx.findRenderObject() as RenderBox;
    final konum = kutu.localToGlobal(Offset.zero);
    final g = MediaQuery.sizeOf(ctx).width;
    final genislik = g <= 700 ? 320.0 : (g <= 1024 ? 272.0 : 240.0);
    await showGeneralDialog<void>(
      context: ctx,
      barrierDismissible: true,
      barrierLabel: 'Kişi menüsü',
      barrierColor: Colors.transparent,
      transitionDuration: Hareket.sure(const Duration(milliseconds: 200)),
      pageBuilder: (dctx, _, _) => Stack(
        children: [
          Positioned(
            left: konum.dx,
            bottom: MediaQuery.sizeOf(dctx).height - konum.dy + 6,
            width: genislik.clamp(200, g - 24),
            child: Container(
              decoration: BoxDecoration(
                color: Kabuk.surface,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: Kabuk.line),
                boxShadow: const [BoxShadow(color: Color(0x610F172A), blurRadius: 48, offset: Offset(0, 20), spreadRadius: -16)],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Padding(padding: const EdgeInsets.all(6), child: kisiMenusu!(dctx)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Kişi menüsünün içi (KisiMenuIc.vue): baş harf kutusu · ad + rol · işletme · şube
/// · "Personel değiştir". Terminalde ÇIKIŞ YOK (işletme kararı).
class KisiMenusuIci extends StatelessWidget {
  const KisiMenusuIci({super.key, required this.ad, this.rol, required this.alt, required this.personelDegistir});
  final String ad;
  final String? rol;
  final String alt;
  final VoidCallback personelDegistir;

  @override
  Widget build(BuildContext context) {
    final harf = ad.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).take(2).map((p) => p[0].toUpperCase()).join();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Kabuk.sunken, borderRadius: BorderRadius.circular(9)),
                child: Text(
                  harf.isEmpty ? '•' : harf,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Kabuk.ink),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: ad,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (rol != null && rol!.isNotEmpty)
                            TextSpan(
                              text: rol,
                              style: const TextStyle(fontStyle: FontStyle.italic, fontWeight: FontWeight.w700),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, color: Kabuk.ink),
                    ),
                    Text(
                      alt,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Kabuk.soft),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: Kabuk.line),
        const SizedBox(height: 4),
        Dokun(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            Navigator.pop(context);
            personelDegistir();
          },
          child: SizedBox(
            height: 38,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(Icons.people_outline_rounded, size: 17, color: Kabuk.ink),
                  SizedBox(width: 10),
                  Text(
                    'Personel değiştir',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Kabuk.ink),
                  ),
                ],
              ),
            ),
          ),
        ),
        // ÇİZİM (2026-12-16): zayıf / ekran kartsız bilgisayar ayarı (yalnız Windows);
        // 2026-12-23: "Tüm animasyonlar kapalı" her cihazda.
        if (!kIsWeb)
          Dokun(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              final kok = Navigator.of(context, rootNavigator: true).context;
              Navigator.pop(context);
              cizimAyariAc(kok);
            },
            child: SizedBox(
              height: 38,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Icon(Icons.speed_rounded, size: 17, color: Kabuk.ink),
                    const SizedBox(width: 10),
                    Text('Akıcılık', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Kabuk.ink)),
                    const Spacer(),
                    Text(
                      Animasyonsuz.acik ? 'Efektsiz' : (!Platform.isWindows ? 'Tam' : switch (CizimModu.tercih) { 'hafif' => 'Hafif', 'tam' => 'Tam', _ => 'Otomatik' }),
                      style: TextStyle(fontSize: 12, color: Kabuk.soft),
                    ),
                  ],
                ),
              ),
            ),
          ),
        // ÖZEL GÜN SİMGELERİ (1.2.195): cihaz ayarı; kapalıyken varsayılan simge + açılış logosu.
        if (!kIsWeb)
          Dokun(
            key: const ValueKey('menu-ozel-gun-simgesi'),
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              final kok = Navigator.of(context, rootNavigator: true).context;
              Navigator.pop(context);
              ozelGunSimgesiAyariAc(kok);
            },
            child: SizedBox(
              height: 38,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Icon(Icons.celebration_outlined, size: 17, color: Kabuk.ink),
                    const SizedBox(width: 10),
                    Text('Özel gün simgeleri', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Kabuk.ink)),
                    const Spacer(),
                    Text(UygulamaSimgesi.ayarAcik.value ? 'Açık' : 'Kapalı', style: TextStyle(fontSize: 12, color: Kabuk.soft)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// ÖZEL GÜN SİMGELERİ (cihaz ayarı, varsayılan açık): yönetimin seçtiği bayram /
/// yılbaşı simgesi ve açılış logosu bu cihazda uygulansın mı.
Future<void> ozelGunSimgesiAyariAc(BuildContext context) {
  return pencereAc<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Özel gün simgeleri'),
      content: SizedBox(
        width: 420,
        child: ValueListenableBuilder<bool>(
          valueListenable: UygulamaSimgesi.ayarAcik,
          builder: (_, acik, _) => SwitchListTile(
            key: const ValueKey('ozel-gun-simgesi-anahtar'),
            value: acik,
            onChanged: (v) => UygulamaSimgesi.ayarla(v),
            title: const Text('Özel gün simgeleri', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            subtitle: const Text(
              'Yılbaşı, bayram ve milli günlerde uygulama simgesi ile açılış logosu o güne göre değişir. Kapalıyken hep standart BamBumPOS simgesi.',
              style: TextStyle(fontSize: 12.5),
            ),
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Kapat'))],
    ),
  );
}

/// AKICILIK AYARI: Otomatik (zayıf bilgisayar algılanır, animasyonlar açık) ·
/// Hafif (animasyonsuz, yeniden açılınca) · Tam (her zaman tam çizim).
Future<void> cizimAyariAc(BuildContext context) {
  var secim = CizimModu.tercih;
  return pencereAc<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, yen) {
        Widget satir(String k, String baslik, String alt) => RadioListTile<String>(
              value: k,
              // Windows 7 derlemesi (Flutter 3.19) RadioGroup bilmiyor: eski API.
              // ignore: deprecated_member_use
              groupValue: secim,
              // ignore: deprecated_member_use
              onChanged: (v) => yen(() => secim = v!),
              title: Text(baslik, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              subtitle: Text(alt, style: const TextStyle(fontSize: 12.5)),
              contentPadding: EdgeInsets.zero,
              dense: true,
            );
        return AlertDialog(
          scrollable: true,
          title: const Text('Akıcılık'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              // 2026-12-23 (Cofil): uygulamanın tamamında efekt yok; anında uygulanır.
              // Müşteri ekranı (ikinci ekran) bu ayardan hiç etkilenmez.
              ValueListenableBuilder<bool>(
                valueListenable: Animasyonsuz.etkin,
                builder: (_, acik, _) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SwitchListTile(
                    key: const ValueKey('akicilik-animasyonsuz'),
                    value: acik,
                    onChanged: (v) => Animasyonsuz.elleAyarla(v),
                    title: const Text('Tüm animasyonlar kapalı', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    subtitle: const Text('Ekran geçişleri, pencereler ve tıklamalar efektsiz, anında. Müşteri ekranı etkilenmez.', style: TextStyle(fontSize: 12.5)),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                  Row(children: [
                    Expanded(
                      child: Text(
                        Animasyonsuz.elle == null
                            ? 'İşletme ayarı izleniyor (${Animasyonsuz.sunucu ? 'açık' : 'kapalı'}).'
                            : 'Bu cihazda elle seçildi · işletme ayarı ${Animasyonsuz.sunucu ? 'açık' : 'kapalı'}.',
                        style: TextStyle(fontSize: 12, color: Kabuk.soft),
                      ),
                    ),
                    if (Animasyonsuz.elle != null)
                      TextButton(onPressed: () => Animasyonsuz.elleAyarla(null), child: const Text('İşletme ayarına dön')),
                  ]),
                ]),
              ),
              if (Platform.isWindows) ...[
              const Divider(height: 20),
              satir('oto', 'Otomatik (önerilen)',
                  CizimModu.otomatikHafif ? 'Bu bilgisayar zayıf algılandı: süs animasyonları daha az karede, resimler küçük boyutta çizilir. Animasyonlar açık.' : 'Bu bilgisayar yeterli algılandı: tam çizim.'),
              satir('hafif', 'Hafif', 'Animasyonlar kapanır, en az işlemci kullanılır. Çok yavaş bilgisayarlar için.'),
              satir('tam', 'Tam', 'Her zaman tam çizim (algılamayı yok sayar).'),
              if (CizimModu.donanim.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(CizimModu.donanim, style: TextStyle(fontSize: 12, color: Kabuk.soft)),
              ],
              ],
              // 1.2.185: gizli tanı — sağ altta kare/sn ve etkin süs döngüsü (boşta 0'a yakın olmalı).
              const Divider(height: 20),
              ValueListenableBuilder<bool>(
                valueListenable: Performans.acik,
                builder: (_, acik, _) => SwitchListTile(
                  value: acik,
                  onChanged: (v) => Performans.acik.value = v,
                  title: const Text('Performans göstergesi', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  subtitle: const Text('Saniyedeki kare sayısı ve çalışan süs animasyonları (tanı için).', style: TextStyle(fontSize: 12.5)),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
            FilledButton(
              onPressed: () {
                final animasyonDegisti = (secim == 'hafif') != (CizimModu.tercih == 'hafif');
                CizimModu.tercihDegistir(secim);
                Navigator.pop(ctx);
                if (animasyonDegisti) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Animasyon ayarı uygulama yeniden açılınca geçerli olur.')));
                }
              },
              child: const Text('Kaydet'),
            ),
          ],
        );
      },
    ),
  );
}

/// TELEFON ALT ŞERİDİ (2026-10-27, web pos-kabuk.css "TELEFON DÜZENİ v2" ile
/// aynı): üstte ince durum satırı (künye + cihaz simgeleri), altta başparmak
/// bölgesinde sekme çubuğu (simge üstte, kısa ad altta) ve sağ uçta "Tümü".
/// Eskiden kısayollar, künye, "Tümü" ve simgeler iki satıra sıkışıyordu.
class _TelefonSeridi extends StatelessWidget {
  const _TelefonSeridi({required this.kim, required this.kisayollar, required this.cihazlar, this.sorunluCihazlar = const [], this.tumu, this.sagMetin, this.ek});
  final Widget? ek;

  /// Tek sıra şeritte yalnız sorun varken görünen cihaz simgeleri.
  final List<Widget> sorunluCihazlar;
  final Widget kim;
  final List<SeritKisayol> kisayollar;
  final List<Widget> cihazlar;
  final VoidCallback? tumu;
  final String? sagMetin;

  @override
  Widget build(BuildContext context) {
    final durum = Container(
      height: 43,
      padding: const EdgeInsets.only(left: 14, right: 8),
      decoration: BoxDecoration(
        color: Kabuk.sunken,
        border: kisayollar.isEmpty && tumu == null ? null : Border(bottom: BorderSide(color: Kabuk.line)),
      ),
      child: Row(children: [
        Expanded(child: kim),
        ?ek,
        if (sagMetin != null)
          Flexible(child: Text(sagMetin!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Kabuk.soft))),
        ...cihazlar,
      ]),
    );
    if (kisayollar.isEmpty && tumu == null) return durum;

    // TEK SIRA (2026-12-29, web 0.40.33 ile birebir): künye satırı kalktı — kişi, yetki,
    // işletme ve personel menüsü "Tümü" kutusunun başında. Cihaz simgeleri yalnız sorunluyken.
    return SizedBox(
        height: 62,
        child: Row(children: [
          Expanded(
            child: LayoutBuilder(builder: (context, k) {
              // Sığdıkça eşit sütun; sığmazsa 64 px'lik sekmeler kayar ve sağ uç solar.
              // İç boşluk (2×4 px) düşülür; yoksa sığan satır 8 px taşıyordu.
              final ic = k.maxWidth - 8;
              final sigar = kisayollar.length * 64 <= ic;
              final gen = sigar && kisayollar.isNotEmpty ? (ic / kisayollar.length).clamp(64.0, 104.0) : 64.0;
              final satir = Row(mainAxisSize: MainAxisSize.min, children: [
                for (final x in kisayollar) _Sekme(ad: x.kisa, ikon: x.ikon, renk: seritRengi(x.renk), secili: x.secili, bas: x.bas, genislik: gen),
              ]);
              final kay = SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: satir,
              );
              if (sigar) return Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: satir);
              return ShaderMask(
                shaderCallback: (r) => const LinearGradient(
                  colors: [Colors.white, Colors.white, Colors.transparent],
                  stops: [0, .9, 1],
                ).createShader(r),
                blendMode: BlendMode.dstIn,
                child: kay,
              );
            }),
          ),
          ?ek,
          ...sorunluCihazlar,
          if (tumu != null)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              decoration: BoxDecoration(border: Border(left: BorderSide(color: Kabuk.line))),
              child: _Sekme(ad: 'Tümü', ikon: Icons.more_vert_rounded, renk: Kabuk.ink, secili: false, bas: tumu!, genislik: 66),
            ),
        ]),
      );
  }
}

class _Sekme extends StatelessWidget {
  const _Sekme({required this.ad, required this.ikon, required this.renk, required this.secili, required this.bas, required this.genislik});
  final String ad;
  final IconData ikon;
  final Color renk;
  final bool secili;
  final VoidCallback bas;
  final double genislik;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Material(
          color: secili ? Kabuk.sunken : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: Dokun(
            borderRadius: BorderRadius.circular(8),
            onTap: bas,
            child: SizedBox(
              width: genislik,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                AnimatedScale(
                  scale: secili ? 1.08 : 1,
                  duration: Hareket.sure(const Duration(milliseconds: 180)),
                  child: Icon(ikon, size: 22, color: renk),
                ),
                const SizedBox(height: 3),
                Text(
                  ad,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, height: 1.1, fontWeight: FontWeight.w700, color: secili ? Kabuk.brand : Kabuk.soft),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _KisayolDugmesi extends StatelessWidget {
  const _KisayolDugmesi({required this.k, required this.g});
  final SeritKisayol k;
  final double g;

  @override
  Widget build(BuildContext context) {
    // Web: >860 tam ad · 701–860 yalnız simge · ≤700 kısa ad.
    final etiket = g > 860 ? k.ad : (g <= 700 ? k.kisa : null);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: k.secili ? Kabuk.sunken : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: Dokun(
          borderRadius: BorderRadius.circular(10),
          onTap: k.bas,
          child: Container(
            height: 36,
            padding: EdgeInsets.symmetric(horizontal: g <= 1024 ? 11 : 13),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(k.ikon, size: 21, color: seritRengi(k.renk)),
                if (etiket != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    etiket,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Kabuk.ink),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TumuDugmesi extends StatelessWidget {
  const _TumuDugmesi({required this.bas});
  final VoidCallback bas;

  @override
  Widget build(BuildContext context) => Dokun(
    borderRadius: BorderRadius.circular(8),
    onTap: bas,
    child: SizedBox(
      height: 36,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.more_vert_rounded, size: 18, color: Kabuk.ink),
            SizedBox(width: 6),
            Text(
              'Tümü',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Kabuk.ink),
            ),
          ],
        ),
      ),
    ),
  );
}

Color _durumRengi(String d) => switch (d) {
  'uyari' => Kabuk.warning,
  'kopuk' => Kabuk.negative,
  _ => Kabuk.success,
};

String _durumAdi(String d) => switch (d) {
  'uyari' => 'Dikkat',
  'kopuk' => 'Çalışmıyor',
  _ => 'Çalışıyor',
};

/// Alt şerit cihaz simgesi: durumuna göre yeşil / sarı / kırmızı yanar;
/// dokununca ne işe yaradığını ve şu anki durumunu anlatan kutu açılır.
class _CihazSimgesi extends StatelessWidget {
  const _CihazSimgesi({required this.c, required this.telefon, this.gizliIyi = false});
  final SeritCihaz c;
  final bool telefon;

  /// Telefon tek sıra şerit (2026-12-29, web 0.40.33): durum "iyi" iken simge çizilmez.
  final bool gizliIyi;

  @override
  Widget build(BuildContext context) {
    final d = c.dinle;
    if (d == null) return _ciz(context, c);
    return ListenableBuilder(listenable: d, builder: (ctx, _) => _ciz(ctx, c.guncel));
  }

  Widget _ciz(BuildContext context, SeritCihaz x) {
    if (gizliIyi && x.durum == 'iyi') return const SizedBox.shrink();
    final simge = _simge(context, x);
    // 2026-12-16 (web ile aynı): bağlantı sorunu yalnız nokta rengiyle gözden kaçıyordu.
    if (telefon || x.ad != 'İnternet' || x.durum == 'iyi') return simge;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      simge,
      Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Text(x.durum == 'kopuk' ? 'Çevrimdışı' : 'Bağlantı zayıf',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _durumRengi(x.durum))),
      ),
    ]);
  }

  Widget _simge(BuildContext context, SeritCihaz x) {
    final boyut = telefon ? 32.0 : 36.0;
    final renk = _durumRengi(x.durum);
    return Tooltip(
      message: '${x.ad} — ${x.balon}',
      child: Dokun(
        borderRadius: BorderRadius.circular(8),
        onTap: () => cihazAyrintiAc(context, c),
        child: SizedBox(
          width: boyut,
          height: boyut,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(x.ikon, size: telefon ? 17 : 18, color: renk),
              Positioned(
                right: telefon ? 5 : 6,
                bottom: telefon ? 5 : 6,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: renk,
                    shape: BoxShape.circle,
                    border: Border.all(color: Kabuk.serit, width: 2),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cihaz simgesine dokununca şeridin üstünde, sağda açılan kutu
/// ("Tüm bölümler" kutusuyla aynı yer ve görünüm).
Future<void> cihazAyrintiAc(BuildContext context, SeritCihaz c) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: c.ad,
    barrierColor: const Color(0x730F172A),
    transitionDuration: Hareket.sure(const Duration(milliseconds: 140)),
    pageBuilder: (ctx, _, _) {
      final mq = MediaQuery.of(ctx);
      final dar = mq.size.width <= 640;
      final altBosluk = (mq.size.width <= 700 ? 62.0 : 49.0) + 7 + mq.padding.bottom;
      Widget govde(SeritCihaz x) {
        final renk = _durumRengi(x.durum);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 55,
              padding: const EdgeInsets.only(left: 14, right: 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: Kabuk.line)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: renk.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
                    child: Icon(x.ikon, size: 18, color: renk),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      x.ad,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Kabuk.ink),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: renk.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(color: renk, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _durumAdi(x.durum),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: renk),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: Icon(Icons.close_rounded, size: 18, color: Kabuk.soft),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      x.balon,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Kabuk.ink),
                    ),
                    if (x.aciklama != null) ...[const SizedBox(height: 8), Text(x.aciklama!, style: TextStyle(fontSize: 13, height: 1.45, color: Kabuk.soft))],
                    if (x.ayrintilar.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: Kabuk.line),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < x.ayrintilar.length; i++)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                decoration: BoxDecoration(
                                  border: i == 0 ? null : Border(top: BorderSide(color: Kabuk.line)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Text(x.ayrintilar[i].$1, style: TextStyle(fontSize: 12.5, color: Kabuk.soft)),
                                    ),
                                    const SizedBox(width: 10),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 170),
                                      child: Text(
                                        x.ayrintilar[i].$2,
                                        textAlign: TextAlign.right,
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Kabuk.ink),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (x.anahtar case final a?) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.ad, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Kabuk.ink)),
                                if (a.alt case final alt?)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(alt, style: TextStyle(fontSize: 12, color: Kabuk.soft)),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Switch.adaptive(value: a.deger, onChanged: a.mesgul ? null : a.degis),
                        ],
                      ),
                    ],
                    if (x.eylem != null) ...[
                      const SizedBox(height: 14),
                      OutlinedButton(
                        onPressed: () {
                          final e = x.eylem!;
                          if (e.kapat) Navigator.pop(ctx);
                          e.bas();
                        },
                        child: Text(x.eylem!.ad),
                      ),
                    ],
                    if (x.ikincil case final k?) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: () {
                          final ust = Navigator.of(ctx, rootNavigator: true).context;
                          Navigator.pop(ctx);
                          k.bas(ust);
                        },
                        icon: Icon(k.ikon, size: 18),
                        label: Text(k.ad),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      }

      return Stack(
        children: [
          Positioned(
            right: dar ? 10 : 14,
            left: dar ? 10 : null,
            bottom: altBosluk,
            width: dar ? null : (mq.size.width * .92).clamp(0, 340).toDouble(),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: mq.size.height * (dar ? .72 : .66)),
              child: Material(
                color: Kabuk.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: Kabuk.line),
                ),
                clipBehavior: Clip.antiAlias,
                elevation: 12,
                shadowColor: const Color(0x2E0F172A),
                child: c.dinle == null ? govde(c) : ListenableBuilder(listenable: c.dinle!, builder: (_, _) => govde(c.guncel)),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/* ═══════════════════════ "TÜMÜ" KUTUSU (.pg-cek) ═══════════════════════ */

class CekmeceOgesi {
  const CekmeceOgesi({required this.ad, required this.ikon, required this.bas, this.secili = false});
  final String ad;
  final IconData ikon;
  final VoidCallback bas;
  final bool secili;
}

/// Şeridin ÜSTÜNDE sağa yaslı kutu: genişlik min(320, %92), ≤640 px'te iki
/// yandan 10 px; köşe 14; başlık 55 px "Tüm bölümler"; satır 38 px; perde %45.
Future<void> tumBolumlerAc(BuildContext context, List<CekmeceOgesi> ogeler, {Widget? telefonUst}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tüm bölümler',
    barrierColor: const Color(0x730F172A),
    transitionDuration: Hareket.sure(const Duration(milliseconds: 140)),
    pageBuilder: (ctx, _, _) {
      final mq = MediaQuery.of(ctx);
      final dar = mq.size.width <= 640;
      final altBosluk = (mq.size.width <= 700 ? 62.0 : 49.0) + 7 + mq.padding.bottom;
      return Stack(
        children: [
          Positioned(
            right: dar ? 10 : 14,
            left: dar ? 10 : null,
            bottom: altBosluk,
            width: dar ? null : (mq.size.width * .92).clamp(0, 320).toDouble(),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: mq.size.height * (dar ? .72 : .66)),
              child: Material(
                color: Kabuk.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: Kabuk.line),
                ),
                clipBehavior: Clip.antiAlias,
                elevation: 12,
                shadowColor: const Color(0x2E0F172A),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 55,
                      padding: const EdgeInsets.only(left: 18, right: 8),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: Kabuk.line)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Tüm bölümler',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Kabuk.ink),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: Icon(Icons.close_rounded, size: 18, color: Kabuk.soft),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(12),
                        children: [
                          if (telefonUst != null && mq.size.width <= 700)
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(color: Kabuk.sunken, borderRadius: BorderRadius.circular(12)),
                              clipBehavior: Clip.antiAlias,
                              child: telefonUst,
                            ),
                          for (final o in ogeler)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Material(
                                color: o.secili ? Kabuk.sunken : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                child: Dokun(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    o.bas();
                                  },
                                  child: SizedBox(
                                    height: 38,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      child: Row(
                                        children: [
                                          Icon(o.ikon, size: 18, color: Kabuk.ink),
                                          const SizedBox(width: 10),
                                          Text(
                                            o.ad,
                                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Kabuk.ink),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Web .pg-tema: 36×36, çerçevesiz, 8 px köşe; simge temayı söyler.
/// Web .pg-eylem.kilit: ekranı kilitler, PIN ekranına döner (cihaz eşli kalır).
/// Yalnız bir personel girişliyken çizilir.
class KilitDugmesi extends StatelessWidget {
  const KilitDugmesi({super.key});

  @override
  Widget build(BuildContext context) {
    final d = context.durum;
    if (d.oturum?.operatorVar != true) return const SizedBox.shrink();
    return Tooltip(
      message: 'Ekranı kilitle — geri dönmek için PIN gerekir',
      // Web .pg-eylem.kilit: kırmızı; burada ayrıca açık kırmızı zemin + kenar
      // ("kapatmak için belirgin olsun").
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Material(
          color: Kabuk.negative.withValues(alpha: .10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: Kabuk.negative.withValues(alpha: .35)),
          ),
          child: Dokun(
            borderRadius: BorderRadius.circular(8),
            hoverColor: Kabuk.negative.withValues(alpha: .16),
            onTap: d.kilitle,
            child: SizedBox(width: 36, height: 36, child: Icon(Icons.lock_rounded, size: 18, color: Kabuk.negative)),
          ),
        ),
      ),
    );
  }
}

class TemaDugmesi extends StatelessWidget {
  const TemaDugmesi({super.key});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: koyuTema.value ? 'Açık temaya geç' : 'Koyu temaya geç',
    child: Dokun(
      borderRadius: BorderRadius.circular(8),
      onTap: temaDegistir,
      child: SizedBox(
        width: 36,
        height: 36,
        child: Icon(koyuTema.value ? Icons.dark_mode_outlined : Icons.light_mode_outlined, size: 18, color: koyuTema.value ? Kabuk.ink : Kabuk.soft),
      ),
    ),
  );
}
