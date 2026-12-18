import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/durum.dart';
import '../core/tedarik.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';
import '../ortak/tedarik_ortak.dart';
import 'kabuk.dart';
import 'tedarik_fatura.dart';

Future<void> telefonAra(String tel) async {
  final t = tel.replaceAll(RegExp(r'[^0-9+]'), '');
  if (t.isEmpty) return;
  if (!await launchUrl(Uri.parse('tel:$t'))) bildir('Arama başlatılamadı', tur: BildirimTur.hata);
}

/* ═════════════════════════ Tedarikçiler ═════════════════════════ */

class TedarikciSatiri extends StatelessWidget {
  const TedarikciSatiri({super.key, required this.t, this.onTap});
  final Map<String, dynamic> t;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final ad = t['ad']?.toString() ?? 'Tedarikçi';
    final kalan = kurus(t['kalan_minor']);
    final gecikmis = kurus(t['gecikmis_minor']);
    final adet = kurus(t['fatura_adet']);
    final alt = [
      '$adet fatura',
      if (t['vade_gun'] != null && kurus(t['vade_gun']) > 0) '${kurus(t['vade_gun'])} gün vade',
      if (t['son_odeme'] != null && kurus(t['vade_gun']) <= 0) 'Son ödeme ${tarihYaz(t['son_odeme'])}',
    ].join(' · ');
    final renk = gecikmis > 0 ? Marka.gul : kalan > 0 ? Marka.mavi : const Color(0xFF059669);
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              titret();
              onTap!();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          PaIkon(Icons.storefront_rounded, boyut: 42, zemin: const Color(0xFFFEF3C7), renk: const Color(0xFFB45309)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: r.metin)),
              Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: r.soluk)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(paraYaz(kalan), style: gosterim(15.5, renk: kalan > 0 ? r.metin : r.silik)),
            const SizedBox(height: 3),
            Rozet(gecikmis > 0 ? 'Gecikmiş' : kalan > 0 ? 'Borç' : 'Borç yok', renk),
          ]),
        ]),
      ),
    );
  }
}

/// GET /api/v1/tedarik/tedarikciler?ara= — bakiye listesi + toplamlar.
class TedarikcilerEkrani extends StatefulWidget {
  const TedarikcilerEkrani({super.key});
  @override
  State<TedarikcilerEkrani> createState() => _TedarikcilerEkraniState();
}

class _TedarikcilerEkraniState extends State<TedarikcilerEkrani> {
  Map<String, dynamic>? _v;
  ApiHata? _hata;
  bool _yukleniyor = true;
  String _ara = '';
  Timer? _bekle;
  int _istek = 0;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  @override
  void dispose() {
    _bekle?.cancel();
    super.dispose();
  }

