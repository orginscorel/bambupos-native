// HIZLI SATIŞ — küçük pencereler (web Panel/HizliSatis birebir):
//   • Barkodsuz ürün (CesitliPenceresi.vue, F6)
//   • Sepet indirimi (IndirimPenceresi.vue, F7)
//   • Kampanya kuponu (Index.vue kuponP)
//   • Fiyat sorgulama (Index.vue fiyatSor, F3)
//   • Veresiye (Index.vue veresiyeP, .vr-*)
//   • Dara listesi düzenleyici (Index.vue daraEd, .dr-*)
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../ortak.dart';
import 'hs_api.dart';
import 'hs_form.dart';
import 'hs_gorsel.dart';
import 'hs_modeller.dart';
import 'hs_ortak.dart';
import '../../app/dokun.dart';

/// Türkçe büyük harf (i → İ, ı → I).
String hsBuyukHarf(String s) => s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

const _tabular = [FontFeature.tabularFigures()];

/* ═════════════ BARKODSUZ (ÇEŞİTLİ) ÜRÜN ═════════════ */

typedef HsCesitliSonuc = ({String ad, int fiyat, String kdv, int qty});

Future<HsCesitliSonuc?> hsCesitliPenceresi(BuildContext context, {required String sonKdv}) => hsPencere<HsCesitliSonuc>(
  context,
  baslik: 'Barkodsuz ürün sat',
  genislik: HsBoy.md,
  ust: true,
  govde: (_) => _Cesitli(sonKdv: sonKdv),
);

class _Cesitli extends StatefulWidget {
  const _Cesitli({required this.sonKdv});
  final String sonKdv;
  @override
  State<_Cesitli> createState() => _CesitliState();
}

class _CesitliState extends State<_Cesitli> {
  final _tutar = TextEditingController();
  final _ad = TextEditingController();
  // web: KDV seçenekleri %1 / %10 / %20; son seçilen hatırlanır.
  late String _kdv = const ['1', '10', '20'].contains(widget.sonKdv) ? widget.sonKdv : '20';
  int _qty = 1;

  int get _minor => hsKurus(_tutar.text);

  @override
  void dispose() {
    _tutar.dispose();
    _ad.dispose();
    super.dispose();
  }

  void _ekle() {
    if (_minor <= 0) return;
    Navigator.pop<HsCesitliSonuc>(context, (ad: _ad.text.trim(), fiyat: _minor, kdv: _kdv, qty: _qty.clamp(1, 999)));
  }

