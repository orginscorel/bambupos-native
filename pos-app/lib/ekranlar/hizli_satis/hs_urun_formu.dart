// KASADAN ÜRÜN EKLE / DÜZENLE (web UrunFormu.vue birebir).
//  - Görsel: telefonda/tablette kamerayla çek ya da dosyadan seç (1000 px, %85).
//  - Satış şekli Adet | Tartılı (kg); tartılıda fiyat kilo fiyatıdır ve terazi
//    etiket barkodu (27/28/29 + PLU + gram) için Terazi PLU kodu alanı açılır.
//  - Reyon: listeden seç ya da yeni yaz (yoksa açılır).
//  - Barkod alanına okuyucuyla okutulabilir (Enter formu göndermez).
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import 'hs_api.dart';
import 'hs_form.dart';
import 'hs_gorsel.dart';
import 'hs_modeller.dart';
import 'hs_ortak.dart';
import '../../app/dokun.dart';

/// Yeni ürün ([urun] null) ya da düzenleme. Kaydedilen ürünü döndürür.
Future<HsUrun?> hsUrunFormu(
  BuildContext context, {
  required HsApi api,
  HsUrun? urun,
  String barkod = '',
  required List<({int id, String ad})> reyonlar,
  int? varsayilanKat,
  required bool fiyatYetki,
  List<String> isaretler = const [],
  bool porsiyon = false,
}) => hsPencere<HsUrun>(
  context,
  baslik: urun == null ? 'Yeni ürün' : 'Ürünü düzenle',
  genislik: HsBoy.xl,
  ust: true,
  govde: (_) => _UrunFormu(api: api, urun: urun, barkod: barkod, reyonlar: reyonlar, varsayilanKat: varsayilanKat, fiyatYetki: fiyatYetki, isaretler: isaretler, porsiyon: porsiyon),
);

class _Ek {
  _Ek(String barkod, int carpan) : barkod = TextEditingController(text: barkod), carpan = TextEditingController(text: '$carpan');
  final TextEditingController barkod;
  final TextEditingController carpan;
  void dispose() {
    barkod.dispose();
    carpan.dispose();
  }
}

class _UrunFormu extends StatefulWidget {
  const _UrunFormu({
    required this.api,
    required this.urun,
    required this.barkod,
    required this.reyonlar,
    required this.varsayilanKat,
    required this.fiyatYetki,
    this.isaretler = const [],
    this.porsiyon = false,
  });
  final HsApi api;
  final HsUrun? urun;
  final String barkod;
  final List<({int id, String ad})> reyonlar;
  final int? varsayilanKat;
  final bool fiyatYetki;

  /// İşletme türünün desteklediği +18 işaretleri (HsAyarlar.urunIsaretleri).
  final List<String> isaretler;

  /// Börekçi (HsAyarlar.porsiyon): tartılı üründe porsiyon fiyatı / gramı alanları.
  final bool porsiyon;

  @override
  State<_UrunFormu> createState() => _UrunFormuState();
}

String _tl(int? m) => m == null ? '' : hsTutarYaz(m);

class _UrunFormuState extends State<_UrunFormu> {
  HsUrun? get _u => widget.urun;
  bool get _yeni => _u == null;
  bool get _fiyatKilitli => !_yeni && !widget.fiyatYetki;

  late final _ad = TextEditingController(text: _u?.ad ?? '');
  late final _fiyat = TextEditingController(text: _u == null ? '' : _tl(_u!.fiyat));
  late final _alis = TextEditingController(text: _tl(_u?.alis));
  late final _barkod = TextEditingController(text: _u?.barkod ?? widget.barkod);
  late final _kod = TextEditingController(text: _u?.kod ?? '');
  final _yeniReyon = TextEditingController();
  late final _porsiyonFiyat = TextEditingController(text: _tl(_u?.porsiyonMinor));
  late final _porsiyonGram = TextEditingController(text: '${_u?.porsiyonGram ?? 250}');
  late final _stok = TextEditingController(
    text: _u != null && _u!.stokTakip && _u!.stok != null ? '${_u!.stok}'.replaceAll(RegExp(r'\.0$'), '').replaceAll('.', ',') : '',
  );

