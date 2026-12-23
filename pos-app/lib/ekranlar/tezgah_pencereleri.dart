// Tezgâh pencereleri — web Panel/Tezgah/Index.vue'deki modallarin birebir karşılığı:
//   • Ürünü düzenle (uf-p): görsel (fotoğraf çek / dosyadan / kaldır), Satışta/Tükendi,
//     ad, kategori, boy fiyatları (−5 / +5, "eski"), bu ürünün ek ürünleri.
//   • Ek ürünler (ek-p): şurup/süt/shot… fiyat + satışta, arama, grup süzgeci.
//   • Fiş ve etiket önizlemesi (on-p): fiş, barista fişi, bardak etiketleri + bas.
//   • Kâğıt görünümleri (kagit fis / hzr / etk) — örnek ve gerçek önizlemede ortak.
import 'dart:convert' show base64Decode, jsonEncode;
import 'dart:io' show Platform;
import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart' show FormData, MultipartFile;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../app/hareket.dart';
import 'package:image_picker/image_picker.dart';

import '../app/tema.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/modeller.dart';
import 'ortak.dart';
import 'urun_gorseli.dart';
import '../app/dokun.dart';

/* ───────── ortak: web .tzp merkez penceresi ───────── */

/// Web `.tzp-k`: ortada, köşe 20, başlık (+ alt satır) · gövde · alt çubuk.
/// Dar ekranda tam ekran.
Future<T?> tezgahPencere<T>(
  BuildContext context, {
  required String baslik,
  String? altBaslik,
  double genislik = 940,
  bool yukseklikDolu = false,
  required Widget Function(BuildContext) govde,
  Widget Function(BuildContext)? alt,
  bool kapatilabilir = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: kapatilabilir,
    barrierLabel: baslik,
    barrierColor: const Color(0x8C0F172A),
    transitionDuration: Hareket.sure(const Duration(milliseconds: 140)),
    pageBuilder: (ctx, _, _) {
      final g = MediaQuery.sizeOf(ctx);
      final dar = g.width < 700;
      final kutu = Material(
        color: Renk.yuzey,
        borderRadius: dar ? null : BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: dar,
          bottom: dar,
          child: Column(mainAxisSize: yukseklikDolu || dar ? MainAxisSize.max : MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(baslik, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Renk.yazi)),
                    if (altBaslik != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(altBaslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: Renk.soluk)),
                      ),
                  ]),
                ),
                IconButton(tooltip: 'Kapat', onPressed: () => Navigator.pop(ctx), icon: Icon(Icons.close_rounded, size: 22, color: Renk.soluk)),
              ]),
            ),
            if (yukseklikDolu || dar) Expanded(child: govde(ctx)) else Flexible(child: govde(ctx)),
            if (alt != null)
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
                child: alt(ctx),
              ),
          ]),
        ),
      );
      if (dar) return kutu;
      // web .tzp-k gölgesi: 0 30px 60px -20px rgb(0 0 0 / .45)
      final golgeli = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 60, spreadRadius: -20, offset: Offset(0, 30))],
        ),
        child: kutu,
      );
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: genislik, maxHeight: g.height - 24),
            child: yukseklikDolu ? SizedBox(height: g.height - 24, child: golgeli) : golgeli,
          ),
        ),
      );
    },
    transitionBuilder: (_, a, _, c) => pencereGecisi(a, c, (a, c) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .98, end: 1.0).animate(a), child: c),
    )),
  );
}

/// Web paraYaz: 18500 → "185", 18550 → "185,5".
String paraYaz(int m) {
  final s = (m / 100).toString();
  return (s.endsWith('.0') ? s.substring(0, s.length - 2) : s).replaceAll('.', ',');
}

/// Web paraOku: "185,50" / "185.5" / "1.250,00" → kuruş; geçersiz → -1.
int paraOku(String t) {
  final x = t.trim().replaceAll(RegExp(r'\s|₺'), '');
  if (x.isEmpty) return -1;
  final n = x.contains(',') ? double.tryParse(x.replaceAll('.', '').replaceAll(',', '.')) : double.tryParse(x);
  if (n == null || n.isNaN || n < 0) return -1;
  return (n * 100).round();
}

/// −5 / [fiyat ₺] / +5 satırı (web .uf-fs / .ek-s ortak parçası).
class _FiyatKutusu extends StatelessWidget {
  const _FiyatKutusu({required this.c, required this.acik, required this.oyna, this.degisti = false, this.gonder, this.yukseklik = 44, this.genislik = 104});
  final TextEditingController c;
  final bool acik;
  final void Function(int) oyna;
  final bool degisti;
  final VoidCallback? gonder;
  final double yukseklik;
  final double genislik;

  @override
  Widget build(BuildContext context) {
    Widget d(String e, int fark) => SizedBox(
          width: yukseklik,
          height: yukseklik,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              foregroundColor: Renk.yazi,
              side: BorderSide(color: Renk.cizgi),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: acik ? () => oyna(fark) : null,
            child: Text(e, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          ),
        );
    final kenar = OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: degisti ? Renk.marka : Renk.cizgi));
    return Row(mainAxisSize: MainAxisSize.min, children: [
      d('−5', -500),
      const SizedBox(width: 6),
      SizedBox(
        width: genislik,
        height: yukseklik,
        child: TextField(
          controller: c,
          enabled: acik,
          textAlign: TextAlign.right,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onSubmitted: gonder == null ? null : (_) => gonder!(),
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Renk.yuzey,
            suffixText: '₺',
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            border: kenar,
            enabledBorder: kenar,
            disabledBorder: kenar,
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: Renk.marka, width: 1.5)),
          ),
        ),
      ),
      const SizedBox(width: 6),
      d('+5', 500),
    ]);
  }
}

