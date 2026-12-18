import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../core/api.dart';
import '../core/durum.dart';
import '../core/tedarik.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';
import '../ortak/tedarik_ortak.dart';
import 'kabuk.dart';
import 'perakende.dart';
import 'tedarik_fatura.dart';

/* ═════════════════════════ Giriş: kaynak seçimi ═════════════════════════ */

enum FaturaKaynak { kamera, galeri, dosya, elle }

/// "Fatura ekle" akışı: kaynak panosu → (dosya) yükle + akıllı okuma →
/// kontrol formu → kaydet → fatura detayı. Kaydedilen faturanın id'sini döner.
Future<int?> faturaEkleBaslat(BuildContext context) async {
  if (!Tedarik.yaz) return null;
  final k = await faturaKaynakSec(context);
  if (k == null || !context.mounted) return null;
  String? yol;
  String? ad;
  if (k != FaturaKaynak.elle) {
    final d = await _dosyaAl(k);
    if (d == null || !context.mounted) return null;
    (yol, ad) = d;
  }
  if (!context.mounted) return null;
  final id = await git<int>(context, FaturaEkleEkrani(dosyaYolu: yol, dosyaAdi: ad));
  if (id != null && context.mounted) unawaited(git(context, FaturaDetayEkrani(id: id)));
  return id;
}

/// Kaynak panosu: Fotoğraf çek / Galeriden / Dosya seç / Elle gir.
Future<FaturaKaynak?> faturaKaynakSec(BuildContext context) {
  final okuma = Tedarik.okuma;
  final alt = okuma ? 'Fotoğrafını çek ya da dosyasını seç; tedarikçi, tutar ve kalemler otomatik dolsun.' : 'Belgeyi ekleyip bilgileri kendin girebilirsin.';
  return panoAc<FaturaKaynak>(
    context,
    baslik: 'Fatura ekle',
    alt: alt,
    icerik: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (okuma) const _AkilliOkumaSeridi(),
      if (okuma) const SizedBox(height: 12),
      SatirGrubu([
        Satir(
          ikon: Icons.photo_camera_rounded,
          baslik: 'Fotoğraf çek',
          alt: 'Faturanın tamamı kadraja girsin',
          grad: true,
          onTap: () => Navigator.pop(ctx, FaturaKaynak.kamera),
        ),
        Satir(
          ikon: Icons.photo_library_rounded,
          baslik: 'Galeriden seç',
          alt: 'Telefondaki fatura fotoğrafı',
          ikonZemin: const Color(0xFFE0F2FE),
          ikonRenk: const Color(0xFF0284C7),
          onTap: () => Navigator.pop(ctx, FaturaKaynak.galeri),
        ),
        Satir(
          ikon: Icons.picture_as_pdf_rounded,
          baslik: 'Dosya seç',
          alt: 'PDF, XML ya da görsel · en çok ${Tedarik.enCokMb} MB',
          ikonZemin: const Color(0xFFFFE4E6),
          ikonRenk: Marka.gul,
          onTap: () => Navigator.pop(ctx, FaturaKaynak.dosya),
        ),
      ]),
      const SizedBox(height: 12),
      SatirGrubu([
        Satir(
          ikon: Icons.edit_note_rounded,
          baslik: 'Elle gir',
          alt: 'Belgesiz, bilgileri yazarak kaydet',
          ikonZemin: const Color(0xFFF1EAFE),
          ikonRenk: const Color(0xFF7C3AED),
          onTap: () => Navigator.pop(ctx, FaturaKaynak.elle),
        ),
      ]),
    ]),
  );
}

class _AkilliOkumaSeridi extends StatelessWidget {
  const _AkilliOkumaSeridi();
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: r.birincilYumusak,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: r.birincil.withValues(alpha: .16)),
      ),
      child: Row(children: [
        ShaderMask(
          shaderCallback: (b) => Marka.grad.createShader(b),
          child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text('Akıllı okuma açık · belge işletmenin sunucusunda okunur, birkaç saniye sürer.',
              style: TextStyle(color: r.soluk, fontSize: 12.5, fontWeight: FontWeight.w500, height: 1.35)),
        ),
      ]),
    );
  }
}

/// Seçilen kaynaktan dosya yolu + adı. Boyut sınırı burada denetlenir.
Future<(String, String)?> _dosyaAl(FaturaKaynak k) async {
  try {
    String? yol;
    String? ad;
    if (k == FaturaKaynak.kamera || k == FaturaKaynak.galeri) {
      // Okuma için yeterli çözünürlük (2400 px) ama yükleme hafif kalsın.
      final x = await ImagePicker().pickImage(
        source: k == FaturaKaynak.kamera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 85,
      );
      if (x == null) return null;
      yol = x.path;
      ad = x.name;
    } else {
      final f = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic', 'xml'],
        dialogTitle: 'Fatura dosyası seç',
      );
      if (f == null) return null;
      ad = f.name;
      yol = f.path;
      if (yol == null) {
        // Bazı sağlayıcılar (bulut) yerel yol vermez: geçici dosyaya kopyala.
        final dizin = await getTemporaryDirectory();
        final hedef = File('${dizin.path}${Platform.pathSeparator}${DateTime.now().millisecondsSinceEpoch}_${f.name}');
        await hedef.writeAsBytes(await f.readAsBytes(), flush: true);
        yol = hedef.path;
      }
    }
    final boyut = await File(yol).length();
    if (boyut > Tedarik.enCokMb * 1024 * 1024) {
      bildir('Dosya çok büyük', mesaj: 'En çok ${Tedarik.enCokMb} MB yüklenebilir.', tur: BildirimTur.hata);
      return null;
    }
    return (yol, ad);
  } on PlatformException catch (e) {
    bildir(
      k == FaturaKaynak.kamera ? 'Kamera açılamadı' : k == FaturaKaynak.galeri ? 'Galeri açılamadı' : 'Dosya açılamadı',
      mesaj: e.code.contains('denied') ? 'Ayarlardan uygulamaya izin ver.' : e.message,
      tur: BildirimTur.hata,
    );
    return null;
  } catch (_) {
    bildir('Dosya okunamadı', tur: BildirimTur.hata);
    return null;
  }
}

/* ═════════════════════════ Fatura ekle ekranı ═════════════════════════ */

enum _Asama { yukleniyor, okunuyor, form }

/// Form satırı (stok kalemi).
class _Kalem {
  _Kalem({this.secim, String miktar = '', String fiyat = '', String kdv = '', this.ocrAd, String yeniAd = ''})
      : miktar = TextEditingController(text: miktar),
        fiyat = TextEditingController(text: fiyat),
        kdv = TextEditingController(text: kdv),
        yeniAd = TextEditingController(text: yeniAd);

  /// Seçilen kalem (form › secim öğesi) ya da {'v':'y'} (yeni stok kalemi). null = seçilmedi.
  Map<String, dynamic>? secim;
  final TextEditingController miktar;
  final TextEditingController fiyat;
  final TextEditingController kdv;
  final TextEditingController yeniAd;
  String yeniBirim = 'adet';
  int birimNo = 0;
  /// Belgedeki ad (eşleşmediyse kullanıcıya ipucu).
  final String? ocrAd;
  final anahtar = UniqueKey();

  bool get yeni => secim?['v'] == 'y';

  List<Map<String, dynamic>> get birimler {
    final b = haritaListesi(secim?['b']);
    return b.isEmpty ? [{'ad': secim?['birim']?.toString() ?? 'adet', 'c': 1}] : b;
  }

  double get carpan {
    if (yeni) return 1;
    final b = birimler;
    final c = (b[birimNo.clamp(0, b.length - 1)]['c'] as num?)?.toDouble() ?? 1;
    return c <= 0 ? 1 : c;
  }

  String get birimAd => yeni ? yeniBirim : birimler[birimNo.clamp(0, birimler.length - 1)]['ad']?.toString() ?? '';

  /// Ana birim adı (çarpanı 1 olan).
  String get anaBirim {
    if (yeni) return yeniBirim;
    final b = birimler.firstWhere((e) => ((e['c'] as num?) ?? 1) == 1, orElse: () => birimler.first);
    return b['ad']?.toString() ?? '';
  }

