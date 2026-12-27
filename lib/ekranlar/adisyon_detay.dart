import 'package:flutter/material.dart';

import '../app/hareket.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/durum.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';

/// ADİSYON DETAYI (2026-12-27) — bildirimden açılır ("Yeni sipariş", "Ürün
/// taşındı", "Borca taşındı", "Ödeme bekliyor"…). Açık ya da kapalı adisyon.
/// GET /api/v1/boss/adisyon/{id} — salt-okur. Açık adisyonda yenile ile
/// güncel hâli görülür.
class AdisyonDetayEkrani extends StatefulWidget {
  const AdisyonDetayEkrani({super.key, required this.id, this.vurgu});
  final int id;

  /// Bildirimin kendisi (başlık) — üstte bağlam olarak gösterilir.
  final String? vurgu;

  @override
  State<AdisyonDetayEkrani> createState() => _AdisyonDetayEkraniState();
}

class _AdisyonDetayEkraniState extends State<AdisyonDetayEkrani> {
  late final _yol = '/api/v1/boss/adisyon/${widget.id}';
  Map<String, dynamic>? _v;
  Object? _hata;

  @override
  void initState() {
    super.initState();
    final o = Api.sonYanit(_yol);
    if (o is Map) _v = Map<String, dynamic>.from(o);
    _yukle();
  }

