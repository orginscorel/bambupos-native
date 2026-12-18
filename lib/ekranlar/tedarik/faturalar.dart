import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/hareket.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../../core/durum.dart';
import '../../core/tema.dart';
import '../../ortak/form.dart';
import '../../ortak/ortak.dart';
import '../kabuk.dart' show git;
import 'belge.dart';
import 'fatura_ekle.dart';
import 'tedarik_ortak.dart';
import 'tedarikciler.dart';

/// ALIŞ FATURALARI: GET /api/v1/tedarik/faturalar?durum=&ara=&t=&page=
/// Süzgeç çipleri + arama + sonsuz kaydırma (30/sayfa).
class FaturalarEkrani extends StatefulWidget {
  const FaturalarEkrani({super.key, this.durum = '', this.tedarikciId, this.tedarikciAdi});
  final String durum;
  final int? tedarikciId;
  final String? tedarikciAdi;
  @override
  State<FaturalarEkrani> createState() => _FaturalarEkraniState();
}

class _FaturalarEkraniState extends State<FaturalarEkrani> {
  static const _durumlar = <(String, String, IconData?)>[
    ('', 'Tümü', null),
    ('acik', 'Açık', Icons.schedule_rounded),
    ('gecikti', 'Gecikmiş', Icons.error_rounded),
    ('odendi', 'Ödendi', Icons.check_circle_rounded),
    ('irsaliye', 'İrsaliye', Icons.local_shipping_rounded),
  ];

  late String _durum = _durumlar.any((e) => e.$1 == widget.durum) ? widget.durum : '';
  String _ara = '';
  final _satirlar = <Map<String, dynamic>>[];
  int _sayfa = 0;
  int _sonSayfa = 1;
  int _toplam = 0;
  bool _yukleniyor = false;
  bool _ilk = true;
  Object? _hata;
  int _istek = 0;

  Map<String, dynamic> get _sorgu => {
        if (_durum.isNotEmpty) 'durum': _durum,
        if (_ara.isNotEmpty) 'ara': _ara,
        if (widget.tedarikciId != null) 't': widget.tedarikciId,
      };

  @override
  void initState() {
    super.initState();
    final o = Api.sonYanit('/api/v1/tedarik/faturalar', sorgu: {..._sorgu, 'page': 1});
    if (o is Map) _uygula(Map<String, dynamic>.from(o), 1);
    TedarikDurum.tazele.addListener(_bastan);
    _bastan();
  }

  @override
  void dispose() {
    TedarikDurum.tazele.removeListener(_bastan);
    super.dispose();
  }

  void _uygula(Map<String, dynamic> v, int sayfa) {
    if (sayfa == 1) _satirlar.clear();
    _satirlar.addAll(v.l('veri'));
    _sayfa = v.i('sayfa') > 0 ? v.i('sayfa') : sayfa;
    _sonSayfa = v.i('son_sayfa') > 0 ? v.i('son_sayfa') : _sayfa;
    _toplam = v.i('toplam');
    _ilk = false;
  }

  Future<void> _bastan() => _getir(1);

  Future<void> _getir(int sayfa) async {
    final no = ++_istek;
    setState(() {
      _yukleniyor = true;
      if (sayfa == 1) _hata = null;
    });
    try {
      final r = await Uyg.api.get('/api/v1/tedarik/faturalar', sorgu: {..._sorgu, 'page': sayfa});
      if (!mounted || no != _istek) return;
      setState(() {
        _uygula(r is Map ? Map<String, dynamic>.from(r) : {}, sayfa);
        _yukleniyor = false;
      });
    } catch (e) {
      if (!mounted || no != _istek) return;
      setState(() {
        _hata = e;
        _yukleniyor = false;
      });
    }
  }

  bool _kaydirma(ScrollNotification n) {
    if (n.metrics.extentAfter < 500 && !_yukleniyor && _hata == null && _sayfa < _sonSayfa) _getir(_sayfa + 1);
    return false;
  }