  /// '' = Reyonsuz, '__yeni' = yeni reyon, aksi halde id.
  late String _kat = _u != null ? (_u!.kategoriId?.toString() ?? '') : (widget.varsayilanKat?.toString() ?? '');
  late bool _tartili = _u?.tartili ?? false;
  late String _kdv = () {
    final k = _u?.kdv ?? 1;
    final s = k == k.roundToDouble() ? '${k.toInt()}' : '$k';
    return const ['0', '1', '10', '20'].contains(s) ? s : '1';
  }();
  late bool _satista = _u?.satista ?? true;
  late bool _hizli = _u?.hizli ?? false;
  late bool _tutun = _u?.tutun ?? false;
  late bool _alkol = _u?.alkol ?? false;
  late final List<_Ek> _ekler = [for (final e in _u?.ekBarkodlar ?? const <HsEkBarkod>[]) _Ek(e.barkod, e.carpan)];

  Uint8List? _yeniGorsel;
  bool _gorselSil = false;
  bool _kaydediliyor = false;
  Map<String, String> _hatalar = {};

  static bool get _mobil => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void dispose() {
    for (final c in [_ad, _fiyat, _alis, _barkod, _kod, _yeniReyon, _stok, _porsiyonFiyat, _porsiyonGram]) {
      c.dispose();
    }
    for (final e in _ekler) {
      e.dispose();
    }
    super.dispose();
  }

  String? get _mevcutGorsel => _gorselSil ? null : _u?.gorsel;
  bool get _gorselVar => _yeniGorsel != null || _mevcutGorsel != null;

  Future<void> _gorselSec(ImageSource kaynak) async {
    try {
      final x = await ImagePicker().pickImage(source: kaynak, maxWidth: 1000, maxHeight: 1000, imageQuality: 85);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (b.isEmpty || !mounted) return;
      setState(() {
        _yeniGorsel = b;
        _gorselSil = false;
        _hatalar = {..._hatalar}..remove('gorsel');
      });
    } catch (_) {
      if (mounted) setState(() => _hatalar = {..._hatalar, 'gorsel': 'Görsel alınamadı.'});
    }
  }

  void _gorseliKaldir() => setState(() {
    _yeniGorsel = null;
    _gorselSil = !_yeni;
  });

  int? get _fiyatMinor => hsKurusOku(_fiyat.text);

  /// Marj % (1 ondalık); alış yoksa null.
  double? get _marj {
    final s = _fiyatMinor;
    final a = hsKurusOku(_alis.text);
    if (s == null || s == 0 || a == null || a <= 0) return null;
    return ((s - a) / s * 1000).round() / 10;
  }