/* ───────── ÜRÜNÜ DÜZENLE (web uf-p) ───────── */

class _FiyatSatir {
  _FiyatSatir(this.varyantId, this.ad, this.eski) : c = TextEditingController(text: paraYaz(eski));
  final int? varyantId;
  final String ad;
  final int eski;
  final TextEditingController c;
  bool get degisti => paraOku(c.text) >= 0 && paraOku(c.text) != eski;
}

/// Kaydedilirse true döner. [ekAc]: "Bu ürünün ek ürünleri" satırı → Ek ürünler penceresi (grup odaklı).
Future<bool?> urunDuzenlePenceresi(
  BuildContext context, {
  required Api api,
  required Urun urun,
  required List<Kategori> kategoriler,
  required bool duzenYetkisi,
  required bool fiyatYetkisi,
  required String Function(String) adres,
  required Future<void> Function(int grupId) ekAc,
}) {
  final anahtar = GlobalKey<_UrunFormuState>();
  return tezgahPencere<bool>(
    context,
    baslik: 'Ürünü düzenle',
    altBaslik: '${urun.ad} · değişiklik hemen kasaya yansır, fiyat geçmişine yazılır',
    genislik: 940,
    govde: (_) => _UrunFormu(key: anahtar, api: api, urun: urun, kategoriler: kategoriler, duzen: duzenYetkisi, fiyat: fiyatYetkisi, adres: adres, ekAc: ekAc),
    alt: (ctx) => _UrunFormuAlt(formu: anahtar),
  );
}

class _UrunFormu extends StatefulWidget {
  const _UrunFormu({super.key, required this.api, required this.urun, required this.kategoriler, required this.duzen, required this.fiyat, required this.adres, required this.ekAc});
  final Api api;
  final Urun urun;
  final List<Kategori> kategoriler;
  final bool duzen;
  final bool fiyat;
  final String Function(String) adres;
  final Future<void> Function(int) ekAc;

  @override
  State<_UrunFormu> createState() => _UrunFormuState();
}

class _UrunFormuState extends State<_UrunFormu> {
  late final _ad = TextEditingController(text: widget.urun.ad);
  late int? _kat = widget.urun.kategoriId;
  late bool _satista = widget.urun.mevcut;
  late final List<_FiyatSatir> _fiyatlar = widget.urun.varyantlar.isNotEmpty
      ? [for (final v in widget.urun.varyantlar) _FiyatSatir(v.id, v.ad, v.fiyat)]
      : [_FiyatSatir(null, 'Satış fiyatı', (widget.urun.ham['price_minor'] as num?)?.toInt() ?? widget.urun.fiyat)];
  late final String? _gorsel = (widget.urun.ham['image_url'] ?? widget.urun.ham['image_thumb_url']) as String?;
  Uint8List? _yeniGorsel;
  bool _sil = false;
  final kayit = ValueNotifier<bool>(false);
  String _hata = '';

  static bool get _mobil => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void dispose() {
    _ad.dispose();
    for (final f in _fiyatlar) {
      f.c.dispose();
    }
    super.dispose();
  }

  Future<void> _gorselSec(ImageSource kaynak) async {
    try {
      final x = await ImagePicker().pickImage(source: kaynak, maxWidth: 1000, maxHeight: 1000, imageQuality: 85);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (b.isEmpty || !mounted) return;
      setState(() {
        _yeniGorsel = b;
        _sil = false;
        _hata = '';
      });
    } on UnsupportedError {
      setState(() => _hata = 'Bu cihazda görsel seçimi desteklenmiyor — görseli web panelden ekleyin.');
    } catch (e) {
      setState(() => _hata = 'Görsel alınamadı: $e');
    }
  }