  double? get tutar {
    final m = sayiOku(miktar.text);
    final f = sayiOku(fiyat.text);
    return m == null || f == null ? null : m * f;
  }

  void dispose() {
    miktar.dispose();
    fiyat.dispose();
    kdv.dispose();
    yeniAd.dispose();
  }
}

class FaturaEkleEkrani extends StatefulWidget {
  const FaturaEkleEkrani({super.key, this.dosyaYolu, this.dosyaAdi});
  final String? dosyaYolu;
  final String? dosyaAdi;
  @override
  State<FaturaEkleEkrani> createState() => _FaturaEkleEkraniState();
}

class _FaturaEkleEkraniState extends State<FaturaEkleEkrani> {
  late _Asama _asama = widget.dosyaYolu == null ? _Asama.form : _Asama.yukleniyor;

  // Okuma
  int? _belgeId;
  String _okumaDurum = 'kuyrukta';
  int? _sira;
  Map<String, dynamic>? _sonuc;
  String? _okumaMesaji; // okunamadı / motor kapalı
  Timer? _yoklama;
  int _yoklamaSayi = 0;

  // Form verisi
  Map<String, dynamic>? _form;
  ApiHata? _formHata;
  final _tedarikciler = <Map<String, dynamic>>[];
  bool _tedarikciYeni = false;

  // Alanlar
  int? _tedarikciId;
  String _tur = 'fatura';
  final _no = TextEditingController();
  DateTime _tarih = DateTime.now();
  DateTime? _vade;
  bool _vadeOtomatik = true;
  final _toplam = TextEditingController();
  bool _kdvDahil = true;
  final _not = TextEditingController();
  bool _odendi = false;
  String _odemeSekli = 'cash';
  bool _stok = false;
  int? _depo;
  final _kalemler = <_Kalem>[];

  Map<String, String> _hatalar = {};
  String? _genelHata;
  bool _kaydediliyor = false;
  final _kaydir = ScrollController();

  @override
  void initState() {
    super.initState();
    _formYukle();
    if (widget.dosyaYolu != null) _yukle();
  }

  @override
  void dispose() {
    _yoklama?.cancel();
    _no.dispose();
    _toplam.dispose();
    _not.dispose();
    for (final k in _kalemler) {
      k.dispose();
    }
    _kaydir.dispose();
    super.dispose();
  }

  /* ───────── veri ───────── */

  Future<void> _formYukle() async {
    try {
      final r = harita(await Uyg.api.get('/api/v1/tedarik/form'));
      if (!mounted) return;
      setState(() {
        _form = r;
        _formHata = null;
        final eldeki = {for (final t in _tedarikciler) kurus(t['id'])};
        _tedarikciler.insertAll(0, haritaListesi(r['tedarikciler']).where((t) => !eldeki.contains(kurus(t['id']))));
        final bugun = tarihOku(r['bugun']);
        if (bugun != null && _sonuc?['tarih'] == null) _tarih = bugun;
        _depo ??= r['on_depo'] == null ? null : kurus(r['on_depo']);
        if (_depo == null) {
          final d = haritaListesi(r['depolar']);
          final v = d.where((e) => e['varsayilan'] == true).toList();
          if (d.isNotEmpty) _depo = kurus((v.isNotEmpty ? v.first : d.first)['id']);
        }
        if (_sonuc != null) _kalemleriEsle();
      });
    } on ApiHata catch (e) {
      if (mounted) setState(() => _formHata = e);
    }
  }

  Future<void> _yukle() async {
    try {
      final r = harita(await Uyg.api.yukle('/api/v1/tedarik/tara', 'belge', widget.dosyaYolu!));
      if (!mounted) return;
      _belgeId = r['belge_id'] == null ? null : kurus(r['belge_id']);
      final sonuc = r['sonuc'];
      if (sonuc is Map) {
        _okundu(Map<String, dynamic>.from(sonuc));
      } else if (r['bekle'] == true && _belgeId != null) {
        setState(() => _asama = _Asama.okunuyor);
        _yoklamaBaslat();
      } else {
        _formaGec(r['motor'] == false
            ? 'Belge eklendi. Akıllı okuma bu işletmede kapalı; bilgileri girin.'
            : (r['mesaj']?.toString() ?? 'Belge eklendi ama okunamadı; bilgileri girin.'));
      }
    } on ApiHata catch (e) {
      if (!mounted) return;
      bildir('Belge yüklenemedi', mesaj: e.mesaj, tur: BildirimTur.hata);
      _formaGec('Belge yüklenemedi (${e.mesaj}). Bilgileri elle girebilirsiniz.');
    }
  }

  void _yoklamaBaslat() {
    _yoklama?.cancel();
    _yoklama = Timer.periodic(const Duration(milliseconds: 1200), (_) => _yokla());
  }

  bool _yoklaniyor = false;
  Future<void> _yokla() async {
    if (_yoklaniyor || _asama != _Asama.okunuyor) return;
    _yoklaniyor = true;
    _yoklamaSayi++;
    try {
      final r = harita(await Uyg.api.get('/api/v1/tedarik/tara/$_belgeId'));
      if (!mounted || _asama != _Asama.okunuyor) return;
      final d = r['durum']?.toString() ?? '';
      if (d == 'okundu' && r['sonuc'] is Map) {
        _okundu(Map<String, dynamic>.from(r['sonuc'] as Map));
      } else if (d == 'hata' || d == 'yok') {
        _formaGec(r['mesaj']?.toString() ?? 'Belge okunamadı; bilgileri elle girin.');
      } else {
        setState(() {
          _okumaDurum = d.isEmpty ? _okumaDurum : d;
          _sira = r['sira'] == null ? null : kurus(r['sira']);
        });
        // ~90 sn'den uzun sürerse beklemeyi bırak (belge yine faturaya eklenir).
        if (_yoklamaSayi > 75) _formaGec('Okuma uzun sürdü; bilgileri elle girin. Belge faturaya eklenecek.');
      }
    } on ApiHata catch (e) {
      if (e.kod != null && e.kod! >= 400 && e.kod! < 500 && mounted) {
        _formaGec(e.mesaj);
      }
      // Bağlantı hatası: bir sonraki turda yeniden dene.
    } finally {
      _yoklaniyor = false;
    }
  }

  void _formaGec([String? mesaj]) {
    _yoklama?.cancel();
    if (!mounted) return;
    setState(() {
      _asama = _Asama.form;
      _okumaMesaji = mesaj;
    });
  }

  /// Okuma sonucunu forma döker (kullanıcı kontrol edip kaydeder).
  void _okundu(Map<String, dynamic> s) {
    _yoklama?.cancel();
    titret(1);
    setState(() {
      _sonuc = s;
      _asama = _Asama.form;
      final yeni = s['tedarikci_yeni'];
      if (yeni is Map) {
        final y = Map<String, dynamic>.from(yeni);
        if (!_tedarikciler.any((t) => kurus(t['id']) == kurus(y['id']))) {
          _tedarikciler.insert(0, {'id': y['id'], 'ad': y['ad'], 'vergi_no': y['vergi_no'], 'vade_gun': y['vade']});
        }
        _tedarikciId = kurus(y['id']);
        _tedarikciYeni = true;
      } else if (s['tedarikci_id'] != null) {
        _tedarikciId = kurus(s['tedarikci_id']);
      }
      _no.text = s['belge_no']?.toString() ?? '';
      _tarih = tarihOku(s['tarih']) ?? _tarih;
      final v = tarihOku(s['vade']);
      if (v != null) {
        _vade = v;
        _vadeOtomatik = false;
      } else {
        _vadeHesapla();
      }
      final t = s['toplam'];
      if (t is num && t > 0) _toplam.text = tlYaz(t);
      final kalemler = haritaListesi(s['kalemler']);
      _stok = kalemler.isNotEmpty;
      if (_form != null) _kalemleriEsle();
    });
  }

  List<Map<String, dynamic>> get _secim => haritaListesi(_form?['secim']);

  String _birimNormal(String b) {
    final s = b.toLowerCase().replaceAll('.', '').trim();
    return switch (s) {
      'gr' || 'gram' || 'g' => 'g',
      'kg' || 'kilo' || 'kilogram' => 'kg',
      'l' || 'lt' || 'litre' || 'ltr' => 'lt',
      'ml' || 'mililitre' => 'ml',
      'ad' || 'adt' || 'adet' || 'ade' || 'pcs' || 'c62' || 'ea' => 'adet',
      'pk' || 'paket' => 'paket',
      'kl' || 'koli' => 'koli',
      _ => s,
    };
  }