  Future<void> _kaydet() async {
    if (_kaydediliyor) return;
    final h = <String, String>{};
    if (_ad.text.trim().length < 2) h['ad'] = 'Ürün adını yazın.';
    if (_fiyatMinor == null) h['fiyat'] = 'Satış fiyatını yazın.';
    if (_alis.text.trim().isNotEmpty && hsKurusOku(_alis.text) == null) h['alis'] = 'Alış fiyatı sayı olmalı.';
    if (_stok.text.trim().isNotEmpty && !((double.tryParse(_stok.text.trim().replaceAll(',', '.')) ?? -1) >= 0)) h['stok'] = 'Stok sayı olmalı.';
    if (_kat == '__yeni' && _yeniReyon.text.trim().length < 2) h['kat'] = 'Yeni reyonun adını yazın.';
    if (_tartili && _kod.text.trim().isNotEmpty && !RegExp(r'^\d{1,5}$').hasMatch(_kod.text.trim())) h['kod'] = 'Terazi PLU kodu en fazla 5 rakam olmalı.';
    final porsiyonAcik = widget.porsiyon && _tartili;
    final pFiyat = _porsiyonFiyat.text.trim().isEmpty ? 0 : hsKurusOku(_porsiyonFiyat.text);
    final pGram = int.tryParse(_porsiyonGram.text.trim());
    if (porsiyonAcik) {
      if (pFiyat == null) {
        h['porsiyon'] = 'Porsiyon fiyatı sayı olmalı.';
      } else if (pFiyat > 0 && (pGram == null || pGram < 10 || pGram > 5000)) {
        h['porsiyonGram'] = 'Porsiyon gramı 10–5000 arası olmalı.';
      }
    }
    setState(() => _hatalar = h);
    if (h.isNotEmpty) return;

    final f = HsUrunFormu(
      ad: _ad.text.trim(),
      fiyat: _fiyatMinor!,
      alis: _alis.text.trim().isEmpty ? null : hsKurusOku(_alis.text),
      barkod: _barkod.text.trim(),
      kod: _kod.text.trim(),
      kategoriId: _kat == '' || _kat == '__yeni' ? null : int.tryParse(_kat),
      yeniReyon: _kat == '__yeni' ? _yeniReyon.text.trim() : null,
      tartili: _tartili,
      kdv: _kdv,
      satista: _satista,
      stok: _stok.text.trim().isEmpty ? null : _stok.text.trim(),
      hizli: _hizli,
      ekBarkodlar: _tartili ? const [] : [for (final e in _ekler) (barkod: e.barkod.text, carpan: (int.tryParse(e.carpan.text.trim()) ?? 1).clamp(1, 10000))],
      gorsel: _yeniGorsel,
      gorselSil: _gorselSil,
      isaretler: {
        if (widget.isaretler.contains('tutun')) 'tutun': _tutun,
        if (widget.isaretler.contains('alkol')) 'alkol': _alkol,
      },
      porsiyonMinor: porsiyonAcik ? pFiyat : null,
      porsiyonGram: porsiyonAcik && (pFiyat ?? 0) > 0 ? pGram : null,
    );
    setState(() => _kaydediliyor = true);
    try {
      final u = await widget.api.urunKaydet(f, id: _u?.id);
      if (mounted) Navigator.pop(context, u);
    } on ApiHata catch (e) {
      const alan = {
        'ad': 'ad',
        'fiyat_minor': 'fiyat',
        'alis_minor': 'alis',
        'stok': 'stok',
        'ek_barkodlar': 'ekler',
        'barkod': 'barkod',
        'kod': 'kod',
        'kategori_id': 'kat',
        'yeni_reyon': 'kat',
        'gorsel': 'gorsel',
        'image': 'gorsel',
        'porsiyon_minor': 'porsiyon',
        'porsiyon_gram': 'porsiyonGram',
      };
      final m = <String, String>{};
      final hatalar = e.govde?['errors'];
      if (hatalar is Map) {
        hatalar.forEach((k, v) => m[alan['$k'] ?? 'genel'] = v is List && v.isNotEmpty ? '${v.first}' : '$v');
      }
      if (m.isEmpty) m['genel'] = e.mesaj;
      if (mounted) setState(() => _hatalar = m);
    } finally {
      if (mounted) setState(() => _kaydediliyor = false);
    }
  }

  /* ───────── çizim (web .uf-*) ───────── */