  void _filtre(String d) {
    if (d == _durum) return;
    setState(() {
      _durum = d;
      _satirlar.clear();
      _ilk = true;
    });
    _bastan();
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final ad = widget.tedarikciAdi;
    return NotificationListener<ScrollNotification>(
      onNotification: _kaydirma,
      child: PaSayfa(
        baslik: 'Alış faturaları',
        alt: ad ?? (_ilk ? null : '${Bicim.sayi(_toplam)} fatura'),
        geri: true,
        yenile: _bastan,
        sag: TedarikDurum.yaz
            ? IconButton(
                tooltip: 'Fatura ekle',
                onPressed: () => faturaEkleBaslat(context),
                icon: Icon(Icons.add_rounded, color: r.birincil),
              )
            : null,
        children: [
          FiltreSeridi<String>(secenekler: _durumlar, secili: _durum, degisti: _filtre),
          const SizedBox(height: 10),
          AramaKutusu(
            ipucu: 'Fatura no ya da tedarikçi ara',
            degisti: (s) {
              if (s == _ara) return;
              _ara = s;
              _bastan();
            },
          ),
          const SizedBox(height: 12),
          if (_satirlar.isEmpty && _hata != null)
            PaKart(child: HataDurum(hata: _hata!, yenile: _bastan))
          else if (_satirlar.isEmpty && (_yukleniyor || _ilk))
            const Column(children: [Iskelet(yukseklik: 84), SizedBox(height: 8), Iskelet(yukseklik: 84), SizedBox(height: 8), Iskelet(yukseklik: 84)])
          else if (_satirlar.isEmpty)
            PaKart(
              child: BosDurum(
                baslik: _ara.isNotEmpty ? '“$_ara” için fatura bulunamadı' : 'Bu süzgeçte fatura yok',
                ikon: Icons.receipt_long_rounded,
              ),
            )
          else ...[
            for (var i = 0; i < _satirlar.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Belirme(sira: i % 30, child: FaturaKarti(_satirlar[i], tedarikciGizli: widget.tedarikciId != null)),
              ),
            if (_sayfa < _sonSayfa || _yukleniyor)
              const Padding(padding: EdgeInsets.all(16), child: Center(child: Yukleyici(boyut: 22)))
            else if (_hata != null)
              Center(child: PaMetinDugme(yazi: 'Devamı yüklenemedi · tekrar dene', ikon: Icons.refresh_rounded, onTap: () => _getir(_sayfa + 1)))
            else if (_satirlar.length > 6)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Center(child: Text('Hepsi bu kadar · ${Bicim.sayi(_toplam)} fatura', style: TextStyle(color: r.silik, fontSize: 12))),
              ),
          ],
        ],
      ),
    );
  }
}

/* ═════════════════════════ Fatura ayrıntısı ═════════════════════════ */

class FaturaDetayEkrani extends StatefulWidget {
  const FaturaDetayEkrani({super.key, required this.id});
  final int id;
  @override
  State<FaturaDetayEkrani> createState() => _FaturaDetayEkraniState();
}