  Widget _tus(String t) => Material(
    color: Renk.yuzey,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Renk.cizgi)),
    child: Dokun(
      borderRadius: BorderRadius.circular(12),
      onTapDown: (_) => setState(() => _tutar.text = hsTusUygula(_tutar.text, t)), // değdiği an
      child: SizedBox(
        height: 50,
        child: Center(
          child: t == 'sil'
              ? Icon(Icons.undo_rounded, size: 19, color: Renk.yazi)
              : Text(t, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Renk.yazi)),
        ),
      ),
    ),
  );

  Widget _adetDugme(IconData i, VoidCallback b) => hsKenarliDugme(bas: b, yukseklik: 42, genislik: 42, kose: 10, child: Icon(i, size: 17));

  @override
  Widget build(BuildContext context) {
    final dar = hsDar(context);
    const tuslar = ['1', '2', '3', '4', '5', '6', '7', '8', '9', ',', '0', 'sil'];
    final sol = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        hsAlanBasligi('Fiyat'),
        hsGiris(
          _tutar,
          yukseklik: 60,
          yaziBoyu: 28,
          kalinlik: FontWeight.w800,
          hiza: TextAlign.right,
          ipucu: '0,00',
          odak: true,
          tur: const TextInputType.numberWithOptions(decimal: true),
          enCok: 9,
          sonEk: Padding(
            padding: const EdgeInsets.only(right: 14, left: 4),
            child: Text('₺', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Renk.ikinci)),
          ),
          degis: (_) => setState(() {}),
          gonder: (_) => _ekle(),
        ),
        const SizedBox(height: 10),
        for (var r = 0; r < 4; r++)
          Padding(
            padding: EdgeInsets.only(bottom: r < 3 ? 8 : 0),
            child: Row(
              children: [
                for (var c = 0; c < 3; c++) ...[if (c > 0) const SizedBox(width: 8), Expanded(child: _tus(tuslar[r * 3 + c]))],
              ],
            ),
          ),
      ],
    );
    final ozet = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Sepete eklenecek', style: TextStyle(fontSize: 13, color: Renk.ikinci)),
          Text(
            para(_minor * _qty),
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: _tabular),
          ),
        ],
      ),
    );
    final sag = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: dar ? MainAxisSize.min : MainAxisSize.max,
      children: [
        hsAlanBasligi('Ürün adı', ek: '(isteğe bağlı, fişte görünür)'),
        hsGiris(_ad, ipucu: 'Örn. Açık lokum, Tamir bedeli', enCok: 120, gonder: (_) => _ekle()),
        const SizedBox(height: 10),
        hsAlanBasligi('KDV'),
        Row(
          children: [
            for (final k in const ['1', '10', '20']) ...[
              if (k != '1') const SizedBox(width: 6),
              Expanded(
                child: hsSecim(secili: _kdv == k, bas: () => setState(() => _kdv = k), child: Text('%$k')),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        hsAlanBasligi('Adet'),
        Row(
          children: [
            _adetDugme(Icons.remove_rounded, () => setState(() => _qty = math.max(1, _qty - 1))),
            SizedBox(
              width: 60,
              child: Text(
                '$_qty',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Renk.yazi, fontFeatures: _tabular),
              ),
            ),
            _adetDugme(Icons.add_rounded, () => setState(() => _qty = math.min(999, _qty + 1))),
          ],
        ),
        if (dar) const SizedBox(height: 10) else const Spacer(),
        ozet,
      ],
    );
    return hsGovde(
      icerik: dar
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 10), sag])
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: sol),
                  const SizedBox(width: 16),
                  Expanded(child: sag),
                ],
              ),
            ),
      alt: [
        hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false),
        hsAltDugme('Sepete ekle (Enter)', _minor > 0 ? _ekle : null),
      ],
    );
  }
}

/* ═════════════ SEPET İNDİRİMİ ═════════════ */

Future<({HsIndirim? indirim})?> hsIndirimPenceresi(BuildContext context, {required int taban, HsIndirim? mevcut}) => hsPencere<({HsIndirim? indirim})>(
  context,
  baslik: 'Sepet indirimi',
  genislik: HsBoy.sm,
  ust: true,
  govde: (_) => _Indirim(taban: taban, mevcut: mevcut),
);

class _Indirim extends StatefulWidget {
  const _Indirim({required this.taban, this.mevcut});
  final int taban;
  final HsIndirim? mevcut;
  @override
  State<_Indirim> createState() => _IndirimState();
}

class _IndirimState extends State<_Indirim> {
  late String _tip = widget.mevcut?.tip ?? 'percent';
  late final _deger = TextEditingController(
    text: widget.mevcut == null
        ? ''
        : (widget.mevcut!.yuzde ? '${widget.mevcut!.deger}'.replaceAll('.', ',').replaceFirst(RegExp(r',0$'), '') : hsTutarYaz(widget.mevcut!.deger.round())),
  );
  late final _sebep = TextEditingController(text: widget.mevcut?.sebep ?? '');

  @override
  void dispose() {
    _deger.dispose();
    _sebep.dispose();
    super.dispose();
  }

  double get _sayi {
    final n = double.tryParse(_deger.text.trim().replaceAll('.', '').replaceAll(',', '.'));
    return n != null && n.isFinite && n > 0 ? n : 0;
  }

  HsIndirim? get _indirim =>
      _sayi <= 0 ? null : HsIndirim(tip: _tip, deger: _tip == 'amount' ? (_sayi * 100).round() : (_sayi * 100).round() / 100, sebep: _sebep.text.trim());

