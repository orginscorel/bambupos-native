import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/canli.dart' show basHarf;
import '../core/durum.dart';
import '../core/hesaplar.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';
import '../ortak/ust_serit.dart' show IzgaraDekor, KapakKutu, selamla;
import 'eslesme.dart';
import 'kabuk.dart';
import 'ozet.dart' show MiniDeger;

/// ÇOKLU İŞLETME (2026-12-14): kayıtlı işletmelerden birini seç / yeni ekle.
///
/// Açılışta 2+ işletme varsa bu ekran gelir (uygulama son işletmeyi kendiliğinden
/// açmaz). Daha fazla › İşletme değiştir de buraya [geri] ile açılır.
///
/// GÖRÜNÜM v2 (2026-12-18): Özet ile aynı dil — tam genişlik lacivert kapak
/// (OzetKapak düzeni: marka işareti, gök etiket, selamlama, büyük sayı, cam
/// [KapakKutu]'lar) + işletme kartları (telefonda tek, geniş ekranda iki sütun).
/// Kartta o işletmenin bu telefonda SON GÖRÜLEN günlük özeti (önbellek; ağ
/// isteği yok) [MiniDeger] düzeninde yazar.
class IsletmeSecEkrani extends StatefulWidget {
  const IsletmeSecEkrani({super.key, this.geri = false});

  final bool geri;

  @override
  State<IsletmeSecEkrani> createState() => _IsletmeSecEkraniState();
}

class _IsletmeSecEkraniState extends State<IsletmeSecEkrani> {
  String? _aciliyor;

