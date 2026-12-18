import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/api.dart';
import '../core/durum.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';
import 'kabuk.dart';

/// ÜRÜN & STOK (2026-12-02) — market/bakkal/manav personeli: barkod okut,
/// fiyat değiştir, mal girişi yap, ürün yoksa oluştur. Backend: /api/v1/portal/
/// perakende/* (tip + yetki kapılı). Yalnız perakende işletmelerde görünür.
class PerakendeEkrani extends StatefulWidget {
  const PerakendeEkrani({super.key});
  @override
  State<PerakendeEkrani> createState() => _PerakendeEkraniState();
}

class _PerakendeEkraniState extends State<PerakendeEkrani> {
  final _kutu = TextEditingController();
  final _odak = FocusNode();
  Map<String, dynamic>? _yetki;
  Map<String, dynamic>? _urun; // bulunan ürün
  String? _yokKod; // bulunamayan barkod (oluşturma için)
  bool _mesgul = false;

  @override
  void initState() {
    super.initState();
    _durumYukle();
  }

  @override
  void dispose() {
    _kutu.dispose();
    _odak.dispose();
    super.dispose();
  }

  Future<void> _durumYukle() async {
    try {
      final r = await Uyg.api.get('/api/v1/portal/perakende/durum');
      if (mounted && r is Map) setState(() => _yetki = (r['yetki'] as Map?)?.cast<String, dynamic>());
    } catch (_) {/* sessiz */}
  }

  bool _y(String k) => _yetki?[k] == true;