  String get _hata {
    if (_sayi <= 0) return '';
    if (_tip == 'percent' && _sayi > 100) return "Yüzde 100'ü geçemez.";
    if (_tip == 'amount' && (_sayi * 100).round() > widget.taban) return 'İndirim sepet toplamını geçemez.';
    return '';
  }

  void _uygula() {
    if (_sayi <= 0 || _hata.isNotEmpty) return;
    Navigator.pop<({HsIndirim? indirim})>(context, (indirim: _indirim));
  }

  @override
  Widget build(BuildContext context) {
    final onizleme = indirimTutari(widget.taban, _indirim);
    Widget sec(String t, bool s, VoidCallback b) => Expanded(child: hsSecim(secili: s, bas: b, yukseklik: 44, child: Text(t)));
    return hsGovde(
      icerik: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              sec('Yüzde (%)', _tip == 'percent', () => setState(() => _tip = 'percent')),
              const SizedBox(width: 6),
              sec('Tutar (₺)', _tip == 'amount', () => setState(() => _tip = 'amount')),
            ],
          ),
          if (_tip == 'percent') ...[
            const SizedBox(height: 12),
            Row(
              children: [
                for (final y in const [5, 10, 15, 20]) ...[
                  if (y != 5) const SizedBox(width: 6),
                  sec('%$y', _sayi == y, () => setState(() => _deger.text = '$y')),
                ],
              ],
            ),
          ],
          const SizedBox(height: 12),
          hsGiris(
            _deger,
            yukseklik: 54,
            yaziBoyu: 24,
            kalinlik: FontWeight.w800,
            hiza: TextAlign.right,
            odak: true,
            tur: const TextInputType.numberWithOptions(decimal: true),
            ipucu: _tip == 'percent' ? 'Yüzde' : '0,00 ₺',
            degis: (_) => setState(() {}),
            gonder: (_) => _uygula(),
          ),
          const SizedBox(height: 12),
          hsGiris(_sebep, ipucu: 'Sebep (isteğe bağlı) — örn. Daimi müşteri', enCok: 120, gonder: (_) => _uygula()),
          if (_hata.isNotEmpty) hsHataYazi(_hata),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Expanded(child: Text('İndirim', style: TextStyle(fontSize: 13, color: Renk.ikinci))),
                Text(
                  '−${para(onizleme)}',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Renk.hata, fontFeatures: _tabular),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text('%10 üzerindeki indirim için yönetici onayı istenir.', style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
        ],
      ),
      alt: [
        if (widget.mevcut != null) hsAltDugme('İndirimi kaldır', () => Navigator.pop<({HsIndirim? indirim})>(context, (indirim: null)), birincil: false),
        hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false),
        hsAltDugme('Uygula', _sayi > 0 && _hata.isEmpty ? _uygula : null),
      ],
    );
  }
}

/* ═════════════ KUPON ═════════════ */

Future<({String? kod})?> hsKuponPenceresi(BuildContext context, {String? mevcut}) {
  final c = TextEditingController(text: mevcut ?? '');
  return hsPencere<({String? kod})>(
    context,
    baslik: 'Kampanya kuponu',
    genislik: HsBoy.sm,
    ust: true,
    govde: (ctx) => StatefulBuilder(
      builder: (ctx, yenile) {
        void uygula() {
          final k = hsBuyukHarf(c.text.trim());
          if (k.isEmpty) return;
          Navigator.pop<({String? kod})>(ctx, (kod: k));
        }

        return hsGovde(
          icerik: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              hsGiris(
                c,
                yukseklik: 52,
                yaziBoyu: 20,
                kalinlik: FontWeight.w700,
                kenar: 2,
                harfAraligi: 1.2,
                buyukHarf: true,
                odak: true,
                enCok: 40,
                ipucu: 'Kupon kodu — örn. HOSGELDIN',
                degis: (_) => yenile(() {}),
                gonder: (_) => uygula(),
              ),
              const SizedBox(height: 8),
              Text("Kuponlar işletme yönetimi › Kampanyalar'da tanımlanır.", style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
            ],
          ),
          alt: [
            if (mevcut != null) hsAltDugme('Kuponu kaldır', () => Navigator.pop<({String? kod})>(ctx, (kod: null)), birincil: false),
            hsAltDugme('Vazgeç', () => Navigator.pop(ctx), birincil: false),
            hsAltDugme('Uygula', c.text.trim().isEmpty ? null : uygula),
          ],
        );
      },
    ),
  );
}