  Future<void> kaydet() async {
    if (kayit.value) return;
    final ad = _ad.text.trim();
    if (ad.length < 2) return setState(() => _hata = 'Ürün adını yazın.');
    for (final f in _fiyatlar) {
      if (paraOku(f.c.text) < 0) return setState(() => _hata = '${f.varyantId != null ? '${f.ad}: ' : ''}geçerli bir fiyat yazın.');
    }
    final veri = <String, dynamic>{};
    if (widget.duzen) {
      veri['ad'] = ad;
      if (_kat != null) veri['kategori_id'] = '$_kat';
      veri['satista'] = _satista ? '1' : '0';
      if (_yeniGorsel != null) {
        veri['gorsel'] = MultipartFile.fromBytes(_yeniGorsel!, filename: 'urun.jpg');
      } else if (_sil) {
        veri['gorsel_sil'] = '1';
      }
    }
    if (widget.fiyat) {
      veri['fiyatlar'] = jsonEncode([
        for (final f in _fiyatlar) {'variant_id': f.varyantId, 'price_minor': paraOku(f.c.text)},
      ]);
    }
    kayit.value = true;
    setState(() => _hata = '');
    try {
      await widget.api.post('/api/v1/tezgah/urun/${widget.urun.id}', FormData.fromMap(veri));
      if (!mounted) return;
      context.bildir2('$ad güncellendi', '');
      Navigator.pop(context, true);
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    } finally {
      kayit.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dar = MediaQuery.sizeOf(context).width < 700;
    final sol = _solSutun();
    final sag = _sagSutun();
    if (dar) {
      return ListView(padding: EdgeInsets.zero, children: [Container(color: Renk.ic, padding: const EdgeInsets.all(14), child: sol), Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 14), child: sag)]);
    }
    return SingleChildScrollView(
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            width: 260,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Renk.ic, border: Border(right: BorderSide(color: Renk.cizgi))),
            child: sol,
          ),
          Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 14), child: sag)),
        ]),
      ),
    );
  }

  Widget _solSutun() {
    final bos = _yeniGorsel == null && (_gorsel == null || _sil);
    Widget foto;
    if (_yeniGorsel != null) {
      foto = Image.memory(_yeniGorsel!, fit: BoxFit.cover);
    } else if (!bos) {
      foto = UrunGorseli(widget.adres(_gorsel!), yedek: Container(color: Renk.yuzey));
    } else {
      foto = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.image_outlined, size: 34, color: Renk.soluk),
        const SizedBox(height: 4),
        Text('Ürün görseli', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Renk.soluk)),
      ]);
    }
    Widget dugme(IconData ikon, String e, VoidCallback bas) => SizedBox(
          height: 40,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Renk.yazi,
              backgroundColor: Renk.yuzey,
              side: BorderSide(color: Renk.cizgi),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: bas,
            icon: Icon(ikon, size: 15),
            label: Text(e, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      AspectRatio(
        aspectRatio: 1,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Renk.yuzey,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Renk.cizgi, width: bos ? 2 : 1),
          ),
          child: Stack(fit: StackFit.expand, children: [
            foto,
            if (!bos && widget.duzen)
              Positioned(
                right: 8,
                top: 8,
                child: Tooltip(
                  message: 'Görseli kaldır',
                  child: Material(
                    color: const Color(0xEBFFFFFF),
                    borderRadius: BorderRadius.circular(10),
                    elevation: 2,
                    child: Dokun(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() {
                        _yeniGorsel = null;
                        _sil = true;
                      }),
                      child: SizedBox(width: 36, height: 36, child: Icon(Icons.delete_outline_rounded, size: 16, color: Renk.hata)),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
      if (widget.duzen) ...[
        const SizedBox(height: 10),
        if (_mobil) ...[dugme(Icons.photo_camera_outlined, 'Fotoğraf çek', () => _gorselSec(ImageSource.camera)), const SizedBox(height: 6)],
        dugme(Icons.image_outlined, 'Dosyadan', () => _gorselSec(ImageSource.gallery)),
      ],
      const SizedBox(height: 10),
      Material(
        color: Renk.yuzey,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Renk.cizgi)),
        child: Dokun(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.duzen ? () => setState(() => _satista = !_satista) : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              SizedBox(
                width: 20,
                height: 20,
                child: Checkbox(value: _satista, onChanged: widget.duzen ? (v) => setState(() => _satista = v ?? true) : null, activeColor: Renk.marka),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: _satista ? 'Satışta' : 'Tükendi', style: TextStyle(fontWeight: FontWeight.w700, color: _satista ? Renk.basari : Renk.hata)),
                    TextSpan(text: _satista ? ' — kasada görünür' : ' — kasada soluk, satılamaz'),
                  ]),
                  style: TextStyle(fontSize: 13, color: Renk.soluk),
                ),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _etiket(String e, [String? ek]) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: e, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Renk.yazi)),
          if (ek != null) TextSpan(text: ek, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.soluk)),
        ])),
      );

  InputDecoration _girdi() {
    final k = OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi));
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: Renk.yuzey,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      border: k,
      enabledBorder: k,
      disabledBorder: k,
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.marka, width: 1.5)),
    );
  }

  Widget _sagSutun() {
    final dar = MediaQuery.sizeOf(context).width < 700;
    final adAlani = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _etiket('Ürün adı'),
      TextField(controller: _ad, enabled: widget.duzen, maxLength: 255, style: TextStyle(fontSize: 15, color: Renk.yazi), decoration: _girdi().copyWith(counterText: '')),
    ]);
    final katAlani = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _etiket('Kategori'),
      DropdownButtonFormField<int>(
        // ignore: deprecated_member_use
        value: widget.kategoriler.any((k) => k.id == _kat) ? _kat : null,
        isExpanded: true,
        decoration: _girdi(),
        items: [for (final k in widget.kategoriler) DropdownMenuItem(value: k.id, child: Text(k.ad, overflow: TextOverflow.ellipsis))],
        onChanged: widget.duzen ? (v) => setState(() => _kat = v) : null,
      ),
    ]);
    final gruplar = widget.urun.gruplar;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (dar) ...[adAlani, const SizedBox(height: 12), katAlani] else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: adAlani), const SizedBox(width: 12), Expanded(child: katAlani)]),
      const SizedBox(height: 14),
      _etiket(_fiyatlar.length > 1 ? 'Boy fiyatları' : 'Satış fiyatı', widget.fiyat ? null : ' · fiyat değiştirme yetkiniz yok'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final f in _fiyatlar)
          AnimatedBuilder(
            animation: f.c,
            builder: (_, _) => Container(
              width: 300,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: f.degisti ? Renk.markaAcik : Renk.yuzey,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: f.degisti ? Renk.marka : Renk.cizgi),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(f.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi))),
                  _FiyatKutusu(
                    c: f.c,
                    acik: widget.fiyat,
                    degisti: f.degisti,
                    genislik: 96,
                    oyna: (d) {
                      final m = paraOku(f.c.text);
                      f.c.text = paraYaz(((m < 0 ? f.eski : m) + d).clamp(0, 100000000));
                    },
                  ),
                ]),
                if (f.degisti) Text('eski ${para(f.eski)}', textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 14),
      _etiket('Bu ürünün ek ürünleri'),
      if (gruplar.isEmpty)
        Text('Seçenek yok — tek dokunuşla sepete eklenir.', style: TextStyle(fontSize: 13, color: Renk.soluk))
      else
        for (final g in gruplar)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: Renk.yuzey,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Renk.cizgi)),
              child: Dokun(
                borderRadius: BorderRadius.circular(12),
                onTap: () => widget.ekAc(g.id),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 46),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
                    child: Row(children: [
                      Text(g.ad, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          [for (final o in g.secenekler.take(4)) o.ad + (o.fiyat > 0 ? ' +${paraYaz(o.fiyat)}' : '')].join(' · ') + (g.secenekler.length > 4 ? ' …' : ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: Renk.soluk),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 18, color: Renk.soluk),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      if (_hata.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: const Color(0xFFFEF3F2), borderRadius: BorderRadius.circular(10)),
          child: Text(_hata, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFB42318))),
        ),
    ]);
  }
}

