import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/hareket.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../../core/canli.dart' show basHarf;
import '../../core/durum.dart';
import '../../core/tema.dart';
import '../../ortak/form.dart';
import '../../ortak/ortak.dart';
import '../../ortak/ust_serit.dart' show KapakKutusu;
import '../kabuk.dart' show git;
import 'faturalar.dart';
import 'tedarik_ortak.dart';

/// TEDARİKÇİLER: GET /api/v1/tedarik/tedarikciler?ara= → bakiye listesi.
class TedarikcilerEkrani extends StatefulWidget {
  const TedarikcilerEkrani({super.key});
  @override
  State<TedarikcilerEkrani> createState() => _TedarikcilerEkraniState();
}

class _TedarikcilerEkraniState extends State<TedarikcilerEkrani> {
  static const _yol = '/api/v1/tedarik/tedarikciler';
  Map<String, dynamic>? _v;
  Object? _hata;
  String _ara = '';
  int _istek = 0;

  @override
  void initState() {
    super.initState();
    final o = Api.sonYanit(_yol);
    if (o is Map) _v = Map<String, dynamic>.from(o);
    _yukle();
  }

  Future<void> _yukle() async {
    final no = ++_istek;
    setState(() => _hata = null);
    try {
      final r = await Uyg.api.get(_yol, sorgu: _ara.isEmpty ? null : {'ara': _ara});
      if (!mounted || no != _istek) return;
      setState(() => _v = r is Map ? Map<String, dynamic>.from(r) : {});
    } catch (e) {
      if (!mounted || no != _istek) return;
      setState(() => _hata = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final v = _v;
    final liste = v?.l('veri') ?? const <Map<String, dynamic>>[];
    return PaSayfa(
      baslik: 'Tedarikçiler',
      alt: v == null ? null : '${liste.length} tedarikçi',
      geri: true,
      yenile: _yukle,
      children: [
        if (v != null)
          Row(children: [
            Expanded(child: KucukDeger('Toplam borç', Bicim.para(v.i('toplam_kalan_minor'), tam: true), ikon: Icons.account_balance_wallet_rounded)),
            const SizedBox(width: 10),
            Expanded(
              child: KucukDeger('Vadesi geçmiş', Bicim.para(v.i('toplam_gecikmis_minor'), tam: true), ikon: Icons.error_rounded, renk: v.i('toplam_gecikmis_minor') > 0 ? r.eksi : null),
            ),
          ]),
        if (v != null) const SizedBox(height: 12),
        AramaKutusu(
          ipucu: 'Tedarikçi ara',
          degisti: (s) {
            if (s == _ara) return;
            _ara = s;
            _yukle();
          },
        ),
        const SizedBox(height: 12),
        if (v == null && _hata != null)
          PaKart(child: HataDurum(hata: _hata!, yenile: _yukle))
        else if (v == null)
          const Column(children: [Iskelet(yukseklik: 72), SizedBox(height: 8), Iskelet(yukseklik: 72), SizedBox(height: 8), Iskelet(yukseklik: 72)])
        else if (liste.isEmpty)
          PaKart(child: BosDurum(baslik: _ara.isEmpty ? 'Henüz tedarikçi yok' : '“$_ara” bulunamadı', ikon: Icons.storefront_rounded))
        else
          SatirGrubu([for (final t in liste) _TedarikciSatiri(t)]),
      ],
    );
  }
}

class _TedarikciSatiri extends StatelessWidget {
  const _TedarikciSatiri(this.t);
  final Map<String, dynamic> t;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final kalan = t.i('kalan_minor');
    final gec = t.i('gecikmis_minor');
    return Basilir(
      onTap: () => git(context, TedarikciDetayEkrani(id: t.i('id'), ad: t.s('ad'))),
      olcek: .98,
      etiket: '${t.s('ad')}, borç ${Bicim.para(kalan)}${gec > 0 ? ', gecikmiş ${Bicim.para(gec)}' : ''}',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: r.birincilYumusak, borderRadius: Marka.yaricap),
            child: Text(basHarf(t.s('ad', '?')), style: TextStyle(color: r.birincil, fontWeight: FontWeight.w800, fontSize: 14)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.s('ad'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: r.metin)),
              Text(
                [
                  '${t.i('fatura_adet')} fatura',
                  if (t.i('vade_gun') > 0) '${t.i('vade_gun')} gün vade',
                  if (t.s('son_odeme').isNotEmpty) 'son ödeme ${gunYaz(t.s('son_odeme'))}',
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: r.silik, fontSize: 12),
              ),
              if (gec > 0) ...[
                const SizedBox(height: 4),
                DurumRozeti((ad: '${Bicim.para(gec, tam: true)} gecikti', ikon: Icons.error_rounded, renk: r.eksi), kucuk: true),
              ],
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(Bicim.para(kalan, tam: true), style: gosterim(15, renk: kalan > 0 ? r.metin : r.silik)),
            if (kalan <= 0)
              Text('Borç yok', style: TextStyle(color: r.arti, fontSize: 11.5, fontWeight: FontWeight.w600)),
          ]),
          Icon(Icons.chevron_right_rounded, color: r.silik),
        ]),
      ),
    );
  }
}

