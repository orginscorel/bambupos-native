// KASADAN ÜRÜN EKLE / DÜZENLE (web UrunFormu.vue birebir).
//  - Görsel: telefonda/tablette kamerayla çek ya da dosyadan seç (1000 px, %85).
//  - Satış şekli Adet | Tartılı (kg); tartılıda fiyat kilo fiyatıdır ve terazi
//    etiket barkodu (27/28/29 + PLU + gram) için Terazi PLU kodu alanı açılır.
//  - Reyon: listeden seç ya da yeni yaz (yoksa açılır).
//  - Barkod alanına okuyucuyla okutulabilir (Enter formu göndermez).
import 'dart:io' show Platform;
import 'dart:typed_data' show Uint8List;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../tezgah_pencereleri.dart' show tezgahPencere;
import '../urun_gorseli.dart';
import 'hs_api.dart';
import 'hs_modeller.dart';
import 'hs_ortak.dart';

/// Yeni ürün ([urun] null) ya da düzenleme. Kaydedilen ürünü döndürür.
Future<HsUrun?> hsUrunFormu(
  BuildContext context, {
  required HsApi api,
  HsUrun? urun,
  String barkod = '',
  required List<({int id, String ad})> reyonlar,
  int? varsayilanKat,
  required bool fiyatYetki,
}) => tezgahPencere<HsUrun>(
  context,
  baslik: urun == null ? 'Yeni ürün' : 'Ürünü düzenle',
  altBaslik: urun?.ad,
  genislik: 760,
  govde: (_) => _UrunFormu(api: api, urun: urun, barkod: barkod, reyonlar: reyonlar, varsayilanKat: varsayilanKat, fiyatYetki: fiyatYetki),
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
  });
  final HsApi api;
  final HsUrun? urun;
  final String barkod;
  final List<({int id, String ad})> reyonlar;
  final int? varsayilanKat;
  final bool fiyatYetki;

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
  late final List<_Ek> _ekler = [for (final e in _u?.ekBarkodlar ?? const <HsEkBarkod>[]) _Ek(e.barkod, e.carpan)];

  Uint8List? _yeniGorsel;
  bool _gorselSil = false;
  bool _kaydediliyor = false;
  Map<String, String> _hatalar = {};

  static bool get _mobil => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void dispose() {
    for (final c in [_ad, _fiyat, _alis, _barkod, _kod, _yeniReyon, _stok]) {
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
      if (b.isEmpty) return;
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

  /* ───────── çizim ───────── */

  Widget _ipucu(String t, {Color? renk}) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      t,
      style: TextStyle(fontSize: 12, color: renk ?? Renk.soluk, fontWeight: renk == null ? FontWeight.w400 : FontWeight.w600),
    ),
  );

  Widget _hata(String k) => _hatalar[k] == null ? const SizedBox.shrink() : _ipucu(_hatalar[k]!, renk: Renk.hata);

  Widget _alan(String etiket, Widget icerik, {List<Widget> alt = const []}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        etiket,
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.ikinci),
      ),
      const SizedBox(height: 5),
      icerik,
      ...alt,
    ],
  );

  InputDecoration _dek({String? ipucu, String? sonEk, Widget? sonIkon}) =>
      InputDecoration(isDense: true, hintText: ipucu, suffixText: sonEk, suffixIcon: sonIkon, counterText: '', border: const OutlineInputBorder());

  Widget _sekilDugmesi(bool tartili, IconData ikon, String ad, String alt) {
    final sec = _tartili == tartili;
    return Expanded(
      child: Material(
        color: sec ? Renk.markaAcik : Renk.yuzey,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: sec ? Renk.marka : Renk.cizgi, width: sec ? 1.6 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _tartili = tartili),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Column(
              children: [
                Icon(ikon, size: 20, color: sec ? Renk.marka : Renk.ikinci),
                const SizedBox(height: 3),
                Text(
                  ad,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: sec ? Renk.marka : Renk.yazi),
                ),
                Text(
                  alt,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Renk.soluk),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _gorselBolumu() {
    Widget kucukDugme(IconData i, String t, VoidCallback b, {bool sil = false}) => OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        foregroundColor: sil ? Renk.hata : null,
        visualDensity: VisualDensity.compact,
      ),
      onPressed: b,
      icon: Icon(i, size: 15),
      label: Text(t, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: 1.25,
          child: Container(
            decoration: BoxDecoration(
              color: Renk.ic,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Renk.cizgi),
            ),
            clipBehavior: Clip.antiAlias,
            child: _yeniGorsel != null
                ? Image.memory(_yeniGorsel!, fit: BoxFit.cover)
                : _mevcutGorsel != null
                ? UrunGorseli(_mevcutGorsel!)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.image_outlined, size: 34, color: Renk.soluk),
                      const SizedBox(height: 4),
                      Text(
                        'Ürün görseli',
                        style: TextStyle(fontWeight: FontWeight.w700, color: Renk.ikinci),
                      ),
                      Text(
                        'isteğe bağlı',
                        style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: Renk.soluk),
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (_mobil) kucukDugme(Icons.photo_camera_outlined, 'Fotoğraf çek', () => _gorselSec(ImageSource.camera)),
            kucukDugme(Icons.image_outlined, 'Dosyadan seç', () => _gorselSec(ImageSource.gallery)),
            if (_gorselVar) kucukDugme(Icons.delete_outline_rounded, 'Kaldır', _gorseliKaldir, sil: true),
          ],
        ),
        _hata('gorsel'),
        const SizedBox(height: 14),
        Text(
          'Nasıl satılır?',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.ikinci),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _sekilDugmesi(false, Icons.inventory_2_outlined, 'Adet', 'barkodla, tane tane'),
            const SizedBox(width: 8),
            _sekilDugmesi(true, Icons.scale_outlined, 'Tartılı (kg)', 'teraziyle, kiloyla'),
          ],
        ),
      ],
    );
  }

  List<Widget> _alanlar() {
    final kgEki = _tartili ? '₺/kg' : '₺';
    final marj = _marj;
    final fiyat = _fiyatMinor;
    final alis = hsKurusOku(_alis.text) ?? 0;
    final kdvAdlari = {'0': '%0', '1': '%1 (temel gıda)', '10': '%10', '20': '%20'};
    return [
      _alan(
        'Ürün adı *',
        TextField(
          controller: _ad,
          autofocus: true,
          maxLength: 255,
          decoration: _dek(ipucu: 'Örn. Domates, Ülker Çikolatalı Gofret 36 g'),
          onChanged: (_) => setState(() {}),
        ),
        alt: [_hata('ad')],
      ),
      _alan(
        _tartili ? 'Kilo fiyatı *' : 'Satış fiyatı *',
        TextField(
          controller: _fiyat,
          enabled: !_fiyatKilitli,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.right,
          decoration: _dek(ipucu: '0,00', sonEk: kgEki),
          onChanged: (_) => setState(() {}),
        ),
        alt: [if (_fiyatKilitli) _ipucu('Fiyat değiştirme yetkiniz yok.'), _hata('fiyat')],
      ),
      _alan(
        'Alış fiyatı (kâr için)',
        TextField(
          controller: _alis,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.right,
          decoration: _dek(ipucu: '0,00', sonEk: kgEki),
          onChanged: (_) => setState(() {}),
        ),
        alt: [
          if (marj != null)
            marj <= 0
                ? _ipucu('Zararına satış! Satış fiyatı alışın altında', renk: Renk.hata)
                : _ipucu(
                    'Kâr ${para((fiyat ?? 0) - alis)}${_tartili ? '/kg' : ''} · marj %${marj.toString().replaceAll('.', ',').replaceAll(RegExp(r',0$'), '')}${marj < 8 ? ' (düşük)' : ''}',
                    renk: marj < 8 ? Renk.uyari : Renk.basari,
                  ),
          _hata('alis'),
        ],
      ),
      _alan(
        'Barkod',
        TextField(
          controller: _barkod,
          maxLength: 64,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) {}, // okuyucunun Enter'ı formu göndermesin
          decoration: _dek(ipucu: 'Okuyucuyla okutun ya da yazın', sonIkon: const Icon(Icons.qr_code_2_rounded, size: 18)),
        ),
        alt: [_hata('barkod')],
      ),
      if (_tartili)
        _alan(
          'Terazi PLU kodu',
          TextField(
            controller: _kod,
            maxLength: 5,
            keyboardType: TextInputType.number,
            onSubmitted: (_) {},
            decoration: _dek(ipucu: 'Örn. 101'),
          ),
          alt: [_ipucu('Etiketli terazide bu ürünün kodu. Terazinin bastığı etiket okutulunca ürün ve ağırlık kendiliğinden gelir.'), _hata('kod')],
        ),
      _alan(
        'Reyon',
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _kat == '' || _kat == '__yeni' || widget.reyonlar.any((r) => '${r.id}' == _kat) ? _kat : '',
              isExpanded: true,
              decoration: _dek(),
              items: [
                const DropdownMenuItem(value: '', child: Text('Reyonsuz')),
                for (final r in widget.reyonlar)
                  DropdownMenuItem(
                    value: '${r.id}',
                    child: Text(r.ad, overflow: TextOverflow.ellipsis),
                  ),
                const DropdownMenuItem(value: '__yeni', child: Text('+ Yeni reyon…')),
              ],
              onChanged: (v) => setState(() => _kat = v ?? ''),
            ),
            if (_kat == '__yeni') ...[
              const SizedBox(height: 8),
              TextField(
                controller: _yeniReyon,
                maxLength: 80,
                decoration: _dek(ipucu: 'Reyon adı (örn. Manav)'),
              ),
            ],
          ],
        ),
        alt: [_hata('kat')],
      ),
      _alan(
        'Eldeki stok (sayım)',
        TextField(
          controller: _stok,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.right,
          decoration: _dek(ipucu: 'takip yok', sonEk: _tartili ? 'kg' : 'ad'),
        ),
        alt: [_ipucu('Saydığınız miktarı yazın; satıldıkça kendiliğinden düşer.'), _hata('stok')],
      ),
      _alan(
        'KDV',
        DropdownButtonFormField<String>(
          initialValue: _kdv,
          isExpanded: true,
          decoration: _dek(),
          items: [for (final e in kdvAdlari.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _kdv = v ?? '1'),
        ),
      ),
    ];
  }

  Widget _ekBarkodlar() => _alan(
    'Ek barkodlar / koli (aynı ürünün farklı barkodları)',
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
                  child: TextField(
                    controller: _ekler[i].barkod,
                    maxLength: 64,
                    keyboardType: TextInputType.number,
                    onSubmitted: (_) {},
                    decoration: _dek(ipucu: 'Barkod okutun'),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '×',
                  style: TextStyle(fontWeight: FontWeight.w800, color: Renk.ikinci),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: _ekler[i].carpan,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.right,
                    decoration: _dek(sonEk: 'adet'),
                  ),
                ),
                IconButton(
                  tooltip: 'Kaldır',
                  onPressed: () => setState(() => _ekler.removeAt(i).dispose()),
                  icon: Icon(Icons.delete_outline_rounded, size: 19, color: Renk.hata),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _ekler.add(_Ek('', 1))),
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Barkod ekle'),
          ),
        ),
      ],
    ),
    alt: [_ipucu('Koli barkodu için çarpanı yazın (örn. 24): okutulunca 24 adet eklenir.'), _hata('ekler')],
  );

  Widget _anahtar(bool deger, ValueChanged<bool> degis, String baslik, String alt) => SwitchListTile(
    value: deger,
    onChanged: degis,
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(baslik, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
    subtitle: Text(alt, style: TextStyle(fontSize: 12, color: Renk.soluk)),
  );

  @override
  Widget build(BuildContext context) {
    final genis = MediaQuery.sizeOf(context).width >= 700;
    final fiyat = _fiyatMinor;
    final alanlar = _alanlar();
    // Geniş ekranda alanlar iki sütun (ad tam satır), dar ekranda tek sütun.
    Widget alanIzgarasi() {
      if (!genis) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final a in alanlar) Padding(padding: const EdgeInsets.only(bottom: 12), child: a)],
        );
      }
      final satirlar = <Widget>[Padding(padding: const EdgeInsets.only(bottom: 12), child: alanlar.first)];
      for (var i = 1; i < alanlar.length; i += 2) {
        satirlar.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: alanlar[i]),
                const SizedBox(width: 12),
                Expanded(child: i + 1 < alanlar.length ? alanlar[i + 1] : const SizedBox.shrink()),
              ],
            ),
          ),
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: satirlar);
    }

    final sag = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        alanIzgarasi(),
        if (!_tartili) ...[_ekBarkodlar(), const SizedBox(height: 6)],
        _anahtar(_satista, (v) => setState(() => _satista = v), 'Satışta', 'Kapalıysa “Tükendi”.'),
        _anahtar(_hizli, (v) => setState(() => _hizli = v), 'Hızlı tuşlarda göster', 'Ekmek, su, poşet gibi sık satılanlar.'),
        if (_tartili && fiyat != null && fiyat > 0)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                Icon(Icons.scale_outlined, size: 16, color: Renk.ikinci),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(fontSize: 13, color: Renk.ikinci),
                      children: [
                        const TextSpan(text: 'Örnek: 750 g = '),
                        TextSpan(
                          text: para((fiyat * 0.75).round()),
                          style: TextStyle(fontWeight: FontWeight.w800, color: Renk.yazi),
                        ),
                        const TextSpan(text: ', 1,5 kg = '),
                        TextSpan(
                          text: para((fiyat * 1.5).round()),
                          style: TextStyle(fontWeight: FontWeight.w800, color: Renk.yazi),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_hatalar['genel'] != null) ...[const SizedBox(height: 10), hsUyari(_hatalar['genel']!)],
      ],
    );

    final govde = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: genis
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 230, child: _gorselBolumu()),
                const SizedBox(width: 18),
                Expanded(child: sag),
              ],
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_gorselBolumu(), const SizedBox(height: 16), sag]),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(child: govde),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Renk.cizgi)),
          ),
          child: Row(
            children: [
              Expanded(child: hsDugme('Vazgeç', _kaydediliyor ? null : () => Navigator.pop(context), ikincil: true)),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: hsDugme(_kaydediliyor ? 'Kaydediliyor…' : (_yeni ? 'Ürünü ekle' : 'Kaydet'), _kaydediliyor ? null : _kaydet, ikon: Icons.check_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