class _UrunFormuAlt extends StatelessWidget {
  const _UrunFormuAlt({required this.formu});
  final GlobalKey<_UrunFormuState> formu;

  @override
  Widget build(BuildContext context) {
    final f = formu.currentState;
    return ValueListenableBuilder<bool>(
      valueListenable: f?.kayit ?? ValueNotifier(false),
      builder: (_, kayit, _) => Row(children: [
        SizedBox(
          height: 56,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Renk.yazi,
              side: BorderSide(color: Renk.cizgi),
              padding: const EdgeInsets.symmetric(horizontal: 22),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            ),
            onPressed: kayit ? null : () => Navigator.pop(context),
            child: const Text('Vazgeç', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: SizedBox(
            height: 56,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Renk.marka, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))),
              onPressed: kayit ? null : () => formu.currentState?.kaydet(),
              icon: const Icon(Icons.check_rounded, size: 20),
              label: Text(kayit ? 'Kaydediliyor…' : 'Kaydet', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      ]),
    );
  }
}

/* ───────── EK ÜRÜNLER (web ek-p) ───────── */

Future<void> ekUrunlerPenceresi(BuildContext context, {required Api api, int? odak, required bool fiyatYetkisi, required bool duzenYetkisi, VoidCallback? degisti}) =>
    tezgahPencere<void>(
      context,
      baslik: 'Ek ürünler',
      altBaslik: 'Şurup, süt, ekstra shot, sos… fiyatı tüm ürünlerde geçerli. Biten ek ürünü kapatın.',
      genislik: 980,
      yukseklikDolu: true,
      govde: (_) => _EkUrunler(api: api, odak: odak, fiyat: fiyatYetkisi, duzen: duzenYetkisi, degisti: degisti),
    );

class _EkSecenek {
  _EkSecenek(Map m)
      : id = (m['id'] as num).toInt(),
        ad = '${m['ad'] ?? ''}',
        fiyat = (m['fiyat_minor'] as num?)?.toInt() ?? 0,
        aktif = m['aktif'] != false {
    c = TextEditingController(text: paraYaz(fiyat));
  }
  final int id;
  final String ad;
  int fiyat;
  bool aktif;
  late final TextEditingController c;
  bool kayit = false;
  bool get degisti => paraOku(c.text) >= 0 && paraOku(c.text) != fiyat;
}

class _EkGrup {
  _EkGrup(Map m)
      : id = (m['id'] as num).toInt(),
        ad = '${m['ad'] ?? ''}',
        urunler = [for (final u in (m['urunler'] as List? ?? const [])) '$u'],
        secenekler = [for (final o in (m['secenekler'] as List? ?? const [])) _EkSecenek(o as Map)];
  final int id;
  final String ad;
  final List<String> urunler;
  final List<_EkSecenek> secenekler;
}

class _EkUrunler extends StatefulWidget {
  const _EkUrunler({required this.api, this.odak, required this.fiyat, required this.duzen, this.degisti});
  final Api api;
  final int? odak;
  final bool fiyat;
  final bool duzen;
  final VoidCallback? degisti;
  @override
  State<_EkUrunler> createState() => _EkUrunlerState();
}

class _EkUrunlerState extends State<_EkUrunler> {
  bool _yukleniyor = true;
  List<_EkGrup> _gruplar = const [];
  late int? _odak = widget.odak;
  final _ara = TextEditingController();

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  @override
  void dispose() {
    _ara.dispose();
    super.dispose();
  }