/* ═════════════════════════ Tedarikçi ayrıntısı ═════════════════════════ */

class TedarikciDetayEkrani extends StatefulWidget {
  const TedarikciDetayEkrani({super.key, required this.id, this.ad});
  final int id;
  final String? ad;
  @override
  State<TedarikciDetayEkrani> createState() => _TedarikciDetayEkraniState();
}

class _TedarikciDetayEkraniState extends State<TedarikciDetayEkrani> {
  late final _yol = '/api/v1/tedarik/tedarikciler/${widget.id}';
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
    final r = context.pa;
    final v = _v;
    return PaSayfa(
      baslik: v?.s('ad') ?? widget.ad ?? 'Tedarikçi',
      alt: 'Tedarikçi',
      geri: true,
      yenile: _yukle,
      children: [
        if (v == null && _hata != null)
          PaKart(child: HataDurum(hata: _hata!, yenile: _yukle))
        else if (v == null)
          const Column(children: [Iskelet(yukseklik: 150), SizedBox(height: 12), Iskelet(yukseklik: 120), SizedBox(height: 12), Iskelet(yukseklik: 200)])
        else
          ..._govde(context, r, v),
      ],
    );
  }

  List<Widget> _govde(BuildContext context, PaRenk r, Map<String, dynamic> v) {
    final b = v.m('bakiye');
    final alimlar = v.l('alimlar');
    final fiyatlar = v.l('fiyatlar');
    var sira = 0;
    Widget bl(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 14), child: Belirme(sira: sira++, child: w));
    final tel = v.s('telefon');
    final eposta = v.s('eposta');
    return [
      bl(_BakiyeKarti(b: b, vadeGun: v.i('vade_gun'))),
      bl(SatirGrubu([
        if (tel.isNotEmpty)
          Satir(
            baslik: tel,
            alt: 'Ara',
            ikon: Icons.call_rounded,
            ikonRenk: r.arti,
            onTap: () => launchUrl(Uri(scheme: 'tel', path: tel.replaceAll(RegExp(r'[^0-9+]'), ''))),
          ),
        if (eposta.isNotEmpty) Satir(baslik: eposta, alt: 'E-posta gönder', ikon: Icons.mail_rounded, onTap: () => launchUrl(Uri(scheme: 'mailto', path: eposta))),
        if (v.s('vergi_no').isNotEmpty) Satir(baslik: v.s('vergi_no'), alt: 'Vergi no', ikon: Icons.badge_rounded, ikonRenk: Marka.mavi),
        Satir(
          baslik: 'Tüm faturaları',
          alt: '${b.i('fatura_adet')} fatura',
          ikon: Icons.receipt_long_rounded,
          onTap: () => git(context, FaturalarEkrani(tedarikciId: widget.id, tedarikciAdi: v.s('ad'))),
        ),
      ])),
      if (fiyatlar.isNotEmpty)
        bl(PaKart(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const BolumBasligi('Fiyat geçmişi', ikon: Icons.price_change_rounded, alt: 'Son alış ile bir önceki alış'),
            for (final (i, f) in fiyatlar.indexed) ...[
              if (i > 0) Divider(height: 14, color: r.kenar),
              _FiyatSatiri(f),
            ],
          ]),
        )),
      bl(PaKart(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        BolumBasligi('Son alımlar', ikon: Icons.shopping_bag_rounded, alt: alimlar.isEmpty ? 'Alım yok' : '${alimlar.length} fatura'),
        for (final (i, f) in alimlar.take(10).indexed) ...[
          if (i > 0) Divider(height: 1, color: r.kenar),
          FaturaKarti(f, tedarikciGizli: true, gruplu: true),
        ],
        if (alimlar.length > 10)
          Center(
            child: PaMetinDugme(
              yazi: 'Tümünü gör',
              sonIkon: Icons.chevron_right_rounded,
              kucuk: true,
              onTap: () => git(context, FaturalarEkrani(tedarikciId: widget.id, tedarikciAdi: v.s('ad'))),
            ),
          ),
        ]),
      )),
    ];
  }
}