  Future<void> _ac(Hesap h) async {
    if (_aciliyor != null) return;
    if (widget.geri && h.id == Hesaplar.aktifId) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _aciliyor = h.id);
    HapticFeedback.selectionClick();
    await Hesaplar.gec(h.id);
    if (!mounted) return;
    kabugaGec(context);
  }

  Future<void> _ekle() async {
    if (_aciliyor != null) return;
    await Hesaplar.yeniBaslat();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const EslesmeEkrani()), (_) => false);
  }

  Future<void> _kaldir(Hesap h) async {
    if (_aciliyor != null) return;
    final evet = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${h.gorunenAd} kaldırılsın mı?'),
        content: const Text(
          'İşletme yalnız bu telefonun listesinden çıkar. Tekrar eklemek için yeni eşleme kodu gerekir. '
          'Sunucudaki eşlemeyi işletme sahibi panelde Cihazlar bölümünden kaldırabilir.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Marka.gul),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Kaldır'),
          ),
        ],
      ),
    );
    if (evet != true || !mounted) return;
    final aktifti = h.id == Hesaplar.aktifId;
    await Hesaplar.kaldir(h.id);
    if (!mounted) return;
    bildir('${h.gorunenAd} kaldırıldı', tur: BildirimTur.bilgi);
    if (Hesaplar.liste.isEmpty) {
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const EslesmeEkrani()), (_) => false);
      return;
    }
    if (aktifti && widget.geri) {
      // Açık işletme kaldırıldı: arkadaki kabuk eski işletmeye ait → seçime yeniden gir.
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const IsletmeSecEkrani()), (_) => false);
      return;
    }
    setState(() {});
  }

  /// Bir hesabın bu telefonda son görülen "Bugün" özeti (yalnız disk önbelleği).
  static Map<String, dynamic>? _sonOzet(Hesap h) {
    final ham = Api.hesapSonYanit(h.id, '/api/v1/boss/overview', sorgu: const {'period': 'day'});
    return ham is Map ? ham.m('data') : null;
  }

  static bool _bugunMu(DateTime? g) {
    final n = DateTime.now();
    return g != null && g.year == n.year && g.month == n.month && g.day == n.day;
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final ust = MediaQuery.paddingOf(context).top;
    final liste = [...Hesaplar.liste]..sort((a, b) => (b.son ?? DateTime(2000)).compareTo(a.son ?? DateTime(2000)));
    final baslik = widget.geri ? 'İşletme değiştir' : 'İşletme seçin';
    final ozetler = {for (final h in liste) h.id: _sonOzet(h)};
    // Kapak toplamı yalnız BUGÜNE ait önbellekten (eski günlerin cirosu karışmaz).
    final bugunkuler = [for (final o in ozetler.values) if (o != null && _bugunMu(Bicim.gunCoz(o.m('range').s('from')))) o.m('sales')];
    final toplamCiro = bugunkuler.fold<int>(0, (a, x) => a + x.i('revenue_minor'));
    final toplamAdisyon = bugunkuler.fold<int>(0, (a, x) => a + x.i('orders'));
    final ad = Uyg.ilkAd;
    final beyaz70 = Colors.white.withValues(alpha: .72);

    final kapak = Container(
      padding: EdgeInsets.fromLTRB(widget.geri ? 4 : 16, ust + 10, 12, 18),
      decoration: const BoxDecoration(gradient: Marka.geceGrad),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Stack(children: [
            const Positioned(right: -20, top: 40, child: IgnorePointer(child: CustomPaint(size: Size(180, 180), painter: IzgaraDekor()))),
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                if (widget.geri) ...[
                  IconButton(
                    tooltip: 'Geri',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 2),
                ] else ...[
                  const PaMark(boyut: 38),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('BAMBUMPOS PATRON', style: TextStyle(color: Marka.gok, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
                    Semantics(header: true, child: Text(baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: gosterim(20, renk: Colors.white))),
                  ]),
                ),
                if (widget.geri) const PaMark(boyut: 38),
              ]),
              Padding(
                padding: EdgeInsets.only(left: widget.geri ? 12 : 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const SizedBox(height: 18),
                  Text('BU TELEFONDA', style: TextStyle(color: Marka.gok.withValues(alpha: .95), fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                  const SizedBox(height: 4),
                  Semantics(
                    label: 'Bu telefona eklenmiş ${liste.length} işletme',
                    excludeSemantics: true,
                    child: Text('${liste.length} işletme', style: gosterim(38, renk: Colors.white)),
                  ),
                  Text('${ad.isEmpty ? selamla() : '${selamla()}, $ad'} · açmak istediğinize dokunun',
                      maxLines: 2, style: TextStyle(color: beyaz70, fontSize: 12.5)),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: KapakKutu(
                        ikon: Icons.storefront_rounded,
                        ad: 'İşletme',
                        deger: liste.length,
                        yaz: (n) => Bicim.sayi(n),
                        altYazi: 'bu telefonda',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: KapakKutu(
                        ikon: Icons.payments_rounded,
                        ad: 'Bugün ciro',
                        deger: toplamCiro,
                        yaz: (n) => bugunkuler.isEmpty ? '—' : Bicim.paraKisa(n),
                        altYazi: bugunkuler.isEmpty ? 'henüz görülmedi' : '${bugunkuler.length} işletmeden',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: KapakKutu(
                        ikon: Icons.receipt_long_rounded,
                        ad: 'Adisyon',
                        deger: toplamAdisyon,
                        yaz: (n) => bugunkuler.isEmpty ? '—' : Bicim.sayi(n),
                        altYazi: 'son görülen',
                      ),
                    ),
                  ]),
                ]),
              ),
            ]),
          ]),
        ),
      ),
    );

    final govde = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const BolumBasligi('İşletmeleriniz', ikon: Icons.storefront_rounded, alt: 'Açmak için dokunun · kaldırmak için basılı tutun'),
            LayoutBuilder(builder: (_, k) {
              final sutun = k.maxWidth >= 600 ? 2 : 1;
              const ara = 10.0;
              final w = (k.maxWidth - ara * (sutun - 1)) / sutun;
              return Wrap(spacing: ara, runSpacing: ara, children: [
                for (final (i, h) in liste.indexed)
                  SizedBox(
                    width: w,
                    child: Belirme(
                      sira: i,
                      child: _IsletmeKarti(
                        h: h,
                        ozet: ozetler[h.id],
                        acik: widget.geri && h.id == Hesaplar.aktifId,
                        sonAcilan: !widget.geri && i == 0 && liste.length > 1,
                        aciliyor: _aciliyor == h.id,
                        soluk: _aciliyor != null && _aciliyor != h.id,
                        ac: () => _ac(h),
                        kaldir: () => _kaldir(h),
                      ),
                    ),
                  ),
              ]);
            }),
            const SizedBox(height: 14),
            Belirme(
              sira: liste.length,
              child: SatirGrubu([
                Satir(
                  baslik: 'Yeni işletme ekle',
                  alt: 'Eşleme koduyla başka bir işletmeye bağlanın',
                  ikon: Icons.add_business_rounded,
                  onTap: _ekle,
                ),
              ]),
            ),
            const SizedBox(height: 14),
            Text(
              'Her işletmenin eşlemesi ayrıdır; birine geçmek ötekinin oturumunu kapatmaz. '
              'Zaten ekli bir işletme yeniden eklenemez.',
              style: TextStyle(color: r.soluk, fontSize: 12.5, height: 1.45),
            ),
          ]),
        ),
      ),
    );

    return PopScope(
      canPop: widget.geri,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        // Üstte lacivert kapak → açık simgeler (her iki temada), Özet gibi.
        value: durumStili(koyuUst: true, koyuTema: r.koyu),
        child: Scaffold(
          body: Stack(children: [
            ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
              children: [kapak, govde],
            ),
            Positioned(top: 0, left: 0, right: 0, height: ust, child: const ColoredBox(color: Marka.gece)),
          ]),
        ),
      ),
    );
  }
}