  Future<void> _yukle() async {
    try {
      final r = (await widget.api.get('/api/v1/tezgah/ekler') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() => _gruplar = [for (final g in (r['gruplar'] as List? ?? const [])) _EkGrup(g as Map)]);
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Ek ürünler yüklenemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  Future<void> _kaydet(_EkSecenek o, Map<String, dynamic> govde) async {
    setState(() => o.kayit = true);
    try {
      final v = (await widget.api.post('/api/v1/tezgah/secenek/${o.id}', govde) as Map).cast<String, dynamic>();
      o.fiyat = (v['fiyat_minor'] as num?)?.toInt() ?? o.fiyat;
      o.aktif = v['aktif'] != false;
      o.c.text = paraYaz(o.fiyat);
      if (mounted) {
        context.bildir2(govde.containsKey('aktif') ? '${o.ad} ${o.aktif ? 'satışa açıldı' : 'kapatıldı (tükendi)'}' : '${o.ad}: +${para(o.fiyat)}', '');
      }
      widget.degisti?.call();
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Kaydedilemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => o.kayit = false);
    }
  }

  void _fiyatKaydet(_EkSecenek o) {
    final m = paraOku(o.c.text);
    if (m < 0) {
      context.bildir2('Geçerli bir fiyat yazın.', '', hata: true);
      return;
    }
    if (m != o.fiyat) _kaydet(o, {'fiyat_minor': m});
  }

  List<_EkGrup> get _gorunen {
    final q = _ara.text.trim().toLowerCase();
    final g0 = _odak != null ? _gruplar.where((g) => g.id == _odak).toList() : _gruplar;
    if (q.isEmpty) return g0;
    return [
      for (final g in g0)
        if (g.ad.toLowerCase().contains(q)) g else if (g.secenekler.any((o) => o.ad.toLowerCase().contains(q))) _EkGrupSuz(g, q),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final gorunen = _gorunen;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 42,
            child: TextField(
              controller: _ara,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Renk.ic,
                hintText: 'Ara (vanilya, yulaf…)',
                prefixIcon: Icon(Icons.search_rounded, size: 17, color: Renk.soluk),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              SecimHapi(etiket: 'Tümü', secili: _odak == null, bas: () => setState(() => _odak = null)),
              for (final g in _gruplar) Padding(padding: const EdgeInsets.only(left: 6), child: SecimHapi(etiket: g.ad, secili: _odak == g.id, bas: () => setState(() => _odak = g.id))),
            ]),
          ),
        ]),
      ),
      Expanded(
        child: _yukleniyor
            ? Center(child: Text('Yükleniyor…', style: TextStyle(color: Renk.soluk)))
            : gorunen.isEmpty
                ? Center(child: Text('Ek ürün yok.', style: TextStyle(color: Renk.soluk)))
                : LayoutBuilder(builder: (_, k) {
                    final n = (k.maxWidth / 430).floor().clamp(1, 3);
                    final gen = (k.maxWidth - 28 - (n - 1) * 10) / n;
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Wrap(spacing: 10, runSpacing: 10, children: [for (final g in gorunen) SizedBox(width: gen, child: _grup(g))]),
                    );
                  }),
      ),
    ]);
  }

  Widget _grup(_EkGrup g) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.cizgi)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(g.ad, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi)),
          if (g.urunler.isNotEmpty)
            Text('${g.urunler.length} üründe: ${g.urunler.take(3).join(', ')}${g.urunler.length > 3 ? ' …' : ''}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.soluk)),
          const SizedBox(height: 6),
          for (final o in g.secenekler) Padding(padding: const EdgeInsets.only(bottom: 5), child: _secenek(o)),
        ]),
      );

  Widget _secenek(_EkSecenek o) => AnimatedBuilder(
        animation: o.c,
        builder: (_, _) => Row(children: [
          Expanded(
            child: Text(o.ad,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: o.aktif ? Renk.yazi : Renk.soluk, decoration: o.aktif ? null : TextDecoration.lineThrough)),
          ),
          _FiyatKutusu(
            c: o.c,
            acik: widget.fiyat,
            degisti: o.degisti,
            yukseklik: 40,
            genislik: 88,
            gonder: () => _fiyatKaydet(o),
            oyna: (d) {
              final m = paraOku(o.c.text);
              o.c.text = paraYaz(((m < 0 ? o.fiyat : m) + d).clamp(0, 100000000));
            },
          ),
          const SizedBox(width: 5),
          SizedBox(
            width: 70,
            height: 40,
            child: FilledButton(
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                backgroundColor: Renk.marka,
                disabledBackgroundColor: Renk.ic,
                disabledForegroundColor: Renk.soluk,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: !o.degisti || o.kayit ? null : () => _fiyatKaydet(o),
              child: const Text('Kaydet', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            ),
          ),
          const SizedBox(width: 5),
          SizedBox(
            width: 70,
            height: 40,
            child: Tooltip(
              message: o.aktif ? 'Bitti — kapat' : 'Yeniden satışa aç',
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: o.aktif ? const Color(0xFF15803D) : const Color(0xFFB42318),
                  backgroundColor: o.aktif ? const Color(0xFFECFDF3) : const Color(0xFFFEF3F2),
                  side: BorderSide(color: o.aktif ? const Color(0xFFABEFC6) : const Color(0xFFFECDCA)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: !widget.duzen || o.kayit ? null : () => _kaydet(o, {'aktif': !o.aktif}),
                child: Text(o.aktif ? 'Satışta' : 'Bitti', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ]),
      );
}

/// Aramada grubun yalnız eşleşen seçenekleri.
class _EkGrupSuz extends _EkGrup {
  _EkGrupSuz(_EkGrup g, String q)
      : super({'id': g.id, 'ad': g.ad, 'urunler': g.urunler, 'secenekler': const []}) {
    secenekler.addAll(g.secenekler.where((o) => o.ad.toLowerCase().contains(q)));
  }
}

/* ───────── KÂĞIT GÖRÜNÜMLERİ (web .kagit) ───────── */

const _kagitYazi = TextStyle(fontFamily: 'monospace', fontFamilyFallback: ['Consolas', 'Menlo', 'Courier New'], fontSize: 12.5, height: 1.4, color: Color(0xFF111111));
const _kagitKucuk = TextStyle(fontSize: 11.5, color: Color(0xFF374151));

class _Kagit extends StatelessWidget {
  const _Kagit({required this.genislik, required this.cocuklar, this.ortala = false, this.kenarli = false});
  final double genislik;
  final List<Widget> cocuklar;
  final bool ortala;
  final bool kenarli;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxWidth: genislik),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: kenarli ? BorderRadius.circular(6) : null,
            border: kenarli ? Border.all(color: const Color(0xFFD1D5DB)) : null,
            boxShadow: const [BoxShadow(color: Color(0xFFE5E7EB), offset: Offset(0, 1)), BoxShadow(color: Color(0x59000000), blurRadius: 24, spreadRadius: -14, offset: Offset(0, 10))],
          ),
          child: DefaultTextStyle(
            style: _kagitYazi,
            textAlign: ortala ? TextAlign.center : TextAlign.start,
            child: Column(crossAxisAlignment: ortala ? CrossAxisAlignment.center : CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: cocuklar),
          ),
        ),
      );
}