  Widget _ipucu(String t, {Color? renk, bool kalin = false}) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      t,
      style: TextStyle(fontSize: 12, height: 1.35, color: renk ?? Renk.ikinci, fontWeight: kalin ? FontWeight.w700 : FontWeight.w400),
    ),
  );

  Widget _hata(String k) => _hatalar[k] == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(_hatalar[k]!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.hata)),
        );

  Widget _alan(String etiket, Widget icerik, {String? ek, bool zorunlu = false, List<Widget> alt = const []}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [hsAlanBasligi(etiket, ek: ek, zorunlu: zorunlu), icerik, ...alt],
  );

  Widget _ek(String t) => Padding(
    padding: const EdgeInsets.only(right: 14, left: 4),
    child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.ikinci)),
  );

  /// Sayı kutusu (.uf-sayi): sağa yaslı 18/w700 + sağda birim.
  Widget _sayiKutusu(TextEditingController c, String birim, {bool etkin = true, String ipucu = '0,00'}) => hsGiris(
    c,
    yukseklik: 48,
    yaziBoyu: 18,
    kalinlik: FontWeight.w700,
    hiza: TextAlign.right,
    ipucu: ipucu,
    etkin: etkin,
    tur: const TextInputType.numberWithOptions(decimal: true),
    sonEk: _ek(birim),
    degis: (_) => setState(() {}),
  );

  /// Web <select class="uf-in">.
  Widget _secim(String deger, Map<String, String> secenekler, ValueChanged<String> degis) => Container(
    height: 48,
    padding: const EdgeInsets.only(left: 14, right: 10),
    decoration: BoxDecoration(
      color: Renk.yuzey,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Renk.cizgi),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: secenekler.containsKey(deger) ? deger : secenekler.keys.first,
        isExpanded: true,
        icon: Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: Renk.yazi),
        style: Theme.of(context).textTheme.bodyMedium!.copyWith(fontSize: 15, color: Renk.yazi),
        items: [for (final e in secenekler.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => setState(() => degis(v ?? secenekler.keys.first)),
      ),
    ),
  );

  Widget _sekilDugmesi(bool tartili, IconData ikon, String ad, String alt) {
    final sec = _tartili == tartili;
    return Expanded(
      child: hsSecim(
        secili: sec,
        kose: 12,
        bas: () => setState(() => _tartili = tartili),
        dolgu: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: Column(
          children: [
            Icon(ikon, size: 20, color: sec ? Renk.marka : Renk.ikinci),
            const SizedBox(height: 2),
            Text(ad, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
            Text(
              alt,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w400, color: sec ? Renk.marka : Renk.ikinci),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mini(IconData i, String t, VoidCallback b, {bool sil = false}) => hsKenarliDugme(
    bas: b,
    yukseklik: 37,
    kose: 10,
    renk: sil ? Renk.hata : Renk.yazi,
    dolgu: const EdgeInsets.symmetric(horizontal: 10),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(i, size: 15),
        const SizedBox(width: 5),
        Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      ],
    ),
  );

  Widget _gorselBolumu(bool dar) {
    final bos = !_gorselVar;
    Widget foto = _yeniGorsel != null
        ? Image.memory(_yeniGorsel!, fit: BoxFit.cover)
        : _mevcutGorsel != null
        ? hsGorselCiz(_mevcutGorsel!)
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.image_outlined, size: 34, color: Renk.soluk),
              const SizedBox(height: 4),
              Text('Ürün görseli', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Renk.soluk)),
              Text('isteğe bağlı', style: TextStyle(fontSize: 12, color: Renk.soluk)),
            ],
          );
    foto = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(color: Renk.zemin, child: SizedBox.expand(child: foto)),
    );
    final cerceve = bos
        ? HsKesikKenar(kose: 16, child: foto)
        : DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: Renk.cizgi)),
            child: foto,
          );
    final dugmeler = <Widget>[
      if (_mobil) _mini(Icons.photo_camera_outlined, 'Fotoğraf çek', () => _gorselSec(ImageSource.camera)),
      _mini(Icons.image_outlined, 'Dosyadan seç', () => _gorselSec(ImageSource.gallery)),
      if (_gorselVar) _mini(Icons.delete_outline_rounded, 'Kaldır', _gorseliKaldir, sil: true),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(aspectRatio: dar ? 16 / 9 : 1, child: cerceve),
        const SizedBox(height: 10),
        // web .uf-foto-d: düğmeler eşit paylaşır, "Kaldır" doğal genişlikte
        Row(
          children: [
            for (var i = 0; i < dugmeler.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              if (_gorselVar && i == dugmeler.length - 1) dugmeler[i] else Expanded(child: dugmeler[i]),
            ],
          ],
        ),
        _hata('gorsel'),
        const SizedBox(height: 14),
        hsAlanBasligi('Nasıl satılır?'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sekilDugmesi(false, Icons.inventory_2_outlined, 'Adet', 'barkodla, tane tane'),
            const SizedBox(width: 8),
            _sekilDugmesi(true, Icons.scale_outlined, 'Tartılı (kg)', 'teraziyle, kiloyla'),
          ],
        ),
      ],
    );
  }

  /// Web .uf-ac: içi soluk kutuda onay kutusu.
  Widget _onayKutusu(bool deger, ValueChanged<bool> degis, String baslik, String alt) => Material(
    color: Renk.ic,
    borderRadius: BorderRadius.circular(12),
    child: Dokun(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => degis(!deger)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: Checkbox(
                value: deger,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                onChanged: (v) => setState(() => degis(v ?? false)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: TextStyle(fontSize: 13.5, height: 1.35, color: Renk.ikinci),
                  children: [
                    TextSpan(
                      text: baslik,
                      style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi),
                    ),
                    TextSpan(text: ' — $alt'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _ekBarkodlar() => _alan(
    'Ek barkodlar / koli',
    ek: '(aynı ürünün farklı barkodları)',
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _ekler.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: hsGiris(_ekler[i].barkod, yukseklik: 48, yaziBoyu: 15, ipucu: 'Barkod okutun', tur: TextInputType.number, enCok: 64, gonder: (_) {}),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: hsDar(context) ? 120 : 150,
                  child: hsGiris(
                    _ekler[i].carpan,
                    yukseklik: 48,
                    yaziBoyu: 15,
                    hiza: TextAlign.right,
                    tur: TextInputType.number,
                    bicim: [FilteringTextInputFormatter.digitsOnly],
                    enCok: 5,
                    onEk: Padding(
                      padding: const EdgeInsets.only(left: 12, right: 2),
                      child: Text('×', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.ikinci)),
                    ),
                    sonEk: Padding(
                      padding: const EdgeInsets.only(right: 10, left: 4),
                      child: Text('adet', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Kaldır',
                  child: hsKenarliDugme(
                    bas: () => setState(() => _ekler.removeAt(i).dispose()),
                    yukseklik: 48,
                    genislik: 37,
                    kose: 10,
                    renk: Renk.hata,
                    child: const Icon(Icons.delete_outline_rounded, size: 15),
                  ),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Dokun(
            onTap: () => setState(() => _ekler.add(_Ek('', 1))),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: 16, color: Renk.marka),
                  const SizedBox(width: 5),
                  Text('Barkod ekle', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Renk.marka)),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    alt: [_ipucu('Koli barkodu için çarpanı yazın (örn. 24): okutulunca 24 adet eklenir.'), _hata('ekler')],
  );

  /// Alanlar (web .uf-a ızgarası sırasıyla); `tam` = iki sütunu kaplar.
  List<({Widget w, bool tam})> _alanlar() {
    final birim = _tartili ? '₺/kg' : '₺';
    final marj = _marj;
    final fiyat = _fiyatMinor;
    final alis = hsKurusOku(_alis.text) ?? 0;
    return [
      (
        w: _alan(
          'Ürün adı',
          zorunlu: true,
          hsGiris(_ad, yukseklik: 48, yaziBoyu: 15, odak: true, enCok: 255, ipucu: 'Örn. Domates, Ülker Çikolatalı Gofret 36 g', degis: (_) => setState(() {})),
          alt: [_hata('ad')],
        ),
        tam: true,
      ),
      (
        w: _alan(
          _tartili ? 'Kilo fiyatı' : 'Satış fiyatı',
          zorunlu: true,
          _sayiKutusu(_fiyat, birim, etkin: !_fiyatKilitli),
          alt: [if (_fiyatKilitli) _ipucu('Fiyat değiştirme yetkiniz yok.'), _hata('fiyat')],
        ),
        tam: false,
      ),
      (
        w: _alan(
          'Alış fiyatı',
          ek: '(kâr için)',
          _sayiKutusu(_alis, birim),
          alt: [
            if (marj != null)
              marj <= 0
                  ? _ipucu('Zararına satış! Satış fiyatı alışın altında', renk: Renk.hata, kalin: true)
                  : _ipucu(
                      'Kâr ${para((fiyat ?? 0) - alis)}${_tartili ? '/kg' : ''} · marj %${marj.toString().replaceAll('.', ',').replaceAll(RegExp(r',0$'), '')}${marj < 8 ? ' (düşük)' : ''}',
                      renk: marj < 8 ? Renk.uyari : Renk.basari,
                      kalin: true,
                    ),
            _hata('alis'),
          ],
        ),
        tam: false,
      ),
      (
        w: _alan(
          'Barkod',
          hsGiris(
            _barkod,
            yukseklik: 48,
            yaziBoyu: 15,
            ipucu: 'Okuyucuyla okutun ya da yazın',
            tur: TextInputType.number,
            enCok: 64,
            gonder: (_) {}, // okuyucunun Enter'ı formu göndermesin
            sonEk: Padding(padding: const EdgeInsets.only(right: 14), child: Icon(Icons.qr_code_2_rounded, size: 18, color: Renk.soluk)),
          ),
          alt: [_hata('barkod')],
        ),
        tam: !_tartili,
      ),
      if (_tartili)
        (
          w: _alan(
            'Terazi PLU kodu',
            hsGiris(_kod, yukseklik: 48, yaziBoyu: 15, ipucu: 'Örn. 101', tur: TextInputType.number, enCok: 5, gonder: (_) {}),
            alt: [_ipucu('Etiketli terazide bu ürünün kodu. Terazinin bastığı etiket okutulunca ürün ve ağırlık kendiliğinden gelir.'), _hata('kod')],
          ),
          tam: false,
        ),
      if (widget.porsiyon && _tartili) ...[
        (
          w: _alan(
            'Porsiyon fiyatı',
            ek: '(tabak)',
            _sayiKutusu(_porsiyonFiyat, '₺', etkin: !_fiyatKilitli, ipucu: 'yok'),
            alt: [_ipucu('Boş bırakılırsa yalnız kiloyla satılır.'), _hata('porsiyon')],
          ),
          tam: false,
        ),
        (
          w: _alan(
            'Porsiyon gramı',
            hsGiris(
              _porsiyonGram,
              yukseklik: 48,
              yaziBoyu: 18,
              kalinlik: FontWeight.w700,
              hiza: TextAlign.right,
              ipucu: '250',
              tur: TextInputType.number,
              bicim: [FilteringTextInputFormatter.digitsOnly],
              enCok: 4,
              sonEk: _ek('g'),
            ),
            alt: [_ipucu('Bir porsiyonda stoktan düşen miktar.'), _hata('porsiyonGram')],
          ),
          tam: false,
        ),
      ],
      (
        w: _alan(
          'Reyon',
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _secim(_kat, {'': 'Reyonsuz', for (final r in widget.reyonlar) '${r.id}': r.ad, '__yeni': '+ Yeni reyon…'}, (v) => _kat = v),
              if (_kat == '__yeni') ...[
                const SizedBox(height: 8),
                hsGiris(_yeniReyon, yukseklik: 48, yaziBoyu: 15, enCok: 80, ipucu: 'Reyon adı (örn. Manav)', odak: true),
              ],
            ],
          ),
          alt: [_hata('kat')],
        ),
        tam: false,
      ),
      (
        w: _alan(
          'Eldeki stok',
          ek: '(sayım)',
          _sayiKutusu(_stok, _tartili ? 'kg' : 'ad', ipucu: 'takip yok'),
          alt: [_ipucu('Saydığınız miktarı yazın; satıldıkça kendiliğinden düşer.'), _hata('stok')],
        ),
        tam: false,
      ),
      (w: _alan('KDV', _secim(_kdv, const {'0': '%0', '1': '%1 (temel gıda)', '10': '%10', '20': '%20'}, (v) => _kdv = v)), tam: false),
      if (!_tartili) (w: _ekBarkodlar(), tam: true),
      (w: _onayKutusu(_satista, (v) => _satista = v, 'Satışta', 'kapalıysa “Tükendi”.'), tam: false),
      (w: _onayKutusu(_hizli, (v) => _hizli = v, 'Hızlı tuşlarda göster', 'ekmek, su, poşet gibi sık satılanlar.'), tam: false),
      if (widget.isaretler.contains('tutun')) (w: _onayKutusu(_tutun, (v) => _tutun = v, 'Tütün ürünü (+18)', 'kartta ve sepette +18 rozeti.'), tam: false),
      if (widget.isaretler.contains('alkol')) (w: _onayKutusu(_alkol, (v) => _alkol = v, 'Alkollü içecek (+18)', 'kartta ve sepette +18 rozeti.'), tam: false),
      if (_tartili && fiyat != null && fiyat > 0)
        (
          w: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Icon(Icons.scale_outlined, size: 16, color: Renk.yazi),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(fontSize: 13, color: Renk.yazi),
                      children: [
                        const TextSpan(text: 'Örnek: 750 g = '),
                        TextSpan(text: para((fiyat * 0.75).round()), style: const TextStyle(fontWeight: FontWeight.w700)),
                        const TextSpan(text: ', 1,5 kg = '),
                        TextSpan(text: para((fiyat * 1.5).round()), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          tam: true,
        ),
      if (_hatalar['genel'] != null)
        (
          w: Text(_hatalar['genel']!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.hata)),
          tam: true,
        ),
    ];
  }

  /// CSS grid otomatik yerleşimi (2 sütun, `tam` öğe kendi satırında; yarım
  /// kalan satır boş kalır). Satırdaki öğeler aynı yükseklikte (stretch).
  Widget _izgara(List<({Widget w, bool tam})> l, bool dar) {
    final satirlar = <Widget>[];
    void ekle(Widget w) => satirlar.add(Padding(padding: EdgeInsets.only(top: satirlar.isEmpty ? 0 : 14), child: w));
    if (dar) {
      for (final a in l) {
        ekle(a.w);
      }
    } else {
      Widget? bekleyen;
      void bosalt([Widget? ikinci]) {
        if (bekleyen == null) return;
        ekle(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [Expanded(child: bekleyen!), const SizedBox(width: 14), Expanded(child: ikinci ?? const SizedBox())],
            ),
          ),
        );
        bekleyen = null;
      }

      for (final a in l) {
        if (a.tam) {
          bosalt();
          ekle(a.w);
        } else if (bekleyen == null) {
          bekleyen = a.w;
        } else {
          bosalt(a.w);
        }
      }
      bosalt();
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: satirlar);
  }

  @override
  Widget build(BuildContext context) {
    final dar = MediaQuery.sizeOf(context).width < 760;
    final alanlar = _izgara(_alanlar(), dar);
    return hsGovde(
      icerik: dar
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_gorselBolumu(true), const SizedBox(height: 20), alanlar])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 260, child: _gorselBolumu(false)),
                const SizedBox(width: 20),
                Expanded(child: alanlar),
              ],
            ),
      alt: [
        hsAltDugme('Vazgeç', _kaydediliyor ? null : () => Navigator.pop(context), birincil: false, buyuk: true),
        hsAltDugme(_kaydediliyor ? 'Kaydediliyor…' : (_yeni ? 'Ürünü ekle' : 'Kaydet'), _kaydediliyor ? null : _kaydet, buyuk: true),
      ],
    );
  }
}
