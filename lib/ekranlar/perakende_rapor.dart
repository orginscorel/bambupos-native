import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api.dart';
import '../core/durum.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';

/// MARKET PERSONELİ (2026-12-19): "Satış hedefim" ve "SKT yaklaşanlar".
/// Web portalındaki sayfalarla aynı kaynak (GET api/v1/portal/satis-hedefim,
/// GET api/v1/portal/skt-yaklasan). Yalnız hızlı satış türünde görünür.

final _sayi = NumberFormat.decimalPattern('tr_TR');

String _deger(num v, String birim) => switch (birim) {
      'para' => paraYaz(v),
      'fis' => '${_sayi.format(v)} fiş',
      'kg' => '${NumberFormat('#,##0.##', 'tr_TR').format(v / 1000)} kg',
      _ => '${_sayi.format(v)} adet',
    };

class SatisHedefimEkrani extends StatefulWidget {
  const SatisHedefimEkrani({super.key});
  @override
  State<SatisHedefimEkrani> createState() => _SatisHedefimEkraniState();
}

class _SatisHedefimEkraniState extends State<SatisHedefimEkrani> {
  Map<String, dynamic>? _v;
  ApiHata? _hata;
  int _donem = 0; // 0 bugün, 1 bu ay

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = await Uyg.api.get('/api/v1/portal/satis-hedefim');
      if (!mounted) return;
      setState(() {
        _v = Map<String, dynamic>.from(r as Map);
        _hata = null;
      });
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  List<Map<String, dynamic>> _liste(Object? x) => ((x as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final hedefler = _liste(v?['hedefler']);
    final benim = hedefler.where((h) => h['kisi'] != null).toList();
    final magaza = hedefler.where((h) => h['kisi'] == null).toList();
    final ben = ((v?['ben'] as Map?)?[_donem == 0 ? 'bugun' : 'ay'] as Map?) ?? const {};
    final enCok = _liste((v?['en_cok'] as Map?)?[_donem == 0 ? 'bugun' : 'ay']);
    return PaSayfa(
      baslik: 'Satış hedefim',
      altBaslik: 'Kasada senin ve mağazanın hedefleri',
      yenile: _yukle,
      govde: _hata != null && v == null
          ? Kaydir(children: [HataDurum(hata: _hata!, onTekrar: _yukle)])
          : v == null
              ? const Kaydir(children: [Iskelet(yukseklik: 120, radius: 24), SizedBox(height: 12), Iskelet(yukseklik: 220, radius: 24)])
              : Kaydir(children: [
                  PaSegment(secili: _donem, ogeler: const ['Bugün', 'Bu ay'], onSec: (i) => setState(() => _donem = i)),
                  const SizedBox(height: 14),
                  _benimKart(ben),
                  if (benim.isNotEmpty) ...[const BolumBasligi('Sana verilen hedefler'), for (final h in benim) _hedefKarti(h)],
                  if (magaza.isNotEmpty) ...[const BolumBasligi('Mağaza hedefleri'), for (final h in magaza) _hedefKarti(h)],
                  if (hedefler.isEmpty) ...[
                    const SizedBox(height: 12),
                    const BosDurum(ikon: Icons.flag_rounded, baslik: 'Henüz hedef tanımlanmadı', aciklama: 'Hedefler yönetim panelinden eklenir.'),
                  ],
                  BolumBasligi(_donem == 0 ? 'Bugün en çok satanlar' : 'Bu ay en çok satanlar'),
                  if (enCok.isEmpty)
                    const BosDurum(ikon: Icons.shopping_basket_rounded, baslik: 'Henüz satış yok')
                  else
                    _enCokKart(enCok),
                ]),
    );
  }

  Widget _benimKart(Map ben) {
    Widget kutu(String e, String d) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e, style: TextStyle(color: Colors.white.withValues(alpha: .65), fontSize: 12.5)),
            const SizedBox(height: 4),
            FittedBox(child: Text(d, style: gosterim(24, renk: Colors.white))),
          ]),
        );
    return PaKart(
      gradient: Marka.hero,
      padding: const EdgeInsets.all(18),
      child: Row(children: [
        kutu('Kestiğin fiş', _sayi.format((ben['fis'] as num?) ?? 0)),
        const SizedBox(width: 12),
        kutu('Satış tutarın', paraYaz((ben['ciro_minor'] as num?) ?? 0)),
      ]),
    );
  }

  Widget _hedefKarti(Map<String, dynamic> h) {
    final r = context.pa;
    final yuzde = (h['yuzde'] as num?)?.toInt() ?? 0;
    final beklenen = (h['beklenen'] as num?)?.toInt() ?? 0;
    final (etiket, renk) = switch (h['durum']) {
      'tamam' => ('Tamamlandı', Marka.zumrut),
      'yolunda' => ('Yolunda', Marka.mavi),
      _ => ('Geride', Marka.kehribar),
    };
    final birim = h['birim']?.toString() ?? 'adet';
    final konu = h['konu']?.toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PaKart(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(h['ad']?.toString() ?? '', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: r.metin)),
                Text([h['donem_ad'], h['metrik_ad'], ?konu].whereType<Object>().join(' · '), style: TextStyle(fontSize: 12, color: r.soluk)),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: renk.withValues(alpha: .14), borderRadius: BorderRadius.circular(20)),
              child: Text(etiket, style: TextStyle(color: renk, fontSize: 11.5, fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (_, c) {
            final w = c.maxWidth;
            return SizedBox(
              height: 10,
              child: Stack(clipBehavior: Clip.none, children: [
                Container(decoration: BoxDecoration(color: r.ic, borderRadius: BorderRadius.circular(6))),
                Container(width: w * math.min(1, yuzde / 100), decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(6))),
                // Dönemin bu anında olması beklenen nokta
                if (beklenen > 0 && beklenen < 100)
                  Positioned(left: w * beklenen / 100 - 1, top: -3, bottom: -3, child: Container(width: 2, color: r.metin.withValues(alpha: .45))),
              ]),
            );
          }),
          const SizedBox(height: 8),
          Row(children: [
            Text('${_deger((h['gercek'] as num?) ?? 0, birim)} / ${_deger((h['hedef'] as num?) ?? 0, birim)}', style: TextStyle(fontSize: 12.5, color: r.soluk, fontWeight: FontWeight.w600)),
            const Spacer(),
            Text('%$yuzde', style: gosterim(16, renk: r.metin)),
          ]),
        ]),
      ),
    );
  }

  Widget _enCokKart(List<Map<String, dynamic>> l) {
    final r = context.pa;
    return PaKart(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(children: [
        for (var i = 0; i < l.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              SizedBox(width: 24, child: Text('${i + 1}', style: gosterim(15, renk: r.silik))),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l[i]['ad']?.toString() ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: r.metin)),
                  Text(
                    '${l[i]['reyon']} · ${l[i]['kg'] == true ? _deger((l[i]['miktar'] as num?) ?? 0, 'kg') : '${_sayi.format(((l[i]['miktar'] as num?) ?? 0) ~/ 1000)} adet'}',
                    style: TextStyle(fontSize: 12, color: r.soluk),
                  ),
                ]),
              ),
              Text(paraYaz((l[i]['ciro'] as num?) ?? 0), style: TextStyle(fontWeight: FontWeight.w700, color: r.metin)),
            ]),
          ),
      ]),
    );
  }
}