  Future<void> _yukle() async {
    final no = ++_istek;
    setState(() => _yukleniyor = true);
    try {
      final r = harita(await Uyg.api.get('/api/v1/tedarik/tedarikciler', sorgu: {if (_ara.trim().isNotEmpty) 'ara': _ara.trim()}));
      if (!mounted || no != _istek) return;
      setState(() {
        _v = r;
        _hata = null;
        _yukleniyor = false;
      });
    } on ApiHata catch (e) {
      if (!mounted || no != _istek) return;
      setState(() {
        _hata = e;
        _yukleniyor = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final l = haritaListesi(_v?['veri']);
    final kalan = kurus(_v?['toplam_kalan_minor']);
    final gecikmis = kurus(_v?['toplam_gecikmis_minor']);
    return PaSayfa(
      baslik: 'Tedarikçiler',
      altBaslik: _v == null ? null : '${l.length} tedarikçi',
      yenile: _yukle,
      govde: Kaydir(altBosluk: 40, children: [
        if (_v != null)
          TonKutuSatiri([
            TonKutu(etiket: 'Toplam borç', metin: paraYaz(kalan), renk: Marka.mavi),
            TonKutu(etiket: 'Gecikmiş', metin: paraYaz(gecikmis), renk: gecikmis > 0 ? Marka.gul : const Color(0xFF059669)),
          ]),
        const SizedBox(height: 12),
        AramaKutusu(
          ipucu: 'Tedarikçi ara',
          onDegis: (v) {
            _bekle?.cancel();
            _bekle = Timer(const Duration(milliseconds: 350), () {
              _ara = v;
              _yukle();
            });
          },
        ),
        const SizedBox(height: 12),
        if (_v == null && _yukleniyor)
          const ListeIskeleti(adet: 6)
        else if (_v == null && _hata != null)
          HataDurum(hata: _hata!, onTekrar: _yukle)
        else if (l.isEmpty)
          BosDurum(ikon: Icons.storefront_rounded, baslik: _ara.isEmpty ? 'Tedarikçi yok' : 'Sonuç yok', aciklama: _ara.isEmpty ? 'Tedarikçiler web panelinden ya da fatura eklerken oluşturulur.' : null)
        else
          AnimatedOpacity(
            opacity: _yukleniyor ? .5 : 1,
            duration: const Duration(milliseconds: 200),
            child: SatirGrubu([for (final t in l) TedarikciSatiri(t: t, onTap: () => git(context, TedarikciDetayEkrani(id: kurus(t['id']), ad: t['ad']?.toString())))]),
          ),
        if (_v != null && l.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Center(child: Text('Ödemeler web panelinden işlenir.', style: TextStyle(color: r.silik, fontSize: 12))),
          ),
      ]),
    );
  }
}

/// GET /api/v1/tedarik/tedarikciler/{id}: bakiye, alımlar, fiyat geçmişi.
class TedarikciDetayEkrani extends StatefulWidget {
  const TedarikciDetayEkrani({super.key, required this.id, this.ad});
  final int id;
  final String? ad;
  @override
  State<TedarikciDetayEkrani> createState() => _TedarikciDetayEkraniState();
}

class _TedarikciDetayEkraniState extends State<TedarikciDetayEkrani> {
  Map<String, dynamic>? _v;
  ApiHata? _hata;
  int _sekme = 0;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = harita(await Uyg.api.get('/api/v1/tedarik/tedarikciler/${widget.id}'));
      if (mounted) {
        setState(() {
          _v = r;
          _hata = null;
        });
      }
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return PaSayfa(
      baslik: v?['ad']?.toString() ?? widget.ad ?? 'Tedarikçi',
      altBaslik: 'Tedarikçi hesabı',
      yenile: _yukle,
      govde: v == null
          ? Kaydir(altBosluk: 40, children: [
              if (_hata != null) HataDurum(hata: _hata!, onTekrar: _yukle) else ...const [Iskelet(yukseklik: 170, radius: 26), SizedBox(height: 12), ListeIskeleti(adet: 4)],
            ])
          : _govde(v),
    );
  }

  Widget _govde(Map<String, dynamic> v) {
    final r = context.pa;
    final b = harita(v['bakiye']);
    final alimlar = haritaListesi(v['alimlar']);
    final fiyatlar = haritaListesi(v['fiyatlar']);
    final tel = v['telefon']?.toString() ?? '';
    final eposta = v['eposta']?.toString() ?? '';
    final gecikmis = kurus(b['gecikmis_minor']);
    return Kaydir(altBosluk: 40, children: [
      HeroKart(
        etiket: 'Kalan borç',
        arkaIkon: Icons.storefront_rounded,
        sag: gecikmis > 0 ? const Rozet('Gecikmiş', Color(0xFFFB7185), dolu: true) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Sayac(deger: kurus(b['kalan_minor']), yaz: paraYaz, stil: gosterim(36, renk: Colors.white, satir: 1))),
          const SizedBox(height: 4),
          Text('Toplam alım ${paraYaz(kurus(b['borc_minor']))} · ${kurus(b['fatura_adet'])} fatura', style: TextStyle(color: Colors.white.withValues(alpha: .65), fontSize: 13.5)),
          const SizedBox(height: 16),
          HeroCubuk(oran: kurus(b['borc_minor']) <= 0 ? 0 : kurus(b['odenen_minor']) / kurus(b['borc_minor']), renkler: const [Color(0xFF6EE7B7), Color(0xFF7DD3FC)]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: HeroAltKutu(etiket: 'Ödenen', deger: paraYaz(kurus(b['odenen_minor'])), nokta: const Color(0xFF6EE7B7))),
            const SizedBox(width: 10),
            Expanded(child: HeroAltKutu(etiket: 'Gecikmiş', deger: paraYaz(gecikmis), nokta: gecikmis > 0 ? const Color(0xFFFB7185) : const Color(0xFF7DD3FC))),
          ]),
        ]),
      ),
      const SizedBox(height: 14),
      BolumKarti(
        baslik: const KartBasligi(ikon: Icons.badge_rounded, baslik: 'Tedarikçi bilgileri', zemin: Color(0xFFFEF3C7), renk: Color(0xFFB45309)),
        govdePadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(children: [
          if (tel.isNotEmpty) BilgiSatiri('Telefon', tel, renk: r.birincil, ikon: Icons.call_rounded, onTap: () => telefonAra(tel)),
          if (eposta.isNotEmpty) BilgiSatiri('E-posta', eposta),
          if ((v['vergi_no']?.toString() ?? '').isNotEmpty) BilgiSatiri('Vergi no', v['vergi_no'].toString()),
          BilgiSatiri('Vade', kurus(v['vade_gun']) > 0 ? '${kurus(v['vade_gun'])} gün' : 'Peşin'),
          BilgiSatiri('Fatura', '${kurus(b['fatura_adet'])} adet'),
          if (b['son_odeme'] != null) BilgiSatiri('Son ödeme', tarihYaz(b['son_odeme'], uzun: true)),
        ]),
      ),
      if (tel.isNotEmpty) ...[
        const SizedBox(height: 12),
        YumusakDugme(yazi: 'Ara · $tel', ikon: Icons.call_rounded, onTap: () => telefonAra(tel)),
      ],
      const SizedBox(height: 16),
      PaSegment(secili: _sekme, ogeler: const ['Alımlar', 'Fiyatlar'], sayilar: [alimlar.length, fiyatlar.length], onSec: (i) => setState(() => _sekme = i)),
      const SizedBox(height: 12),
      if (_sekme == 0)
        alimlar.isEmpty
            ? const IcBos('Bu tedarikçiden alım yok.', ikon: Icons.receipt_long_rounded, renk: Marka.mor)
            : SatirGrubu([
                for (final f in alimlar) FaturaSatiri(f: f, onTap: () => git(context, FaturaDetayEkrani(id: kurus(f['id']), on: f))),
              ])
      else
        fiyatlar.isEmpty
            ? const IcBos('Fiyat geçmişi yok.', ikon: Icons.sell_rounded, renk: Marka.mavi)
            : SatirGrubu([for (final f in fiyatlar) _FiyatSatiri(f: f)]),
      if (_sekme == 0 && alimlar.length >= 10)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: PaMetinDugme(
            yazi: 'Tüm faturaları',
            sonIkon: Icons.chevron_right_rounded,
            onTap: () => git(context, FaturalarEkrani(tedarikciId: widget.id, tedarikciAd: v['ad']?.toString())),
          ),
        ),
    ]);
  }

}