/* ═════════════ FİYAT SORGULAMA ═════════════ */

String _sayiYaz(num n, {int ondalik = 0}) {
  if (ondalik == 0 || n == n.roundToDouble()) return '${n.round()}';
  return n.toStringAsFixed(ondalik).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '').replaceAll('.', ',');
}

Future<bool> hsFiyatSorPenceresi(BuildContext context, {required HsUrun urun, int adet = 1, bool yuzGram = false}) async {
  final harf = Container(
    height: 140,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: Renk.zemin, borderRadius: BorderRadius.circular(14)),
    child: Text(
      urun.ad.trim().isEmpty ? '?' : hsBuyukHarf(urun.ad.trim().characters.first),
      style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: Renk.marka),
    ),
  );
  final r = await hsPencere<bool>(
    context,
    baslik: 'Fiyat',
    genislik: HsBoy.sm,
    govde: (ctx) => hsGovde(
      icerik: Column(
        children: [
          if (urun.gorsel == null)
            harf
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: SizedBox(width: 122, height: 131, child: hsGorselCiz(urun.gorsel!, yedek: harf)),
            ),
          const SizedBox(height: 6),
          Text(
            urun.ad,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Renk.yazi),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: para(urun.fiyat),
                  style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: -.8, color: Renk.marka, fontFeatures: _tabular),
                ),
                if (urun.birimEki.isNotEmpty)
                  TextSpan(
                    text: urun.birimEki,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Renk.marka),
                  ),
              ],
            ),
          ),
          if (yuzGram && urun.tartili && urun.fiyat > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '100 g ${para(hsYuzGramFiyat(urun.fiyat))}',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.soluk),
              ),
            ),
          if (adet > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Koli: $adet adet = ${para(urun.fiyat * adet)}', style: TextStyle(fontSize: 13, color: Renk.ikinci)),
            ),
          if (urun.stokTakip)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text.rich(
                TextSpan(
                  style: TextStyle(fontSize: 13, color: Renk.ikinci),
                  children: [
                    const TextSpan(text: 'Kalan stok: '),
                    TextSpan(
                      text: '${_sayiYaz(urun.stok ?? 0, ondalik: urun.tartili ? 3 : 0)} ${urun.tartili ? 'kg' : 'adet'}',
                      style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi),
                    ),
                  ],
                ),
              ),
            ),
          if (urun.barkod != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(urun.barkod!, style: TextStyle(fontSize: 11.5, color: Renk.soluk, fontFeatures: _tabular)),
            ),
        ],
      ),
      alt: [
        hsAltDugme('Kapat', () => Navigator.pop(ctx, false), birincil: false),
        hsAltDugme('Sepete ekle', () => Navigator.pop(ctx, true)),
      ],
    ),
  );
  return r ?? false;
}

/* ═════════════ VERESİYE ═════════════ */

typedef HsVeresiyeSonuc = ({HsCari cari, int pesin});

Future<HsVeresiyeSonuc?> hsVeresiyePenceresi(
  BuildContext context, {
  required HsApi api,
  required int toplam,
  required bool nakitVar,
  required bool listeYetki,
  required bool ekleYetki,
}) => hsPencere<HsVeresiyeSonuc>(
  context,
  baslik: 'Veresiyeye yaz',
  genislik: HsBoy.lg,
  ust: true,
  govde: (_) => _Veresiye(api: api, toplam: toplam, nakitVar: nakitVar, listeYetki: listeYetki, ekleYetki: ekleYetki),
);

