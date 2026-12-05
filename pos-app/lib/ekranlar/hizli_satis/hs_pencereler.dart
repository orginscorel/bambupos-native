// HIZLI SATIŞ — küçük pencereler (web Panel/HizliSatis birebir):
//   • Barkodsuz ürün (CesitliPenceresi.vue, F6)
//   • Sepet indirimi (IndirimPenceresi.vue, F7)
//   • Kampanya kuponu (Index.vue kuponP)
//   • Fiyat sorgulama (Index.vue fiyatSor, F3)
//   • Veresiye (Index.vue veresiyeP)
//   • Dara listesi düzenleyici (Index.vue daraEd)
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../ortak.dart';
import '../tezgah_pencereleri.dart' show tezgahPencere;
import '../urun_gorseli.dart';
import 'hs_api.dart';
import 'hs_modeller.dart';
import 'hs_ortak.dart';

/// Türkçe büyük harf (i → İ, ı → I).
String hsBuyukHarf(String s) => s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

Widget _altCubuk(List<Widget> d) => Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: d);

Widget _etiket(String t) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Text(
    t,
    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk),
  ),
);

/* ═════════════ BARKODSUZ (ÇEŞİTLİ) ÜRÜN ═════════════ */

typedef HsCesitliSonuc = ({String ad, int fiyat, String kdv, int qty});

Future<HsCesitliSonuc?> hsCesitliPenceresi(BuildContext context, {required String sonKdv}) => tezgahPencere<HsCesitliSonuc>(
  context,
  baslik: 'Barkodsuz ürün sat',
  altBaslik: 'Sisteme girilmemiş ürünü fiyatıyla satın',
  genislik: 640,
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
  late String _kdv = const ['0', '1', '10', '20'].contains(widget.sonKdv) ? widget.sonKdv : '20';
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

  @override
  Widget build(BuildContext context) {
    final dar = MediaQuery.sizeOf(context).width < 640;
    final sol = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _etiket('Fiyat'),
        TextField(
          controller: _tutar,
          autofocus: true,
          textAlign: TextAlign.right,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [LengthLimitingTextInputFormatter(9)],
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          decoration: const InputDecoration(hintText: '0,00', suffixText: '₺', border: OutlineInputBorder()),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _ekle(),
        ),
        const SizedBox(height: 10),
        HsTusTakimi(
          tuslar: const ['1', '2', '3', '4', '5', '6', '7', '8', '9', ',', '0', 'sil'],
          bas: (t) => setState(() => _tutar.text = hsTusUygula(_tutar.text, t)),
        ),
      ],
    );
    final sag = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        hsKutu(_ad, 'Ürün adı (isteğe bağlı, fişte görünür)', ipucu: 'Örn. Açık lokum, Tamir bedeli', enCok: 120, gonder: (_) => _ekle()),
        const SizedBox(height: 14),
        _etiket('KDV'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final k in const ['0', '1', '10', '20']) SecimHapi(etiket: '%$k', secili: _kdv == k, bas: () => setState(() => _kdv = k)),
          ],
        ),
        const SizedBox(height: 14),
        _etiket('Adet'),
        Row(
          children: [
            IconButton.outlined(onPressed: () => setState(() => _qty = math.max(1, _qty - 1)), icon: const Icon(Icons.remove_rounded)),
            SizedBox(
              width: 56,
              child: Text(
                '$_qty',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ),
            IconButton.outlined(onPressed: () => setState(() => _qty = math.min(999, _qty + 1)), icon: const Icon(Icons.add_rounded)),
          ],
        ),
        const SizedBox(height: 14),
        HsTutarKutusu(etiket: 'Sepete eklenecek', deger: para(_minor * _qty)),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: dar
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 16), sag])
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: sol),
                      const SizedBox(width: 16),
                      Expanded(child: sag),
                    ],
                  ),
          ),
        ),
        _alt([
          hsDugme('Vazgeç', () => Navigator.pop(context), ikincil: true),
          hsDugme('Sepete ekle', _minor > 0 ? _ekle : null, ikon: Icons.add_shopping_cart_rounded),
        ]),
      ],
    );
  }
}

Widget _alt(List<Widget> d) => Builder(
  builder: (_) => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: Renk.cizgi)),
    ),
    child: _altCubuk(d),
  ),
);

/* ═════════════ SEPET İNDİRİMİ ═════════════ */