class _FiyatSatiri extends StatelessWidget {
  const _FiyatSatiri({required this.f});
  final Map<String, dynamic> f;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final son = kurus(f['son_minor']);
    final onceki = f['onceki_minor'] == null ? null : kurus(f['onceki_minor']);
    final fark = onceki == null || onceki == 0 ? null : (son - onceki) / onceki * 100;
    final renk = fark == null || fark.abs() < .05 ? r.silik : fark > 0 ? Marka.gul : const Color(0xFF059669);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(children: [
        PaIkon(Icons.sell_rounded, boyut: 42, zemin: const Color(0xFFE0F2FE), renk: const Color(0xFF0284C7)),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f['ad']?.toString() ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: r.metin)),
            Text(onceki == null ? 'İlk alım' : 'Önceki ${paraYaz(onceki)}', style: TextStyle(fontSize: 12, color: r.soluk)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: paraYaz(son), style: gosterim(15, agirlik: FontWeight.w700, renk: r.metin)),
            TextSpan(text: ' / ${f['birim'] ?? ''}', style: TextStyle(fontSize: 11.5, color: r.soluk)),
          ])),
          if (fark != null && fark.abs() >= .05)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(fark > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 13, color: tonla(context, renk)),
              Text('%${fark.abs().toStringAsFixed(1).replaceAll('.', ',')}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: tonla(context, renk))),
            ]),
        ]),
      ]),
    );
  }
}

/* ═════════════════════════ Stok ═════════════════════════ */

/// GET /api/v1/tedarik/stok?depo=&durum=(|uyari)&ara= — depo seçici, uyarılar, arama.
class StokEkrani extends StatefulWidget {
  const StokEkrani({super.key, this.uyari = false, this.depo});
  final bool uyari;
  final int? depo;
  @override
  State<StokEkrani> createState() => _StokEkraniState();
}

class _StokEkraniState extends State<StokEkrani> {
  Map<String, dynamic>? _v;
  ApiHata? _hata;
  bool _yukleniyor = true;
  late int _sekme = widget.uyari ? 1 : 0;
  late int? _depo = widget.depo;
  String _ara = '';
  Timer? _bekle;
  int _istek = 0;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  @override
  void dispose() {
    _bekle?.cancel();
    super.dispose();
  }