class _Kesik extends StatelessWidget {
  const _Kesik();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: LayoutBuilder(
          builder: (_, k) => Row(children: [
            for (var i = 0; i < (k.maxWidth / 6).floor(); i++) Container(width: 3, height: 1, margin: const EdgeInsets.only(right: 3), color: const Color(0xFF9CA3AF)),
          ]),
        ),
      );
}

Widget _sr(String a, String b, {bool buyuk = false}) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Text(a, textAlign: TextAlign.left, style: buyuk ? const TextStyle(fontSize: 15, fontWeight: FontWeight.w800) : null)),
      const SizedBox(width: 10),
      Text(b, style: buyuk ? const TextStyle(fontSize: 15, fontWeight: FontWeight.w800) : null),
    ]);

/// Web .kagit.fis — receiptData: business, branch, title, time, lines[{name,amount}],
/// totals[{label,value,big}], payments[{label,value}], footer[].
class FisKagidi extends StatelessWidget {
  const FisKagidi(this.v, {super.key});
  final Map v;

  @override
  Widget build(BuildContext context) {
    List<Map> l(String k) => (v[k] as List? ?? const []).whereType<Map>().toList();
    final odemeler = l('payments');
    final altlar = [for (final f in (v['footer'] as List? ?? const [])) '$f'];
    return _Kagit(genislik: 300, ortala: true, cocuklar: [
      Text('${v['business'] ?? ''}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      if ('${v['branch'] ?? ''}'.isNotEmpty) Text('${v['branch']}', style: _kagitKucuk),
      Text('${v['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
      Text('${v['time'] ?? ''}', style: _kagitKucuk),
      if ((v['staff'] ?? '').toString().isNotEmpty) Text('Personel: ${v['staff']}', style: _kagitKucuk),
      const _Kesik(),
      for (final x in l('lines')) _sr('${x['name'] ?? ''}', '${x['amount'] ?? ''}'),
      const _Kesik(),
      for (final x in l('totals')) _sr('${x['label'] ?? ''}', '${x['value'] ?? ''}', buyuk: x['big'] == true),
      if (odemeler.isNotEmpty) ...[const _Kesik(), for (final x in odemeler) _sr('${x['label'] ?? ''}', '${x['value'] ?? ''}')],
      if (altlar.isNotEmpty) ...[const _Kesik(), for (final f in altlar) Text(f, style: _kagitKucuk)],
    ]);
  }
}

/// Web .kagit.hzr — kitchenTicketData: business, station, orderNo, time, destination,
/// serviceType, areaWaiter, lines[{qty,name,variant,options[],note}], note.
class HazirlikKagidi extends StatelessWidget {
  const HazirlikKagidi(this.v, {super.key});
  final Map v;

  @override
  Widget build(BuildContext context) {
    final alt = [v['serviceType'], v['areaWaiter']].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
    final no = v['orderNo'];
    return _Kagit(genislik: 270, cocuklar: [
      Text('${v['business'] ?? 'İşletme'}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
      Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(vertical: 3),
        color: const Color(0xFF111111),
        child: Text('${v['station'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
      ),
      _sr(no == null || no == 0 ? '#—' : '#$no', '${v['time'] ?? ''}'),
      Text('${v['destination'] ?? ''}', style: const TextStyle(fontSize: 18, height: 1.2, fontWeight: FontWeight.w700)),
      if (alt.isNotEmpty) Text(alt, style: _kagitKucuk),
      const _Kesik(),
      for (final x in (v['lines'] as List? ?? const []).whereType<Map>())
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              constraints: const BoxConstraints(minWidth: 30),
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(border: Border.all(color: const Color(0xFF111111), width: 2)),
              child: Text('${x['qty'] ?? 1}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${x['name'] ?? ''}${x['variant'] != null && '${x['variant']}'.isNotEmpty ? ' (${x['variant']})' : ''}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                if ((x['options'] as List? ?? const []).isNotEmpty) Text((x['options'] as List).join(' · '), style: _kagitKucuk),
                if (x['note'] != null && '${x['note']}'.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(border: Border.all(color: const Color(0xFF111111), width: 1.5)),
                    child: Text('${x['note']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
          ]),
        ),
      if (v['note'] != null && '${v['note']}'.isNotEmpty) ...[const _Kesik(), Text('Not: ${v['note']}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700))],
    ]);
  }
}

/// Web .kagit.etk — SelfEtiket: no, count, customer, name, detail, note, orderNote, business, time.
/// ÖNİZLEME = GERÇEK ÇIKTI (2026-12-15): sunucunun yazıcıya gönderdiği bilgi
/// etiketinin PNG'si (data URL), etiket oranında. Görsel yoksa [EtiketKagidi].
class EtiketGorseli extends StatelessWidget {
  const EtiketGorseli(this.dataUrl, {super.key, this.oran = 384 / 224, this.genislik = 300});
  final String dataUrl;
  final double oran;
  final double genislik;

  static Uint8List? _coz(String u) {
    final i = u.indexOf('base64,');
    if (i < 0) return null;
    try {
      return base64Decode(u.substring(i + 7));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = _coz(dataUrl);
    if (b == null) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: genislik),
      child: AspectRatio(
        aspectRatio: oran > 0 ? oran : 384 / 224,
        child: Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFD1D5DB))),
          clipBehavior: Clip.antiAlias,
          child: Image.memory(b, fit: BoxFit.contain, filterQuality: FilterQuality.medium, gaplessPlayback: true),
        ),
      ),
    );
  }
}