  Future<void> _yukle() async {
    setState(() => _hata = null);
    try {
      final r = await Uyg.api.get(_yol);
      if (!mounted) return;
      setState(() => _v = r is Map ? Map<String, dynamic>.from(r) : {});
    } catch (e) {
      if (!mounted) return;
      setState(() => _hata = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _v?.m('adisyon');
    return PaSayfa(
      baslik: a == null ? 'Adisyon' : a.s('masa', 'Adisyon'),
      alt: a == null ? '#${widget.id}' : 'Adisyon #${a.s('no')} · ${a.s('durum_ad')}',
      geri: true,
      yenile: _yukle,
      children: [
        if (_v == null && _hata != null)
          PaKart(
            child: _hata is ApiHata && (_hata as ApiHata).kod == 404
                ? const BosDurum(baslik: 'Adisyon bulunamadı', mesaj: 'Silinmiş, birleştirilmiş ya da bu işletmeye ait değil.', ikon: Icons.search_off_rounded)
                : _hata is ApiHata && (_hata as ApiHata).kod == 403
                    ? const BosDurum(baslik: 'Yetkiniz yok', mesaj: 'Adisyon ayrıntısını görmek için sahip ya da müdür yetkisi gerekir.', ikon: Icons.lock_rounded)
                    : HataDurum(hata: _hata!, yenile: _yukle),
          )
        else if (_v == null)
          const Column(children: [Iskelet(yukseklik: 150), SizedBox(height: 12), Iskelet(yukseklik: 200), SizedBox(height: 12), Iskelet(yukseklik: 120)])
        else
          ..._govde(context, _v!),
      ],
    );
  }

  List<Widget> _govde(BuildContext context, Map<String, dynamic> v) {
    final r = context.pa;
    final a = v.m('adisyon');
    final t = v.m('toplamlar');
    final kalemler = v.l('kalemler');
    final odemeler = v.l('odemeler');
    final olaylar = v.l('olaylar');
    final acik = a.b('acik');
    var sira = 0;
    Widget b(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 14), child: Belirme(sira: sira++, child: w));

    final durumRenk = switch (a.s('durum')) {
      'cancelled' => r.eksi,
      'debt_transferred' => r.uyari,
      'paid' => r.arti,
      _ => r.birincil,
    };
    final kalan = t.i('toplam_minor') - t.i('tahsil_minor') - t.i('borc_minor');

    String? saat(String iso) {
      final d = DateTime.tryParse(iso);
      return d == null ? null : Bicim.tarihSaat(d);
    }

    return [
      if (widget.vurgu != null && widget.vurgu!.isNotEmpty)
        b(Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: r.birincilYumusak, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Icon(Icons.notifications_active_rounded, size: 18, color: r.birincil),
            const SizedBox(width: 8),
            Expanded(child: Text(widget.vurgu!, style: TextStyle(color: r.metin, fontSize: 13, fontWeight: FontWeight.w600))),
          ]),
        )),
      // Kapak: tutar + durum.
      b(PaKart(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(
              switch (a.s('tur')) { 'masa' => Icons.table_restaurant_rounded, 'sahis' => Icons.person_rounded, _ => Icons.shopping_bag_rounded },
              color: r.birincil,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(a.s('masa'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: r.metin))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: durumRenk.withValues(alpha: .12), borderRadius: BorderRadius.circular(99)),
              child: Text(a.s('durum_ad'), style: TextStyle(color: durumRenk, fontWeight: FontWeight.w700, fontSize: 12)),
            ),
          ]),
          const SizedBox(height: 12),
          Text(Bicim.para(t.i('toplam_minor')), style: gosterim(28, renk: r.metin)),
          const SizedBox(height: 4),
          Text(
            [
              if (t.i('tahsil_minor') > 0) 'Tahsil ${Bicim.para(t.i('tahsil_minor'))}',
              if (t.i('borc_minor') > 0) 'Borca ${Bicim.para(t.i('borc_minor'))}',
              if (acik && kalan > 0) 'Kalan ${Bicim.para(kalan)}',
              '${a.i('urun_adedi')} ürün',
              if (a.i('misafir') > 0) '${a.i('misafir')} kişi',
            ].join(' · '),
            style: TextStyle(color: r.soluk, fontSize: 13),
          ),
          if (a.s('iptal_sebep').isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('İptal sebebi: ${a.s('iptal_sebep')}', style: TextStyle(color: r.eksi, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 10),
          Divider(height: 1, color: r.kenar),
          const SizedBox(height: 8),
          Wrap(spacing: 16, runSpacing: 4, children: [
            if (saat(a.s('acilis')) != null) _Bilgi(Icons.schedule_rounded, 'Açılış ${saat(a.s('acilis'))}'),
            if (saat(a.s('kapanma')) != null) _Bilgi(Icons.task_alt_rounded, 'Kapanış ${saat(a.s('kapanma'))}'),
            if (a.s('acan').isNotEmpty) _Bilgi(Icons.person_outline_rounded, 'Açan ${a.s('acan')}'),
            if (a.s('kapatan').isNotEmpty) _Bilgi(Icons.point_of_sale_rounded, 'Kapatan ${a.s('kapatan')}'),
          ]),
        ]),
      )),
      if (kalemler.isNotEmpty)
        b(PaKart(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BolumBasligi('Ürünler', ikon: Icons.receipt_long_rounded, alt: '${kalemler.length} satır'),
            for (final (i, k) in kalemler.indexed) ...[
              if (i > 0) Divider(height: 14, color: r.kenar),
              _KalemSatiri(k),
            ],
            if (t.i('indirim_minor') > 0 || t.i('iskonto_minor') > 0 || t.i('ikram_minor') > 0 || t.i('iptal_iade_minor') > 0 || t.i('servis_minor') > 0) ...[
              Divider(height: 20, color: r.kenar),
              _ToplamSatiri('Ara toplam', t.i('ara_toplam_minor')),
              if (t.i('ikram_minor') > 0) _ToplamSatiri('İkram', -t.i('ikram_minor')),
              if (t.i('indirim_minor') > 0)
                _ToplamSatiri('İndirim${t.s('indirim_sebep').isNotEmpty ? ' (${t.s('indirim_sebep')})' : ''}', -t.i('indirim_minor')),
              if (t.i('iskonto_minor') > 0) _ToplamSatiri('İskonto', -t.i('iskonto_minor')),
              if (t.i('iptal_iade_minor') > 0) _ToplamSatiri('İptal / iade', -t.i('iptal_iade_minor')),
              if (t.i('servis_minor') > 0) _ToplamSatiri('Servis', t.i('servis_minor')),
              _ToplamSatiri('Toplam', t.i('toplam_minor'), kalin: true),
            ],
          ]),
        )),
      b(PaKart(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          BolumBasligi('Ödemeler', ikon: Icons.payments_rounded, alt: odemeler.isEmpty ? (acik ? 'Henüz ödeme alınmadı' : 'Ödeme yok') : '${odemeler.length} ödeme'),
          for (final o in odemeler)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Icon(
                  o.b('iade') ? Icons.undo_rounded : (o.b('iyi') ? Icons.check_circle_rounded : Icons.error_outline_rounded),
                  size: 18,
                  color: o.b('iade') ? r.uyari : (o.b('iyi') ? r.arti : r.eksi),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    [o.s('etiket', 'Ödeme'), if (saat(o.s('zaman')) != null) saat(o.s('zaman'))!, if (!o.b('iyi') && o.s('durum_ad').isNotEmpty) o.s('durum_ad')].join(' · '),
                    style: TextStyle(color: r.metin, fontSize: 13.5),
                  ),
                ),
                Text(Bicim.para(o.i('tutar_minor')), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: o.b('iade') ? r.uyari : r.metin)),
              ]),
            ),
        ]),
      )),
      if (olaylar.isNotEmpty)
        b(PaKart(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BolumBasligi('Hareketler', ikon: Icons.history_rounded, alt: 'Son ${olaylar.length} hareket'),
            for (final o in olaylar)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: 46,
                    child: Text(
                      DateTime.tryParse(o.s('zaman')) == null ? '' : Bicim.saat(DateTime.parse(o.s('zaman'))),
                      style: TextStyle(color: r.silik, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: o.s('ad'), style: TextStyle(color: r.metin, fontWeight: FontWeight.w600)),
                      if (o.s('ek').isNotEmpty) TextSpan(text: ' · ${o.s('ek')}', style: TextStyle(color: r.soluk)),
                    ]), style: const TextStyle(fontSize: 13)),
                  ),
                ]),
              ),
          ]),
        )),
      if (a.s('not').isNotEmpty)
        b(PaKart(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.sticky_note_2_rounded, color: r.silik, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(a.s('not'), style: TextStyle(color: r.metin, fontSize: 13.5, height: 1.45))),
          ]),
        )),
    ];
  }
}