  Future<void> _barkodCoz(String kod) async {
    kod = kod.trim();
    if (kod.isEmpty || _mesgul) return;
    _odak.unfocus();
    setState(() {
      _mesgul = true;
      _urun = null;
      _yokKod = null;
    });
    try {
      final r = await Uyg.api.get('/api/v1/portal/perakende/urun', sorgu: {'kod': kod});
      if (!mounted) return;
      setState(() => _urun = (r as Map)['urun'] != null ? (r['urun'] as Map).cast<String, dynamic>() : null);
    } on ApiHata catch (e) {
      if (!mounted) return;
      if (e.kod == 404) {
        setState(() => _yokKod = kod); // oluşturma seçeneği
      } else {
        bildir('Barkod okunamadı', mesaj: e.mesaj, tur: BildirimTur.hata);
      }
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _kameraTara() async {
    final kod = await git<String>(context, const BarkodTarayiciEkrani());
    if (kod != null && kod.isNotEmpty) {
      _kutu.text = kod;
      await _barkodCoz(kod);
    }
  }

  int? _tlToMinor(String s) {
    final t = double.tryParse(s.trim().replaceAll('.', '').replaceAll(',', '.'));
    if (t == null || t < 0) return null;
    return (t * 100).round();
  }

  Future<void> _fiyatDegistir() async {
    final u = _urun;
    if (u == null) return;
    final c = TextEditingController(text: ((u['fiyat_minor'] as num) / 100).toStringAsFixed(2).replaceAll('.', ','));
    final ok = await _girdiDialog('Fiyat değiştir', u['ad'].toString(), c, suffix: '₺', klavye: const TextInputType.numberWithOptions(decimal: true));
    if (ok != true) return;
    final minor = _tlToMinor(c.text);
    if (minor == null) {
      bildir('Geçersiz fiyat', tur: BildirimTur.hata);
      return;
    }
    await _islem(() async {
      final r = await Uyg.api.post('/api/v1/portal/perakende/fiyat', {'urun_id': u['id'], 'fiyat_minor': minor});
      _urun = ((r as Map)['urun'] as Map).cast<String, dynamic>();
      bildir('Fiyat güncellendi', mesaj: '${u['ad']} · ${paraYaz(minor)}');
    });
  }

  Future<void> _malGirisi() async {
    final u = _urun;
    if (u == null) return;
    final tartili = u['tartili'] == true;
    final c = TextEditingController();
    final ok = await _girdiDialog('Mal girişi', u['ad'].toString(), c,
        suffix: tartili ? 'kg' : 'adet', klavye: TextInputType.numberWithOptions(decimal: tartili), ipucu: tartili ? 'Örn. 12,5' : 'Örn. 24');
    if (ok != true) return;
    await _islem(() async {
      final r = await Uyg.api.post('/api/v1/portal/perakende/stok-girisi', {'urun_id': u['id'], 'miktar': c.text.trim()});
      _urun = ((r as Map)['urun'] as Map).cast<String, dynamic>();
      final stok = _urun?['stok'] as Map?;
      bildir('Mal girişi yapıldı', mesaj: stok != null ? 'Yeni stok: ${stok['miktar']} ${stok['birim']}' : null);
    });
  }

  Future<void> _urunOlustur() async {
    final kod = _yokKod;
    if (kod == null) return;
    final sonuc = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _UrunOlusturForm(barkod: kod),
    );
    if (sonuc == null) return;
    await _islem(() async {
      final r = await Uyg.api.post('/api/v1/portal/perakende/urun-olustur', sonuc);
      _urun = ((r as Map)['urun'] as Map).cast<String, dynamic>();
      _yokKod = null;
      bildir('Ürün eklendi', mesaj: _urun?['ad']?.toString());
    });
  }

  Future<void> _islem(Future<void> Function() f) async {
    if (_mesgul) return;
    setState(() => _mesgul = true);
    try {
      await f();
    } on ApiHata catch (e) {
      bildir('İşlem yapılamadı', mesaj: e.mesaj, tur: BildirimTur.hata);
    } finally {
      if (mounted) setState(() {});
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<bool?> _girdiDialog(String baslik, String alt, TextEditingController c,
      {String? suffix, String? ipucu, TextInputType? klavye}) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(baslik),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(alt, style: TextStyle(fontSize: 13, color: ctx.pa.soluk)),
          const SizedBox(height: 12),
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: klavye,
            inputFormatters: [LengthLimitingTextInputFormatter(12)],
            decoration: InputDecoration(suffixText: suffix, hintText: ipucu, border: const OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Kaydet')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return PaSayfa(
      baslik: 'Ürün & Stok',
      altBaslik: 'Barkod okut · fiyat · mal girişi',
      govde: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // Barkod girişi + kamera
          PaKart(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Barkod', style: TextStyle(fontWeight: FontWeight.w700, color: r.metin)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _kutu,
                    focusNode: _odak,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _barkodCoz,
                    decoration: const InputDecoration(hintText: 'Barkodu yaz ya da okut', border: OutlineInputBorder(), prefixIcon: Icon(Icons.qr_code_2_rounded)),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 56,
                  child: FilledButton.icon(
                    onPressed: _mesgul ? null : _kameraTara,
                    icon: const Icon(Icons.photo_camera_rounded),
                    label: const Text('Tara'),
                    style: FilledButton.styleFrom(backgroundColor: Marka.mor),
                  ),
                ),
              ]),
            ]),
          ),
          const SizedBox(height: 14),

          if (_mesgul && _urun == null && _yokKod == null)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),

          // BULUNAN ÜRÜN
          if (_urun != null) _urunKarti(r),

          // BULUNAMADI → oluştur
          if (_yokKod != null)
            PaKart(
              renk: Marka.kehribar.withValues(alpha: .08),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.info_outline_rounded, color: Marka.kehribar),
                  const SizedBox(width: 8),
                  Expanded(child: Text('$_yokKod barkodlu ürün yok', style: TextStyle(fontWeight: FontWeight.w700, color: r.metin))),
                ]),
                const SizedBox(height: 6),
                Text('Bu barkodu bir ürüne tanımlayın; sonra okutunca satışta çıkar.', style: TextStyle(fontSize: 13, color: r.soluk)),
                const SizedBox(height: 12),
                if (_y('urun_olustur'))
                  FilledButton.icon(onPressed: _mesgul ? null : _urunOlustur, icon: const Icon(Icons.add_rounded), label: const Text('Ürün oluştur'))
                else
                  Text('Ürün ekleme yetkiniz yok.', style: TextStyle(fontSize: 12.5, color: r.silik)),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _urunKarti(PaRenk r) {
    final u = _urun!;
    final stok = u['stok'] as Map?;
    return PaKart(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(u['ad'].toString(), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: r.metin)),
        if ((u['barkod'] ?? '').toString().isNotEmpty)
          Text(u['barkod'].toString(), style: TextStyle(fontSize: 13, color: r.silik)),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _kutuDeger('Fiyat', paraYaz((u['fiyat_minor'] as num)), Marka.mor)),
          const SizedBox(width: 10),
          Expanded(child: _kutuDeger('Stok', stok != null ? '${stok['miktar']} ${stok['birim']}' : 'Takip yok', Marka.zumrut)),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          if (_y('fiyat'))
            Expanded(child: OutlinedButton.icon(onPressed: _mesgul ? null : _fiyatDegistir, icon: const Icon(Icons.sell_rounded, size: 18), label: const Text('Fiyat'))),
          if (_y('fiyat') && _y('stok_girisi')) const SizedBox(width: 10),
          if (_y('stok_girisi'))
            Expanded(child: FilledButton.icon(onPressed: _mesgul ? null : _malGirisi, icon: const Icon(Icons.add_box_rounded, size: 18), label: const Text('Mal girişi'))),
        ]),
      ]),
    );
  }

  Widget _kutuDeger(String etiket, String deger, Color renk) {
    final r = context.pa;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: renk.withValues(alpha: .08), borderRadius: BorderRadius.circular(14), border: Border.all(color: renk.withValues(alpha: .2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(etiket, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: r.soluk)),
        const SizedBox(height: 2),
        Text(deger, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: renk)),
      ]),
    );
  }
}