class EtiketKagidi extends StatelessWidget {
  const EtiketKagidi(this.v, {super.key});
  final Map v;

  bool _var(String k) => v[k] != null && '${v[k]}'.isNotEmpty;

  @override
  Widget build(BuildContext context) => _Kagit(genislik: 230, kenarli: true, cocuklar: [
        if (_var('no')) Container(
          padding: const EdgeInsets.only(bottom: 4),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF111111), width: 2))),
          child: Row(children: [
            Expanded(child: Text('${v['no'] ?? ''}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
            Text('${v['count'] ?? ''}', style: const TextStyle(fontSize: 13)),
          ]),
        ),
        if (_var('customer')) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${v['customer']}', style: const TextStyle(fontSize: 20, height: 1.15, fontWeight: FontWeight.w700))),
        Text('${v['name'] ?? ''}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        if (_var('detail')) Text('${v['detail']}', style: _kagitKucuk),
        if (_var('note')) Text('★ ${v['note']}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
        if (_var('orderNote')) Text('${v['orderNote']}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.only(top: 4),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF9CA3AF)))),
          child: Row(children: [
            Expanded(child: Text('${v['business'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF4B5563)))),
            Text('${v['time'] ?? ''}', style: const TextStyle(fontSize: 11, color: Color(0xFF4B5563))),
          ]),
        ),
      ]);
}

/// Web ornekFis / ornekHazirlik / ornekEtiket (sipariş yokken panelde gösterilen örnek).
({Map fis, Map hazirlik, Map etiket}) ornekKagitlar(String isletme, int siradaki) {
  final simdi = DateTime.now();
  String iki(int n) => n.toString().padLeft(2, '0');
  final saat = '${iki(simdi.hour)}:${iki(simdi.minute)}';
  final tarih = '${iki(simdi.day)}.${iki(simdi.month)}.${simdi.year} $saat';
  return (
    fis: {
      'business': (isletme.isEmpty ? 'İşletme' : isletme).toUpperCase(),
      'title': 'Sipariş #$siradaki · Elif',
      'time': tarih,
      'lines': [
        {'name': '1x Caffè Latte (Büyük)', 'amount': '185,00 TL'},
        {'name': '1x San Sebastian', 'amount': '210,00 TL'},
      ],
      'totals': [
        {'label': 'Ara toplam', 'value': '395,00 TL'},
        {'label': 'TOPLAM', 'value': '395,00 TL', 'big': true},
      ],
      'payments': [
        {'label': 'Nakit', 'value': '395,00 TL'},
      ],
      'footer': ['Afiyet olsun, teşekkür ederiz', 'BamBumPOS'],
    },
    hazirlik: {
      'business': isletme.isEmpty ? 'İşletme' : isletme,
      'station': 'BARİSTA',
      'orderNo': 0,
      'destination': 'Sipariş #$siradaki · Elif',
      'serviceType': 'Gel-al',
      'time': saat,
      'note': 'Al-götür',
      'lines': [
        {'qty': 2, 'name': 'Caffè Latte', 'variant': 'Büyük', 'options': ['Yulaf sütü', 'Karamel şurubu'], 'note': 'Az sıcak'},
      ],
    },
    etiket: {
      'no': 'SİPARİŞ #$siradaki',
      'customer': 'Elif',
      'name': 'Caffè Latte',
      'detail': 'Büyük · Yulaf sütü · Karamel şurubu',
      'note': 'Az sıcak',
      'orderNote': 'Al-götür',
      'count': '1/2',
      'time': saat,
      'business': isletme,
    },
  );
}

/* ───────── FİŞ + ETİKET ÖNİZLEME (bir sipariş — web on-p) ───────── */

Future<void> siparisOnizlemePenceresi(BuildContext context, {required Api api, required int id, required String baslik, String yaziciOzeti = ''}) =>
    tezgahPencere<void>(
      context,
      baslik: baslik,
      altBaslik: 'Fiş ve bardak etiketi — yazıcıdan bu şekilde çıkar',
      genislik: 1080,
      govde: (_) => _Onizleme(api: api, id: id, yaziciOzeti: yaziciOzeti),
    );

class _Onizleme extends StatefulWidget {
  const _Onizleme({required this.api, required this.id, required this.yaziciOzeti});
  final Api api;
  final int id;
  final String yaziciOzeti;
  @override
  State<_Onizleme> createState() => _OnizlemeState();
}

class _OnizlemeState extends State<_Onizleme> {
  Map? _fis;
  List<Map> _etiketler = const [];
  List<String> _etiketGorseller = const [];
  double _etiketOran = 384 / 224;
  List<Map> _hazirlik = const [];
  String _basiliyor = '';

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final v = (await widget.api.get('/api/v1/tezgah/${widget.id}/onizleme') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _fis = (v['fis'] as Map?) ?? const {};
        _etiketler = (v['etiketler'] as List? ?? const []).whereType<Map>().toList();
        _etiketGorseller = (v['etiket_gorseller'] as List? ?? const []).whereType<String>().toList();
        _etiketOran = (v['etiket_oran'] as num?)?.toDouble() ?? 384 / 224;
        _hazirlik = (v['hazirlik'] as List? ?? const []).whereType<Map>().toList();
      });
    } on ApiHata catch (e) {
      if (!mounted) return;
      context.bildir2('Önizleme alınamadı', e.mesaj, hata: true);
      Navigator.pop(context);
    }
  }

  Future<void> _bas(String tur) async {
    setState(() => _basiliyor = tur);
    try {
      final r = (await widget.api.post('/api/v1/tezgah/${widget.id}/$tur', const <String, dynamic>{}) as Map).cast<String, dynamic>();
      final n = (r['basilan'] as num?)?.toInt() ?? 0;
      if (n == 0 && r['bilgi'] != null) {
        if (mounted) context.bildir2('${r['bilgi']}', '');
        return;
      }
      if (mounted) {
        context.bildir2(
            switch (tur) {
              'etiket' => '$n etiket yazıcıya gönderildi',
              'hazirlik' => n > 1 ? '$n hazırlık yazıcısına gönderildi' : 'Barista fişi yazıcıya gönderildi',
              _ => n > 1 ? '$n yazıcıya fiş gönderildi' : 'Fiş yazıcıya gönderildi',
            },
            '');
      }
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Basılamadı', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _basiliyor = '');
    }
  }

  Widget _bolum(IconData ikon, String baslik, String? ek, List<Widget> icerik) => Column(crossAxisAlignment: CrossAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Icon(ikon, size: 17, color: Renk.yazi),
            const SizedBox(width: 7),
            Text(baslik, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
            const Spacer(),
            if (ek != null) Text(ek, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.soluk)),
          ]),
        ),
        ...icerik,
      ]);

  @override
  Widget build(BuildContext context) {
    final yuk = Text('Yükleniyor…', style: TextStyle(color: Renk.soluk));
    final fis = _bolum(Icons.receipt_long_outlined, 'Fiş', null, [if (_fis == null) yuk else FisKagidi(_fis!)]);
    final haz = _bolum(Icons.local_cafe_outlined, 'Barista fişi', _hazirlik.isNotEmpty ? '${_hazirlik.first['yazici'] ?? 'istasyon fişi'}' : 'istasyon fişi', [
      if (_fis == null)
        yuk
      else if (_hazirlik.isEmpty)
        Text('Bu siparişte hazırlanacak ürün yok (vitrin ürünü).', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Renk.soluk))
      else
        for (final h in _hazirlik) Padding(padding: const EdgeInsets.only(bottom: 10), child: HazirlikKagidi((h['veri'] as Map?) ?? const {})),
    ]);
    final etk = _bolum(Icons.local_offer_outlined, 'Bardak etiketleri', '${_etiketler.length} adet', [
      if (_fis != null && _etiketler.isEmpty)
        Text('Bu siparişte etiket basılacak ürün yok (yalnız etiketli kategoriler).', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Renk.soluk))
      else if (_etiketGorseller.isNotEmpty)
        for (final g in _etiketGorseller) Padding(padding: const EdgeInsets.only(bottom: 10), child: Center(child: EtiketGorseli(g, oran: _etiketOran)))
      else
        for (final e in _etiketler) Padding(padding: const EdgeInsets.only(bottom: 10), child: EtiketKagidi(e)),
    ]);
    final mesgul = _basiliyor.isNotEmpty || _fis == null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Flexible(
        child: Container(
          color: Renk.ic,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(builder: (_, k) {
              final n = (k.maxWidth / 268).floor().clamp(1, 3);
              final gen = (k.maxWidth - (n - 1) * 18) / n;
              return Wrap(spacing: 18, runSpacing: 18, children: [for (final b in [fis, haz, etk]) SizedBox(width: gen, child: b)]);
            }),
          ),
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, alignment: WrapAlignment.end, children: [
          if (widget.yaziciOzeti.isNotEmpty) Text(widget.yaziciOzeti, style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
            onPressed: mesgul || _hazirlik.isEmpty ? null : () => _bas('hazirlik'),
            icon: const Icon(Icons.local_cafe_outlined, size: 18),
            label: const Text('Barista fişi', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
            onPressed: mesgul ? null : () => _bas('etiket'),
            icon: const Icon(Icons.local_offer_outlined, size: 18),
            label: const Text('Etiketler', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(180, 50), backgroundColor: Renk.marka, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
            onPressed: mesgul ? null : () => _bas('fis'),
            icon: const Icon(Icons.print_outlined, size: 18),
            label: const Text('Fişi bas', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    ]);
  }
}