Future<({HsIndirim? indirim})?> hsIndirimPenceresi(BuildContext context, {required int taban, HsIndirim? mevcut}) => tezgahPencere<({HsIndirim? indirim})>(
  context,
  baslik: 'Sepet indirimi',
  altBaslik: 'İndirimden önce ${para(taban)}',
  genislik: 440,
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'percent', label: Text('Yüzde (%)')),
                    ButtonSegment(value: 'amount', label: Text('Tutar (₺)')),
                  ],
                  selected: {_tip},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _tip = s.first),
                ),
                if (_tip == 'percent') ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final y in const [5, 10, 15, 20]) ...[
                        Expanded(
                          child: SecimHapi(etiket: '%$y', secili: _sayi == y, bas: () => setState(() => _deger.text = '$y')),
                        ),
                        if (y != 20) const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _deger,
                  autofocus: true,
                  textAlign: TextAlign.right,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  decoration: InputDecoration(
                    hintText: _tip == 'percent' ? 'Yüzde' : '0,00',
                    suffixText: _tip == 'percent' ? '%' : '₺',
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _uygula(),
                ),
                const SizedBox(height: 10),
                hsKutu(_sebep, 'Sebep (isteğe bağlı)', ipucu: 'örn. Daimi müşteri', enCok: 120, gonder: (_) => _uygula()),
                if (_hata.isNotEmpty) ...[const SizedBox(height: 8), hsUyari(_hata)],
                const SizedBox(height: 10),
                HsTutarKutusu(etiket: 'İndirim', deger: '−${para(onizleme)}', renk: Renk.hata, buyuk: false),
                const SizedBox(height: 8),
                Text('%10 üzerindeki indirim için yönetici onayı istenir.', style: TextStyle(fontSize: 12, color: Renk.soluk)),
              ],
            ),
          ),
        ),
        _alt([
          if (widget.mevcut != null) hsDugme('İndirimi kaldır', () => Navigator.pop<({HsIndirim? indirim})>(context, (indirim: null)), ikincil: true),
          hsDugme('Vazgeç', () => Navigator.pop(context), ikincil: true),
          hsDugme('Uygula', _sayi > 0 && _hata.isEmpty ? _uygula : null),
        ]),
      ],
    );
  }
}

/* ═════════════ KUPON ═════════════ */