  /// OCR kalemlerini seçim listesine bağlar: item_id → "k:ID", sonra barkod.
  void _kalemleriEsle() {
    final s = _sonuc;
    if (s == null || _kalemler.isNotEmpty) return;
    final secim = _secim;
    for (final k in haritaListesi(s['kalemler'])) {
      Map<String, dynamic>? bulunan;
      final itemId = k['item_id'];
      if (itemId != null) {
        bulunan = secim.where((e) => e['v'] == 'k:${kurus(itemId)}').firstOrNull;
      }
      final barkod = k['barkod']?.toString() ?? '';
      if (bulunan == null && barkod.isNotEmpty) {
        bulunan = secim.where((e) => e['bk']?.toString() == barkod).firstOrNull;
      }
      final m = (k['miktar'] as num?)?.toDouble();
      var f = (k['birim_fiyat'] as num?)?.toDouble();
      final tutar = (k['tutar'] as num?)?.toDouble();
      if (f == null && tutar != null && m != null && m > 0) f = tutar / m;
      final satir = _Kalem(
        secim: bulunan,
        miktar: m == null ? '' : sayiYaz(m),
        fiyat: f == null ? '' : tlYaz(f),
        kdv: k['kdv'] == null ? '' : sayiYaz(k['kdv'] as num),
        ocrAd: k['ad']?.toString(),
      );
      if (bulunan != null) {
        final hedef = _birimNormal(k['birim']?.toString() ?? '');
        final i = satir.birimler.indexWhere((b) => _birimNormal(b['ad']?.toString() ?? '') == hedef);
        if (i >= 0) satir.birimNo = i;
      }
      _kalemler.add(satir);
    }
  }

  void _vadeHesapla() {
    if (!_vadeOtomatik) return;
    final t = _tedarikciler.where((e) => kurus(e['id']) == _tedarikciId).firstOrNull;
    final g = kurus(t?['vade_gun']);
    _vade = g > 0 ? _tarih.add(Duration(days: g)) : null;
  }

  Map<String, dynamic>? get _secilenTedarikci => _tedarikciler.where((e) => kurus(e['id']) == _tedarikciId).firstOrNull;

  double get _kalemToplami => _kalemler.fold<double>(0, (a, k) => a + (k.tutar ?? 0));

  /* ───────── seçiciler ───────── */

  Future<void> _tedarikciSec() async {
    FocusScope.of(context).unfocus();
    final ipucu = harita(_sonuc?['tedarikci'])['ad']?.toString();
    final t = await aramaliSec<Map<String, dynamic>>(
      context,
      baslik: 'Tedarikçi seç',
      ipucu: 'Tedarikçi ara',
      ogeler: _tedarikciler,
      ad: (t) => t['ad']?.toString() ?? '',
      alt: (t) => [
        if ((t['vergi_no']?.toString() ?? '').isNotEmpty) 'VKN ${t['vergi_no']}',
        if (kurus(t['vade_gun']) > 0) '${kurus(t['vade_gun'])} gün vade',
      ].join(' · '),
      ilkArama: _tedarikciId == null ? ipucu : null,
      ikon: (_) => Icons.storefront_rounded,
      bos: 'Tedarikçi bulunamadı. Yeni tedarikçiyi web panelinden ekleyin.',
    );
    if (t == null) return;
    setState(() {
      _tedarikciId = kurus(t['id']);
      _tedarikciYeni = false;
      _hatalar.remove('supplier_id');
      _vadeHesapla();
    });
  }

  Future<void> _kalemSec(_Kalem k) async {
    FocusScope.of(context).unfocus();
    final s = await kalemSec(context, _secim, ilkArama: k.secim == null ? k.ocrAd : null);
    if (s == null) return;
    setState(() => _uygula(k, s));
  }

  void _uygula(_Kalem k, Map<String, dynamic> s) {
    k.secim = s;
    k.birimNo = 0;
    if (s['v'] == 'y') {
      if (k.yeniAd.text.isEmpty) k.yeniAd.text = s['ad']?.toString() ?? k.ocrAd ?? '';
    } else {
      if (k.fiyat.text.isEmpty && kurus(s['f']) > 0) k.fiyat.text = tlYaz(kurus(s['f']) / 100);
      if (k.kdv.text.isEmpty && s['kdv'] != null) k.kdv.text = sayiYaz(s['kdv'] as num);
    }
    _hatalar.removeWhere((a, _) => a.startsWith('kalemler'));
  }

  Future<void> _kalemEkle({bool barkod = false}) async {
    FocusScope.of(context).unfocus();
    Map<String, dynamic>? s;
    if (barkod) {
      final kod = await git<String>(context, const BarkodTarayiciEkrani());
      if (kod == null || kod.isEmpty || !mounted) return;
      s = _secim.where((e) => e['bk']?.toString() == kod).firstOrNull;
      if (s == null) {
        bildir('Barkod eşleşmedi', mesaj: '$kod barkodlu stok kalemi yok. Listeden seçin ya da yeni kalem ekleyin.', tur: BildirimTur.uyari);
        s = await kalemSec(context, _secim);
      }
    } else {
      s = await kalemSec(context, _secim);
    }
    if (s == null || !mounted) return;
    final k = _Kalem();
    setState(() {
      _uygula(k, s!);
      _kalemler.add(k);
    });
  }

  Future<void> _tarihSec({required bool vade}) async {
    FocusScope.of(context).unfocus();
    final ilk = vade ? (_vade ?? _tarih) : _tarih;
    final d = await showDatePicker(
      context: context,
      initialDate: ilk,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
      locale: const Locale('tr', 'TR'),
      helpText: vade ? 'Vade tarihi' : 'Fatura tarihi',
    );
    if (d == null) return;
    setState(() {
      if (vade) {
        _vade = d;
        _vadeOtomatik = false;
        _hatalar.remove('vade');
      } else {
        _tarih = d;
        _hatalar.remove('tarih');
        _vadeHesapla();
      }
    });
  }

  /* ───────── kaydet ───────── */

  bool _denetle() {
    final h = <String, String>{};
    if (_tedarikciId == null) h['supplier_id'] = 'Tedarikçi seçin.';
    if (_tur != 'irsaliye' && _no.text.trim().isEmpty) h['belge_no'] = 'Belge numarasını yazın.';
    final toplam = sayiOku(_toplam.text);
    if (_toplam.text.trim().isNotEmpty && toplam == null) h['toplam'] = 'Tutarı 1.250,50 biçiminde yazın.';
    if (!_stok || _kalemler.isEmpty) {
      if (_stok) h['kalemler'] = 'En az bir kalem ekleyin ya da stok girişini kapatın.';
      if (!_stok && (toplam == null || toplam <= 0)) h['toplam'] = 'Kalemsiz faturada toplam tutar gerekli.';
    }
    if (_stok && _depo == null) h['warehouse_id'] = 'Depo seçin.';
    if (_stok) {
      for (var i = 0; i < _kalemler.length; i++) {
        final k = _kalemler[i];
        if (k.secim == null) {
          h['kalemler.$i.kalem'] = 'Bu satır için stok kalemi seçin.';
        } else if (k.yeni && k.yeniAd.text.trim().isEmpty) {
          h['kalemler.$i.yeni_ad'] = 'Yeni kalemin adını yazın.';
        }
        final m = sayiOku(k.miktar.text);
        if (m == null || m <= 0) h['kalemler.$i.miktar'] = 'Miktar girin.';
        if (k.fiyat.text.trim().isNotEmpty && sayiOku(k.fiyat.text) == null) h['kalemler.$i.fiyat'] = 'Fiyatı 40,00 biçiminde yazın.';
      }
    }
    setState(() {
      _hatalar = h;
      _genelHata = h.isEmpty ? null : 'Eksik alanları tamamlayın.';
    });
    return h.isEmpty;
  }

