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
import 'adisyon_detay.dart';
import 'analiz.dart';
import 'borclar.dart';
import 'gorevler.dart';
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

  void _ac(Map<String, dynamic> n) => bildirimAc(context, n);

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
                      onTap: () {
                        final n = liste[i];
                        if (!n.b('read')) BildirimMerkezi.okundu(n.i('id'));
                        _ac(n);
                      },
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _TurSimgesi(liste[i]),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(liste[i].s('title', 'Bildirim'), style: TextStyle(fontWeight: FontWeight.w700, color: r.metin)),
                            if (liste[i].s('body').isNotEmpty) Text(liste[i].s('body'), style: TextStyle(color: r.soluk, fontSize: 13)),
                            if (DateTime.tryParse(liste[i].s('created_at')) != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(goreliZaman(DateTime.parse(liste[i].s('created_at'))), style: TextStyle(color: r.silik, fontSize: 11.5)),
                              ),
                          ]),
                        ),
                        Icon(bildirimEkranVar(liste[i]) ? Icons.chevron_right_rounded : Icons.more_horiz_rounded, color: r.silik),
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

/* ───────────── Bildirimden ekrana (2026-12-27) ─────────────
 * Her bildirim bir yere açılır: ilgili kayıt (adisyon, fatura, stok, görev…),
 * yoksa ilgili rapor; hiçbiri yoksa bildirimin tam metni alttan açılır.
 * Liste ve uygulama içi kısa bildirim ("Aç") aynı yolu kullanır. */

/// Bildirimdeki adisyon kimliği: ref.order_id, yoksa url (/panel/siparisler/123).
int? _siparisId(Map<String, dynamic> n) {
  final ref = n.m('ref');
  if (ref.i('order_id') > 0) return ref.i('order_id');
  final m = RegExp(r'/siparisler/(\d+)').firstMatch(n.s('url'));
  return m == null ? null : int.tryParse(m.group(1)!);
}

String? _tedarikUrl(Map<String, dynamic> n) {
  final ref = n.m('ref');
  if (ref.i('purchase_order_id') > 0) return '/tedarik/fatura/${ref.i('purchase_order_id')}';
  final u = n.m('data').s('url').ifBos(n.s('url'));
  return u.contains('/tedarik/') ? u : null;
}

Widget? _rapor(String anahtar, DonemTur d) {
  final t = raporlar.where((e) => e.anahtar == anahtar).firstOrNull;
  return t == null ? null : RaporEkrani(tanim: t, donem: Donem.hazir(d));
}

/// Türüne göre açılacak ekran (kayda özel olanlar önce).
Widget? _ekran(Map<String, dynamic> n) {
  final tur = n.s('type');
  final siparis = _siparisId(n);
  const siparisTurleri = {
    'order_placed', 'item_moved', 'item_ready', 'order_served', 'awaiting_payment',
    'order_needs_approval', 'delivery_delivered', 'delivery_assigned', 'delivery_sla_breach', 'debt_transferred',
  };
  if (siparis != null && siparisTurleri.contains(tur)) {
    return AdisyonDetayEkrani(id: siparis, vurgu: n.s('title'));
  }
  return switch (tur) {
    'leave_requested' || 'swap_requested' => const MesaiEkrani(sekme: 1),
    'staff_break' || 'shift_reminder' || 'leave_decided' => const MesaiEkrani(),
    'debt_transferred' => const BorclarEkrani(),
    'low_stock' => const StokEkrani(uyari: true),
    'task_assigned' => const GorevlerEkrani(),
    'service_call' => _rapor('ops-service-requests', DonemTur.bugun),
    'delivery_sla_breach' => _rapor('ops-delivery-sla', DonemTur.bugun),
    'isletme_icgorusu' => const AnalizEkrani(),
    // Patron bildirimleri (2026-12-20): ilgili rapora.
    'iptal_yuksek' => _rapor(isletmeTezgah.value ? 'ops-tezgah-iptal' : 'sales-cancellations', DonemTur.bugun),
    'acik_adisyon' => _rapor('finance-open-accounts', DonemTur.bugun),
    'gunluk_ozet' => _rapor('sales-daily', DonemTur.hafta),
    'order_placed' || 'item_moved' || 'awaiting_payment' || 'order_needs_approval' => _rapor('sales-open-items', DonemTur.bugun),
    _ => null,
  };
}

/// Dokununca bir ekrana mı gider (yoksa ayrıntı penceresi)?
bool bildirimEkranVar(Map<String, dynamic> n) => DogumGunu.bildirimMi(n) || _tedarikUrl(n) != null || _ekran(n) != null;