class _Bilgi extends StatelessWidget {
  const _Bilgi(this.ikon, this.yazi);
  final IconData ikon;
  final String yazi;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(ikon, size: 15, color: r.silik),
      const SizedBox(width: 4),
      Text(yazi, style: TextStyle(color: r.soluk, fontSize: 12.5)),
    ]);
  }
}

class _KalemSatiri extends StatelessWidget {
  const _KalemSatiri(this.k);
  final Map<String, dynamic> k;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final iptal = k.s('durum') == 'cancelled';
    final etiket = iptal ? 'İPTAL' : (k.b('iade') ? 'İADE' : (k.b('ikram') ? 'İKRAM' : null));
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 32,
        child: Text('${k.i('adet')}×', style: TextStyle(color: r.soluk, fontWeight: FontWeight.w700, fontSize: 13.5)),
      ),
      Expanded(
        child: Text(
          k.s('ad'),
          style: TextStyle(
            color: iptal ? r.silik : r.metin,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            decoration: iptal ? TextDecoration.lineThrough : null,
          ),
        ),
      ),
      if (etiket != null)
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Text(etiket, style: TextStyle(color: iptal || k.b('iade') ? r.eksi : r.uyari, fontSize: 11, fontWeight: FontWeight.w800)),
        ),
      const SizedBox(width: 8),
      Text(Bicim.para(k.i('tutar_minor')), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: iptal ? r.silik : r.metin)),
    ]);
  }
}

class _ToplamSatiri extends StatelessWidget {
  const _ToplamSatiri(this.ad, this.tutar, {this.kalin = false});
  final String ad;
  final int tutar;
  final bool kalin;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final st = TextStyle(color: kalin ? r.metin : r.soluk, fontSize: kalin ? 14.5 : 13, fontWeight: kalin ? FontWeight.w800 : FontWeight.w500);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [Expanded(child: Text(ad, style: st)), Text(Bicim.para(tutar), style: st)]),
    );
  }
}
