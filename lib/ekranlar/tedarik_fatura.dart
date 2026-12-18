import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/durum.dart';
import '../core/tedarik.dart';
import '../core/tema.dart';
import '../ortak/gorev_foto.dart';
import '../ortak/ortak.dart';
import '../ortak/tedarik_ortak.dart';
import 'kabuk.dart';
import 'tedarik_fatura_ekle.dart';
import 'tedarik_stok.dart';

/* ═════════════════════════ Fatura listesi ═════════════════════════ */

const _suzgecler = [('', 'Tümü'), ('acik', 'Açık'), ('gecikti', 'Geciken'), ('odendi', 'Ödendi'), ('irsaliye', 'İrsaliye')];

/// Alış faturaları: durum süzgeci, arama, sonsuz kaydırma (30/sayfa).
/// GET /api/v1/tedarik/faturalar?durum=&ara=&t=&page=
class FaturalarEkrani extends StatefulWidget {
  const FaturalarEkrani({super.key, this.durum = '', this.tedarikciId, this.tedarikciAd});
  final String durum;
  final int? tedarikciId;
  final String? tedarikciAd;
  @override
  State<FaturalarEkrani> createState() => _FaturalarEkraniState();
}

class _FaturalarEkraniState extends State<FaturalarEkrani> {
  late int _suzgec = _suzgecler.indexWhere((s) => s.$1 == widget.durum).clamp(0, _suzgecler.length - 1);
  String _ara = '';
  final _satirlar = <Map<String, dynamic>>[];
  int _sayfa = 0;
  int _sonSayfa = 1;
  int? _toplam;
  bool _yukleniyor = false;
  ApiHata? _hata;
  Timer? _bekle;
  int _istek = 0;
  final _kaydir = ScrollController();

  @override
  void initState() {
    super.initState();
    _kaydir.addListener(() {
      if (_kaydir.position.extentAfter < 500) _devam();
    });
    _bastan();
  }

  @override
  void dispose() {
    _bekle?.cancel();
    _kaydir.dispose();
    super.dispose();
  }

  Future<void> _bastan() async {
    _istek++;
    setState(() {
      _satirlar.clear();
      _sayfa = 0;
      _sonSayfa = 1;
      _toplam = null;
      _hata = null;
      _yukleniyor = false;
    });
    await _devam();
  }