/// Bildirimi aç: doğum günü → kutlama; tedarik → fatura; tür → ekran; yoksa ayrıntı.
void bildirimAc(BuildContext context, Map<String, dynamic> n) {
  if (DogumGunu.bildirimMi(n)) {
    DogumGunu.bildirimdenAc(n);
    return;
  }
  if (tedarikBaglantisiAc(context, _tedarikUrl(n))) return;
  final e = _ekran(n);
  if (e != null) {
    git(context, e);
    return;
  }
  _ayrinti(context, n);
}

void _ayrinti(BuildContext context, Map<String, dynamic> n) {
  final r = context.pa;
  final metin = n.s('metin').ifBos(n.s('body'));
  final zaman = DateTime.tryParse(n.s('created_at'));
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: r.kart,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _TurSimgesi(n),
            const SizedBox(width: 10),
            Expanded(child: Text(n.s('title', 'Bildirim'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: r.metin))),
          ]),
          if (zaman != null) ...[
            const SizedBox(height: 6),
            Text(Bicim.tarihSaat(zaman), style: TextStyle(color: r.silik, fontSize: 12)),
          ],
          if (metin.isNotEmpty) ...[
            const SizedBox(height: 12),
            Flexible(child: SingleChildScrollView(child: SelectableText(metin, style: TextStyle(color: r.metin, fontSize: 14, height: 1.45)))),
          ],
        ]),
      ),
    ),
  );
}

/// "5 dk önce", "Dün 14:20", "12 Ara 09:30".
String goreliZaman(DateTime d) {
  final y = d.toLocal();
  final fark = DateTime.now().difference(y);
  if (fark.inSeconds < 60) return 'Az önce';
  if (fark.inMinutes < 60) return '${fark.inMinutes} dk önce';
  final bugun = DateTime.now();
  final ayniGun = y.year == bugun.year && y.month == bugun.month && y.day == bugun.day;
  if (ayniGun) return '${fark.inHours} sa önce · ${Bicim.saat(y)}';
  final dun = bugun.subtract(const Duration(days: 1));
  if (y.year == dun.year && y.month == dun.month && y.day == dun.day) return 'Dün ${Bicim.saat(y)}';
  return Bicim.tarihSaat(y);
}

/// Türe özgü simge (stok, sipariş, fatura, personel…).
class _TurSimgesi extends StatelessWidget {
  const _TurSimgesi(this.n);
  final Map<String, dynamic> n;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final (ikon, renk) = switch (n.s('type')) {
      'low_stock' => (Icons.inventory_2_rounded, r.uyari),
      'purchase_invoice' => (Icons.receipt_long_rounded, r.birincil),
      'supplier_due' => (Icons.event_busy_rounded, r.eksi),
      'supplier_payment' => (Icons.payments_rounded, r.arti),
      'stock_received' => (Icons.move_to_inbox_rounded, r.birincil),
      'order_placed' || 'order_needs_approval' => (Icons.room_service_rounded, r.birincil),
      'item_moved' => (Icons.swap_horiz_rounded, r.birincil),
      'item_ready' || 'order_served' => (Icons.done_all_rounded, r.arti),
      'awaiting_payment' => (Icons.point_of_sale_rounded, r.birincil),
      'debt_transferred' || 'acik_adisyon' => (Icons.account_balance_wallet_rounded, r.uyari),
      'iptal_yuksek' => (Icons.trending_down_rounded, r.eksi),
      'gunluk_ozet' || 'isletme_icgorusu' => (Icons.insights_rounded, r.birincil),
      'leave_requested' || 'swap_requested' || 'staff_break' || 'shift_reminder' || 'leave_decided' => (Icons.badge_rounded, r.birincil),
      'task_assigned' => (Icons.task_alt_rounded, r.birincil),
      'service_call' => (Icons.notifications_active_rounded, r.uyari),
      'delivery_assigned' || 'delivery_delivered' || 'delivery_sla_breach' => (Icons.delivery_dining_rounded, r.birincil),
      'dogum_gunu' => (Icons.cake_rounded, r.birincil),
      _ => (Icons.notifications_rounded, r.birincil),
    };
    final okundu = n.b('read');
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: renk.withValues(alpha: okundu ? .08 : .16), borderRadius: BorderRadius.circular(10)),
      child: Icon(ikon, size: 20, color: okundu ? renk.withValues(alpha: .6) : renk),
    );
  }
}

extension on String {
  String ifBos(String yedek) => isEmpty ? yedek : this;
}