class _FaturaDetayEkraniState extends State<FaturaDetayEkrani> {
  late final _yol = '/api/v1/tedarik/faturalar/${widget.id}';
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
    final v = _v;
    return PaSayfa(
      baslik: v == null ? 'Fatura' : (v.s('no').isEmpty ? (v.b('irsaliye') ? 'İrsaliye' : 'Fatura') : v.s('no')),
      alt: v?.s('tedarikci'),
      geri: true,
      yenile: _yukle,
      children: [
        if (v == null && _hata != null)
          PaKart(
            child: _hata is ApiHata && (_hata as ApiHata).kod == 404
                ? const BosDurum(baslik: 'Fatura bulunamadı', mesaj: 'Silinmiş ya da bu işletmeye ait değil.', ikon: Icons.search_off_rounded)
                : HataDurum(hata: _hata!, yenile: _yukle),
          )
        else if (v == null)
          const Column(children: [Iskelet(yukseklik: 190), SizedBox(height: 12), Iskelet(yukseklik: 120), SizedBox(height: 12), Iskelet(yukseklik: 160)])
        else
          ..._govde(context, v),
      ],
    );
  }

  List<Widget> _govde(BuildContext context, Map<String, dynamic> v) {
    final r = context.pa;
    final kalemler = v.l('kalemler');
    final odemeler = v.l('odemeler');
    final belgeler = v.l('belgeler');
    var sira = 0;
    Widget b(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 14), child: Belirme(sira: sira++, child: w));
    final bilgi = <(IconData, String, String, VoidCallback?)>[
      (Icons.event_rounded, 'Fatura tarihi', gunYaz(v.s('tarih')), null),
      if (v.s('vade').isNotEmpty) (Icons.event_available_rounded, 'Vade', '${gunYaz(v.s('vade'))} · ${vadeYazisi(v.s('vade'), odendi: v.s('durum') == 'odendi').yazi}', null),
      if (v.s('depo').isNotEmpty) (Icons.warehouse_rounded, 'Depo', v.s('depo'), null),
      if (v.s('kaydeden').isNotEmpty) (Icons.person_rounded, 'Kaydeden', v.s('kaydeden'), null),
      if (v.s('tedarikci_vkn').isNotEmpty) (Icons.badge_rounded, 'Vergi no', v.s('tedarikci_vkn'), null),
      if (v.s('tedarikci_tel').isNotEmpty)
        (Icons.call_rounded, 'Tedarikçi telefonu', v.s('tedarikci_tel'), () => launchUrl(Uri(scheme: 'tel', path: v.s('tedarikci_tel').replaceAll(' ', '')))),
    ];
    return [
      b(_FaturaKapak(v)),
      b(PaKart(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (final (i, (ikon, ad, deger, dokun)) in bilgi.indexed) ...[
            if (i > 0) Divider(height: 1, color: r.kenar, indent: 50, endIndent: 14),
            _BilgiSatiri(ikon: ikon, ad: ad, deger: deger, onTap: dokun),
          ],
          if (v.i('tedarikci_id') > 0) ...[
            Divider(height: 1, color: r.kenar, indent: 50, endIndent: 14),
            _BilgiSatiri(
              ikon: Icons.storefront_rounded,
              ad: 'Tedarikçi',
              deger: v.s('tedarikci'),
              onTap: () => git(context, TedarikciDetayEkrani(id: v.i('tedarikci_id'), ad: v.s('tedarikci'))),
            ),
          ],
        ]),
      )),
      if (kalemler.isNotEmpty)
        b(PaKart(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BolumBasligi('Kalemler', ikon: Icons.inventory_2_rounded, alt: '${kalemler.length} kalem${v.s('depo').isNotEmpty ? ' · ${v.s('depo')} deposuna girdi' : ''}'),
            for (final (i, k) in kalemler.indexed) ...[
              if (i > 0) Divider(height: 16, color: r.kenar),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(k.s('ad'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: r.metin)),
                    Text(
                      '${k.s('miktar')} ${k.s('birim')} × ${Bicim.para(k.i('birim_fiyat_minor'))}${k.s('kdv').isNotEmpty ? ' · KDV %${k.s('kdv')}' : ''}',
                      style: TextStyle(color: r.silik, fontSize: 12),
                    ),
                  ]),
                ),
                const SizedBox(width: 8),
                Text(Bicim.para(k.i('tutar_minor')), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: r.metin)),
              ]),
            ],
          ]),
        )),
      b(PaKart(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          BolumBasligi('Ödemeler', ikon: Icons.payments_rounded, alt: odemeler.isEmpty ? 'Henüz ödeme yok' : '${odemeler.length} ödeme · ${Bicim.para(v.i('odenen_minor'))}'),
          if (odemeler.isEmpty)
            Text(
              v.i('kalan_minor') > 0 ? 'Ödeme web panelden ya da POS kasasından tedarikçi ödemesi olarak girilir.' : 'Bu belge için ödeme beklenmiyor.',
              style: TextStyle(color: r.silik, fontSize: 12.5),
            ),
          for (final o in odemeler)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Icon(Icons.check_circle_rounded, size: 18, color: r.arti),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('${gunYaz(o.s('tarih'))} · ${TedarikDurum.odemeSekilleri[o.s('sekil')] ?? o.s('sekil', 'Ödeme')}',
                      style: TextStyle(color: r.metin, fontSize: 13.5)),
                ),
                Text(Bicim.para(o.i('tutar_minor')), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: r.arti)),
              ]),
            ),
        ]),
      )),
      b(PaKart(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          BolumBasligi('Belgeler', ikon: Icons.attach_file_rounded, alt: belgeler.isEmpty ? 'Belge eklenmemiş' : '${belgeler.length} belge · dokunarak açın'),
          if (belgeler.isNotEmpty) BelgeSeridi(belgeler: belgeler),
        ]),
      )),
      if (v.s('not').isNotEmpty)
        b(PaKart(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.sticky_note_2_rounded, color: r.silik, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(v.s('not'), style: TextStyle(color: r.metin, fontSize: 13.5, height: 1.45))),
          ]),
        )),
    ];
  }
}

