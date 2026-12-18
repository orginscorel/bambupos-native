import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/durum.dart';
import '../core/onbellek.dart';
import '../core/tedarik.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';
import '../ortak/tedarik_ortak.dart';
import 'kabuk.dart';
import 'tedarik_fatura.dart';
import 'tedarik_fatura_ekle.dart';
import 'tedarik_stok.dart';

/// STOK & TEDARİK merkezi: bu ay alış, açık/gecikmiş borç, kritik stok, stok
/// değeri, 6 aylık alış çubukları, vade listesi, son faturalar, kısayollar.
/// GET /api/v1/tedarik/ozet. Yalnız `Tedarik.gor` iken açılır.
class TedarikEkrani extends StatefulWidget {
  const TedarikEkrani({super.key});
  @override
  State<TedarikEkrani> createState() => _TedarikEkraniState();
}

class _TedarikEkraniState extends State<TedarikEkrani> {
  Map<String, dynamic>? _ozet;
  ApiHata? _hata;
  bool _yukleniyor = true;

  @override
  void initState() {
    super.initState();
    _ozet = Onbellek.harita(Tedarik.ucOzet, enEski: const Duration(hours: 6));
    _yukle();
  }

  Future<void> _yukle() async {
    if (_ozet == null) setState(() => _yukleniyor = true);
    try {
      final sonuc = await Future.wait([Uyg.api.get(Tedarik.ucOzet), Tedarik.yukle()]);
      final o = harita(sonuc[0]);
      Onbellek.yaz(Tedarik.ucOzet, o);
      if (!mounted) return;
      setState(() {
        _ozet = o;
        _hata = null;
        _yukleniyor = false;
      });
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() {
        _hata = e;
        _yukleniyor = false;
      });
    }
  }

  Future<void> _ekle() async {
    final id = await faturaEkleBaslat(context);
    if (id != null) _yukle();
  }

  Future<void> _git(Widget s) async {
    await git(context, s);
    if (mounted) _yukle();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: Tedarik.durum,
      builder: (_, _, _) => PaSayfa(
        baslik: 'Stok & Tedarik',
        altBaslik: 'Alış faturası · borç · stok',
        yenile: _yukle,
        eylem: Tedarik.yaz ? _UstEkle(onTap: _ekle) : null,
        govde: _govde(),
      ),
    );
  }

  Widget _govde() {
    final o = _ozet;
    if (o == null && _yukleniyor) {
      return Kaydir(altBosluk: 40, children: const [
        Iskelet(yukseklik: 190, radius: 26),
        SizedBox(height: 12),
        Row(children: [Expanded(child: Iskelet(yukseklik: 92, radius: 22)), SizedBox(width: 12), Expanded(child: Iskelet(yukseklik: 92, radius: 22))]),
        SizedBox(height: 12),
        Iskelet(yukseklik: 210, radius: 24),
        SizedBox(height: 12),
        ListeIskeleti(adet: 3),
      ]);
    }
    if (o == null) {
      final h = _hata ?? ApiHata(null, 'Yüklenemedi');
      return Kaydir(altBosluk: 40, children: [
        if (h.kod == 404)
          const BosDurum(ikon: Icons.inventory_2_rounded, baslik: 'Stok & Tedarik kapalı', aciklama: 'İşletmede stok eklentisi açık değil. Yöneticin web panelinden açabilir.')
        else
          HataDurum(hata: h, onTekrar: _yukle),
      ]);
    }

    final kpi = harita(o['kpi']);
    final aylar = haritaListesi(o['aylar']);
    final son = haritaListesi(o['son']);
    final vade = haritaListesi(o['vade']);
    final kritik = haritaListesi(o['kritik']);
    final borclular = haritaListesi(o['borclular']);
    final depolar = haritaListesi(o['depolar']);
    final kritikSayi = kurus(kpi['kritik']);
    final dusukSayi = kurus(kpi['dusuk']);
    final gecikmis = kurus(kpi['gecikmis_minor']);
    final aylikToplam = aylar.fold<int>(0, (a, m) => a + kurus(m['tutar_minor']));

    final r = context.pa;
    return Kaydir(altBosluk: 40, children: [
      _OzetKarti(kpi: kpi, onAcik: () => _git(const FaturalarEkrani(durum: 'acik')), onGecikmis: () => _git(const FaturalarEkrani(durum: 'gecikti'))),
      const SizedBox(height: 12),
      TonKutuSatiri([
        TonKutu(etiket: 'Kritik stok', sayi: kritikSayi, renk: kritikSayi > 0 ? const Color(0xFFEA580C) : const Color(0xFF059669), onTap: () => _git(const StokEkrani(uyari: true))),
        TonKutu(etiket: 'Düşük stok', sayi: dusukSayi, renk: const Color(0xFFD97706), onTap: () => _git(const StokEkrani(uyari: true))),
        TonKutu(etiket: 'Stok değeri', metin: paraKisa(kurus(kpi['stok_deger_minor'])), renk: const Color(0xFF0284C7), onTap: () => _git(const StokEkrani())),
      ]),
      if (Tedarik.yaz) ...[
        const SizedBox(height: 14),
        GradDugme(yazi: 'Fatura ekle', ikon: Icons.document_scanner_rounded, sonIkon: Icons.auto_awesome_rounded, onTap: _ekle),
      ],
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: _Kisayol(ikon: Icons.receipt_long_rounded, yazi: 'Faturalar', grad: true, onTap: () => _git(const FaturalarEkrani()))),
        const SizedBox(width: 10),
        Expanded(child: _Kisayol(ikon: Icons.storefront_rounded, yazi: 'Tedarikçi', zemin: const Color(0xFFFEF3C7), renk: const Color(0xFFB45309), onTap: () => _git(const TedarikcilerEkrani()))),
        const SizedBox(width: 10),
        Expanded(child: _Kisayol(ikon: Icons.inventory_2_rounded, yazi: 'Stok', zemin: const Color(0xFFE0F2FE), renk: const Color(0xFF0284C7), onTap: () => _git(const StokEkrani()))),
        const SizedBox(width: 10),
        Expanded(child: _Kisayol(ikon: Icons.swap_horiz_rounded, yazi: 'Transfer', zemin: const Color(0xFFD1FAE5), renk: const Color(0xFF047857), onTap: () => _git(const TransferlerEkrani()))),
      ]),
      const SizedBox(height: 14),
      PaKart(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('SON 6 AY ALIŞ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: r.silik)),
                Sayac(deger: aylikToplam, yaz: (v) => paraYaz(v), stil: gosterim(23, renk: r.metin)),
              ]),
            ),
            PaMetinDugme(yazi: 'Faturalar', kucuk: true, sonIkon: Icons.chevron_right_rounded, onTap: () => _git(const FaturalarEkrani())),
          ]),
          const SizedBox(height: 12),
          AlisCubuklari(aylar: aylar),
        ]),
      ),
      const SizedBox(height: 14),
      ListeKarti(
        baslik: KartBasligi(
          ikon: Icons.event_busy_rounded,
          baslik: 'Vadesi yaklaşan / geçen',
          alt: vade.isEmpty ? 'Önümüzdeki 7 gün' : '${vade.length} ödenmemiş fatura${gecikmis > 0 ? ' · ${paraYaz(gecikmis)} gecikmiş' : ''}',
          zemin: const Color(0xFFFFE4E6),
          renk: Marka.gul,
          onTumu: () => _git(FaturalarEkrani(durum: gecikmis > 0 ? 'gecikti' : 'acik')),
        ),
        bos: const IcBos('Önümüzdeki 7 günde vadesi gelen fatura yok.'),
        satirlar: [for (final f in vade.take(6)) FaturaSatiri(f: f, vadeVurgu: true, onTap: () => _git(FaturaDetayEkrani(id: kurus(f['id']))))],
      ),
      const SizedBox(height: 14),
      ListeKarti(
        baslik: KartBasligi(
          ikon: Icons.inventory_rounded,
          baslik: 'Kritik stok',
          alt: kritik.isEmpty ? 'Tüm kalemler yeterli' : '$kritikSayi kritik · $dusukSayi düşük',
          zemin: const Color(0xFFFFEDD5),
          renk: const Color(0xFFEA580C),
          onTumu: () => _git(const StokEkrani(uyari: true)),
        ),
        bos: const IcBos('Kritik seviyede kalem yok.'),
        satirlar: [for (final s in kritik) StokSatiri(s: s)],
      ),
      const SizedBox(height: 14),
      ListeKarti(
        baslik: KartBasligi(
          ikon: Icons.receipt_long_rounded,
          baslik: 'Son faturalar',
          alt: '${kurus(kpi['bu_ay_adet'])} fatura bu ay',
          grad: true,
          onTumu: () => _git(const FaturalarEkrani()),
        ),
        bos: const IcBos('Henüz alış faturası yok.', ikon: Icons.receipt_long_rounded, renk: Marka.mor),
        satirlar: [for (final f in son) FaturaSatiri(f: f, onTap: () => _git(FaturaDetayEkrani(id: kurus(f['id']))))],
      ),
      if (borclular.isNotEmpty) ...[
        const SizedBox(height: 14),
        ListeKarti(
          baslik: KartBasligi(
            ikon: Icons.storefront_rounded,
            baslik: 'En çok borç',
            alt: '${kurus(kpi['tedarikci'])} tedarikçi',
            zemin: const Color(0xFFFEF3C7),
            renk: const Color(0xFFB45309),
            onTumu: () => _git(const TedarikcilerEkrani()),
          ),
          satirlar: [for (final t in borclular) TedarikciSatiri(t: t, onTap: () => _git(TedarikciDetayEkrani(id: kurus(t['id']), ad: t['ad']?.toString())))],
        ),
      ],
      if (depolar.length > 1) ...[
        const BolumBasligi('Depolar'),
        SatirGrubu([
          for (final d in depolar)
            Satir(
              ikon: Icons.warehouse_rounded,
              ikonZemin: const Color(0xFFE0F2FE),
              ikonRenk: const Color(0xFF0284C7),
              baslik: d['ad']?.toString() ?? 'Depo',
              alt: '${kurus(d['kalem'])} kalem',
              sag: Text(paraYaz(kurus(d['deger_minor'])), style: gosterim(14, agirlik: FontWeight.w700, renk: r.metin)),
              onTap: () => _git(StokEkrani(depo: kurus(d['id']))),
            ),
        ]),
      ],
    ]);
  }
}