Future<({String? kod})?> hsKuponPenceresi(BuildContext context, {String? mevcut}) {
  final c = TextEditingController(text: mevcut ?? '');
  return tezgahPencere<({String? kod})>(
    context,
    baslik: 'Kampanya kuponu',
    genislik: 420,
    govde: (ctx) => StatefulBuilder(
      builder: (ctx, yenile) {
        void uygula() {
          final k = hsBuyukHarf(c.text.trim());
          if (k.isEmpty) return;
          Navigator.pop<({String? kod})>(ctx, (kod: k));
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: c,
                      autofocus: true,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [LengthLimitingTextInputFormatter(40)],
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1.5),
                      decoration: const InputDecoration(hintText: 'Kupon kodu — örn. HOSGELDIN', border: OutlineInputBorder()),
                      onChanged: (_) => yenile(() {}),
                      onSubmitted: (_) => uygula(),
                    ),
                    const SizedBox(height: 8),
                    Text("Kuponlar işletme yönetimi › Kampanyalar'da tanımlanır.", style: TextStyle(fontSize: 12, color: Renk.soluk)),
                  ],
                ),
              ),
            ),
            _alt([
              if (mevcut != null) hsDugme('Kuponu kaldır', () => Navigator.pop<({String? kod})>(ctx, (kod: null)), ikincil: true),
              hsDugme('Vazgeç', () => Navigator.pop(ctx), ikincil: true),
              hsDugme('Uygula', c.text.trim().isEmpty ? null : uygula),
            ]),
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
  final r = await tezgahPencere<bool>(
    context,
    baslik: 'Fiyat',
    genislik: 420,
    govde: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(16)),
                  clipBehavior: Clip.antiAlias,
                  child: urun.gorsel == null
                      ? Center(
                          child: Text(
                            urun.ad.trim().isEmpty ? '?' : hsBuyukHarf(urun.ad.trim().characters.first),
                            style: TextStyle(fontSize: 42, fontWeight: FontWeight.w800, color: Renk.soluk),
                          ),
                        )
                      : UrunGorseli(urun.gorsel!),
                ),
                const SizedBox(height: 12),
                Text(
                  urun.ad,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: para(urun.fiyat),
                        style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: Renk.marka),
                      ),
                      if (urun.birimEki.isNotEmpty)
                        TextSpan(
                          text: ' ${urun.birimEki}',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Renk.soluk),
                        ),
                    ],
                  ),
                ),
                if (yuzGram && urun.tartili && urun.fiyat > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '100 g ${para(hsYuzGramFiyat(urun.fiyat))}',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.ikinci),
                    ),
                  ),
                if (adet > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Koli: $adet adet = ${para(urun.fiyat * adet)}', style: TextStyle(fontSize: 13.5, color: Renk.ikinci)),
                  ),
                if (urun.stokTakip)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text.rich(
                      TextSpan(
                        style: TextStyle(fontSize: 13.5, color: Renk.ikinci),
                        children: [
                          const TextSpan(text: 'Kalan stok: '),
                          TextSpan(
                            text: '${_sayiYaz(urun.stok ?? 0, ondalik: urun.tartili ? 3 : 0)} ${urun.tartili ? 'kg' : 'adet'}',
                            style: TextStyle(fontWeight: FontWeight.w800, color: Renk.yazi),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (urun.barkod != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      urun.barkod!,
                      style: TextStyle(fontSize: 12, color: Renk.soluk, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
              ],
            ),
          ),
        ),
        _alt([
          hsDugme('Kapat', () => Navigator.pop(ctx, false), ikincil: true),
          hsDugme('Sepete ekle', () => Navigator.pop(ctx, true), ikon: Icons.add_shopping_cart_rounded),
        ]),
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
}) => tezgahPencere<HsVeresiyeSonuc>(
  context,
  baslik: 'Veresiyeye yaz',
  altBaslik: 'Sepet toplamı ${para(toplam)}',
  genislik: 860,
  yukseklikDolu: true,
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

  Widget _kisi(HsCari c) {
    final sec = _secili?.id == c.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: sec ? Renk.markaAcik : Renk.yuzey,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: sec ? Renk.marka : Renk.cizgi),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _secili = c),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: sec ? Renk.marka : Renk.ic,
                  child: Text(
                    c.ad.isEmpty ? '?' : hsBuyukHarf(c.ad.characters.first),
                    style: TextStyle(fontWeight: FontWeight.w800, color: sec ? Colors.white : Renk.ikinci),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.ad,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(c.tel ?? 'telefon yok', style: TextStyle(fontSize: 12, color: Renk.soluk)),
                    ],
                  ),
                ),
                Text(
                  c.bakiye > 0 ? para(c.bakiye) : 'borç yok',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c.bakiye > 0 ? Renk.hata : Renk.soluk),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sol() {
    final liste = <Widget>[
      if (!widget.listeYetki)
        hsUyari('Müşteri listesini görme yetkiniz yok. Yeni müşteri ekleyebilir ya da yöneticiye başvurabilirsiniz.', hata: false)
      else if (_yukleniyor && _liste.isEmpty)
        const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (_liste.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(
            children: [
              Text(_q.text.trim().isNotEmpty ? 'Bu aramayla müşteri yok.' : 'Henüz veresiye müşterisi yok.', style: TextStyle(color: Renk.ikinci)),
              if (widget.ekleYetki)
                TextButton(
                  onPressed: () => setState(() {
                    _yeniAcik = true;
                    _yeniAd.text = _q.text.trim();
                  }),
                  child: const Text('+ Yeni müşteri ekle'),
                ),
            ],
          ),
        )
      else
        for (final c in _liste) _kisi(c),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.listeYetki)
          TextField(
            controller: _q,
            autofocus: true,
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Müşteri adı ya da telefon',
              border: OutlineInputBorder(),
            ),
            onChanged: _araDegisti,
          ),
        const SizedBox(height: 10),
        ...liste,
        if (widget.ekleYetki) ...[
          const SizedBox(height: 6),
          if (_yeniAcik)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Yeni müşteri', style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  hsKutu(_yeniAd, 'Ad soyad', enCok: 150, degis: (_) => setState(() {}), odak: true),
                  const SizedBox(height: 8),
                  hsKutu(_yeniTel, 'Telefon', tur: TextInputType.phone, enCok: 32),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: () => setState(() => _yeniAcik = false), child: const Text('Vazgeç')),
                      const SizedBox(width: 6),
                      hsDugme(_ekleniyor ? 'Ekleniyor…' : 'Ekle', _yeniAd.text.trim().length >= 2 && !_ekleniyor ? _olustur : null, yukseklik: 40),
                    ],
                  ),
                ],
              ),
            )
          else
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => setState(() => _yeniAcik = true),
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
              label: const Text('Yeni müşteri ekle'),
            ),
        ],
      ],
    );
  }

  Widget _sag() {
    final c = _secili;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        HsTutarKutusu(etiket: 'Sepet toplamı', deger: para(widget.toplam)),
        if (widget.nakitVar) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _pesin,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            decoration: const InputDecoration(labelText: 'Peşin alınan nakit (isteğe bağlı)', hintText: '0,00', suffixText: '₺', border: OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c != null ? Renk.markaAcik : Renk.ic,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c != null ? Renk.markaKenar : Renk.cizgi),
          ),
          child: c == null
              ? Column(
                  children: [
                    Icon(Icons.person_outline_rounded, size: 26, color: Renk.soluk),
                    const SizedBox(height: 4),
                    Text('Müşteri seçin', style: TextStyle(color: Renk.ikinci)),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.ad, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    Text('hesabına yazılacak', style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
                    const SizedBox(height: 4),
                    Text(
                      para(_yazilacak),
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Renk.marka),
                    ),
                    if (c.bakiye > 0)
                      Text(
                        'Yeni toplam borç: ${para(c.bakiye + _yazilacak)}',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.hata),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dar = MediaQuery.sizeOf(context).width < 700;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hata.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: hsUyari(_hata)),
        Expanded(
          child: dar
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_sag(), const SizedBox(height: 16), _sol()]),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: _sol()),
                    ),
                    Container(width: 1, color: Renk.cizgi),
                    SizedBox(
                      width: 320,
                      child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: _sag()),
                    ),
                  ],
                ),
        ),
        _alt([
          hsDugme('Vazgeç', () => Navigator.pop(context), ikincil: true),
          hsDugme('Veresiyeye yaz', _secili != null ? _onay : null, ikon: Icons.menu_book_outlined),
        ]),
      ],
    );
  }
}