/// Lacivert kapak: tedarikçi, durum, kalan (büyük), toplam/ödenen/kalan + ödeme oranı.
class _FaturaKapak extends StatelessWidget {
  const _FaturaKapak(this.v);
  final Map<String, dynamic> v;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final durum = v.s('durum', 'acik');
    final g = faturaDurumu(PaRenk.karanlik, durum);
    final toplam = v.i('toplam_minor');
    final odenen = v.i('odenen_minor');
    final kalan = v.i('kalan_minor');
    final oran = toplam <= 0 ? (durum == 'odendi' ? 1.0 : 0.0) : (odenen / toplam).clamp(0.0, 1.0);
    final tur = TedarikDurum.turler;
    final turAd = v.b('irsaliye') ? (tur['irsaliye'] ?? 'İrsaliye') : (tur['fatura'] ?? 'Alış faturası');
    const beyaz70 = Color(0xB3FFFFFF);
    Widget kutu(String ad, int deger, {Color renk = Colors.white}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ad, style: const TextStyle(color: beyaz70, fontSize: 11.5)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(Bicim.para(deger), style: gosterim(15, renk: renk)),
            ),
          ]),
        );
    return Semantics(
      container: true,
      label: '${v.s('tedarikci')}, $turAd ${v.s('no')}, ${g.ad}, toplam ${Bicim.para(toplam)}, ödenen ${Bicim.para(odenen)}, kalan ${Bicim.para(kalan)}',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(gradient: Marka.geceGrad, borderRadius: Marka.yaricap, border: r.koyu ? Border.all(color: r.kenar) : null),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: Marka.yaricap),
              child: const Icon(Icons.receipt_long_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.s('tedarikci', 'Tedarikçi'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                Text([turAd, if (v.s('no').isNotEmpty) v.s('no')].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: beyaz70, fontSize: 12)),
              ]),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(6)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(g.ikon, size: 14, color: g.renk),
                const SizedBox(width: 4),
                Text(g.ad, style: TextStyle(color: g.renk, fontWeight: FontWeight.w700, fontSize: 12)),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Text(durum == 'odendi' ? 'Fatura tutarı' : 'Kalan borç', style: const TextStyle(color: beyaz70, fontSize: 12.5)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Bicim.para(durum == 'odendi' ? toplam : kalan), style: gosterim(32, renk: Colors.white)),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Stack(children: [
              Container(height: 6, color: Colors.white.withValues(alpha: .14)),
              FractionallySizedBox(
                widthFactor: oran,
                child: Container(height: 6, decoration: const BoxDecoration(gradient: LinearGradient(colors: [Marka.zumrutAcik, Marka.gok]))),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Row(children: [
            kutu('Toplam', toplam),
            kutu('Ödenen', odenen, renk: Marka.zumrutAcik),
            kutu('Kalan', kalan, renk: kalan > 0 ? (durum == 'gecikti' ? Marka.gulAcik : Marka.kehribarAcik) : Colors.white),
          ]),
        ]),
      ),
    );
  }
}

class _BilgiSatiri extends StatelessWidget {
  const _BilgiSatiri({required this.ikon, required this.ad, required this.deger, this.onTap});
  final IconData ikon;
  final String ad;
  final String deger;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final ic = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        Icon(ikon, size: 20, color: onTap != null ? r.birincil : r.silik),
        const SizedBox(width: 16),
        Text(ad, style: TextStyle(color: r.silik, fontSize: 13)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(deger,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: onTap != null ? r.birincil : r.metin, fontWeight: FontWeight.w600, fontSize: 13.5)),
        ),
        if (onTap != null) ...[const SizedBox(width: 2), Icon(Icons.chevron_right_rounded, size: 18, color: r.silik)],
      ]),
    );
    return onTap == null ? ic : Basilir(onTap: onTap, etiket: '$ad: $deger', olcek: .98, child: ic);
  }
}