class _BakiyeKarti extends StatelessWidget {
  const _BakiyeKarti({required this.b, required this.vadeGun});
  final Map<String, dynamic> b;
  final int vadeGun;
  @override
  Widget build(BuildContext context) {
    final kalan = b.i('kalan_minor');
    final gec = b.i('gecikmis_minor');
    final beyaz70 = Colors.white.withValues(alpha: .72);
    return TedarikKapak(
      etiket: 'Kalan borç ${Bicim.para(kalan)}, gecikmiş ${Bicim.para(gec)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const KapakEtiketi('Kalan borç'),
          const Spacer(),
          if (gec > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Marka.gul.withValues(alpha: .22), borderRadius: BorderRadius.circular(6), border: Border.all(color: Marka.gulAcik.withValues(alpha: .35))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.error_rounded, size: 13, color: Marka.gulAcik),
                const SizedBox(width: 4),
                Text('${Bicim.para(gec, tam: true)} gecikti', style: const TextStyle(color: Marka.gulAcik, fontSize: 11.5, fontWeight: FontWeight.w700)),
              ]),
            ),
        ]),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SayacMetin(deger: kalan, yaz: (n) => Bicim.para(n), stil: gosterim(36, renk: Colors.white)),
        ),
        Text(
          [vadeGun > 0 ? '$vadeGun gün vade' : 'Peşin çalışır', if (b.s('son_odeme').isNotEmpty) 'son ödeme ${gunYaz(b.s('son_odeme'))}'].join(' · '),
          style: TextStyle(color: beyaz70, fontSize: 12.5),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: KapakKutusu(ikon: Icons.shopping_bag_rounded, ad: 'Alım', deger: b.i('borc_minor'), yaz: (n) => Bicim.paraKisa(n), altYazi: '${b.i('fatura_adet')} fatura')),
          const SizedBox(width: 8),
          Expanded(child: KapakKutusu(ikon: Icons.check_circle_rounded, ad: 'Ödenen', deger: b.i('odenen_minor'), yaz: (n) => Bicim.paraKisa(n), altYazi: b.i('borc_minor') > 0 ? '%${(b.i('odenen_minor') * 100 / b.i('borc_minor')).round()}' : '')),
          const SizedBox(width: 8),
          Expanded(child: KapakKutusu(ikon: Icons.error_rounded, ad: 'Gecikmiş', deger: gec, yaz: (n) => Bicim.paraKisa(n), altYazi: gec > 0 ? 'bekliyor' : 'yok')),
        ]),
      ]),
    );
  }
}

class _FiyatSatiri extends StatelessWidget {
  const _FiyatSatiri(this.f);
  final Map<String, dynamic> f;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final son = f.i('son_minor');
    final onceki = f['onceki_minor'] is num ? f.i('onceki_minor') : null;
    final yuzde = onceki == null || onceki <= 0 ? null : double.parse(((son - onceki) * 100 / onceki).toStringAsFixed(1));
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.s('ad'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: r.metin)),
          Text(onceki == null ? 'İlk alış' : 'Önceki ${Bicim.para(onceki)}', style: TextStyle(color: r.silik, fontSize: 12)),
        ]),
      ),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('${Bicim.para(son)}/${f.s('birim', 'birim')}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: r.metin)),
        const SizedBox(height: 2),
        // Fiyat artışı alıcı için kötü → kırmızı.
        if (yuzde != null) DegisimRozeti(yuzde, tersi: true),
      ]),
    ]);
  }
}