class _Veresiye extends StatefulWidget {
  const _Veresiye({required this.api, required this.toplam, required this.nakitVar, required this.listeYetki, required this.ekleYetki});
  final HsApi api;
  final int toplam;
  final bool nakitVar;
  final bool listeYetki;
  final bool ekleYetki;
  @override
  State<_Veresiye> createState() => _VeresiyeState();
}

class _VeresiyeState extends State<_Veresiye> {
  final _q = TextEditingController();
  final _pesin = TextEditingController();
  final _yeniAd = TextEditingController();
  final _yeniTel = TextEditingController();
  List<HsCari> _liste = const [];
  HsCari? _secili;
  bool _yukleniyor = false;
  bool _yeniAcik = false;
  bool _ekleniyor = false;
  String _hata = '';
  Timer? _zaman;

  @override
  void initState() {
    super.initState();
    _ara();
  }

  @override
  void dispose() {
    _zaman?.cancel();
    for (final c in [_q, _pesin, _yeniAd, _yeniTel]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _ara() async {
    if (!widget.listeYetki) return;
    final q = _q.text.trim();
    setState(() => _yukleniyor = true);
    try {
      final l = await widget.api.cariAra(q);
      if (mounted && q == _q.text.trim()) setState(() => _liste = l);
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = hsHataMetni(e));
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  void _araDegisti(String _) {
    _zaman?.cancel();
    _zaman = Timer(const Duration(milliseconds: 250), _ara);
  }

  Future<void> _olustur() async {
    final ad = _yeniAd.text.trim();
    if (ad.length < 2 || _ekleniyor) return;
    setState(() {
      _ekleniyor = true;
      _hata = '';
    });
    try {
      final c = await widget.api.cariOlustur(ad, _yeniTel.text.trim().isEmpty ? null : _yeniTel.text.trim());
      if (!mounted) return;
      setState(() {
        _secili = c;
        _yeniAcik = false;
        _yeniAd.clear();
        _yeniTel.clear();
      });
      unawaited(_ara());
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = hsHataMetni(e));
    } finally {
      if (mounted) setState(() => _ekleniyor = false);
    }
  }

  int get _pesinMinor => widget.nakitVar ? math.min(hsKurus(_pesin.text), widget.toplam) : 0;
  int get _yazilacak => math.max(0, widget.toplam - _pesinMinor);

  void _onay() {
    final c = _secili;
    if (c == null) return;
    Navigator.pop<HsVeresiyeSonuc>(context, (cari: c, pesin: _pesinMinor));
  }

  void _yeniAc() => setState(() {
    _yeniAcik = true;
    if (_yeniAd.text.isEmpty) _yeniAd.text = _q.text.trim();
  });

  /// web .vr-kisi
  Widget _kisi(HsCari c, bool son) {
    final sec = _secili?.id == c.id;
    return Material(
      color: sec ? Renk.markaAcik : Colors.transparent,
      child: Dokun(
        onTap: () => setState(() => _secili = c),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: sec ? Renk.marka : Colors.transparent, width: 3),
              bottom: son ? BorderSide.none : BorderSide(color: Renk.cizgi),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: sec ? Renk.marka : Renk.ic, borderRadius: BorderRadius.circular(10)),
                child: Text(
                  c.ad.isEmpty ? '?' : hsBuyukHarf(c.ad.characters.first),
                  style: TextStyle(fontWeight: FontWeight.w800, color: sec ? Colors.white : Renk.marka),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.ad,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Renk.yazi),
                    ),
                    Text(c.tel ?? 'telefon yok', style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
                  ],
                ),
              ),
              Text(
                c.bakiye > 0 ? para(c.bakiye) : 'borç yok',
                style: TextStyle(fontSize: 13, fontWeight: c.bakiye > 0 ? FontWeight.w700 : FontWeight.w400, color: c.bakiye > 0 ? Renk.hata : Renk.soluk, fontFeatures: _tabular),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _baglanti(String t, {bool arti = false}) => Dokun(
    onTap: _yeniAc,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (arti) ...[Icon(Icons.add_rounded, size: 17, color: Renk.marka), const SizedBox(width: 6)],
          Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.marka)),
        ],
      ),
    ),
  );

  Widget _sol(double listeYuksekligi) {
    Widget liste;
    if (!widget.listeYetki) {
      liste = Padding(padding: const EdgeInsets.all(12), child: hsUyari('Müşteri listesini görme yetkiniz yok. Yeni müşteri ekleyebilir ya da yöneticiye başvurabilirsiniz.', hata: false));
    } else if (_yukleniyor && _liste.isEmpty) {
      liste = Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Text('Yükleniyor…', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: Renk.ikinci)),
      );
    } else if (_liste.isEmpty) {
      liste = Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
        child: Column(
          children: [
            Text(
              _q.text.trim().isNotEmpty ? 'Bu aramayla müşteri yok.' : 'Henüz veresiye müşterisi yok.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Renk.ikinci),
            ),
            if (widget.ekleYetki) ...[const SizedBox(height: 8), _baglanti('+ Yeni müşteri ekle')],
          ],
        ),
      );
    } else {
      liste = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (var i = 0; i < _liste.length; i++) _kisi(_liste[i], i == _liste.length - 1)],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.listeYetki) ...[
          hsGiris(
            _q,
            yukseklik: 48,
            yaziBoyu: 15,
            odak: true,
            ipucu: 'Müşteri adı ya da telefon',
            onEk: Padding(padding: const EdgeInsets.only(left: 12, right: 6), child: Icon(Icons.search_rounded, size: 19, color: Renk.soluk)),
            degis: _araDegisti,
          ),
          const SizedBox(height: 10),
        ],
        Container(
          height: listeYuksekligi,
          decoration: BoxDecoration(
            border: Border.all(color: Renk.cizgi),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(child: liste),
        ),
        if (widget.ekleYetki) ...[
          const SizedBox(height: 10),
          if (_yeniAcik)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Yeni müşteri', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: hsGiris(_yeniAd, yukseklik: 44, yaziBoyu: 14, kose: 10, ipucu: 'Ad soyad', enCok: 150, odak: true, degis: (_) => setState(() {})),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: hsDar(context) ? 120 : 150,
                        child: hsGiris(_yeniTel, yukseklik: 44, yaziBoyu: 14, kose: 10, ipucu: 'Telefon', tur: TextInputType.phone, enCok: 32),
                      ),
                      const SizedBox(width: 8),
                      hsAltDugme(_ekleniyor ? 'Ekleniyor…' : 'Ekle', _yeniAd.text.trim().length >= 2 && !_ekleniyor ? _olustur : null),
                    ],
                  ),
                ],
              ),
            )
          else
            Align(alignment: Alignment.centerLeft, child: _baglanti('Yeni müşteri ekle', arti: true)),
        ],
      ],
    );
  }

  Widget _ozet() {
    final c = _secili;
    final icerik = Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: c == null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.person_outline_rounded, size: 22, color: Renk.ikinci),
                  const SizedBox(height: 4),
                  Text('Soldan müşteri seçin', style: TextStyle(fontSize: 14, color: Renk.ikinci)),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    c.ad,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Renk.yazi),
                  ),
                  const SizedBox(height: 4),
                  Text('hesabına yazılacak', style: TextStyle(fontSize: 14, color: Renk.yazi)),
                  const SizedBox(height: 4),
                  Text(
                    para(_yazilacak),
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Renk.uyari, fontFeatures: _tabular),
                  ),
                  if (c.bakiye > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Yeni toplam borç: ${para(c.bakiye + _yazilacak)}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: Renk.ikinci),
                    ),
                  ],
                ],
              ),
      ),
    );
    if (c == null) return HsKesikKenar(child: icerik);
    return Container(
      decoration: BoxDecoration(
        color: Renk.uyariZemin,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Renk.uyari, width: 2),
      ),
      child: icerik,
    );
  }

  Widget _sag({required bool dar}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: dar ? MainAxisSize.min : MainAxisSize.max,
    children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sepet toplamı', style: TextStyle(fontSize: 13, color: Renk.ikinci)),
            const SizedBox(height: 2),
            Text(
              para(widget.toplam),
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: _tabular),
            ),
          ],
        ),
      ),
      if (widget.nakitVar) ...[
        const SizedBox(height: 12),
        hsAlanBasligi('Peşin alınan nakit', ek: '(isteğe bağlı)'),
        hsGiris(
          _pesin,
          yukseklik: 48,
          yaziBoyu: 20,
          kalinlik: FontWeight.w700,
          kose: 10,
          hiza: TextAlign.right,
          ipucu: '0,00',
          tur: const TextInputType.numberWithOptions(decimal: true),
          degis: (_) => setState(() {}),
        ),
      ],
      const SizedBox(height: 12),
      if (dar) SizedBox(height: 180, child: _ozet()) else Expanded(child: _ozet()),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final dar = hsDar(context);
    final h = MediaQuery.sizeOf(context).height;
    final icerik = dar
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_sol(math.max(160, h * .36)), const SizedBox(height: 16), _sag(dar: true)],
          )
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 135, child: _sol(math.max(240, math.min(h * .46, _yeniAcik ? 307 : 330)))),
                const SizedBox(width: 16),
                Expanded(flex: 100, child: _sag(dar: false)),
              ],
            ),
          );
    return hsGovde(
      icerik: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          icerik,
          if (_hata.isNotEmpty) hsHataYazi(_hata),
        ],
      ),
      alt: [
        hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false, buyuk: true),
        hsAltDugme('Veresiyeye yaz', _secili != null ? _onay : null, buyuk: true),
      ],
    );
  }
}