  Map<String, dynamic> _govde() {
    final toplam = sayiOku(_toplam.text);
    return {
      'supplier_id': _tedarikciId,
      'tur': _tur,
      'belge_no': _no.text.trim(),
      'tarih': tarihApi(_tarih),
      if (_vade != null) 'vade': tarihApi(_vade!),
      'stok_girisi': _stok,
      if (_stok) 'warehouse_id': _depo,
      if (toplam != null) 'toplam': tlYaz(toplam),
      if (_not.text.trim().isNotEmpty) 'not': _not.text.trim(),
      if (_belgeId != null) 'taranan_belge': _belgeId,
      if (Tedarik.odeme && _odendi) ...{'odendi': true, 'odeme_sekli': _odemeSekli},
      'kdv_dahil': _kdvDahil,
      if (_stok)
        'kalemler': [
          for (final k in _kalemler)
            {
              'kalem': k.yeni ? 'y' : k.secim?['v'],
              // Kullanıcı "500 g" girdiyse ana birime (kg) çevrilir: 500 × 0,001 = 0,5; fiyat da ana birime (fiyat / c).
              'miktar': sayiYaz((sayiOku(k.miktar.text) ?? 0) * k.carpan),
              'fiyat': sayiYaz((sayiOku(k.fiyat.text) ?? 0) / k.carpan),
              'kdv': k.kdv.text.trim().isEmpty ? '0' : k.kdv.text.trim(),
              if (k.yeni) 'yeni_ad': k.yeniAd.text.trim(),
              if (k.yeni) 'yeni_birim': k.yeniBirim,
            },
        ],
    };
  }

  Future<void> _kaydet() async {
    FocusScope.of(context).unfocus();
    if (_kaydediliyor) return;
    if (!_denetle()) {
      titret(1);
      _basaKaydir();
      return;
    }
    setState(() => _kaydediliyor = true);
    try {
      final r = harita(await Uyg.api.post('/api/v1/tedarik/faturalar', _govde()));
      if (!mounted) return;
      titret(2);
      bildir('Fatura kaydedildi', mesaj: r['mesaj']?.toString());
      Navigator.of(context).pop(r['id'] == null ? null : kurus(r['id']));
    } on ApiHata catch (e) {
      if (!mounted) return;
      final h = <String, String>{};
      final hatalar = e.govde?['errors'];
      if (hatalar is Map) {
        hatalar.forEach((k, v) {
          final ilk = v is List && v.isNotEmpty ? v.first.toString() : v.toString();
          h[k.toString()] = ilk;
        });
      }
      setState(() {
        _hatalar = h;
        _genelHata = e.mesaj;
        _kaydediliyor = false;
      });
      bildir('Kaydedilemedi', mesaj: e.mesaj, tur: BildirimTur.hata);
      _basaKaydir();
    }
  }