/// "az önce" · "8 dk önce" · "3 sa önce" · "dün" · "9 gün önce" · "14 Eki".
String _gecen(DateTime? t) {
  if (t == null) return 'henüz açılmadı';
  final f = DateTime.now().difference(t);
  if (f.inMinutes < 1) return 'az önce';
  if (f.inMinutes < 60) return '${f.inMinutes} dk önce';
  if (f.inHours < 24) return '${f.inHours} sa önce';
  if (f.inDays < 2) return 'dün';
  if (f.inDays < 30) return '${f.inDays} gün önce';
  return Bicim.gunAyKisa(t);
}

/// İşletme kartı: PaKart yüzeyi (8 px, kenarlık), Daha fazla'daki gibi gece
/// geçişli yuvarlak avatar, ayraçtan sonra Özet'in MiniDeger düzeninde son
/// görülen ciro. Dokun = aç, basılı tut / ⋮ = kaldır.
class _IsletmeKarti extends StatelessWidget {
  const _IsletmeKarti({
    required this.h,
    required this.ozet,
    required this.acik,
    required this.sonAcilan,
    required this.aciliyor,
    required this.soluk,
    required this.ac,
    required this.kaldir,
  });
  final Hesap h;
  final Map<String, dynamic>? ozet;
  final bool acik;
  final bool sonAcilan;
  final bool aciliyor;
  final bool soluk;
  final VoidCallback ac;
  final VoidCallback kaldir;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final satis = ozet?.m('sales');
    final gun = Bicim.gunCoz(ozet?.m('range').s('from'));
    final n = DateTime.now();
    final gunYazi = gun == null ? '' : (gun.year == n.year && gun.month == n.month && gun.day == n.day) ? 'bugün' : Bicim.gunAyKisa(gun);
    final zaman = _gecen(h.son);
    final rozet = acik
        ? _Rozet(yazi: 'Açık', renk: r.birincil)
        : sonAcilan
            ? _Rozet(yazi: 'Son açılan', renk: r.silik)
            : null;

    final icerik = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: Marka.geceGrad, border: Border.all(color: acik ? Marka.gok : Colors.transparent, width: 2)),
            child: Text(basHarf(h.gorunenAd), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(h.gorunenAd, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.metin, fontWeight: FontWeight.w700, fontSize: 15.5)),
                ),
                if (rozet != null) ...[const SizedBox(width: 8), rozet],
              ]),
              Text(
                [if (h.kisi.isNotEmpty) h.kisi, 'son açılış $zaman'].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: r.silik, fontSize: 12.5),
              ),
            ]),
          ),
          SizedBox(
            width: 44,
            height: 44,
            child: aciliyor
                ? const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)))
                : PopupMenuButton<String>(
                    tooltip: 'Seçenekler',
                    icon: Icon(Icons.more_vert_rounded, color: r.silik),
                    onSelected: (_) => kaldir(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'kaldir', child: Text('Bu telefondan kaldır')),
                    ],
                  ),
          ),
        ]),
      ),
      Divider(height: 1, thickness: 1, color: r.kenar, indent: 14, endIndent: 14),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: satis == null
            ? Row(children: [
                Icon(Icons.insights_rounded, size: 16, color: r.silik),
                const SizedBox(width: 8),
                Expanded(child: Text('Özet bu telefonda henüz görülmedi · açınca güncellenir', style: TextStyle(color: r.silik, fontSize: 12))),
              ])
            : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: MiniDeger(
                    ad: 'Son görülen ciro · $gunYazi',
                    deger: satis.i('revenue_minor'),
                    alt: '${Bicim.sayi(satis.i('orders'))} adisyon',
                  ),
                ),
                Padding(padding: const EdgeInsets.only(bottom: 20), child: DegisimRozeti(satis.m('delta_pct').d('revenue'))),
              ]),
      ),
    ]);

    final etiket = [
      h.gorunenAd,
      if (h.kisi.isNotEmpty) h.kisi,
      'son açılış $zaman',
      if (acik) 'şu an açık',
      if (satis != null) 'son görülen ciro ${Bicim.para(satis.i('revenue_minor'), tam: true)}',
    ].join(', ');

    return AnimatedOpacity(
      duration: Hareket.kapali(context) ? Duration.zero : Hareket.kisa,
      opacity: soluk ? .5 : 1,
      child: Semantics(
        button: true,
        selected: acik,
        label: etiket,
        hint: 'Açmak için dokunun; kaldırmak için basılı tutun',
        child: Material(
          color: r.kart,
          shape: RoundedRectangleBorder(borderRadius: Marka.yaricap, side: BorderSide(color: acik ? r.birincil : r.kenar, width: acik ? 1.4 : 1)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: ac, onLongPress: kaldir, child: icerik),
        ),
      ),
    );
  }
}

class _Rozet extends StatelessWidget {
  const _Rozet({required this.yazi, required this.renk});
  final String yazi;
  final Color renk;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: renk.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
        child: Text(yazi, style: TextStyle(color: renk, fontSize: 11.5, fontWeight: FontWeight.w700)),
      );
}