/* ═════════════ DARA LİSTESİ ═════════════ */

Future<List<HsDara>?> hsDaraPenceresi(BuildContext context, {required HsApi api, required List<HsDara> mevcut, required List<HsUrun> ambalajUrunleri}) =>
    hsPencere<List<HsDara>>(
      context,
      baslik: 'Dara listesi (kap / kese kâğıdı)',
      genislik: HsBoy.lg,
      ust: true,
      govde: (_) => _Dara(api: api, mevcut: mevcut, ambalaj: [...ambalajUrunleri]..sort((a, b) => aramaAnahtari(a.ad).compareTo(aramaAnahtari(b.ad)))),
    );

class _DaraSatir {
  _DaraSatir(String ad, String gram, this.urunId) : ad = TextEditingController(text: ad), gram = TextEditingController(text: gram);
  final TextEditingController ad;
  final TextEditingController gram;
  int? urunId;
}

class _Dara extends StatefulWidget {
  const _Dara({required this.api, required this.mevcut, required this.ambalaj});
  final HsApi api;
  final List<HsDara> mevcut;
  final List<HsUrun> ambalaj;
  @override
  State<_Dara> createState() => _DaraState();
}

class _DaraState extends State<_Dara> {
  late final List<_DaraSatir> _s = [
    for (final d in widget.mevcut) _DaraSatir(d.ad, '${d.gram}', d.urunId),
    if (widget.mevcut.isEmpty) _DaraSatir('', '', null),
  ];
  bool _kaydediliyor = false;
  String _hata = '';