  void _basaKaydir() {
    if (_kaydir.hasClients) _kaydir.animateTo(0, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  /* ───────── çizim ───────── */

  @override
  Widget build(BuildContext context) {
    final okuyor = _asama != _Asama.form;
    return PaSayfa(
      baslik: okuyor ? 'Fatura okunuyor' : 'Fatura ekle',
      altBaslik: okuyor ? widget.dosyaAdi : (_sonuc != null ? 'Okunan bilgileri kontrol edin' : 'Alış faturası · irsaliye'),
      govde: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: Curves.easeOutCubic,
        child: okuyor ? _okumaGovde() : _formGovde(),
      ),
    );
  }

  Widget _okumaGovde() {
    final r = context.pa;
    final yuklendi = _asama == _Asama.okunuyor;
    final okunuyor = yuklendi && _okumaDurum == 'okunuyor';
    final (baslik, alt) = !yuklendi
        ? ('Belge yükleniyor', 'Güvenli bağlantıyla işletmenin sunucusuna gönderiliyor.')
        : _okumaDurum == 'kuyrukta'
            ? ('Sırada bekliyor', _sira != null && _sira! > 0 ? 'Önünde $_sira belge var, birazdan başlıyor.' : 'Okuma birazdan başlıyor.')
            : ('Fatura okunuyor', 'Tedarikçi, tarih, tutar ve kalemler çıkarılıyor. Fotoğrafta 4–6 sn sürer.');
    Widget adim(String yazi, int durum) {
      // durum: 0 bekliyor, 1 sürüyor, 2 tamam
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: durum == 2 ? const LinearGradient(colors: [Color(0xFF34D399), Color(0xFF059669)]) : null,
              color: durum == 2 ? null : (durum == 1 ? r.birincilYumusak : r.ic),
            ),
            child: durum == 2
                ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                : durum == 1
                    ? Padding(padding: const EdgeInsets.all(5), child: Yukleyici(boyut: 16, renk: r.birincil))
                    : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(yazi,
                style: TextStyle(fontSize: 14, fontWeight: durum == 1 ? FontWeight.w700 : FontWeight.w500, color: durum == 0 ? r.silik : r.metin)),
          ),
        ]),
      );
    }

    return ListView(
      key: const ValueKey('okuma'),
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(24, 30, 24, 40 + MediaQuery.paddingOf(context).bottom),
      children: [
        const Center(child: BelgeTarayiciAnimasyonu()),
        const SizedBox(height: 26),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          child: Column(key: ValueKey(baslik), children: [
            Text(baslik, textAlign: TextAlign.center, style: gosterim(22, renk: r.metin)),
            const SizedBox(height: 6),
            Text(alt, textAlign: TextAlign.center, style: TextStyle(color: r.soluk, fontSize: 13.5, height: 1.45)),
          ]),
        ),
        const SizedBox(height: 22),
        PaKart(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(children: [
            adim('Belge yüklendi', yuklendi ? 2 : 1),
            adim('Metin okunuyor', !yuklendi ? 0 : (okunuyor ? 1 : (_okumaDurum == 'kuyrukta' ? 0 : 2))),
            adim('Tedarikçi ve kalemler eşleştiriliyor', 0),
          ]),
        ),
        const SizedBox(height: 18),
        Center(
          child: PaMetinDugme(
            yazi: 'Beklemeden elle doldur',
            ikon: Icons.edit_note_rounded,
            onTap: () => _formaGec(_belgeId != null ? 'Belge faturaya eklenecek; bilgileri siz girin.' : null),
          ),
        ),
      ],
    );
  }

  Widget _formGovde() {
    final r = context.pa;
    if (_form == null && _formHata != null) {
      return Kaydir(key: const ValueKey('hata'), altBosluk: 40, children: [HataDurum(hata: _formHata!, onTekrar: _formYukle)]);
    }
    if (_form == null) {
      return Kaydir(key: const ValueKey('iskelet'), altBosluk: 40, children: const [
        Iskelet(yukseklik: 70, radius: 20),
        SizedBox(height: 12),
        Iskelet(yukseklik: 280, radius: 24),
        SizedBox(height: 12),
        Iskelet(yukseklik: 120, radius: 24),
      ]);
    }
    final depolar = haritaListesi(_form!['depolar']);
    final tedarikci = _secilenTedarikci;
    final okunanAd = harita(_sonuc?['tedarikci'])['ad']?.toString();
    final kalemToplami = _kalemToplami;
    final toplam = sayiOku(_toplam.text);
    final fark = _stok && _kalemler.isNotEmpty && toplam != null && kalemToplami > 0 ? toplam - kalemToplami : null;
    final turler = Tedarik.turler;
    const turKisa = {'fatura': 'Fatura', 'irsaliyeli_fatura': 'İrsaliyeli', 'irsaliye': 'İrsaliye'};
    final turAnahtar = turler.keys.toList();

    return GestureDetector(
      key: const ValueKey('form'),
      onTap: () => FocusScope.of(context).unfocus(),
      child: ListView(
        controller: _kaydir,
        physics: const BouncingScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(16, 20, 16, 40 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (_sonuc != null)
            _Bant(
              ikon: Icons.auto_awesome_rounded,
              grad: true,
              baslik: 'Belgeden okundu',
              yazi: [
                if (haritaListesi(_sonuc!['kalemler']).isNotEmpty) '${haritaListesi(_sonuc!['kalemler']).length} kalem',
                if (_sonuc!['toplam'] is num) paraYaz(((_sonuc!['toplam'] as num) * 100).round()),
                'Kaydetmeden önce kontrol edin',
              ].join(' · '),
              sag: _sonuc!['guven'] is num ? Rozet('%${((_sonuc!['guven'] as num) <= 1 ? (_sonuc!['guven'] as num) * 100 : _sonuc!['guven'] as num).round()} güven', Marka.zumrut) : null,
            )
          else if (_okumaMesaji != null)
            _Bant(ikon: Icons.info_outline_rounded, renk: Marka.kehribar, baslik: _belgeId != null ? 'Belge eklendi' : 'Elle giriş', yazi: _okumaMesaji!),
          if (_genelHata != null) ...[
            if (_sonuc != null || _okumaMesaji != null) const SizedBox(height: 10),
            _Bant(ikon: Icons.error_outline_rounded, renk: Marka.gul, baslik: 'Kaydedilemedi', yazi: _genelHata!),
          ],
          const SizedBox(height: 14),
          BolumKarti(
            baslik: const KartBasligi(ikon: Icons.description_rounded, baslik: 'Fatura bilgileri', alt: 'Tedarikçi, tür, numara ve tarihler', grad: true),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _SeciciAlan(
                etiket: 'Tedarikçi',
                deger: tedarikci?['ad']?.toString(),
                bosYazi: 'Tedarikçi seçin',
                ikon: Icons.storefront_rounded,
                hata: _hatalar['supplier_id'],
                ipucu: tedarikci == null && okunanAd != null && okunanAd.isNotEmpty ? 'Faturada: $okunanAd' : null,
                rozet: _tedarikciYeni ? const Rozet('Yeni eklendi', Marka.zumrut, ikon: Icons.auto_awesome_rounded) : null,
                onTap: _tedarikciSec,
              ),
              const SizedBox(height: 14),
              PaSegment(
                yukseklik: 46,
                secili: math.max(0, turAnahtar.indexOf(_tur)),
                ogeler: [for (final k in turAnahtar) turKisa[k] ?? turler[k]!],
                onSec: (i) => setState(() {
                  _tur = turAnahtar[i];
                  _hatalar.remove('tur');
                  _hatalar.remove('belge_no');
                }),
              ),
              if (_hatalar['tur'] != null) _AlanHatasi(_hatalar['tur']!),
              const SizedBox(height: 14),
              TextField(
                controller: _no,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => _hatalar.remove('belge_no'),
                decoration: InputDecoration(
                  labelText: _tur == 'irsaliye' ? 'Belge no (isteğe bağlı)' : 'Belge no',
                  prefixIcon: const Icon(Icons.tag_rounded),
                  errorText: _hatalar['belge_no'],
                ),
              ),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: _TarihAlan(etiket: 'Tarih', tarih: _tarih, hata: _hatalar['tarih'], onTap: () => _tarihSec(vade: false)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _TarihAlan(
                    etiket: 'Vade',
                    tarih: _vade,
                    bos: 'Vadesiz',
                    hata: _hatalar['vade'],
                    onTap: () => _tarihSec(vade: true),
                    onTemizle: _vade == null
                        ? null
                        : () => setState(() {
                              _vade = null;
                              _vadeOtomatik = false;
                            }),
                  ),
                ),
              ]),
              if (_vade != null && _vadeOtomatik && kurus(tedarikci?['vade_gun']) > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: Text('Vade, tedarikçinin ${kurus(tedarikci?['vade_gun'])} günlük vadesinden hesaplandı.', style: TextStyle(fontSize: 12, color: r.silik)),
                ),
            ]),
          ),
          const SizedBox(height: 14),
          BolumKarti(
            baslik: KartBasligi(
              ikon: Icons.payments_rounded,
              baslik: 'Tutar ve ödeme',
              alt: Tedarik.odeme ? 'Toplam, KDV ve peşin ödeme' : 'Toplam ve KDV',
              zemin: const Color(0xFFD1FAE5),
              renk: const Color(0xFF047857),
            ),
            govdePadding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: _toplam,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                onChanged: (_) => setState(() => _hatalar.remove('toplam')),
                style: gosterim(20, renk: r.metin),
                decoration: InputDecoration(
                  labelText: _stok && _kalemler.isNotEmpty ? 'Fatura toplamı (isteğe bağlı)' : 'Fatura toplamı',
                  hintText: '0,00',
                  prefixText: '₺ ',
                  errorText: _hatalar['toplam'],
                  helperText: fark != null && fark.abs() >= 1
                      ? 'Kalemler ${paraYaz((kalemToplami * 100).round())} · fark ${paraYaz((fark * 100).round())}'
                      : (_stok && kalemToplami > 0 ? 'Kalemler toplamı ${paraYaz((kalemToplami * 100).round())}' : null),
                  helperStyle: TextStyle(color: fark != null && fark.abs() >= 1 ? tonla(context, const Color(0xFFD97706)) : r.silik, fontWeight: FontWeight.w500),
                ),
              ),
              _AnahtarSatir(
                baslik: 'Fiyatlara KDV dahil',
                alt: _kdvDahil ? 'Birim fiyatlar KDV içerir' : 'KDV birim fiyatın üstüne eklenir',
                deger: _kdvDahil,
                onDegis: (v) => setState(() => _kdvDahil = v),
              ),
              if (Tedarik.odeme) ...[
                Divider(height: 1, color: r.kenar),
                _AnahtarSatir(
                  baslik: 'Peşin ödendi',
                  alt: _odendi ? 'Ödeme kaydı da oluşturulur' : 'Tedarikçiye borç yazılır',
                  deger: _odendi,
                  onDegis: (v) => setState(() => _odendi = v),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: !_odendi
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 4, bottom: 4),
                          child: Wrap(spacing: 8, runSpacing: 8, children: [
                            for (final e in Tedarik.odemeSekilleri.entries)
                              _Cip(yazi: e.value, secili: _odemeSekli == e.key, onTap: () => setState(() => _odemeSekli = e.key)),
                          ]),
                        ),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 14),
          BolumKarti(
            baslik: KartBasligi(
              ikon: Icons.inventory_2_rounded,
              baslik: 'Stok girişi',
              alt: _stok ? '${_kalemler.length} kalem · seçilen depoya' : 'Kapalı',
              zemin: const Color(0xFFE0F2FE),
              renk: const Color(0xFF0284C7),
            ),
            govdePadding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _AnahtarSatir(
                baslik: 'Stoğa gir',
                alt: _stok ? 'Kalemler seçilen depoya eklenir' : 'Kapalı · yalnız borç yazılır (hizmet, nakliye…)',
                deger: _stok,
                onDegis: (v) => setState(() {
                  _stok = v;
                  _hatalar.remove('kalemler');
                }),
              ),
              if (_stok && depolar.isNotEmpty) ...[
                Divider(height: 1, color: r.kenar),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Depo', style: TextStyle(color: r.soluk, fontSize: 12.5, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final d in depolar)
                        _Cip(
                          yazi: d['ad']?.toString() ?? 'Depo',
                          ikon: Icons.warehouse_rounded,
                          secili: _depo == kurus(d['id']),
                          onTap: () => setState(() {
                            _depo = kurus(d['id']);
                            _hatalar.remove('warehouse_id');
                          }),
                        ),
                    ]),
                    if (_hatalar['warehouse_id'] != null) _AlanHatasi(_hatalar['warehouse_id']!),
                  ]),
                ),
              ],
            ]),
          ),
          if (_stok) ...[
            const SizedBox(height: 12),
            for (var i = 0; i < _kalemler.length; i++)
              Padding(
                key: _kalemler[i].anahtar,
                padding: const EdgeInsets.only(bottom: 10),
                child: _KalemKarti(
                  sira: i + 1,
                  k: _kalemler[i],
                  hatalar: {
                    for (final e in _hatalar.entries)
                      if (e.key.startsWith('kalemler.$i.')) e.key.substring('kalemler.$i.'.length): e.value,
                  },
                  onSec: () => _kalemSec(_kalemler[i]),
                  onSil: () => setState(() => _kalemler.removeAt(i).dispose()),
                  onDegis: () => setState(() => _hatalar.removeWhere((a, _) => a.startsWith('kalemler.$i.'))),
                ),
              ),
            if (_hatalar['kalemler'] != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: _AlanHatasi(_hatalar['kalemler']!)),
            Row(children: [
              Expanded(child: YumusakDugme(yazi: 'Kalem ekle', ikon: Icons.add_rounded, onTap: () => _kalemEkle())),
              const SizedBox(width: 10),
              Expanded(child: YumusakDugme(yazi: 'Barkodla', ikon: Icons.qr_code_scanner_rounded, onTap: () => _kalemEkle(barkod: true))),
            ]),
          ],
          const SizedBox(height: 14),
          BolumKarti(
            baslik: const KartBasligi(ikon: Icons.sticky_note_2_rounded, baslik: 'Not', alt: 'İsteğe bağlı', zemin: Color(0xFFFEF3C7), renk: Color(0xFFB45309)),
            child: TextField(
              controller: _not,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Teslimat, iskonto vb. açıklama'),
            ),
          ),
          const SizedBox(height: 22),
          GradDugme(yazi: 'Faturayı kaydet', ikon: Icons.check_rounded, yukleniyor: _kaydediliyor, onTap: _kaydet),
          if (_belgeId != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.attach_file_rounded, size: 15, color: r.silik),
                const SizedBox(width: 4),
                Flexible(child: Text('${widget.dosyaAdi ?? 'Belge'} faturaya eklenecek', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 12))),
              ]),
            ),
        ],
      ),
    );
  }
}

