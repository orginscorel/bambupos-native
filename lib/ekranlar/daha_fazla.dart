import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../app/hareket.dart';
import '../core/bildirim.dart';
import '../core/raporlar.dart' show isletmeVeresiye;
import '../core/durum.dart';
import '../core/guncelleme.dart';
import '../core/tema.dart';
import '../core/uygulama_simgesi.dart';
import '../ortak/ortak.dart';
import 'ara.dart';
import 'bildirim_tercih.dart';
import 'bildirimler.dart';
import '../core/canli.dart';
import '../ortak/ust_serit.dart';
import 'borclar.dart';
import 'ekip.dart';
import 'gorevler.dart';
import 'mesai.dart';
import 'vardiya.dart';
import 'tedarik/tedarik_ortak.dart' show TedarikDurum;
import 'tedarik/tedarik_merkez.dart' show TedarikGirisKarti;
import 'kabuk.dart';
import 'isletme_sec.dart';
import '../core/hesaplar.dart';
import '../core/demo_veri.dart' show demoKipi;

/// DAHA FAZLA: borca yazılanlar, bildirimler, hesap, görünüm, sürüm.
/// ÇIKIŞ YOK: patron telefonu cihazdır; eşlemeyi yalnız işletme sahibi
/// panelden (Cihazlar) kaldırır — o anda uygulama eşleme ekranına döner.
class DahaFazlaEkrani extends StatefulWidget {
  const DahaFazlaEkrani({super.key});
  @override
  State<DahaFazlaEkrani> createState() => _DahaFazlaEkraniState();
}

class _DahaFazlaEkraniState extends State<DahaFazlaEkrani> {
  String _surum = '';