/* ───────────────────────── Parçalar ───────────────────────── */

class _UstEkle extends StatelessWidget {
  const _UstEkle({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Fatura ekle',
        button: true,
        child: Basilir(
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: .14))),
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 26),
          ),
        ),
      );
}

class _OzetKarti extends StatelessWidget {
  const _OzetKarti({required this.kpi, required this.onAcik, required this.onGecikmis});
  final Map<String, dynamic> kpi;
  final VoidCallback onAcik;
  final VoidCallback onGecikmis;

  @override
  Widget build(BuildContext context) {
    const aylar = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
    final gecikmis = kurus(kpi['gecikmis_minor']);
    final irsaliye = kurus(kpi['irsaliye']);
    return HeroKart(
      etiket: '${aylar[DateTime.now().month - 1]} alışları',
      arkaIkon: Icons.receipt_long_rounded,
      sag: irsaliye > 0 ? Rozet('$irsaliye irsaliye', Marka.gok, dolu: true) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Sayac(deger: kurus(kpi['bu_ay_minor']), yaz: (v) => paraYaz(v), stil: gosterim(36, renk: Colors.white, satir: 1)),
        ),
        const SizedBox(height: 4),
        Text('${kurus(kpi['bu_ay_adet'])} fatura · ${kurus(kpi['tedarikci'])} tedarikçi', style: TextStyle(color: Colors.white.withValues(alpha: .65), fontSize: 13.5)),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: HeroAltKutu(etiket: 'Açık borç', deger: paraYaz(kurus(kpi['acik_minor'])), nokta: const Color(0xFF7DD3FC), onTap: onAcik)),
          const SizedBox(width: 10),
          Expanded(
            child: HeroAltKutu(
              etiket: 'Gecikmiş',
              deger: paraYaz(gecikmis),
              nokta: gecikmis > 0 ? const Color(0xFFFB7185) : const Color(0xFF6EE7B7),
              onTap: onGecikmis,
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Ana sayfa _HizliKutu ölçüsü: PaKart(16/6), PaIkon 46, 13/w700 etiket.
class _Kisayol extends StatelessWidget {
  const _Kisayol({required this.ikon, required this.yazi, required this.onTap, this.zemin, this.renk, this.grad = false});
  final IconData ikon;
  final String yazi;
  final VoidCallback onTap;
  final Color? zemin;
  final Color? renk;
  final bool grad;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return PaKart(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
      child: Column(children: [
        PaIkon(ikon, boyut: 46, grad: grad, zemin: r.koyu ? null : zemin, renk: r.koyu ? null : renk),
        const SizedBox(height: 8),
        FittedBox(fit: BoxFit.scaleDown, child: Text(yazi, maxLines: 1, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: r.metin))),
      ]),
    );
  }
}

/* ───────────────────────── Ana sayfa giriş kartı ───────────────────────── */

/// Ana sayfadaki "Stok & Tedarik" kartı (yalnız Tedarik.gor iken).
class TedarikGirisKarti extends StatelessWidget {
  const TedarikGirisKarti({super.key, this.ozet, required this.onTap});
  final Map<String, dynamic>? ozet;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final kpi = harita(ozet?['kpi']);
    final acik = kurus(kpi['acik_minor']);
    final gecikmis = kurus(kpi['gecikmis_minor']);
    final kritik = kurus(kpi['kritik']);
    Widget parca(Color renk, String yazi) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: renk, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text(yazi, style: TextStyle(color: r.soluk, fontSize: 12, fontWeight: FontWeight.w600)),
        ]);
    return PaKart(
      onTap: onTap,
      child: Row(children: [
        PaIkon(Icons.inventory_2_rounded, boyut: 46, zemin: r.koyu ? null : const Color(0xFFE0F2FE), renk: r.koyu ? null : const Color(0xFF0369A1)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Stok & Tedarik', style: gosterim(16.5, renk: r.metin)),
            const SizedBox(height: 3),
            if (ozet == null)
              Text('Alış faturası, borç ve stok', style: TextStyle(color: r.soluk, fontSize: 12))
            else
              Wrap(spacing: 10, runSpacing: 2, children: [
                parca(Marka.mavi, '${paraKisa(acik)} açık borç'),
                if (gecikmis > 0) parca(Marka.gul, '${paraKisa(gecikmis)} gecikmiş'),
                parca(kritik > 0 ? const Color(0xFFEA580C) : Marka.zumrut, kritik > 0 ? '$kritik kritik stok' : 'Stok yeterli'),
              ]),
          ]),
        ),
        const SizedBox(width: 4),
        Icon(Icons.chevron_right_rounded, color: r.silik),
      ]),
    );
  }
}