/* ═════════════════════════ Form parçaları ═════════════════════════ */

class _Bant extends StatelessWidget {
  const _Bant({required this.ikon, required this.baslik, required this.yazi, this.renk, this.grad = false, this.sag});
  final IconData ikon;
  final String baslik;
  final String yazi;
  final Color? renk;
  final bool grad;
  final Widget? sag;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final c = renk ?? r.birincil;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: grad ? r.birincilYumusak : c.withValues(alpha: r.koyu ? .16 : .08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: (grad ? r.birincil : c).withValues(alpha: .2)),
      ),
      child: Row(children: [
        PaIkon(ikon, boyut: 38, grad: grad, zemin: grad ? null : c.withValues(alpha: .14), renk: grad ? null : c),
        const SizedBox(width: 11),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(baslik, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: r.metin)),
            Text(yazi, style: TextStyle(fontSize: 12.5, color: r.soluk, height: 1.35)),
          ]),
        ),
        if (sag != null) ...[const SizedBox(width: 8), sag!],
      ]),
    );
  }
}

class _AlanHatasi extends StatelessWidget {
  const _AlanHatasi(this.yazi);
  final String yazi;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, left: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.error_outline_rounded, size: 15, color: Theme.of(context).colorScheme.error),
          const SizedBox(width: 5),
          Expanded(child: Text(yazi, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12, fontWeight: FontWeight.w500))),
        ]),
      );
}

/// Dokununca seçici açan, metin alanı görünümlü kutu.
class _SeciciAlan extends StatelessWidget {
  const _SeciciAlan({required this.etiket, required this.deger, required this.bosYazi, required this.ikon, required this.onTap, this.hata, this.ipucu, this.rozet});
  final String etiket;
  final String? deger;
  final String bosYazi;
  final IconData ikon;
  final VoidCallback onTap;
  final String? hata;
  final String? ipucu;
  final Widget? rozet;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final hataRenk = Theme.of(context).colorScheme.error;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Basilir(
        onTap: onTap,
        olcek: .98,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          decoration: BoxDecoration(
            color: r.ic,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: hata != null ? hataRenk : Colors.transparent, width: 1.4),
          ),
          child: Row(children: [
            Icon(ikon, color: deger == null ? r.silik : r.birincil),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(etiket, style: TextStyle(fontSize: 11.5, color: r.soluk, fontWeight: FontWeight.w500)),
                Text(deger ?? bosYazi,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: deger == null ? FontWeight.w500 : FontWeight.w600, color: deger == null ? r.silik : r.metin)),
              ]),
            ),
            if (rozet != null) ...[rozet!, const SizedBox(width: 4)],
            Icon(Icons.unfold_more_rounded, color: r.silik),
          ]),
        ),
      ),
      if (hata != null) _AlanHatasi(hata!),
      if (ipucu != null)
        Padding(
          padding: const EdgeInsets.only(top: 6, left: 4),
          child: Row(children: [
            Icon(Icons.auto_awesome_rounded, size: 14, color: r.birincil),
            const SizedBox(width: 5),
            Expanded(child: Text(ipucu!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.birincil, fontSize: 12, fontWeight: FontWeight.w600))),
          ]),
        ),
    ]);
  }
}

class _TarihAlan extends StatelessWidget {
  const _TarihAlan({required this.etiket, required this.tarih, required this.onTap, this.bos = 'Seçin', this.hata, this.onTemizle});
  final String etiket;
  final DateTime? tarih;
  final VoidCallback onTap;
  final String bos;
  final String? hata;
  final VoidCallback? onTemizle;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final hataRenk = Theme.of(context).colorScheme.error;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Basilir(
        onTap: onTap,
        olcek: .98,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
          decoration: BoxDecoration(color: r.ic, borderRadius: BorderRadius.circular(16), border: Border.all(color: hata != null ? hataRenk : Colors.transparent, width: 1.4)),
          child: Row(children: [
            Icon(Icons.event_rounded, size: 20, color: tarih == null ? r.silik : r.birincil),
            const SizedBox(width: 9),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(etiket, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: r.soluk, fontWeight: FontWeight.w500)),
                Text(tarih == null ? bos : tarihYaz(tarihApi(tarih!), uzun: false),
                    maxLines: 1, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: tarih == null ? r.silik : r.metin)),
              ]),
            ),
            if (onTemizle != null)
              GestureDetector(
                onTap: onTemizle,
                behavior: HitTestBehavior.opaque,
                child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 18, color: r.silik)),
              ),
          ]),
        ),
      ),
      if (hata != null) _AlanHatasi(hata!),
    ]);
  }
}

class _AnahtarSatir extends StatelessWidget {
  const _AnahtarSatir({required this.baslik, required this.alt, required this.deger, required this.onDegis});
  final String baslik;
  final String alt;
  final bool deger;
  final ValueChanged<bool> onDegis;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return InkWell(
      onTap: () {
        titret();
        onDegis(!deger);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(baslik, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: r.metin)),
              Text(alt, style: TextStyle(fontSize: 12, color: r.soluk)),
            ]),
          ),
          Switch.adaptive(value: deger, activeTrackColor: Marka.mor, onChanged: onDegis),
        ]),
      ),
    );
  }
}

class _Cip extends StatelessWidget {
  const _Cip({required this.yazi, required this.secili, required this.onTap, this.ikon});
  final String yazi;
  final bool secili;
  final VoidCallback onTap;
  final IconData? ikon;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Basilir(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          gradient: secili ? Marka.grad : null,
          color: secili ? null : r.ic,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: secili ? Colors.white.withValues(alpha: .18) : r.kenar),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (ikon != null) ...[Icon(ikon, size: 15, color: secili ? Colors.white : r.soluk), const SizedBox(width: 5)],
          Text(yazi, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: secili ? Colors.white : r.soluk)),
        ]),
      ),
    );
  }
}

/// Bir stok satırı: kalem seçimi, miktar + birim, birim fiyat + KDV, tutar.
class _KalemKarti extends StatelessWidget {
  const _KalemKarti({required this.sira, required this.k, required this.hatalar, required this.onSec, required this.onSil, required this.onDegis});
  final int sira;
  final _Kalem k;
  final Map<String, String> hatalar;
  final VoidCallback onSec;
  final VoidCallback onSil;
  final VoidCallback onDegis;