/* ───────────────────────── SKT yaklaşanlar ───────────────────────── */

class SktEkrani extends StatefulWidget {
  const SktEkrani({super.key});
  @override
  State<SktEkrani> createState() => _SktEkraniState();
}

class _SktEkraniState extends State<SktEkrani> {
  List<Map<String, dynamic>>? _l;
  ApiHata? _hata;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = await Uyg.api.get('/api/v1/portal/skt-yaklasan') as Map;
      final l = ((r['kalemler'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        ..sort((a, b) => ((a['gun'] as num?) ?? 99).compareTo((b['gun'] as num?) ?? 99));
      if (!mounted) return;
      setState(() {
        _l = l;
        _hata = null;
      });
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  String _miktar(Map k) {
    final v = (k['kalan'] as num?) ?? 0;
    return k['birim'] == 'kg' ? '${NumberFormat('#,##0.##', 'tr_TR').format(v / 1000)} kg' : '${_sayi.format(v ~/ 1000)} adet';
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    final bugun = l?.where((k) => ((k['gun'] as num?) ?? 99) <= 0).length ?? 0;
    final hafta = l?.where((k) => ((k['gun'] as num?) ?? 99) <= 7).length ?? 0;
    return PaSayfa(
      baslik: 'SKT yaklaşanlar',
      altBaslik: 'Son kullanma tarihine 14 gün ve daha az kalanlar',
      yenile: _yukle,
      govde: _hata != null && l == null
          ? Kaydir(children: [HataDurum(hata: _hata!, onTekrar: _yukle)])
          : l == null
              ? const Kaydir(children: [Iskelet(yukseklik: 90, radius: 24), SizedBox(height: 12), Iskelet(yukseklik: 260, radius: 24)])
              : Kaydir(children: [
                  Row(children: [
                    _sayac('Bugün / geçti', bugun, Marka.gul),
                    const SizedBox(width: 10),
                    _sayac('7 gün içinde', hafta, Marka.kehribar),
                    const SizedBox(width: 10),
                    _sayac('Toplam', l.length, Marka.mavi),
                  ]),
                  const SizedBox(height: 14),
                  if (l.isEmpty)
                    const BosDurum(ikon: Icons.verified_rounded, baslik: 'SKT’si yaklaşan ürün yok', aciklama: 'Raflar temiz görünüyor.')
                  else
                    for (final k in l) _satir(k),
                ]),
    );
  }

  Widget _sayac(String e, int v, Color c) {
    final r = context.pa;
    return Expanded(
      child: PaKart(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        child: Column(children: [
          Text('$v', style: gosterim(22, renk: c)),
          Text(e, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: r.soluk)),
        ]),
      ),
    );
  }

  Widget _satir(Map<String, dynamic> k) {
    final r = context.pa;
    final gun = (k['gun'] as num?)?.toInt() ?? 0;
    final (yazi, renk) = gun < 0
        ? ('${-gun} gün geçti', Marka.gul)
        : gun == 0
            ? ('Bugün', Marka.gul)
            : gun <= 3
                ? ('$gun gün', Marka.kehribar)
                : ('$gun gün', Marka.mavi);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PaKart(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(children: [
          Container(
            width: 58,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: renk.withValues(alpha: .13), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              Text(yazi, textAlign: TextAlign.center, style: TextStyle(color: renk, fontWeight: FontWeight.w800, fontSize: 12.5)),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k['ad']?.toString() ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: r.metin)),
              Text(
                [k['reyon'], 'SKT ${k['skt']}', if (k['lot'] != null) 'Parti ${k['lot']}'].whereType<Object>().join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: r.soluk),
              ),
              if (k['son_satis'] != null)
                Text('Bugün ${_miktar({'kalan': k['bugun_satilan'], 'birim': k['birim']})} satıldı · son ${k['son_satis']}', style: TextStyle(fontSize: 11.5, color: r.silik)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_miktar(k), style: TextStyle(fontWeight: FontWeight.w700, color: r.metin)),
            Text('rafta', style: TextStyle(fontSize: 11, color: r.silik)),
          ]),
        ]),
      ),
    );
  }
}