/* ───────────── Kamera tarayıcı (Stok & Tedarik fatura kalemi de kullanır) ───────────── */
class BarkodTarayiciEkrani extends StatefulWidget {
  const BarkodTarayiciEkrani({super.key});
  @override
  State<BarkodTarayiciEkrani> createState() => _BarkodTarayiciEkraniState();
}

class _BarkodTarayiciEkraniState extends State<BarkodTarayiciEkrani> {
  final _kamera = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates);
  bool _dondu = false;

  @override
  void dispose() {
    _kamera.dispose();
    super.dispose();
  }

  void _algila(BarcodeCapture c) {
    if (_dondu) return;
    final kod = c.barcodes.isNotEmpty ? (c.barcodes.first.rawValue ?? '') : '';
    if (kod.isEmpty) return;
    _dondu = true;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(kod);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('Barkod tara'), backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: Stack(children: [
        MobileScanner(controller: _kamera, onDetect: _algila),
        Center(
          child: Container(
            width: 260,
            height: 160,
            decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(16)),
          ),
        ),
        const Positioned(
          left: 0, right: 0, bottom: 40,
          child: Text('Barkodu çerçeveye getirin', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 15)),
        ),
      ]),
    );
  }
}

/* ───────────── Yeni ürün formu ───────────── */
class _UrunOlusturForm extends StatefulWidget {
  const _UrunOlusturForm({required this.barkod});
  final String barkod;
  @override
  State<_UrunOlusturForm> createState() => _UrunOlusturFormState();
}

class _UrunOlusturFormState extends State<_UrunOlusturForm> {
  final _ad = TextEditingController();
  final _fiyat = TextEditingController();
  final _stok = TextEditingController();
  bool _tartili = false;

  @override
  void dispose() {
    _ad.dispose();
    _fiyat.dispose();
    _stok.dispose();
    super.dispose();
  }

  void _kaydet() {
    final ad = _ad.text.trim();
    final t = double.tryParse(_fiyat.text.trim().replaceAll('.', '').replaceAll(',', '.'));
    if (ad.isEmpty || t == null) {
      bildir('Ad ve fiyat gerekli', tur: BildirimTur.hata);
      return;
    }
    Navigator.of(context).pop(<String, dynamic>{
      'ad': ad,
      'fiyat_minor': (t * 100).round(),
      'barkod': widget.barkod,
      'tartili': _tartili,
      if (_stok.text.trim().isNotEmpty) 'stok': _stok.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final alt = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + alt),
      decoration: BoxDecoration(color: r.zemin, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 16), decoration: BoxDecoration(color: r.kenar, borderRadius: BorderRadius.circular(2)), alignment: Alignment.center),
        Text('Yeni ürün', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: r.metin)),
        Text('Barkod: ${widget.barkod}', style: TextStyle(fontSize: 13, color: r.silik)),
        const SizedBox(height: 14),
        TextField(controller: _ad, autofocus: true, decoration: const InputDecoration(labelText: 'Ürün adı', border: OutlineInputBorder())),
        const SizedBox(height: 10),
        TextField(controller: _fiyat, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Satış fiyatı', suffixText: '₺', border: OutlineInputBorder())),
        const SizedBox(height: 10),
        TextField(controller: _stok, keyboardType: TextInputType.numberWithOptions(decimal: _tartili), decoration: InputDecoration(labelText: 'Başlangıç stok (isteğe bağlı)', suffixText: _tartili ? 'kg' : 'adet', border: const OutlineInputBorder())),
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _tartili,
          onChanged: (v) => setState(() => _tartili = v),
          title: Text('Tartılı (kg)', style: TextStyle(color: r.metin)),
          subtitle: Text('Terazi ile gramajlı satılır', style: TextStyle(fontSize: 12.5, color: r.silik)),
        ),
        const SizedBox(height: 8),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: _kaydet, style: FilledButton.styleFrom(backgroundColor: Marka.mor, padding: const EdgeInsets.symmetric(vertical: 14)), child: const Text('Ürünü oluştur'))),
      ]),
    );
  }
}