  InputDecoration _dek(BuildContext context, String etiket, {String? onEk, String? sonEk, String? hata}) {
    final r = context.pa;
    return InputDecoration(
      labelText: etiket,
      prefixText: onEk,
      suffixText: sonEk,
      errorText: hata,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      labelStyle: TextStyle(color: r.soluk, fontWeight: FontWeight.w500, fontSize: 13),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: r.birincil, width: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final secili = k.secim != null;
    final eslesmedi = !secili && k.ocrAd != null;
    final tutar = k.tutar;
    final c = k.carpan;
    final m = sayiOku(k.miktar.text);
    final sayi = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    final kalemHata = hatalar['kalem'] ?? hatalar['yeni_ad'];
    return PaKart(
      padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: secili ? Marka.grad : null,
              color: secili ? null : Marka.kehribar.withValues(alpha: .16),
              borderRadius: BorderRadius.circular(32 * .34),
              boxShadow: secili ? const [BoxShadow(color: Color(0x995443D2), blurRadius: 14, offset: Offset(0, 6), spreadRadius: -7)] : null,
            ),
            child: secili
                ? Text('$sira', style: gosterim(14, renk: Colors.white))
                : Icon(Icons.priority_high_rounded, size: 18, color: tonla(context, const Color(0xFFB45309))),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Basilir(
              onTap: onSec,
              olcek: .98,
              child: Row(children: [
                Flexible(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      k.yeni ? 'Yeni stok kalemi' : (k.secim?['ad']?.toString() ?? 'Kalem seçin'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: secili ? r.metin : tonla(context, const Color(0xFFB45309))),
                    ),
                    if (eslesmedi)
                      Text('Faturada: ${k.ocrAd} · eşleşmedi', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: r.soluk))
                    else if (secili && !k.yeni && (k.secim?['alt']?.toString() ?? '').isNotEmpty)
                      Text(k.secim!['alt'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: r.soluk))
                    else if (secili && k.ocrAd != null && !k.yeni && k.ocrAd != k.secim?['ad'])
                      Text('Faturada: ${k.ocrAd}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: r.soluk)),
                  ]),
                ),
                const SizedBox(width: 2),
                Icon(Icons.unfold_more_rounded, size: 18, color: r.silik),
              ]),
            ),
          ),
          IconButton(
            onPressed: onSil,
            tooltip: 'Satırı sil',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.delete_outline_rounded, color: r.silik, size: 21),
          ),
        ]),
        if (kalemHata != null) Padding(padding: const EdgeInsets.only(right: 4), child: _AlanHatasi(kalemHata)),
        if (k.yeni) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextField(
              controller: k.yeniAd,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => onDegis(),
              decoration: _dek(context, 'Yeni kalem adı'),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              flex: 4,
              child: TextField(
                controller: k.miktar,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: sayi,
                onChanged: (_) => onDegis(),
                decoration: _dek(context, 'Miktar', hata: hatalar['miktar']),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(flex: 4, child: _BirimSecici(k: k, onDegis: onDegis)),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: TextField(
                controller: k.kdv,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => onDegis(),
                decoration: _dek(context, 'KDV %', hata: hatalar['kdv']),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              flex: 8,
              child: TextField(
                controller: k.fiyat,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: sayi,
                onChanged: (_) => onDegis(),
                decoration: _dek(context, 'Birim fiyat (${k.birimAd})', onEk: '₺ ', hata: hatalar['fiyat']),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 7,
              child: Padding(
                padding: const EdgeInsets.only(top: 4, right: 2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('Tutar', style: TextStyle(fontSize: 11.5, color: r.soluk)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(tutar == null ? '—' : paraYaz((tutar * 100).round()), style: gosterim(16, agirlik: FontWeight.w700, renk: r.metin)),
                  ),
                ]),
              ),
            ),
          ]),
        ),
        if ((c != 1 && m != null) || k.yeni)
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 2, right: 6),
            child: Row(children: [
              Icon(k.yeni ? Icons.add_circle_outline_rounded : Icons.sync_alt_rounded, size: 14, color: r.silik),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  k.yeni ? 'Yeni kalem stokta oluşturulur' : '= ${sayiYaz(m! * c)} ${k.anaBirim} stoğa girer',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: r.silik, fontWeight: FontWeight.w500),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _BirimSecici extends StatelessWidget {
  const _BirimSecici({required this.k, required this.onDegis});
  final _Kalem k;
  final VoidCallback onDegis;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final secenekler = k.yeni ? const ['adet', 'kg', 'lt'] : [for (final b in k.birimler) b['ad']?.toString() ?? ''];
    final secili = k.yeni ? math.max(0, secenekler.indexOf(k.yeniBirim)) : k.birimNo.clamp(0, secenekler.length - 1);
    return PopupMenuButton<int>(
      tooltip: 'Birim',
      enabled: secenekler.length > 1,
      initialValue: secili,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onSelected: (i) {
        if (k.yeni) {
          k.yeniBirim = secenekler[i];
        } else {
          k.birimNo = i;
        }
        onDegis();
      },
      itemBuilder: (_) => [for (var i = 0; i < secenekler.length; i++) PopupMenuItem(value: i, child: Text(secenekler[i]))],
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: r.ic, borderRadius: BorderRadius.circular(13)),
        child: Row(children: [
          Expanded(
            child: Text(secenekler.isEmpty ? '—' : secenekler[secili], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: r.metin)),
          ),
          if (secenekler.length > 1) Icon(Icons.expand_more_rounded, size: 18, color: r.silik),
        ]),
      ),
    );
  }
}

/* ═════════════════════════ Aramalı seçici ═════════════════════════ */

String _katla(String s) => s
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('İ', 'i')
    .replaceAll('ş', 's')
    .replaceAll('ğ', 'g')
    .replaceAll('ü', 'u')
    .replaceAll('ö', 'o')
    .replaceAll('ç', 'c')
    .replaceAll('i̇', 'i');

/// Alttan açılan, aramalı liste seçici (tedarikçi / stok kalemi).
Future<T?> aramaliSec<T>(
  BuildContext context, {
  required String baslik,
  required String ipucu,
  required List<T> ogeler,
  required String Function(T) ad,
  String Function(T)? alt,
  String Function(T)? ara,
  IconData Function(T)? ikon,
  String? ilkArama,
  String bos = 'Sonuç yok',
  List<Widget> Function(BuildContext ctx, String arama)? ustEylemler,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8C09081E),
    builder: (ctx) => _AramaliPano<T>(
      baslik: baslik,
      ipucu: ipucu,
      ogeler: ogeler,
      ad: ad,
      alt: alt,
      ara: ara,
      ikon: ikon,
      ilkArama: ilkArama,
      bos: bos,
      ustEylemler: ustEylemler,
    ),
  );
}

class _AramaliPano<T> extends StatefulWidget {
  const _AramaliPano({
    required this.baslik,
    required this.ipucu,
    required this.ogeler,
    required this.ad,
    this.alt,
    this.ara,
    this.ikon,
    this.ilkArama,
    required this.bos,
    this.ustEylemler,
  });
  final String baslik;
  final String ipucu;
  final List<T> ogeler;
  final String Function(T) ad;
  final String Function(T)? alt;
  final String Function(T)? ara;
  final IconData Function(T)? ikon;
  final String? ilkArama;
  final String bos;
  final List<Widget> Function(BuildContext ctx, String arama)? ustEylemler;
  @override
  State<_AramaliPano<T>> createState() => _AramaliPanoState<T>();
}

class _AramaliPanoState<T> extends State<_AramaliPano<T>> {
  late final _c = TextEditingController(text: widget.ilkArama ?? '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  List<T> get _suzulen {
    final q = _katla(_c.text.trim());
    if (q.isEmpty) return widget.ogeler;
    final parcalar = q.split(RegExp(r'\s+')).where((e) => e.length > 1).toList();
    final skor = <T, int>{};
    for (final o in widget.ogeler) {
      final metin = _katla('${widget.ad(o)} ${widget.ara?.call(o) ?? ''}');
      if (metin.contains(q)) {
        skor[o] = metin.startsWith(q) ? 3 : 2;
      } else if (parcalar.isNotEmpty && parcalar.every(metin.contains)) {
        skor[o] = 1;
      } else if (parcalar.length > 1 && parcalar.any((p) => p.length > 2 && metin.contains(p))) {
        skor[o] = 0; // OCR metni için gevşek eşleşme
      }
    }
    final l = skor.keys.toList()..sort((a, b) => skor[b]!.compareTo(skor[a]!));
    return l;
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final l = _suzulen;
    final yuk = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        height: yuk * .82,
        decoration: BoxDecoration(color: r.kart, borderRadius: const BorderRadius.vertical(top: Radius.circular(30))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 10),
          Center(child: Container(width: 42, height: 5, decoration: BoxDecoration(color: r.kenar, borderRadius: BorderRadius.circular(9)))),
          Padding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 12), child: Text(widget.baslik, style: gosterim(21, renk: r.metin))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: TextField(
              controller: _c,
              autofocus: widget.ilkArama == null,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: widget.ipucu,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _c.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(_c.clear)),
              ),
            ),
          ),
          if (widget.ustEylemler != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
              child: Row(children: [
                for (final (i, w) in widget.ustEylemler!(context, _c.text.trim()).indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: w)],
              ]),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: l.isEmpty
                ? Padding(padding: const EdgeInsets.all(18), child: IcBos(widget.bos, ikon: Icons.search_off_rounded, renk: r.silik))
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(8, 4, 8, 16 + MediaQuery.paddingOf(context).bottom),
                    itemCount: l.length,
                    separatorBuilder: (_, _) => Divider(height: 1, indent: 66, endIndent: 10, color: r.kenar),
                    itemBuilder: (_, i) {
                      final o = l[i];
                      final a = widget.alt?.call(o) ?? '';
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          titret();
                          Navigator.of(context).pop(o);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          child: Row(children: [
                            PaIkon(widget.ikon?.call(o) ?? Icons.circle_outlined, boyut: 40),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(widget.ad(o), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: r.metin)),
                                if (a.isNotEmpty) Text(a, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: r.soluk)),
                              ]),
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

