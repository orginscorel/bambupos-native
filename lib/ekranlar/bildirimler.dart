import 'package:flutter/material.dart';

import '../app/hareket.dart';
import '../core/bicim.dart';
import '../core/bildirim.dart';
import '../core/dogum_gunu.dart';
import '../core/raporlar.dart';
import '../core/tema.dart';
import '../ortak/donem.dart';
import '../ortak/ortak.dart';
import 'bildirim_tercih.dart';
import 'borclar.dart';
import 'kabuk.dart' show git;
import 'mesai.dart';
import 'rapor.dart';
import 'tedarik/stok.dart';
import 'tedarik/tedarik_ortak.dart' show tedarikBaglantisiAc;

/// BİLDİRİMLER: GET /api/v1/notifications; okundu: POST …/{id}/read, read-all.
class BildirimlerEkrani extends StatefulWidget {
  const BildirimlerEkrani({super.key});
  @override
  State<BildirimlerEkrani> createState() => _BildirimlerEkraniState();
}

class _BildirimlerEkraniState extends State<BildirimlerEkrani> {
  bool _yukleniyor = true;

  /// Bildirimin açtığı ekran (data.url, ör. /tedarik/fatura/12). Tanınmayan → null.
  static String? _baglanti(Map<String, dynamic> n) {
    final u = n.m('data').s('url').ifBos(n.s('url'));
    return u.contains('/tedarik/') ? u : null;
  }

  /// 6.4 (2026-12-19): türüne göre açılacak ekran — izin talebi → Mesai › Talepler,
  /// borca taşındı → Borca yazılanlar, düşük stok → Stok (uyarılar), mola → Mesai.
  static Widget? _ekran(Map<String, dynamic> n) => switch (n.s('type')) {
        'leave_requested' || 'swap_requested' => const MesaiEkrani(sekme: 1),
        'staff_break' => const MesaiEkrani(),
        'debt_transferred' => const BorclarEkrani(),
        'low_stock' => const StokEkrani(uyari: true),
        // Patron bildirimleri (2026-12-20): ilgili rapora.
        'iptal_yuksek' => _rapor(isletmeTezgah.value ? 'ops-tezgah-iptal' : 'sales-cancellations', DonemTur.bugun),
        'acik_adisyon' => _rapor('finance-open-accounts', DonemTur.bugun),
        'gunluk_ozet' => _rapor('sales-daily', DonemTur.hafta),
        _ => null,
      };

  static Widget? _rapor(String anahtar, DonemTur d) {
    final t = raporlar.where((e) => e.anahtar == anahtar).firstOrNull;
    return t == null ? null : RaporEkrani(tanim: t, donem: Donem.hazir(d));
  }

  static bool _acilir(Map<String, dynamic> n) => DogumGunu.bildirimMi(n) || _baglanti(n) != null || _ekran(n) != null;

  void _ac(Map<String, dynamic> n) {
    // Doğum günü (tur=dogum_gunu): kutlama penceresi.
    if (DogumGunu.bildirimMi(n)) {
      DogumGunu.bildirimdenAc(n);
      return;
    }
    if (tedarikBaglantisiAc(context, _baglanti(n))) return;
    final e = _ekran(n);
    if (e != null) git(context, e);
  }

  @override
  void initState() {
    super.initState();
    _yenile();
  }

  Future<void> _yenile() async {
    await BildirimMerkezi.yokla(ilk: true);
    if (mounted) setState(() => _yukleniyor = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return ValueListenableBuilder<List<Map<String, dynamic>>>(
      valueListenable: BildirimMerkezi.liste,
      builder: (_, liste, _) => ValueListenableBuilder<int>(
        valueListenable: BildirimMerkezi.okunmamis,
        builder: (_, okunmamis, _) => PaSayfa(
          baslik: 'Bildirimler',
          alt: okunmamis > 0 ? '$okunmamis okunmamış' : 'Hepsi okundu',
          geri: true,
          yenile: _yenile,
          sag: Row(mainAxisSize: MainAxisSize.min, children: [
            if (okunmamis > 0) TextButton(onPressed: BildirimMerkezi.hepsiOkundu, child: const Text('Tümünü okundu say')),
            IconButton(
              tooltip: 'Bildirim tercihleri',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () => git(context, const BildirimTercihEkrani()),
            ),
          ]),
          children: [
            if (_yukleniyor && liste.isEmpty)
              const Column(children: [Iskelet(yukseklik: 64), SizedBox(height: 8), Iskelet(yukseklik: 64), SizedBox(height: 8), Iskelet(yukseklik: 64)])
            else if (liste.isEmpty)
              const PaKart(child: BosDurum(baslik: 'Bildirim yok', ikon: Icons.notifications_none_rounded))
            else
              for (var i = 0; i < liste.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Belirme(
                    sira: i,
                    child: PaKart(
                      padding: const EdgeInsets.all(12),
                      renk: liste[i].b('read') ? null : r.birincilYumusak,
                      etiket: '${liste[i].b('read') ? '' : 'Okunmamış. '}${liste[i].s('title')}. ${liste[i].s('body')}',
                      onTap: liste[i].b('read') && !_acilir(liste[i])
                          ? null
                          : () {
                              final n = liste[i];
                              if (!n.b('read')) BildirimMerkezi.okundu(n.i('id'));
                              _ac(n);
                            },
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(liste[i].b('read') ? Icons.notifications_none_rounded : Icons.notifications_active_rounded, color: r.birincil, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(liste[i].s('title', 'Bildirim'), style: TextStyle(fontWeight: FontWeight.w700, color: r.metin)),
                            if (liste[i].s('body').isNotEmpty) Text(liste[i].s('body'), style: TextStyle(color: r.soluk, fontSize: 13)),
                            if (DateTime.tryParse(liste[i].s('created_at')) != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(Bicim.tarihSaat(DateTime.parse(liste[i].s('created_at'))), style: TextStyle(color: r.silik, fontSize: 11.5)),
                              ),
                          ]),
                        ),
                        if (_acilir(liste[i])) Icon(Icons.chevron_right_rounded, color: r.silik),
                      ]),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

extension on String {
  String ifBos(String yedek) => isEmpty ? yedek : this;
}