  @override
  void dispose() {
    for (final s in _s) {
      s.ad.dispose();
      s.gram.dispose();
    }
    super.dispose();
  }

  Future<void> _kaydet() async {
    final liste = [for (final s in _s) (ad: s.ad.text.trim(), gram: int.tryParse(s.gram.text.trim()) ?? 0, urunId: s.urunId)]
        .where((d) => d.ad.isNotEmpty || d.gram > 0)
        .toList();
    if (liste.any((d) => d.ad.isEmpty || d.gram <= 0 || d.gram > 5000)) {
      setState(() => _hata = 'Her satıra ad ve 1–5000 arası gram yazın.');
      return;
    }
    setState(() {
      _kaydediliyor = true;
      _hata = '';
    });
    try {
      final v = await widget.api.daralarKaydet([for (final d in liste) HsDara(ad: d.ad, gram: d.gram, urunId: d.urunId)]);
      if (!mounted) return;
      context.bildir2('Dara listesi kaydedildi', 'Tüm kasalarda geçerli.');
      Navigator.pop<List<HsDara>>(context, v);
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = hsHataMetni(e));
    } finally {
      if (mounted) setState(() => _kaydediliyor = false);
    }
  }

  /// web .dr-bas / .dr-satir ızgarası: 1.4fr 70px 1.6fr 36px, aralık 6.
  Widget _izgara(List<Widget> c) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Expanded(flex: 14, child: c[0]),
      const SizedBox(width: 6),
      SizedBox(width: 70, child: c[1]),
      const SizedBox(width: 6),
      Expanded(flex: 16, child: c[2]),
      const SizedBox(width: 6),
      SizedBox(width: 36, child: c[3]),
    ],
  );

  Widget _satir(int i) {
    final s = _s[i];
    final ids = {for (final u in widget.ambalaj) u.id};
    final secim = Container(
      height: 40,
      padding: const EdgeInsets.only(left: 10, right: 6),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Renk.cizgi, width: 1.5),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int?>(
          value: ids.contains(s.urunId) ? s.urunId : null,
          isExpanded: true,
          isDense: true,
          icon: Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: Renk.yazi),
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(fontSize: 14, color: Renk.yazi),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('— Stoktan düşmesin —', overflow: TextOverflow.ellipsis)),
            for (final u in widget.ambalaj) DropdownMenuItem<int?>(value: u.id, child: Text(u.ad, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => s.urunId = v),
        ),
      ),
    );
    final sil = IconButton(
      tooltip: 'Satırı sil',
      padding: EdgeInsets.zero,
      onPressed: () => setState(() {
        final x = _s.removeAt(i);
        x.ad.dispose();
        x.gram.dispose();
      }),
      icon: Icon(Icons.delete_outline_rounded, size: 17, color: Renk.hata),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _izgara([
        hsGiris(s.ad, yukseklik: 40, yaziBoyu: 14, kose: 9, kenar: 1.5, ipucu: 'örn. Kese kâğıdı (küçük)', enCok: 40),
        hsGiris(s.gram, yukseklik: 40, yaziBoyu: 14, kose: 9, kenar: 1.5, ipucu: '5', tur: TextInputType.number, bicim: [FilteringTextInputFormatter.digitsOnly], enCok: 4),
        secim,
        sil,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    TextStyle bas() => TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.ikinci);
    return hsGovde(
      icerik: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              style: TextStyle(fontSize: 13, height: 1.45, color: Renk.ikinci),
              children: [
                const TextSpan(text: 'Elle yazılan ağırlıktan ve teraziden seçilen dara düşülür; fişe ve etikete yazılır. '),
                TextSpan(
                  text: 'Ambalaj ürünü',
                  style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi),
                ),
                const TextSpan(text: ' seçerseniz her tartılı satışta o üründen 1 adet stoktan düşer.'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _izgara([Text('Ad', style: bas()), Text('Gram', style: bas()), Text('Ambalaj ürünü (stoktan düşer)', style: bas()), const SizedBox()]),
          const SizedBox(height: 6),
          for (var i = 0; i < _s.length; i++) _satir(i),
          if (_s.length < 12)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Dokun(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => setState(() => _s.add(_DaraSatir('', '', null))),
                  child: HsKesikKenar(
                    kalinlik: 1.5,
                    kose: 9,
                    kesik: 4,
                    bosluk: 3,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_rounded, size: 15, color: Renk.marka),
                          const SizedBox(width: 5),
                          Text('Dara ekle', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.marka)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (widget.ambalaj.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Kese kâğıdını stoktan düşmek için önce "Kese kâğıdı" adında stok takipli bir ürün ekleyin (fiyatı 0 olabilir).',
                style: TextStyle(fontSize: 12, color: Renk.ikinci),
              ),
            ),
          if (_hata.isNotEmpty) hsHataYazi(_hata),
        ],
      ),
      alt: [
        hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false),
        hsAltDugme(_kaydediliyor ? 'Kaydediliyor…' : 'Kaydet', _kaydediliyor ? null : _kaydet),
      ],
    );
  }
}