  Future<void> _yukle() async {
    final no = ++_istek;
    setState(() => _yukleniyor = true);
    try {
      final r = harita(await Uyg.api.get('/api/v1/tedarik/stok', sorgu: {
        if (_depo != null) 'depo': _depo,
        if (_sekme == 1) 'durum': 'uyari',
        if (_ara.trim().isNotEmpty) 'ara': _ara.trim(),
      }));
      if (!mounted || no != _istek) return;
      setState(() {
        _v = r;
        _depo ??= r['depo'] == null ? null : kurus(r['depo']);
        _hata = null;
        _yukleniyor = false;
      });
    } on ApiHata catch (e) {
      if (!mounted || no != _istek) return;
      setState(() {
        _hata = e;
        _yukleniyor = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final depolar = haritaListesi(_v?['depolar']);
    final sayim = harita(_v?['sayim']);
    final l = haritaListesi(_v?['veri']);
    final uyariSayi = kurus(sayim['kritik']) + kurus(sayim['dusuk']);
    return PaSayfa(
      baslik: 'Stok',
      altBaslik: _v == null ? null : '${kurus(sayim['toplam'])} kalem · ${paraYaz(kurus(sayim['deger_minor']))}',
      yenile: _yukle,
      govde: Column(children: [
        const SizedBox(height: 18),
        if (depolar.length > 1 && depolar.length <= 4) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: PaSegment(
              yukseklik: 46,
              secili: depolar.indexWhere((d) => kurus(d['id']) == _depo).clamp(0, depolar.length - 1),
              ogeler: [for (final d in depolar) d['ad']?.toString() ?? 'Depo'],
              onSec: (i) {
                setState(() => _depo = kurus(depolar[i]['id']));
                _yukle();
              },
            ),
          ),
          const SizedBox(height: 10),
        ] else if (depolar.length > 4) ...[
          SuzgecCipleri(
            ogeler: [for (final d in depolar) d['ad']?.toString() ?? 'Depo'],
            secili: depolar.indexWhere((d) => kurus(d['id']) == _depo).clamp(0, depolar.length - 1),
            onSec: (i) {
              setState(() => _depo = kurus(depolar[i]['id']));
              _yukle();
            },
          ),
          const SizedBox(height: 12),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PaSegment(
            yukseklik: 46,
            secili: _sekme,
            ogeler: const ['Tüm kalemler', 'Uyarılar'],
            sayilar: [null, _v == null ? null : uyariSayi],
            onSec: (i) {
              setState(() => _sekme = i);
              _yukle();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: AramaKutusu(
            ipucu: 'Kalem ara',
            onDegis: (v) {
              _bekle?.cancel();
              _bekle = Timer(const Duration(milliseconds: 350), () {
                _ara = v;
                _yukle();
              });
            },
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _yukle,
            color: Marka.mor,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: EdgeInsets.fromLTRB(16, 12, 16, 40 + MediaQuery.paddingOf(context).bottom),
              children: [
                if (_v == null && _yukleniyor)
                  const ListeIskeleti(adet: 7, yukseklik: 70)
                else if (_v == null && _hata != null)
                  HataDurum(hata: _hata!, onTekrar: _yukle)
                else if (l.isEmpty)
                  BosDurum(
                    ikon: _sekme == 1 ? Icons.verified_rounded : Icons.inventory_2_rounded,
                    baslik: _ara.isNotEmpty ? 'Sonuç yok' : _sekme == 1 ? 'Uyarı yok' : 'Kalem yok',
                    aciklama: _ara.isNotEmpty ? null : _sekme == 1 ? 'Bu depoda kritik ya da düşük seviyede kalem yok.' : 'Bu depoda stok kalemi bulunmuyor.',
                  )
                else ...[
                  if (_ara.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TonKutuSatiri([
                        TonKutu(etiket: 'Kritik', sayi: kurus(sayim['kritik']), renk: const Color(0xFFEA580C), secili: _sekme == 1, onTap: () {
                          setState(() => _sekme = 1);
                          _yukle();
                        }),
                        TonKutu(etiket: 'Düşük', sayi: kurus(sayim['dusuk']), renk: const Color(0xFFD97706)),
                        TonKutu(etiket: 'Stok değeri', metin: paraKisa(kurus(sayim['deger_minor'])), renk: const Color(0xFF0284C7)),
                      ]),
                    ),
                  AnimatedOpacity(
                    opacity: _yukleniyor ? .5 : 1,
                    duration: const Duration(milliseconds: 200),
                    child: SatirGrubu([for (final s in l) StokSatiri(s: s)]),
                  ),
                  if (l.length >= 500)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Center(child: Text('İlk 500 kalem gösteriliyor · aramayı daraltın', style: TextStyle(color: r.silik, fontSize: 12))),
                    ),
                ],
              ],
            ),
          ),
        ),
      ]),
    );
  }
}

/* ═════════════════════════ Transferler ═════════════════════════ */

/// GET /api/v1/tedarik/transferler — depolar arası son 60 hareket.
class TransferlerEkrani extends StatefulWidget {
  const TransferlerEkrani({super.key});
  @override
  State<TransferlerEkrani> createState() => _TransferlerEkraniState();
}

class _TransferlerEkraniState extends State<TransferlerEkrani> {
  List<Map<String, dynamic>>? _l;
  ApiHata? _hata;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = harita(await Uyg.api.get('/api/v1/tedarik/transferler'));
      if (mounted) {
        setState(() {
          _l = haritaListesi(r['veri']);
          _hata = null;
        });
      }
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    final gruplar = <(String, List<Map<String, dynamic>>)>[];
    for (final t in l ?? const <Map<String, dynamic>>[]) {
      final g = tarihYaz((t['zaman']?.toString() ?? '').split(' ').first, uzun: true);
      if (gruplar.isNotEmpty && gruplar.last.$1 == g) {
        gruplar.last.$2.add(t);
      } else {
        gruplar.add((g, [t]));
      }
    }
    return PaSayfa(
      baslik: 'Transferler',
      altBaslik: 'Depolar arası son hareketler',
      yenile: _yukle,
      govde: Kaydir(altBosluk: 40, children: [
        if (l == null && _hata != null)
          HataDurum(hata: _hata!, onTekrar: _yukle)
        else if (l == null)
          const ListeIskeleti(adet: 6, yukseklik: 72)
        else if (l.isEmpty)
          const BosDurum(ikon: Icons.swap_horiz_rounded, baslik: 'Transfer yok', aciklama: 'Depolar arası stok aktarımları burada listelenir.')
        else ...[
          TonKutuSatiri([
            TonKutu(etiket: 'Hareket', sayi: l.length, renk: const Color(0xFF047857)),
            TonKutu(etiket: 'Bugün', sayi: l.where((t) => (t['zaman']?.toString() ?? '').startsWith(tarihApi(DateTime.now()))).length, renk: Marka.mor),
            TonKutu(etiket: 'Toplam değer', metin: paraKisa(l.fold<int>(0, (a, t) => a + kurus(t['deger_minor']))), renk: const Color(0xFF0284C7)),
          ]),
          for (final (g, grup) in gruplar) ...[
            BolumBasligi(g),
            SatirGrubu([for (final t in grup) _TransferSatiri(t: t)]),
          ],
        ],
      ]),
    );
  }
}