/* ═════════════ DARA LİSTESİ ═════════════ */

Future<List<HsDara>?> hsDaraPenceresi(BuildContext context, {required HsApi api, required List<HsDara> mevcut, required List<HsUrun> ambalajUrunleri}) =>
    tezgahPencere<List<HsDara>>(
      context,
      baslik: 'Dara listesi (kap / kese kâğıdı)',
      genislik: 720,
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

  Widget _satir(int i) {
    final s = _s[i];
    final dar = MediaQuery.sizeOf(context).width < 600;
    final ids = {for (final u in widget.ambalaj) u.id};
    final secim = DropdownButtonFormField<int?>(
      initialValue: ids.contains(s.urunId) ? s.urunId : null,
      isExpanded: true,
      isDense: true,
      decoration: const InputDecoration(labelText: 'Ambalaj ürünü', isDense: true, border: OutlineInputBorder()),
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('— Stoktan düşmesin —', overflow: TextOverflow.ellipsis)),
        for (final u in widget.ambalaj)
          DropdownMenuItem<int?>(
            value: u.id,
            child: Text(u.ad, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => setState(() => s.urunId = v),
    );
    final sil = IconButton(
      tooltip: 'Satırı sil',
      onPressed: () => setState(() {
        final x = _s.removeAt(i);
        x.ad.dispose();
        x.gram.dispose();
      }),
      icon: Icon(Icons.delete_outline_rounded, color: Renk.hata),
    );
    final ad = hsKutu(s.ad, 'Ad', ipucu: 'örn. Kese kâğıdı (küçük)', enCok: 40);
    final gram = TextField(
      controller: s.gram,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
      decoration: const InputDecoration(labelText: 'Gram', hintText: '5', isDense: true, suffixText: 'g', border: OutlineInputBorder()),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: dar
          ? Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Renk.cizgi),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: ad),
                      const SizedBox(width: 8),
                      SizedBox(width: 90, child: gram),
                      sil,
                    ],
                  ),
                  const SizedBox(height: 8),
                  secim,
                ],
              ),
            )
          : Row(
              children: [
                Expanded(flex: 3, child: ad),
                const SizedBox(width: 8),
                SizedBox(width: 96, child: gram),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: secim),
                sil,
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text.rich(
                TextSpan(
                  style: TextStyle(fontSize: 13, color: Renk.ikinci),
                  children: const [
                    TextSpan(text: 'Elle yazılan ağırlıktan ve teraziden seçilen dara düşülür; fişe ve etikete yazılır. '),
                    TextSpan(
                      text: 'Ambalaj ürünü',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    TextSpan(text: ' seçerseniz her tartılı satışta o üründen 1 adet stoktan düşer.'),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < _s.length; i++) _satir(i),
              if (_s.length < 12)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _s.add(_DaraSatir('', '', null))),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Dara ekle'),
                  ),
                ),
              if (widget.ambalaj.isEmpty)
                Text(
                  'Kese kâğıdını stoktan düşmek için önce "Kese kâğıdı" adında stok takipli bir ürün ekleyin (fiyatı 0 olabilir).',
                  style: TextStyle(fontSize: 12, color: Renk.soluk),
                ),
              if (_hata.isNotEmpty) ...[const SizedBox(height: 8), hsUyari(_hata)],
            ],
          ),
        ),
      ),
      _alt([
        hsDugme('Vazgeç', () => Navigator.pop(context), ikincil: true),
        hsDugme(_kaydediliyor ? 'Kaydediliyor…' : 'Kaydet', _kaydediliyor ? null : _kaydet, ikon: Icons.check_rounded),
      ]),
    ],
  );
}