/// Stok kalemi seçici: arama + "Barkod okut" + "Yeni stok kalemi".
/// Dönüş: secim öğesi ya da {'v':'y', 'ad': aranan} (yeni kalem).
Future<Map<String, dynamic>?> kalemSec(BuildContext context, List<Map<String, dynamic>> secim, {String? ilkArama}) {
  return aramaliSec<Map<String, dynamic>>(
    context,
    baslik: 'Stok kalemi seç',
    ipucu: 'Kalem adı ya da barkod',
    ogeler: secim,
    ilkArama: ilkArama,
    ad: (s) => s['ad']?.toString() ?? '',
    ara: (s) => s['bk']?.toString() ?? '',
    alt: (s) {
      final b = haritaListesi(s['b']);
      return [
        if ((s['alt']?.toString() ?? '').isNotEmpty) s['alt'].toString(),
        if (s['tip'] == 'urun' || s['tip'] == 'urun-yeni') 'Ürün',
        if (b.isNotEmpty) b.map((e) => e['ad']).join(' / '),
        if (kurus(s['f']) > 0) 'Son alış ${paraYaz(kurus(s['f']))}',
      ].join(' · ');
    },
    ikon: (s) => s['tip'] == 'stok' ? Icons.inventory_2_rounded : Icons.sell_rounded,
    bos: 'Eşleşen kalem yok. "Yeni kalem" ile ekleyebilirsiniz.',
    ustEylemler: (ctx, arama) => [
      YumusakDugme(
        yazi: 'Barkod okut',
        ikon: Icons.qr_code_scanner_rounded,
        yukseklik: 44,
        onTap: () async {
          final kod = await git<String>(ctx, const BarkodTarayiciEkrani());
          if (kod == null || kod.isEmpty || !ctx.mounted) return;
          final s = secim.where((e) => e['bk']?.toString() == kod).firstOrNull;
          if (s == null) {
            bildir('Barkod eşleşmedi', mesaj: '$kod barkodlu kalem yok.', tur: BildirimTur.uyari);
            return;
          }
          Navigator.of(ctx).pop(s);
        },
      ),
      YumusakDugme(
        yazi: 'Yeni kalem',
        ikon: Icons.add_rounded,
        yukseklik: 44,
        onTap: () => Navigator.of(ctx).pop(<String, dynamic>{'v': 'y', 'ad': arama}),
      ),
    ],
  );
}

/* ═════════════════════════ Okuma animasyonu ═════════════════════════ */

/// Belge çizimi üzerinde gidip gelen tarama ışığı + beliren satırlar.
class BelgeTarayiciAnimasyonu extends StatefulWidget {
  const BelgeTarayiciAnimasyonu({super.key, this.boyut = 190});
  final double boyut;
  @override
  State<BelgeTarayiciAnimasyonu> createState() => _BelgeTarayiciAnimasyonuState();
}

class _BelgeTarayiciAnimasyonuState extends State<BelgeTarayiciAnimasyonu> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (hareketAzalt(context)) {
      _c.value = .5;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.boyut * .82,
        height: widget.boyut,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(
            painter: _BelgeCizer(t: Curves.easeInOutSine.transform(_c.value), kart: r.kart, kenar: r.kenar, cizgi: r.ic, koyu: r.koyu),
          ),
        ),
      ),
    );
  }
}

class _BelgeCizer extends CustomPainter {
  _BelgeCizer({required this.t, required this.kart, required this.kenar, required this.cizgi, required this.koyu});
  final double t;
  final Color kart, kenar, cizgi;
  final bool koyu;

  @override
  void paint(Canvas c, Size s) {
    final belge = RRect.fromRectAndRadius(Rect.fromLTWH(8, 8, s.width - 16, s.height - 16), const Radius.circular(18));
    // ışıma
    c.drawRRect(
        belge.shift(const Offset(0, 10)),
        Paint()
          ..color = Marka.mor.withValues(alpha: koyu ? .45 : .28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22));
    c.drawRRect(belge, Paint()..color = kart);
    c.drawRRect(
        belge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = kenar);

    final x0 = belge.left + 16, x1 = belge.right - 16;
    final w = x1 - x0;
    final tarama = belge.top + 14 + (belge.height - 28) * t;
    final cizgiP = Paint()..strokeCap = StrokeCap.round;
    void satir(double y, double oran, {double kalin = 6, bool vurgu = false}) {
      final okundu = y < tarama;
      cizgiP
        ..strokeWidth = kalin
        ..color = okundu ? (vurgu ? Marka.mor.withValues(alpha: .55) : Marka.mor.withValues(alpha: .22)) : cizgi;
      c.drawLine(Offset(x0, y), Offset(x0 + w * oran, y), cizgiP);
    }

    // başlık bloğu
    final logo = RRect.fromRectAndRadius(Rect.fromLTWH(x0, belge.top + 16, 26, 26), const Radius.circular(8));
    c.drawRRect(logo, Paint()..color = tarama > logo.top ? Marka.mor.withValues(alpha: .35) : cizgi);
    var y = belge.top + 22.0;
    cizgiP
      ..strokeWidth = 6
      ..color = tarama > y ? Marka.mor.withValues(alpha: .4) : cizgi;
    c.drawLine(Offset(x0 + 36, y), Offset(x0 + w * .78, y), cizgiP);
    c.drawLine(Offset(x0 + 36, y + 13), Offset(x0 + w * .55, y + 13), cizgiP..color = tarama > y + 13 ? Marka.mor.withValues(alpha: .22) : cizgi);
    y = belge.top + 66;
    for (final o in const [.92, .7, .84, .6, .88, .5]) {
      satir(y, o);
      y += 15;
    }
    // toplam satırı
    y += 6;
    satir(y, .36, kalin: 9, vurgu: true);
    cizgiP
      ..strokeWidth = 9
      ..color = tarama > y ? Marka.mor.withValues(alpha: .55) : cizgi;
    c.drawLine(Offset(x1 - w * .3, y), Offset(x1, y), cizgiP);

    // tarama ışığı
    c.save();
    c.clipRRect(belge);
    final isik = Rect.fromLTWH(belge.left, tarama - 34, belge.width, 34);
    c.drawRect(
        isik,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Marka.gok.withValues(alpha: 0), Marka.gok.withValues(alpha: .28)],
          ).createShader(isik));
    c.restore();
    c.drawLine(
        Offset(belge.left - 4, tarama),
        Offset(belge.right + 4, tarama),
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..shader = const LinearGradient(colors: [Marka.morAcik, Marka.gok, Marka.mavi]).createShader(Rect.fromLTWH(belge.left, tarama - 2, belge.width, 4)));
    c.drawLine(
        Offset(belge.left, tarama),
        Offset(belge.right, tarama),
        Paint()
          ..strokeWidth = 8
          ..color = Marka.gok.withValues(alpha: .35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
  }

  @override
  bool shouldRepaint(_BelgeCizer o) => o.t != t || o.kart != kart;
}