class _TransferSatiri extends StatelessWidget {
  const _TransferSatiri({required this.t});
  final Map<String, dynamic> t;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final saat = (t['zaman']?.toString() ?? '').split(' ').last;
    final aciklama = t['aciklama']?.toString() ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PaIkon(Icons.swap_horiz_rounded, boyut: 42, zemin: const Color(0xFFD1FAE5), renk: const Color(0xFF047857)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(t['kalem']?.toString() ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: r.metin))),
              const SizedBox(width: 8),
              Text(t['miktar']?.toString() ?? '', style: gosterim(14.5, agirlik: FontWeight.w700, renk: r.metin)),
            ]),
            const SizedBox(height: 3),
            Row(children: [
              Flexible(child: Text(t['kaynak']?.toString() ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: r.soluk, fontWeight: FontWeight.w600))),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: Icon(Icons.arrow_forward_rounded, size: 14, color: r.birincil)),
              Flexible(child: Text(t['hedef']?.toString() ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: r.soluk, fontWeight: FontWeight.w600))),
            ]),
            const SizedBox(height: 2),
            Text(
              [saat, if ((t['kim']?.toString() ?? '').isNotEmpty) t['kim'], if (kurus(t['deger_minor']) > 0) paraYaz(kurus(t['deger_minor'])), if (aciklama.isNotEmpty) aciklama].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: r.silik),
            ),
          ]),
        ),
      ]),
    );
  }
}