  @override
  void initState() {
    super.initState();
    TedarikDurum.yukle();
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _surum = '${p.version} (${p.buildNumber})');
    }).catchError((_) {});
  }

  Future<void> _temaSec() async {
    final secim = await pencereAc<ThemeMode>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Görünüm'),
        children: [
          RadioGroup<ThemeMode>(
            groupValue: temaKipi.value,
            onChanged: (v) => Navigator.of(ctx).pop(v),
            child: Column(children: [
              for (final (m, ad) in const [(ThemeMode.system, 'Telefonla aynı'), (ThemeMode.light, 'Açık'), (ThemeMode.dark, 'Koyu')])
                RadioListTile<ThemeMode>(value: m, title: Text(ad)),
            ]),
          ),
        ],
      ),
    );
    if (secim != null) await Uyg.temaDegistir(secim);
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final ad = Uyg.ad;
    return PaSayfa(
      baslik: 'Daha fazla',
      sag: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(tooltip: 'Ara', onPressed: () => aramaAc(context), icon: const Icon(Icons.search_rounded)),
        const ZilDugmesi(),
      ]),
      altBosluk: 90,
      children: [
        Belirme(
          sira: 0,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(gradient: Marka.geceGrad, borderRadius: Marka.yaricap),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, border: Border.all(color: Marka.gok, width: 2.5)),
                child: Text(basHarf(ad.isEmpty ? 'Patron' : ad), style: const TextStyle(color: Marka.mor, fontWeight: FontWeight.w800, fontSize: 18)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ad.isEmpty ? 'Patron hesabı' : ad, style: gosterim(19, renk: Colors.white)),
                  ValueListenableBuilder(
                    valueListenable: Canli.meta,
                    builder: (_, _, _) => Text(
                        [Hesaplar.aktif?.isletme ?? '', Canli.subeAdi].where((e) => e.trim().isNotEmpty).toSet().join(' · ').ifEmpty('Bu telefon patron uygulaması olarak eşli'),
                        style: TextStyle(color: Colors.white.withValues(alpha: .75), fontSize: 12.5)),
                  ),
                ]),
              ),
              const PaMark(boyut: 36),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        // ÇOKLU İŞLETME (2026-12-14): kayıtlı işletmeler arasında geçiş / yeni ekleme.
        if (!demoKipi) Belirme(
          sira: 0,
          child: SatirGrubu([
            Satir(
              baslik: Hesaplar.liste.length > 1 ? 'İşletme değiştir' : 'İşletme ekle',
              alt: Hesaplar.liste.length > 1
                  ? '${Hesaplar.liste.length} işletme ekli · şu an ${Hesaplar.aktif?.gorunenAd ?? ''}'
                  : 'Başka bir işletmeyi bu telefona eşleyin',
              ikon: Icons.swap_horiz_rounded,
              onTap: () => git(context, const IsletmeSecEkrani(geri: true)),
            ),
          ]),
        ),
        if (!demoKipi) const SizedBox(height: 16),
        // STOK & TEDARİK: eklenti kapalı / görme yetkisi yoksa çizilmez.
        const Belirme(sira: 0, child: TedarikGirisKarti()),
        Belirme(
          sira: 0,
          child: SatirGrubu([
            Satir(
              baslik: 'Ekip',
              alt: 'Kadro, izin ve takas talepleri',
              ikon: Icons.groups_rounded,
              sag: ValueListenableBuilder<int>(
                valueListenable: Canli.ekipRozet,
                builder: (_, n, _) => Row(mainAxisSize: MainAxisSize.min, children: [
                  if (n > 0) Rozet(n),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, color: context.pa.silik),
                ]),
              ),
              onTap: () => git(context, const EkipEkrani()),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Belirme(
          sira: 1,
          child: SatirGrubu([
            Satir(
              baslik: 'Vardiya planı',
              alt: 'Haftalık takvim, şablonla ekle',
              ikon: Icons.calendar_view_week_rounded,
              onTap: () => git(context, const VardiyaEkrani()),
            ),
            Satir(
              baslik: 'Mesai ve devam',
              alt: 'Giriş/çıkış, geç kalan, talepler',
              ikon: Icons.fact_check_rounded,
              ikonRenk: r.arti,
              onTap: () => git(context, const MesaiEkrani()),
            ),
            Satir(
              baslik: 'Görevler',
              alt: 'Ekibe iş ata, takip et',
              ikon: Icons.checklist_rounded,
              ikonRenk: Marka.mavi,
              onTap: () => git(context, const GorevlerEkrani()),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Belirme(
          sira: 2,
          child: SatirGrubu([
            if (isletmeVeresiye) Satir(
              baslik: 'Borca yazılanlar',
              alt: 'Kim, ne zaman, ne kadar',
              ikon: Icons.receipt_long_rounded,
              ikonRenk: r.uyari,
              onTap: () => git(context, const BorclarEkrani()),
            ),
            ValueListenableBuilder<int>(
              valueListenable: BildirimMerkezi.okunmamis,
              builder: (_, n, _) => Satir(
                baslik: 'Bildirimler',
                alt: n > 0 ? '$n okunmamış' : 'Hepsi okundu',
                ikon: Icons.notifications_rounded,
                onTap: () => git(context, const BildirimlerEkrani()),
                sag: n > 0
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: Marka.gul, borderRadius: BorderRadius.circular(6)),
                        child: Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                      )
                    : null,
              ),
            ),
            Satir(
              baslik: 'Bildirim tercihleri',
              alt: 'Hangi olaylardan haber alacağınız',
              ikon: Icons.tune_rounded,
              onTap: () => git(context, const BildirimTercihEkrani()),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Belirme(
          sira: 3,
          child: SatirGrubu([
            ValueListenableBuilder<ThemeMode>(
              valueListenable: temaKipi,
              builder: (_, m, _) => Satir(
                baslik: 'Görünüm',
                alt: switch (m) { ThemeMode.light => 'Açık', ThemeMode.dark => 'Koyu', _ => 'Telefonla aynı' },
                ikon: Icons.contrast_rounded,
                onTap: _temaSec,
              ),
            ),
            // ÖZEL GÜN SİMGESİ (2026-12-25): yılbaşı/bayram simgesi ve giriş logosu.
            if (!kIsWeb)
              ValueListenableBuilder<bool>(
                valueListenable: UygulamaSimgesi.acik,
                builder: (_, acik, _) => Satir(
                  baslik: 'Özel gün simgeleri',
                  alt: acik ? 'Bayram ve özel günlerde uygulama simgesi değişir' : 'Her zaman standart simge',
                  ikon: Icons.celebration_rounded,
                  sag: Switch.adaptive(value: acik, onChanged: UygulamaSimgesi.ayarDegistir),
                  onTap: () => UygulamaSimgesi.ayarDegistir(!acik),
                ),
              ),
            if (!kIsWeb)
              Satir(
                baslik: 'Uygulama güncellemesi',
                alt: Guncelleme.magazaKurulumu ? 'Sürüm $_surum · App Store' : Guncelleme.playMagaza ? 'Sürüm $_surum · Google Play' : 'Sürüm $_surum',
                ikon: Icons.system_update_rounded,
                onTap: guncellemeDenetle,
                sag: const GuncellemeSatiriDurum(),
              ),
          ]),
        ),
        const SizedBox(height: 16),
        Belirme(
          sira: 4,
          child: PaKart(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline_rounded, color: r.silik, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Bu telefonda çıkış yapılmaz. Eşlemeyi yalnız işletme sahibi panelde İşletme Yönetimi › Cihazlar bölümünden kaldırabilir; '
                  'kaldırıldığında yalnız o işletme listeden çıkar, eklenmiş öteki işletmeler etkilenmez.',
                  style: TextStyle(color: r.soluk, fontSize: 12.5, height: 1.45),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        Center(child: Text('BamBumPOS Patron${_surum.isEmpty ? '' : ' · $_surum'}', style: TextStyle(color: r.silik, fontSize: 12))),
        const SizedBox(height: 70),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String yedek) => isEmpty ? yedek : this;
}