  Future<void> _devam() async {
    if (_yukleniyor || _sayfa >= _sonSayfa) return;
    final no = _istek;
    setState(() => _yukleniyor = true);
    try {
      final r = harita(await Uyg.api.get('/api/v1/tedarik/faturalar', sorgu: {
        if (_suzgecler[_suzgec].$1.isNotEmpty) 'durum': _suzgecler[_suzgec].$1,
        if (_ara.trim().isNotEmpty) 'ara': _ara.trim(),
        if (widget.tedarikciId != null) 't': widget.tedarikciId,
        'page': _sayfa + 1,
      }));
      if (!mounted || no != _istek) return;
      setState(() {
        _satirlar.addAll(haritaListesi(r['veri']));
        _sayfa = kurus(r['sayfa']) == 0 ? _sayfa + 1 : kurus(r['sayfa']);
        _sonSayfa = kurus(r['son_sayfa']) == 0 ? _sayfa : kurus(r['son_sayfa']);
        _toplam = r['toplam'] == null ? _satirlar.length : kurus(r['toplam']);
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

  void _aramaDegisti(String v) {
    _bekle?.cancel();
    _bekle = Timer(const Duration(milliseconds: 380), () {
      _ara = v;
      _bastan();
    });
  }

  Future<void> _ekle() async {
    final id = await faturaEkleBaslat(context);
    if (id != null) _bastan();
  }

  /// Aynı aya düşen faturalar tek kartta: "Aralık 2026".
  List<(String, List<Map<String, dynamic>>)> _gruplar() {
    const aylar = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
    final out = <(String, List<Map<String, dynamic>>)>[];
    for (final f in _satirlar) {
      final t = tarihOku(f['tarih']);
      final ad = t == null ? 'Tarihsiz' : '${aylar[t.month - 1]} ${t.year}';
      if (out.isNotEmpty && out.last.$1 == ad) {
        out.last.$2.add(f);
      } else {
        out.add((ad, [f]));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final gruplar = _gruplar();
    final alt = widget.tedarikciAd ?? (_toplam == null ? 'Yükleniyor…' : '$_toplam fatura');
    return PaSayfa(
      baslik: 'Alış faturaları',
      altBaslik: alt,
      eylem: Tedarik.yaz ? _EkleDugmesi(onTap: _ekle) : null,
      govde: Column(children: [
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PaSegment(
            yukseklik: 46,
            secili: _suzgec,
            ogeler: [for (final s in _suzgecler) s.$2],
            onSec: (i) {
              setState(() => _suzgec = i);
              _bastan();
            },
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: AramaKutusu(ipucu: 'Tedarikçi ya da fatura no ara', onDegis: _aramaDegisti)),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _bastan,
            color: Marka.mor,
            child: ListView(
              controller: _kaydir,
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: EdgeInsets.fromLTRB(16, 4, 16, 40 + MediaQuery.paddingOf(context).bottom),
              children: [
                if (_satirlar.isEmpty && _yukleniyor)
                  const Padding(padding: EdgeInsets.only(top: 14), child: ListeIskeleti(adet: 6))
                else if (_satirlar.isEmpty && _hata != null)
                  Padding(padding: const EdgeInsets.only(top: 14), child: HataDurum(hata: _hata!, onTekrar: _bastan))
                else if (_satirlar.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: BosDurum(
                      ikon: Icons.receipt_long_rounded,
                      baslik: _ara.isNotEmpty ? 'Sonuç yok' : 'Fatura yok',
                      aciklama: _ara.isNotEmpty ? '"$_ara" için eşleşen fatura bulunamadı.' : 'Bu süzgeçte gösterilecek alış faturası yok.',
                      eylem: Tedarik.yaz && _ara.isEmpty ? GradDugme(yazi: 'Fatura ekle', ikon: Icons.document_scanner_rounded, onTap: _ekle) : null,
                    ),
                  )
                else ...[
                  for (final (ay, l) in gruplar) ...[
                    BolumBasligi(ay),
                    SatirGrubu([for (final f in l) FaturaSatiri(f: f, onTap: () => _detay(f))]),
                  ],
                  if (_yukleniyor)
                    Padding(padding: const EdgeInsets.all(20), child: Center(child: Yukleyici(boyut: 26, renk: r.birincil)))
                  else if (_hata != null)
                    Padding(padding: const EdgeInsets.only(top: 12), child: YumusakDugme(yazi: 'Devamı yüklenemedi · tekrar dene', ikon: Icons.refresh_rounded, onTap: _devam))
                  else if (_sayfa >= _sonSayfa && _satirlar.length > 8)
                    Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: Center(child: Text('Hepsi bu kadar · ${_satirlar.length} fatura', style: TextStyle(color: r.silik, fontSize: 12))),
                    ),
                ],
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Future<void> _detay(Map<String, dynamic> f) async {
    final degisti = await git<bool>(context, FaturaDetayEkrani(id: kurus(f['id']), on: f));
    if (degisti == true) _bastan();
  }
}

class _EkleDugmesi extends StatelessWidget {
  const _EkleDugmesi({required this.onTap});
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

/* ═════════════════════════ Fatura detayı ═════════════════════════ */

/// GET /api/v1/tedarik/faturalar/{id}: kalemler, ödemeler, belgeler.
class FaturaDetayEkrani extends StatefulWidget {
  const FaturaDetayEkrani({super.key, required this.id, this.on});
  final int id;
  /// Listeden gelen satır (ağ beklerken üst kart hemen çizilsin).
  final Map<String, dynamic>? on;
  @override
  State<FaturaDetayEkrani> createState() => _FaturaDetayEkraniState();
}

class _FaturaDetayEkraniState extends State<FaturaDetayEkrani> {
  Map<String, dynamic>? _f;
  ApiHata? _hata;
  String? _aciliyor; // indirilen belge url'i

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = harita(await Uyg.api.get('/api/v1/tedarik/faturalar/${widget.id}'));
      if (mounted) {
        setState(() {
          _f = r;
          _hata = null;
        });
      }
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  /// PDF (ve görsel olmayan belgeler): oturum çereziyle indir → sistemin
  /// paylaş/aç sayfası (iOS'ta önizleme, Android'de PDF görüntüleyici seçimi).
  Future<void> _belgeAc(Map<String, dynamic> b) async {
    final url = b['url']?.toString() ?? '';
    if (url.isEmpty || _aciliyor != null) return;
    setState(() => _aciliyor = url);
    try {
      final bayt = await Uyg.api.indir(url);
      if (bayt == null) throw ApiHata(null, 'Belge boş geldi.');
      final dizin = await getTemporaryDirectory();
      var ad = (b['ad']?.toString() ?? 'belge').replaceAll(RegExp(r'[^\wçğıöşüÇĞİÖŞÜ.\- ]'), '_');
      final pdf = (b['mime']?.toString() ?? '').contains('pdf');
      if (pdf && !ad.toLowerCase().endsWith('.pdf')) ad = '$ad.pdf';
      final dosya = File('${dizin.path}${Platform.pathSeparator}$ad');
      await dosya.writeAsBytes(bayt, flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(dosya.path, mimeType: b['mime']?.toString())], subject: ad));
    } on ApiHata catch (e) {
      bildir('Belge açılamadı', mesaj: e.mesaj, tur: BildirimTur.hata);
    } catch (_) {
      bildir('Belge açılamadı', tur: BildirimTur.hata);
    } finally {
      if (mounted) setState(() => _aciliyor = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _f ?? widget.on;
    final no = f?['no']?.toString() ?? '';
    return PaSayfa(
      baslik: f?['tedarikci']?.toString() ?? 'Fatura',
      altBaslik: f == null ? null : [if (no.isNotEmpty) no, tarihYaz(f['tarih'], uzun: true)].join(' · '),
      yenile: _yukle,
      govde: _govde(f),
    );
  }

  Widget _govde(Map<String, dynamic>? f) {
    final r = context.pa;
    if (f == null && _hata != null) {
      return Kaydir(altBosluk: 40, children: [HataDurum(hata: _hata!, onTekrar: _yukle)]);
    }
    if (f == null) {
      return Kaydir(altBosluk: 40, children: const [Iskelet(yukseklik: 200, radius: 26), SizedBox(height: 12), ListeIskeleti(adet: 4)]);
    }
    final tam = _f != null;
    final kalemler = haritaListesi(f['kalemler']);
    final odemeler = haritaListesi(f['odemeler']);
    final belgeler = haritaListesi(f['belgeler']);
    final gorseller = belgeler.where((b) => b['gorsel'] == true).toList();
    final dosyalar = belgeler.where((b) => b['gorsel'] != true).toList();
    final tel = f['tedarikci_tel']?.toString() ?? '';
    final not = f['not']?.toString() ?? '';
    final vade = vadeYaz(f['vade']);
    final sekiller = Tedarik.odemeSekilleri;

    return Kaydir(altBosluk: 40, children: [
      _FaturaUstKarti(f: f),
      const SizedBox(height: 14),
      BolumKarti(
        baslik: const KartBasligi(ikon: Icons.description_rounded, baslik: 'Fatura bilgileri', zemin: Color(0xFFE0E7FF), renk: Color(0xFF4338CA)),
        govdePadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(children: [
          BilgiSatiri('Belge no', (f['no']?.toString() ?? '').isEmpty ? '—' : f['no'].toString()),
          BilgiSatiri('Tür', f['tur'] != null ? (Tedarik.turler[f['tur'].toString()] ?? f['tur'].toString()) : (f['irsaliye'] == true ? 'İrsaliyeli' : 'Alış faturası')),
          BilgiSatiri('Fatura tarihi', tarihYaz(f['tarih'], uzun: true)),
          if (f['vade'] != null)
            BilgiSatiri('Vade', '${tarihYaz(f['vade'], uzun: true)}${vade != null && f['durum'] != 'odendi' ? ' · $vade' : ''}',
                renk: f['durum'] == 'gecikti' ? tonla(context, Marka.gul) : null),
          if (tam) BilgiSatiri('Depo', (f['depo']?.toString() ?? '').isEmpty ? 'Stoğa girilmedi' : f['depo'].toString()),
          if (tam && (f['kaydeden']?.toString() ?? '').isNotEmpty) BilgiSatiri('Kaydeden', f['kaydeden'].toString()),
          if ((f['tedarikci_vkn']?.toString() ?? '').isNotEmpty) BilgiSatiri('Vergi no', f['tedarikci_vkn'].toString()),
          if (tel.isNotEmpty) BilgiSatiri('Tedarikçi tel.', tel, renk: r.birincil, ikon: Icons.call_rounded, onTap: () => telefonAra(tel)),
        ]),
      ),
      if (!tam)
        const Padding(padding: EdgeInsets.only(top: 14), child: ListeIskeleti(adet: 3))
      else ...[
        const SizedBox(height: 14),
        ListeKarti(
          baslik: KartBasligi(ikon: Icons.format_list_bulleted_rounded, baslik: 'Kalemler', alt: kalemler.isEmpty ? 'Kalemsiz fatura' : '${kalemler.length} kalem', grad: true),
          bos: const IcBos('Bu faturada stok kalemi yok (hizmet / toplam tutar).', ikon: Icons.info_outline_rounded, renk: Marka.mavi),
          satirlar: [for (final k in kalemler) _KalemSatiri(k: k)],
        ),
        if (kalemler.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(children: [
              Text('Toplam', style: TextStyle(color: r.soluk, fontWeight: FontWeight.w600)),
              const Spacer(),
              Text(paraYaz(kurus(f['toplam_minor'])), style: gosterim(17, renk: r.metin)),
            ]),
          ),
        const SizedBox(height: 14),
        ListeKarti(
          baslik: KartBasligi(
            ikon: Icons.payments_rounded,
            baslik: 'Ödemeler',
            alt: odemeler.isEmpty ? 'Henüz ödeme yok' : '${odemeler.length} ödeme · ${paraYaz(kurus(f['odenen_minor']))}',
            zemin: const Color(0xFFD1FAE5),
            renk: const Color(0xFF047857),
          ),
          bos: IcBos(
            kurus(f['kalan_minor']) > 0 ? 'Kalan ${paraYaz(kurus(f['kalan_minor']))}. Ödemeler web panelinden işlenir.' : 'Ödenecek tutar yok.',
            ikon: kurus(f['kalan_minor']) > 0 ? Icons.schedule_rounded : Icons.check_rounded,
            renk: kurus(f['kalan_minor']) > 0 ? Marka.kehribar : Marka.zumrut,
          ),
          satirlar: [
            for (final o in odemeler)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(children: [
                  PaIkon(_odemeIkon(o['sekil']?.toString()), boyut: 42, zemin: const Color(0xFFD1FAE5), renk: const Color(0xFF047857)),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(sekiller[o['sekil']?.toString()] ?? o['sekil']?.toString() ?? 'Ödeme', style: TextStyle(fontWeight: FontWeight.w600, color: r.metin, fontSize: 14)),
                      Text(tarihYaz(o['tarih'], uzun: true), style: TextStyle(fontSize: 12, color: r.soluk)),
                    ]),
                  ),
                  Text(paraYaz(kurus(o['tutar_minor'])), style: gosterim(15, agirlik: FontWeight.w700, renk: tonla(context, const Color(0xFF059669)))),
                ]),
              ),
          ],
        ),
        if (belgeler.isNotEmpty) ...[
          const SizedBox(height: 14),
          ListeKarti(
            baslik: KartBasligi(ikon: Icons.attach_file_rounded, baslik: 'Belgeler', alt: '${belgeler.length} dosya', zemin: const Color(0xFFE0F2FE), renk: const Color(0xFF0284C7)),
            satirlar: [
              if (gorseller.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(14, 6, 14, 10), child: FotoSeridi(fotolar: gorseller, boyut: 76)),
              for (final b in dosyalar)
                Satir(
                  ikon: (b['mime']?.toString() ?? '').contains('pdf') ? Icons.picture_as_pdf_rounded : Icons.description_rounded,
                  ikonZemin: const Color(0xFFFFE4E6),
                  ikonRenk: Marka.gul,
                  baslik: b['ad']?.toString() ?? 'Belge',
                  alt: (b['mime']?.toString() ?? '').contains('pdf') ? 'PDF · dokun, aç' : 'Dosya · dokun, aç',
                  onTap: () => _belgeAc(b),
                  sag: _aciliyor == b['url'] ? Yukleyici(boyut: 20, renk: r.birincil) : Icon(Icons.open_in_new_rounded, size: 19, color: r.silik),
                ),
            ],
          ),
        ],
        if (not.isNotEmpty) ...[
          const SizedBox(height: 14),
          PaKart(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const KartBasligi(ikon: Icons.sticky_note_2_rounded, baslik: 'Not', zemin: Color(0xFFFEF3C7), renk: Color(0xFFB45309)),
              Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), child: Text(not, style: TextStyle(color: r.metin, fontSize: 13.5, height: 1.45))),
            ]),
          ),
        ],
        if (f['tedarikci_id'] != null) ...[
          const SizedBox(height: 16),
          YumusakDugme(
            yazi: 'Tedarikçi hesabı',
            ikon: Icons.storefront_rounded,
            onTap: () => git(context, TedarikciDetayEkrani(id: kurus(f['tedarikci_id']), ad: f['tedarikci']?.toString())),
          ),
        ],
      ],
    ]);
  }

  IconData _odemeIkon(String? s) => switch (s) {
        'cash' => Icons.payments_rounded,
        'credit_card' => Icons.credit_card_rounded,
        'transfer' => Icons.account_balance_rounded,
        _ => Icons.receipt_rounded,
      };
}

class _FaturaUstKarti extends StatelessWidget {
  const _FaturaUstKarti({required this.f});
  final Map<String, dynamic> f;
  @override
  Widget build(BuildContext context) {
    final (etiket, renk) = faturaDurumu(f);
    final toplam = kurus(f['toplam_minor']);
    final odenen = kurus(f['odenen_minor']);
    final kalan = kurus(f['kalan_minor']);
    final oran = toplam <= 0 ? 0.0 : odenen / toplam;
    return HeroKart(
      etiket: 'Fatura toplamı',
      arkaIkon: f['irsaliye'] == true ? Icons.local_shipping_rounded : Icons.receipt_long_rounded,
      sag: Rozet(etiket, renk == Marka.mavi ? const Color(0xFF7DD3FC) : renk, dolu: true),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Sayac(deger: toplam, yaz: paraYaz, stil: gosterim(36, renk: Colors.white, satir: 1))),
        const SizedBox(height: 4),
        Text(f['vade'] != null && f['durum'] != 'odendi' ? 'Vade ${tarihYaz(f['vade'])} · ${vadeYaz(f['vade'])}' : 'Fatura ${tarihYaz(f['tarih'], uzun: true)}',
            style: TextStyle(color: Colors.white.withValues(alpha: .65), fontSize: 13.5)),
        const SizedBox(height: 16),
        HeroCubuk(oran: oran, renkler: const [Color(0xFF6EE7B7), Color(0xFF7DD3FC)]),
        const SizedBox(height: 6),
        Row(children: [
          Text('Ödenen ${paraYaz(odenen)}', style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 12)),
          const Spacer(),
          Text('Kalan ', style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 12)),
          Text(paraYaz(kalan), style: gosterim(12.5, agirlik: FontWeight.w700, renk: kalan > 0 ? Colors.white : const Color(0xFF6EE7B7))),
        ]),
      ]),
    );
  }
}

class _KalemSatiri extends StatelessWidget {
  const _KalemSatiri({required this.k});
  final Map<String, dynamic> k;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final kdv = k['kdv'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(children: [
        const PaIkon(Icons.inventory_2_rounded, boyut: 42),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k['ad']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: r.metin, fontSize: 14)),
            const SizedBox(height: 1),
            Text(
              '${k['miktar'] ?? ''} ${k['birim'] ?? ''} × ${paraYaz(kurus(k['birim_fiyat_minor']))}${kdv != null ? ' · KDV %$kdv' : ''}',
              style: TextStyle(fontSize: 12, color: r.soluk),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Text(paraYaz(kurus(k['tutar_minor'])), style: gosterim(14.5, agirlik: FontWeight.w700, renk: r.metin)),
      ]),
    );
  }
}
