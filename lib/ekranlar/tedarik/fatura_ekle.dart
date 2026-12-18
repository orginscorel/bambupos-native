import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/hareket.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../../core/durum.dart';
import '../../core/tema.dart';
import '../../ortak/form.dart';
import '../../ortak/ortak.dart';
import '../kabuk.dart' show git;
import 'belge.dart';
import 'faturalar.dart';
import 'tedarik_ortak.dart';

/// FATURA EKLE (akıllı okuma):
///  1) Kaynak: fotoğraf çek · galeriden seç · dosya (PDF/görsel/XML) · elle gir
///  2) POST /api/v1/tedarik/tara (multipart `belge`) → bekle ise
///     GET /tara/{belge_id} ~1,2 sn'de bir yoklanır ("Fatura okunuyor")
///  3) Okunan bilgilerle dolu kontrol formu → POST /api/v1/tedarik/faturalar
/// Okuma kapalı / hata → aynı form boş açılır, belge yine faturaya eklenir.

/// Seçilen belge (yerel yol ya da bayt).
class TaramaDosyasi {
  const TaramaDosyasi({this.yol, this.bayt, required this.ad, this.boyut});
  final String? yol;
  final Uint8List? bayt;
  final String ad;
  final int? boyut;

  String get uzanti => ad.contains('.') ? ad.split('.').last.toLowerCase() : '';
  bool get gorsel => const {'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'}.contains(uzanti);
  bool get pdf => uzanti == 'pdf';
}

enum _Kaynak { kamera, galeri, dosya, elle }

/// "Fatura ekle" akışını başlatır (kaynak sayfası → okuma/form ekranı).
Future<void> faturaEkleBaslat(BuildContext context) async {
  final kaynak = await altSayfaAc<_Kaynak>(context, (_) => const _KaynakSayfasi());
  if (kaynak == null || !context.mounted) return;
  TaramaDosyasi? d;
  try {
    switch (kaynak) {
      case _Kaynak.kamera:
      case _Kaynak.galeri:
        final x = await ImagePicker().pickImage(
          source: kaynak == _Kaynak.kamera ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 2400,
          maxHeight: 2400,
          imageQuality: 85,
          requestFullMetadata: false,
        );
        if (x == null) return;
        d = TaramaDosyasi(yol: kIsWeb ? null : x.path, bayt: kIsWeb ? await x.readAsBytes() : null, ad: x.name, boyut: await x.length());
      case _Kaynak.dosya:
        final f = await FilePicker.pickFile(
          dialogTitle: 'Fatura dosyası seçin',
          type: FileType.custom,
          allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic', 'xml'],
        );
        if (f == null) return;
        final yol = f.path;
        d = TaramaDosyasi(yol: yol, bayt: yol == null ? await f.readAsBytes() : null, ad: f.name, boyut: f.lengthSync() ?? await f.length());
      case _Kaynak.elle:
        break;
    }
  } on PlatformException catch (e) {
    final izin = e.code.contains('access') || e.code.contains('permission');
    bildir(izin ? 'İzin verilmedi' : 'Belge seçilemedi',
        mesaj: izin ? 'Ayarlar › BamBumPOS Patron bölümünden kamera / fotoğraf iznini açın.' : e.message, tur: BildirimTur.uyari);
    return;
  } catch (_) {
    bildir('Belge seçilemedi', mesaj: 'Başka bir dosya deneyin.', tur: BildirimTur.hata);
    return;
  }
  final sinir = TedarikDurum.enCokMb * 1024 * 1024;
  if (d != null && (d.boyut ?? 0) > sinir) {
    bildir('Dosya çok büyük', mesaj: 'En çok ${TedarikDurum.enCokMb} MB (${boyutYaz(d.boyut!)} seçildi).', tur: BildirimTur.uyari);
    return;
  }
  if (!context.mounted) return;
  await git(context, FaturaEkleEkrani(dosya: d));
}

class _KaynakSayfasi extends StatelessWidget {
  const _KaynakSayfasi();
  @override
  Widget build(BuildContext context) {
    final okuma = TedarikDurum.okuma;
    final kamera = !kIsWeb && ImagePicker().supportsImageSource(ImageSource.camera);
    void sec(_Kaynak k) => Navigator.of(context).pop(k);
    final kutular = <Widget>[
      if (kamera)
        _KaynakKutusu(ikon: Icons.photo_camera_rounded, baslik: 'Fotoğraf çek', alt: 'Faturayı düz zeminde çekin', vurgu: true, onTap: okuma ? () => sec(_Kaynak.kamera) : null),
      _KaynakKutusu(ikon: Icons.photo_library_rounded, baslik: 'Galeriden seç', alt: 'Çekilmiş fatura fotoğrafı', vurgu: !kamera, onTap: okuma ? () => sec(_Kaynak.galeri) : null),
      _KaynakKutusu(ikon: Icons.upload_file_rounded, baslik: 'Dosya seç', alt: 'PDF, görsel ya da e-Fatura XML', onTap: okuma ? () => sec(_Kaynak.dosya) : null),
      _KaynakKutusu(ikon: Icons.edit_note_rounded, baslik: 'Elle gir', alt: 'Belgesiz, bilgileri yazarak', onTap: () => sec(_Kaynak.elle)),
    ];
    return AltSayfa(
      baslik: 'Fatura ekle',
      alt: okuma ? 'Akıllı okuma bilgileri sizin için doldurur' : 'Bilgileri elle girin',
      ikon: Icons.document_scanner_rounded,
      children: [
        const SizedBox(height: 10),
        LayoutBuilder(builder: (_, k) {
          final w = (k.maxWidth - 10) / 2;
          return Wrap(spacing: 10, runSpacing: 10, children: [for (final x in kutular) SizedBox(width: w, child: x)]);
        }),
        const SizedBox(height: 14),
        BilgiNotu(
          okuma
              ? 'Faturanın tamamı kadrajda ve ışık yeterli olsun. e-Fatura PDF ya da XML en doğru sonucu verir. En çok ${TedarikDurum.enCokMb} MB.'
              : 'Akıllı fatura okuma bu işletmede kapalı. Faturayı elle girebilirsiniz.',
          ikon: okuma ? Icons.tips_and_updates_rounded : Icons.info_outline_rounded,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _KaynakKutusu extends StatelessWidget {
  const _KaynakKutusu({required this.ikon, required this.baslik, required this.alt, this.onTap, this.vurgu = false});
  final IconData ikon;
  final String baslik;
  final String alt;
  final VoidCallback? onTap;
  final bool vurgu;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final kapali = onTap == null;
    return Opacity(
      opacity: kapali ? .45 : 1,
      child: Basilir(
        onTap: onTap,
        etiket: '$baslik. $alt',
        child: Container(
          height: 136,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: vurgu && !kapali ? Marka.grad : null,
            color: vurgu && !kapali ? null : r.ic,
            borderRadius: Marka.yaricap,
            border: Border.all(color: vurgu && !kapali ? Colors.transparent : r.kenar),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: vurgu && !kapali ? Colors.white.withValues(alpha: .18) : r.kart,
                borderRadius: Marka.yaricap,
              ),
              child: Icon(ikon, color: vurgu && !kapali ? Colors.white : r.birincil, size: 22),
            ),
            const Spacer(),
            Text(baslik, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: vurgu && !kapali ? Colors.white : r.metin)),
            Text(alt,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, height: 1.3, color: vurgu && !kapali ? Colors.white.withValues(alpha: .8) : r.silik)),
          ]),
        ),
      ),
    );
  }
}

/* ═════════════════════════ Okuma + form ekranı ═════════════════════════ */

enum _Asama { yukleme, okuma, form }

class FaturaEkleEkrani extends StatefulWidget {
  const FaturaEkleEkrani({super.key, this.dosya, this.yoklamaAraligi = const Duration(milliseconds: 1200)});
  final TaramaDosyasi? dosya;
  final Duration yoklamaAraligi;
  @override
  State<FaturaEkleEkrani> createState() => _FaturaEkleEkraniState();
}

class _FaturaEkleEkraniState extends State<FaturaEkleEkrani> {
  late _Asama _asama = widget.dosya == null ? _Asama.form : _Asama.yukleme;
  double _ilerleme = 0;
  ApiHata? _yuklemeHata;
  int? _belgeId;
  String _okumaDurumu = 'kuyrukta';
  int? _sira;
  final _okumaSaati = Stopwatch();
  bool _vazgecildi = false;
  Timer? _adimZamani;

  Map<String, dynamic>? _sonuc;
  String? _okumaNotu;

  Map<String, dynamic>? _formVeri;
  Object? _formHata;

  @override
  void initState() {
    super.initState();
    _formYukle();
    if (widget.dosya != null) _taraBaslat();
  }

  @override
  void dispose() {
    _vazgecildi = true;
    _adimZamani?.cancel();
    super.dispose();
  }

  Future<void> _formYukle() async {
    setState(() => _formHata = null);
    try {
      final r = await Uyg.api.get('/api/v1/tedarik/form');
      if (!mounted) return;
      setState(() => _formVeri = r is Map ? Map<String, dynamic>.from(r) : {});
    } catch (e) {
      if (!mounted) return;
      setState(() => _formHata = e);
    }
  }

  Future<void> _taraBaslat() async {
    final d = widget.dosya!;
    setState(() {
      _asama = _Asama.yukleme;
      _ilerleme = 0;
      _yuklemeHata = null;
    });
    try {
      final r = await Uyg.api.yukle('/api/v1/tedarik/tara', dosyaYolu: d.yol, bayt: d.bayt, dosyaAdi: d.ad, ilerleme: (o) {
        if (mounted && (o - _ilerleme).abs() > .02) setState(() => _ilerleme = o);
      });
      if (!mounted) return;
      final m = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
      _belgeId = m.i('belge_id') > 0 ? m.i('belge_id') : null;
      if (m['sonuc'] is Map) {
        _sonucAl(m.m('sonuc'));
      } else if (m.b('bekle') && _belgeId != null) {
        setState(() {
          _asama = _Asama.okuma;
          _ilerleme = 1;
        });
        _okumaSaati
          ..reset()
          ..start();
        _adimZamani = Timer.periodic(const Duration(milliseconds: 500), (_) {
          if (mounted) setState(() {});
        });
        _yokla();
      } else {
        _okumaYok(m.s('mesaj', m['motor'] == false ? 'Akıllı okuma şu an kullanılamıyor.' : 'Belge okunamadı.'));
      }
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() => _yuklemeHata = e);
    }
  }

  Future<void> _yokla() async {
    var hataSay = 0;
    while (mounted && !_vazgecildi && _asama == _Asama.okuma) {
      await Future<void>.delayed(widget.yoklamaAraligi);
      if (!mounted || _vazgecildi || _asama != _Asama.okuma) return;
      if (_okumaSaati.elapsed > const Duration(seconds: 75)) {
        _okumaYok('Okuma beklenenden uzun sürdü.');
        return;
      }
      try {
        final r = await Uyg.api.get('/api/v1/tedarik/tara/$_belgeId');
        if (!mounted || _vazgecildi || _asama != _Asama.okuma) return;
        hataSay = 0;
        final m = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
        final durum = m.s('durum');
        if (durum == 'okundu' && m['sonuc'] is Map) {
          _sonucAl(m.m('sonuc'));
          return;
        }
        if (durum == 'hata' || durum == 'yok' || m['ok'] == false) {
          _okumaYok(m.s('mesaj', 'Belge okunamadı.'));
          return;
        }
        setState(() {
          _okumaDurumu = durum.isEmpty ? 'okunuyor' : durum;
          _sira = m['sira'] is num ? m.i('sira') : null;
        });
      } on ApiHata catch (e) {
        if (++hataSay >= 3 || (e.kod != null && e.kod != 429 && e.kod! < 500)) {
          _okumaYok(e.mesaj);
          return;
        }
      }
    }
  }

  void _sonucAl(Map<String, dynamic> s) {
    _adimZamani?.cancel();
    HapticFeedback.mediumImpact();
    setState(() {
      _sonuc = s;
      _okumaDurumu = 'okundu';
    });
    // Son adımın tik işareti görünsün, sonra forma geç.
    Future<void>.delayed(Hareket.kapali(context) ? Duration.zero : const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _asama = _Asama.form);
    });
  }

  void _okumaYok(String mesaj) {
    _adimZamani?.cancel();
    if (!mounted) return;
    setState(() {
      _okumaNotu = mesaj;
      _asama = _Asama.form;
    });
  }

  void _elleGec() {
    _vazgecildi = true;
    _adimZamani?.cancel();
    setState(() {
      _okumaNotu = _belgeId != null ? 'Okuma beklenmeden elle girişe geçildi.' : null;
      _asama = _Asama.form;
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final Widget govde;
    if (_asama != _Asama.form) {
      govde = _OkumaGorunumu(
        key: const ValueKey('okuma'),
        dosya: widget.dosya!,
        yukleme: _asama == _Asama.yukleme,
        ilerleme: _ilerleme,
        hata: _yuklemeHata,
        durum: _okumaDurumu,
        sira: _sira,
        gecen: _okumaSaati.elapsed,
        bitti: _sonuc != null,
        tekrar: _taraBaslat,
        elle: _elleGec,
      );
    } else if (_formVeri == null) {
      govde = Scaffold(
        key: const ValueKey('formbekle'),
        body: PaSayfa(
          baslik: 'Yeni alış faturası',
          geri: true,
          children: [
            if (_formHata != null)
              PaKart(child: HataDurum(hata: _formHata!, yenile: _formYukle))
            else
              const Column(children: [Iskelet(yukseklik: 70), SizedBox(height: 12), Iskelet(yukseklik: 220), SizedBox(height: 12), Iskelet(yukseklik: 160)]),
          ],
        ),
      );
    } else {
      govde = FaturaFormu(
        key: const ValueKey('form'),
        form: _formVeri!,
        sonuc: _sonuc,
        belgeId: _belgeId,
        belgeAdi: _belgeId != null ? widget.dosya?.ad : null,
        okumaNotu: _okumaNotu,
      );
    }
    return ColoredBox(
      color: r.zemin,
      child: AnimatedSwitcher(
        duration: Hareket.kapali(context) ? Duration.zero : Hareket.orta,
        transitionBuilder: asamaGecisi,
        child: govde,
      ),
    );
  }
}

/* ───────────────────────── "Fatura okunuyor" ───────────────────────── */

class _OkumaGorunumu extends StatelessWidget {
  const _OkumaGorunumu({
    super.key,
    required this.dosya,
    required this.yukleme,
    required this.ilerleme,
    required this.hata,
    required this.durum,
    required this.sira,
    required this.gecen,
    required this.bitti,
    required this.tekrar,
    required this.elle,
  });
  final TaramaDosyasi dosya;
  final bool yukleme;
  final double ilerleme;
  final ApiHata? hata;
  final String durum;
  final int? sira;
  final Duration gecen;
  final bool bitti;
  final VoidCallback tekrar;
  final VoidCallback elle;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final mq = MediaQuery.of(context);
    // Adımlar: yükleme → metin → tedarikçi/tutar → kalem eşleme (süreye göre ilerler).
    final sn = gecen.inMilliseconds / 1000;
    final etkin = bitti
        ? 4
        : yukleme
            ? 0
            : durum == 'kuyrukta'
                ? 1
                : sn < 2.2
                    ? 1
                    : sn < 4.2
                        ? 2
                        : 3;
    final adimlar = [
      yukleme ? 'Belge yükleniyor · %${(ilerleme * 100).round()}' : 'Belge yüklendi',
      durum == 'kuyrukta' && !bitti ? (sira != null && sira! > 0 ? 'Sırada bekliyor · önünde $sira belge' : 'Sıraya alındı') : 'Metin okunuyor',
      'Tedarikçi, tarih ve tutarlar bulunuyor',
      'Kalemler stokla eşleştiriliyor',
    ];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: context.durumCubugu(),
      child: Scaffold(
        backgroundColor: r.zemin,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
              child: Row(children: [
                IconButton(tooltip: 'Kapat', onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.close_rounded, color: r.metin)),
                const Spacer(),
                if (hata == null) PaMetinDugme(yazi: 'Elle gir', ikon: Icons.edit_note_rounded, kucuk: true, onTap: elle),
              ]),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Center(child: _BelgeTarayici(dosya: dosya, calisiyor: hata == null && !bitti, yukseklik: math.min(260, mq.size.height * .32))),
                      const SizedBox(height: 26),
                      Text(
                        hata != null
                            ? 'Belge yüklenemedi'
                            : bitti
                                ? 'Fatura okundu'
                                : 'Fatura okunuyor',
                        textAlign: TextAlign.center,
                        style: gosterim(24, renk: r.metin),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        hata != null
                            ? hata!.mesaj
                            : bitti
                                ? 'Bilgiler forma dolduruluyor…'
                                : 'Birkaç saniye sürer. Bu sırada ekranı kapatmayın.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: hata != null ? r.eksi : r.silik, fontSize: 13.5, height: 1.4),
                      ),
                      const SizedBox(height: 22),
                      if (hata != null) ...[
                        GradDugme(yazi: 'Tekrar dene', ikon: Icons.refresh_rounded, onTap: tekrar),
                        const SizedBox(height: 10),
                        YumusakDugme(yazi: 'Belgesiz elle gir', ikon: Icons.edit_note_rounded, onTap: elle),
                      ] else
                        PaKart(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          child: Column(children: [
                            for (var i = 0; i < adimlar.length; i++) _Adim(yazi: adimlar[i], durum: i < etkin ? 2 : i == etkin ? 1 : 0, ilerleme: i == 0 && yukleme ? ilerleme : null),
                          ]),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Adim extends StatelessWidget {
  const _Adim({required this.yazi, required this.durum, this.ilerleme});
  final String yazi;

  /// 0 bekliyor · 1 sürüyor · 2 bitti
  final int durum;
  final double? ilerleme;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final Widget isaret = switch (durum) {
      2 => Icon(Icons.check_circle_rounded, key: const ValueKey(2), color: r.arti, size: 22),
      1 => SizedBox.square(
          key: const ValueKey(1),
          dimension: 22,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: CircularProgressIndicator(strokeWidth: 2.6, strokeCap: StrokeCap.round, value: ilerleme, color: r.birincil, backgroundColor: r.birincilYumusak),
          ),
        ),
      _ => Icon(Icons.radio_button_unchecked_rounded, key: const ValueKey(0), color: r.kenar, size: 22),
    };
    return Semantics(
      label: '$yazi, ${durum == 2 ? 'tamamlandı' : durum == 1 ? 'sürüyor' : 'bekliyor'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(children: [
          AnimatedSwitcher(duration: Hareket.kisa, child: isaret),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedDefaultTextStyle(
              duration: Hareket.kisa,
              style: TextStyle(
                fontFamily: 'Poppins',
                color: durum == 0 ? r.silik : r.metin,
                fontWeight: durum == 1 ? FontWeight.w600 : FontWeight.w500,
                fontSize: 13.5,
              ),
              child: Text(yazi),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Belge önizlemesi + yukarı aşağı gezen tarama ışığı.
class _BelgeTarayici extends StatefulWidget {
  const _BelgeTarayici({required this.dosya, required this.calisiyor, required this.yukseklik});
  final TaramaDosyasi dosya;
  final bool calisiyor;
  final double yukseklik;
  @override
  State<_BelgeTarayici> createState() => _BelgeTarayiciState();
}

class _BelgeTarayiciState extends State<_BelgeTarayici> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ayarla();
  }

  @override
  void didUpdateWidget(_BelgeTarayici o) {
    super.didUpdateWidget(o);
    _ayarla();
  }

  void _ayarla() {
    if (widget.calisiyor && !Hareket.kapali(context)) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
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
    final d = widget.dosya;
    final h = widget.yukseklik;
    final w = h * .74;
    Widget onizleme;
    if (d.gorsel && d.uzanti != 'heic' && d.uzanti != 'heif') {
      final cw = (w * MediaQuery.devicePixelRatioOf(context)).round();
      onizleme = d.bayt != null
          ? Image.memory(d.bayt!, fit: BoxFit.cover, cacheWidth: cw, errorBuilder: (_, _, _) => _dosyaSimgesi(r, d))
          : Image.file(File(d.yol!), fit: BoxFit.cover, cacheWidth: cw, errorBuilder: (_, _, _) => _dosyaSimgesi(r, d));
    } else {
      onizleme = _dosyaSimgesi(r, d);
    }
    return ExcludeSemantics(
      child: Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: r.kart,
          borderRadius: Marka.yaricap,
          border: Border.all(color: r.kenar),
          boxShadow: [BoxShadow(color: Marka.mor.withValues(alpha: r.koyu ? .35 : .18), blurRadius: 40, offset: const Offset(0, 16), spreadRadius: -12)],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(fit: StackFit.expand, children: [
          onizleme,
          if (widget.calisiyor)
            AnimatedBuilder(
              animation: _c,
              builder: (_, _) {
                final y = Curves.easeInOut.transform(_c.value);
                return CustomPaint(painter: _TaramaIsigi(y, ileri: _c.status != AnimationStatus.reverse));
              },
            ),
          // Köşe işaretleri (vizör)
          const CustomPaint(painter: _Vizor()),
        ]),
      ),
    );
  }

  Widget _dosyaSimgesi(PaRenk r, TaramaDosyasi d) => ColoredBox(
        color: r.ic,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(d.pdf ? Icons.picture_as_pdf_rounded : d.uzanti == 'xml' ? Icons.code_rounded : Icons.description_rounded, size: 48, color: d.pdf ? r.eksi : r.birincil),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(d.ad, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(color: r.soluk, fontSize: 11.5)),
          ),
        ]),
      );
}

class _TaramaIsigi extends CustomPainter {
  const _TaramaIsigi(this.y, {required this.ileri});
  final double y;
  final bool ileri;
  @override
  void paint(Canvas c, Size s) {
    final cy = s.height * (.04 + .92 * y);
    // İz: ışığın geldiği yönde yumuşak mor perde.
    final iz = Rect.fromLTRB(0, ileri ? cy - 70 : cy, s.width, ileri ? cy : cy + 70);
    c.drawRect(
      iz,
      Paint()
        ..shader = LinearGradient(
          begin: ileri ? Alignment.bottomCenter : Alignment.topCenter,
          end: ileri ? Alignment.topCenter : Alignment.bottomCenter,
          colors: [Marka.morAcik.withValues(alpha: .28), Marka.morAcik.withValues(alpha: 0)],
        ).createShader(iz),
    );
    final cizgi = Rect.fromLTWH(0, cy - 1.5, s.width, 3);
    c.drawRect(
      cizgi,
      Paint()
        ..shader = const LinearGradient(colors: [Color(0x0038BDF8), Marka.gok, Marka.morAcik, Color(0x006D5EF2)], stops: [0, .3, .7, 1]).createShader(cizgi),
    );
    c.drawRect(cizgi.inflate(4), Paint()
      ..color = Marka.gok.withValues(alpha: .25)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
  }

  @override
  bool shouldRepaint(_TaramaIsigi o) => o.y != y || o.ileri != ileri;
}

class _Vizor extends CustomPainter {
  const _Vizor();
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: .9)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const k = 18.0, m = 10.0;
    for (final (x, y, dx, dy) in [(m, m, 1.0, 1.0), (s.width - m, m, -1.0, 1.0), (m, s.height - m, 1.0, -1.0), (s.width - m, s.height - m, -1.0, -1.0)]) {
      c.drawPath(Path()
        ..moveTo(x, y + k * dy)
        ..lineTo(x, y)
        ..lineTo(x + k * dx, y), p);
    }
  }

  @override
  bool shouldRepaint(_Vizor o) => false;
}

/* ═════════════════════════ Kontrol formu ═════════════════════════ */

String _kucuk(String s) => s.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase().replaceAll('ı', 'i');

/// Okunan birim → yeni kalem birimi (adet/kg/lt).
String _anaBirim(String b) {
  final k = _kucuk(b.trim());
  if (k.startsWith('kg') || k == 'kilo' || k == 'kilogram') return 'kg';
  if (k == 'lt' || k == 'l' || k.startsWith('litre') || k.startsWith('liter')) return 'lt';
  return 'adet';
}

class _Kalem {
  _Kalem();
  Map<String, dynamic>? secim;
  bool yeni = false;
  String yeniBirim = 'adet';
  int birim = 0;
  String? okunanAd;
  final ad = TextEditingController();
  final miktar = TextEditingController();
  final fiyat = TextEditingController();
  final kdv = TextEditingController();

  List<Map<String, dynamic>> get birimler {
    final b = secim?.l('b') ?? const [];
    return b.isEmpty ? [{'ad': secim?.s('birim', 'adet') ?? 'adet', 'c': 1}] : b;
  }

  double get carpan {
    final b = birimler;
    final c = b[birim.clamp(0, b.length - 1)].d('c') ?? 1;
    return c <= 0 ? 1 : c;
  }

  String get birimAdi => yeni ? yeniBirim : birimler[birim.clamp(0, birimler.length - 1)].s('ad', 'adet');

  double tutar({required bool kdvDahil}) {
    final m = sayiCoz(miktar.text) ?? 0;
    final f = sayiCoz(fiyat.text) ?? 0;
    final k = sayiCoz(kdv.text) ?? 0;
    return kdvDahil ? m * f : m * f * (1 + k / 100);
  }

  void dispose() {
    ad.dispose();
    miktar.dispose();
    fiyat.dispose();
    kdv.dispose();
  }
}

class FaturaFormu extends StatefulWidget {
  const FaturaFormu({super.key, required this.form, this.sonuc, this.belgeId, this.belgeAdi, this.okumaNotu});
  final Map<String, dynamic> form;
  final Map<String, dynamic>? sonuc;
  final int? belgeId;
  final String? belgeAdi;
  final String? okumaNotu;
  @override
  State<FaturaFormu> createState() => _FaturaFormuState();
}

class _FaturaFormuState extends State<FaturaFormu> {
  late final List<Map<String, dynamic>> _tedarikciler = widget.form.l('tedarikciler');
  late final List<Map<String, dynamic>> _depolar = widget.form.l('depolar');
  late final List<Map<String, dynamic>> _secim = widget.form.l('secim');

  Map<String, dynamic>? _tedarikci;
  String _tur = 'fatura';
  final _no = TextEditingController();
  late DateTime _tarih;
  DateTime? _vade;
  bool _vadeElle = false;
  final _toplam = TextEditingController();
  bool _kdvDahil = true;
  final _not = TextEditingController();
  bool _odendi = false;
  String _odemeSekli = 'cash';
  bool _stok = false;
  int? _depo;
  final _kalemler = <_Kalem>[];

  bool _mesgul = false;
  Map<String, String> _hatalar = {};
  String? _genelHata;

  @override
  void initState() {
    super.initState();
    final f = widget.form;
    final s = widget.sonuc;
    _tarih = Bicim.gunCoz(f.s('bugun')) ?? DateTime.now();
    _depo = f['on_depo'] is num ? f.i('on_depo') : _depolar.where((d) => d.b('varsayilan')).firstOrNull?.i('id') ?? _depolar.firstOrNull?.i('id');
    _odemeSekli = TedarikDurum.odemeSekilleri.keys.first;
    if (s == null) return;

    // Tedarikçi: sunucunun eşlediği id, yoksa yeni açılan, yoksa vergi no / ad.
    final yeni = s.m('tedarikci_yeni');
    if (yeni.isNotEmpty && yeni.i('id') > 0 && !_tedarikciler.any((t) => t.i('id') == yeni.i('id'))) {
      _tedarikciler.insert(0, {'id': yeni.i('id'), 'ad': yeni.s('ad'), 'vergi_no': yeni.s('vergi_no'), 'vade_gun': yeni.i('vade'), 'yeni': true});
    }
    final tid = s['tedarikci_id'] is num ? s.i('tedarikci_id') : (yeni.i('id') > 0 ? yeni.i('id') : null);
    final vkn = s.m('tedarikci').s('vergi_no');
    _tedarikci = _tedarikciler.where((t) => t.i('id') == tid).firstOrNull ??
        (vkn.isEmpty ? null : _tedarikciler.where((t) => t.s('vergi_no') == vkn).firstOrNull);

    _no.text = s.s('belge_no');
    _tarih = Bicim.gunCoz(s.s('tarih')) ?? _tarih;
    final v = Bicim.gunCoz(s.s('vade'));
    if (v != null) {
      _vade = v;
      _vadeElle = true;
    }
    final toplam = s.d('toplam');
    if (toplam != null && toplam > 0) _toplam.text = tlAlan(toplam);

    for (final k in s.l('kalemler')) {
      _kalemler.add(_okunanKalem(k));
    }
    _stok = _kalemler.isNotEmpty && _depolar.isNotEmpty;
    // KDV dahil mi? Kalem toplamı fatura toplamına hangi hâliyle yakınsa.
    if (_kalemler.isNotEmpty && toplam != null && toplam > 0) {
      final dahil = _kalemler.fold<double>(0, (t, k) => t + k.tutar(kdvDahil: true));
      final haric = _kalemler.fold<double>(0, (t, k) => t + k.tutar(kdvDahil: false));
      _kdvDahil = (dahil - toplam).abs() <= (haric - toplam).abs();
    }
    _vadeHesapla();
  }

  _Kalem _okunanKalem(Map<String, dynamic> k) {
    final x = _Kalem()..okunanAd = k.s('ad');
    Map<String, dynamic>? sec;
    if (k['item_id'] is num) sec = _secim.where((e) => e.s('v') == 'k:${k.i('item_id')}').firstOrNull;
    if (sec == null && k.s('barkod').isNotEmpty) sec = _secim.where((e) => e.s('bk') == k.s('barkod')).firstOrNull;
    if (sec == null && k.s('ad').isNotEmpty) sec = _secim.where((e) => _kucuk(e.s('ad')) == _kucuk(k.s('ad'))).firstOrNull;
    if (sec != null) {
      x.secim = sec;
      final ob = _kucuk(k.s('birim'));
      final i = x.birimler.indexWhere((b) => _kucuk(b.s('ad')) == ob || _anaBirim(b.s('ad')) == _anaBirim(ob) && ob.isNotEmpty);
      x.birim = i < 0 ? 0 : i;
    } else {
      x.yeni = true;
      x.ad.text = k.s('ad');
      x.yeniBirim = _anaBirim(k.s('birim'));
    }
    x.miktar.text = miktarAlan(k.d('miktar') ?? 1);
    final bf = k.d('birim_fiyat') ?? ((k.d('tutar') ?? 0) / math.max(1e-9, k.d('miktar') ?? 1));
    x.fiyat.text = bf > 0 ? tlAlan(bf) : '';
    x.kdv.text = k['kdv'] == null ? (sec?.s('kdv') ?? '') : miktarAlan(k.d('kdv'));
    return x;
  }

  @override
  void dispose() {
    _no.dispose();
    _toplam.dispose();
    _not.dispose();
    for (final k in _kalemler) {
      k.dispose();
    }
    super.dispose();
  }

  void _vadeHesapla() {
    if (_vadeElle) return;
    final g = _tedarikci?.i('vade_gun') ?? 0;
    _vade = g > 0 ? _tarih.add(Duration(days: g)) : null;
  }

  void _hataSil(String k) {
    if (_hatalar.containsKey(k) || _genelHata != null) {
      setState(() {
        _hatalar = {..._hatalar}..remove(k);
        _genelHata = null;
      });
    }
  }

  double get _kalemToplam => _kalemler.fold<double>(0, (t, k) => t + k.tutar(kdvDahil: _kdvDahil));

  /* ───── seçiciler ───── */

  Future<void> _tedarikciSec() async {
    final s = await altSayfaAc<Map<String, dynamic>>(
      context,
      (_) => _AramaliSecim(
        baslik: 'Tedarikçi seçin',
        ipucu: 'Ad ya da vergi no',
        ogeler: _tedarikciler,
        eslesir: (t, q) => _kucuk(t.s('ad')).contains(q) || t.s('vergi_no').contains(q),
        satir: (t, r) => (
          t.s('ad'),
          [if (t.b('yeni')) 'Faturadan yeni eklendi', if (t.s('vergi_no').isNotEmpty) 'VKN ${t.s('vergi_no')}', if (t.i('vade_gun') > 0) '${t.i('vade_gun')} gün vade'].join(' · '),
          Icons.storefront_rounded,
        ),
        secili: _tedarikci,
      ),
    );
    if (s == null) return;
    setState(() {
      _tedarikci = s;
      _vadeHesapla();
    });
    _hataSil('supplier_id');
  }

  Future<void> _kalemSec(_Kalem k) async {
    final s = await altSayfaAc<Map<String, dynamic>>(
      context,
      (_) => _AramaliSecim(
        baslik: 'Stok kalemi seçin',
        ipucu: 'Ad ya da barkod',
        ogeler: _secim,
        eslesir: (e, q) => _kucuk(e.s('ad')).contains(q) || _kucuk(e.s('alt')).contains(q) || (q.length >= 4 && e.s('bk').contains(q)),
        satir: (e, r) => (
          e.s('ad'),
          [
            switch (e.s('tip')) { 'stok' => 'Stok kalemi', 'urun' => 'Ürün', _ => 'Ürün · stok kartı açılır' },
            if (e.s('alt').isNotEmpty) e.s('alt'),
            if (e.i('f') > 0) 'son ${Bicim.para(e.i('f'))}/${e.l('b').firstOrNull?.s('ad') ?? 'birim'}',
          ].join(' · '),
          e.s('tip') == 'stok' ? Icons.inventory_2_rounded : Icons.local_cafe_rounded,
        ),
        secili: k.secim,
        yeniOgesi: (q) => {'_yeni': true, 'ad': q},
        ilkArama: k.secim == null ? (k.okunanAd ?? '') : '',
      ),
    );
    if (s == null) return;
    setState(() {
      if (s['_yeni'] == true) {
        k.secim = null;
        k.yeni = true;
        if (s.s('ad').isNotEmpty) k.ad.text = s.s('ad');
      } else {
        k.secim = s;
        k.yeni = false;
        k.birim = 0;
        if (k.fiyat.text.trim().isEmpty && s.i('f') > 0) k.fiyat.text = tlAlan(s.i('f') / 100);
        if (k.kdv.text.trim().isEmpty && s.s('kdv').isNotEmpty) k.kdv.text = s.s('kdv');
      }
    });
    _hataSil('kalemler.${_kalemler.indexOf(k)}.kalem');
  }

  Future<void> _tarihSec({required bool vade}) async {
    final ilk = vade ? (_vade ?? _tarih) : _tarih;
    final d = await gunSec(context, ilk, ilkGun: DateTime(ilk.year - 2), sonGun: DateTime(DateTime.now().year + 2, 12, 31));
    if (d == null) return;
    setState(() {
      if (vade) {
        _vade = d;
        _vadeElle = true;
      } else {
        _tarih = d;
        _vadeHesapla();
      }
    });
    _hataSil(vade ? 'vade' : 'tarih');
  }

  /* ───── kaydet ───── */

  Map<String, String> _denetle() {
    final h = <String, String>{};
    if (_tedarikci == null) h['supplier_id'] = 'Tedarikçi seçin.';
    if (_tur != 'irsaliye' && _no.text.trim().isEmpty) h['belge_no'] = 'Fatura numarasını yazın.';
    final kalemli = _stok && _kalemler.isNotEmpty;
    final t = sayiCoz(_toplam.text);
    if (!kalemli && (t == null || t <= 0)) h['toplam'] = 'Fatura toplamını yazın.';
    if (_stok) {
      if (_depo == null) h['warehouse_id'] = 'Depo seçin.';
      if (_kalemler.isEmpty) h['kalemler'] = 'Stoğa girecek en az bir kalem ekleyin ya da stok girişini kapatın.';
      for (final (i, k) in _kalemler.indexed) {
        if (k.secim == null && !(k.yeni && k.ad.text.trim().isNotEmpty)) h['kalemler.$i.kalem'] = 'Kalem seçin ya da yeni kalem adı yazın.';
        if ((sayiCoz(k.miktar.text) ?? 0) <= 0) h['kalemler.$i.miktar'] = 'Miktar';
        if (sayiCoz(k.fiyat.text) == null) h['kalemler.$i.fiyat'] = 'Fiyat';
      }
    }
    return h;
  }

  Map<String, dynamic> _govde() {
    final t = sayiCoz(_toplam.text);
    return {
      'supplier_id': _tedarikci!.i('id'),
      'tur': _tur,
      'belge_no': _no.text.trim(),
      'tarih': Bicim.iso(_tarih),
      if (_vade != null) 'vade': Bicim.iso(_vade!),
      'stok_girisi': _stok,
      if (_stok) 'warehouse_id': _depo,
      if (t != null && t > 0) 'toplam': tlAlan(t),
      if (_not.text.trim().isNotEmpty) 'not': _not.text.trim(),
      'taranan_belge': ?widget.belgeId,
      if (TedarikDurum.odeme && _odendi) ...{'odendi': true, 'odeme_sekli': _odemeSekli},
      'kdv_dahil': _kdvDahil,
      if (_stok)
        'kalemler': [
          for (final k in _kalemler)
            {
              'kalem': k.secim?.s('v') ?? 'y',
              // Seçilen birim ana birime çevrilir: 500 g → 0,5 kg; fiyat / çarpan.
              'miktar': miktarAlan((sayiCoz(k.miktar.text) ?? 0) * (k.yeni ? 1 : k.carpan)),
              'fiyat': tlAlan((sayiCoz(k.fiyat.text) ?? 0) / (k.yeni ? 1 : k.carpan)),
              'kdv': k.kdv.text.trim().isEmpty ? '0' : k.kdv.text.trim(),
              if (k.secim == null) ...{'yeni_ad': k.ad.text.trim(), 'yeni_birim': k.yeniBirim},
            },
        ],
    };
  }

  Future<void> _kaydet() async {
    FocusScope.of(context).unfocus();
    final h = _denetle();
    if (h.isNotEmpty) {
      HapticFeedback.heavyImpact();
      setState(() {
        _hatalar = h;
        _genelHata = h.length == 1 ? h.values.first : 'Eksik alanları tamamlayın (${h.length}).';
      });
      return;
    }
    setState(() {
      _mesgul = true;
      _hatalar = {};
      _genelHata = null;
    });
    try {
      final r = await Uyg.api.post('/api/v1/tedarik/faturalar', _govde());
      if (!mounted) return;
      final m = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
      HapticFeedback.mediumImpact();
      bildir('Kaydedildi', mesaj: m.s('mesaj', 'Alış faturası kaydedildi'));
      TedarikDurum.tazele.value++;
      final id = m.i('id');
      if (id > 0) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => FaturaDetayEkrani(id: id)));
      } else {
        Navigator.of(context).maybePop();
      }
    } on ApiHata catch (e) {
      if (!mounted) return;
      final hatalar = <String, String>{};
      final g = e.govde?['errors'];
      if (g is Map) {
        for (final x in g.entries) {
          final v = x.value;
          hatalar[x.key.toString()] = v is List && v.isNotEmpty ? v.first.toString() : v.toString();
        }
      }
      HapticFeedback.heavyImpact();
      setState(() {
        _mesgul = false;
        _hatalar = hatalar;
        _genelHata = e.yetkiYok ? 'Fatura eklemek için yetkiniz yok.' : e.mesaj;
      });
    }
  }

  /* ───── çizim ───── */

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final klavye = MediaQuery.viewInsetsOf(context).bottom > 0;
    final s = widget.sonuc;
    final turler = TedarikDurum.turler;
    return Scaffold(
      backgroundColor: r.zemin,
      bottomNavigationBar: klavye ? null : _altCubuk(r),
      body: PaSayfa(
        baslik: 'Yeni alış faturası',
        alt: s != null ? 'Okunan bilgileri kontrol edin' : 'Bilgileri girin',
        geri: true,
        altBosluk: 24,
        children: [
          if (s != null)
            BilgiNotu(
              [
                'Fatura okundu.',
                if (s.d('guven') != null) 'Güven ${Bicim.yuzde((s.d('guven')! <= 1 ? s.d('guven')! * 100 : s.d('guven')!).round())}.',
                'Kaydetmeden önce tutarları ve kalemleri gözden geçirin.',
              ].join(' '),
              ikon: Icons.auto_awesome_rounded,
            )
          else if (widget.okumaNotu != null)
            BilgiNotu(
              '${widget.okumaNotu} ${widget.belgeId != null ? 'Bilgileri elle girin; belge faturaya eklenecek.' : 'Bilgileri elle girin.'}',
              ikon: Icons.info_outline_rounded,
              renk: r.uyari,
            ),
          if (widget.belgeId != null && widget.belgeAdi != null) ...[
            const SizedBox(height: 8),
            Row(children: [
              Icon(Icons.attach_file_rounded, size: 16, color: r.silik),
              const SizedBox(width: 6),
              Expanded(child: Text('Ekli belge: ${widget.belgeAdi}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 12.5))),
            ]),
          ],
          const SizedBox(height: 14),

          // ── Belge ──
          _bolum('Belge', Icons.description_rounded, 'Tedarikçi, tür, numara ve tarihler', [
          _SecimKutusu(
            ikon: Icons.storefront_rounded,
            yazi: _tedarikci?.s('ad') ?? 'Tedarikçi seçin',
            alt: _tedarikci == null
                ? (s?.m('tedarikci').s('ad').isNotEmpty == true ? 'Faturada: ${s!.m('tedarikci').s('ad')}' : null)
                : [if (_tedarikci!.b('yeni')) 'Faturadan yeni eklendi', if (_tedarikci!.s('vergi_no').isNotEmpty) 'VKN ${_tedarikci!.s('vergi_no')}'].join(' · '),
            bos: _tedarikci == null,
            hata: _hatalar['supplier_id'],
            onTap: _tedarikciSec,
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in turler.entries)
              SecimCipi(
                yazi: e.value,
                secili: _tur == e.key,
                onTap: () {
                  setState(() => _tur = e.key);
                  _hataSil('belge_no');
                },
              ),
          ]),
          const SizedBox(height: 14),
          TextField(
            controller: _no,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => _hataSil('belge_no'),
            decoration: InputDecoration(
              labelText: _tur == 'irsaliye' ? 'İrsaliye no (isteğe bağlı)' : 'Fatura no',
              errorText: _hatalar['belge_no'],
              prefixIcon: const Icon(Icons.tag_rounded),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _TarihKutusu(ad: 'Fatura tarihi', gun: _tarih, hata: _hatalar['tarih'], onTap: () => _tarihSec(vade: false))),
            const SizedBox(width: 10),
            Expanded(
              child: _TarihKutusu(
                ad: 'Vade',
                gun: _vade,
                not: !_vadeElle && (_tedarikci?.i('vade_gun') ?? 0) > 0 ? '+${_tedarikci!.i('vade_gun')} gün' : null,
                hata: _hatalar['vade'],
                onTap: () => _tarihSec(vade: true),
              ),
            ),
          ]),
          ]),

          // ── Tutar ──
          _bolum('Tutar ve ödeme', Icons.payments_rounded, _odendi && TedarikDurum.odeme ? 'Peşin ödendi olarak kaydedilir' : 'Tedarikçiye borç yazılır', [
          TextField(
            controller: _toplam,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            onChanged: (_) {
              _hataSil('toplam');
              setState(() {});
            },
            style: gosterim(20, renk: r.metin),
            decoration: InputDecoration(
              labelText: 'Fatura toplamı (KDV dahil)',
              prefixText: '₺ ',
              errorText: _hatalar['toplam'],
              helperText: _stok && _kalemler.isNotEmpty ? 'Boş bırakılırsa kalemlerden hesaplanır' : null,
            ),
          ),
          const SizedBox(height: 6),
          _Anahtar(
            yazi: 'Kalem fiyatlarına KDV dahil',
            alt: _kdvDahil ? 'Birim fiyatlar KDV dahil girildi' : 'Birim fiyatlara KDV eklenerek hesaplanır',
            deger: _kdvDahil,
            degisti: (v) => setState(() => _kdvDahil = v),
          ),
          if (TedarikDurum.odeme) ...[
            _Anahtar(
              yazi: 'Peşin ödendi',
              alt: _odendi ? 'Borç yazılmaz, ödeme kaydı açılır' : 'Kapalıysa tutar tedarikçiye borç yazılır',
              deger: _odendi,
              degisti: (v) => setState(() => _odendi = v),
            ),
            AnimatedSize(
              duration: Hareket.kapali(context) ? Duration.zero : Hareket.orta,
              curve: Hareket.giris,
              alignment: Alignment.topCenter,
              child: !_odendi
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 6),
                      child: Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final e in TedarikDurum.odemeSekilleri.entries)
                          SecimCipi(
                            yazi: e.value,
                            ikon: switch (e.key) {
                              'cash' => Icons.payments_rounded,
                              'credit_card' => Icons.credit_card_rounded,
                              'transfer' => Icons.account_balance_rounded,
                              _ => Icons.more_horiz_rounded,
                            },
                            secili: _odemeSekli == e.key,
                            onTap: () => setState(() => _odemeSekli = e.key),
                          ),
                      ]),
                    ),
            ),
          ],
          ]),

          // ── Stok girişi ──
          _bolum('Stok girişi', Icons.inventory_2_rounded, null, [
            _Anahtar(
              yazi: 'Stoğa gir',
              alt: _stok ? 'Kalemler seçilen depoya eklenir' : 'Hizmet, nakliye gibi stoksuz faturalar için kapalı bırakın',
              deger: _stok,
              degisti: _depolar.isEmpty
                  ? null
                  : (v) {
                      setState(() {
                        _stok = v;
                        if (v && _kalemler.isEmpty) _kalemler.add(_Kalem());
                      });
                      _hataSil('kalemler');
                    },
            ),
          AnimatedSize(
            duration: Hareket.kapali(context) ? Duration.zero : Hareket.orta,
            curve: Hareket.giris,
            alignment: Alignment.topCenter,
            child: !_stok ? const SizedBox(width: double.infinity) : _stokBolumu(r),
          ),
          ]),

          _bolum('Not', Icons.sticky_note_2_rounded, null, [
          TextField(
            controller: _not,
            minLines: 1,
            maxLines: 3,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'İsteğe bağlı', counterText: ''),
          ),
          ]),
        ],
      ),
    );
  }

  /// Form bölümü: PaKart + simgeli BolumBasligi (Özet'teki bölüm kartları gibi).
  Widget _bolum(String baslik, IconData ikon, String? alt, List<Widget> ic) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: PaKart(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [BolumBasligi(baslik, ikon: ikon, alt: alt), ...ic]),
        ),
      );

  Widget _stokBolumu(PaRenk r) {
    final toplam = sayiCoz(_toplam.text);
    final kt = _kalemToplam;
    final fark = toplam == null || toplam <= 0 ? null : toplam - kt;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 12),
      Text('Depo', style: TextStyle(color: r.soluk, fontWeight: FontWeight.w600, fontSize: 12.5)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final d in _depolar)
          SecimCipi(
            yazi: d.s('ad'),
            ikon: Icons.warehouse_rounded,
            secili: _depo == d.i('id'),
            onTap: () {
              setState(() => _depo = d.i('id'));
              _hataSil('warehouse_id');
            },
          ),
      ]),
      if (_hatalar['warehouse_id'] != null) _HataYazi(_hatalar['warehouse_id']!),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: Text('Kalemler · ${_kalemler.length}', style: TextStyle(color: r.soluk, fontWeight: FontWeight.w600, fontSize: 12.5))),
        PaMetinDugme(
          yazi: 'Kalem ekle',
          ikon: Icons.add_rounded,
          kucuk: true,
          onTap: () {
            setState(() => _kalemler.add(_Kalem()));
            _hataSil('kalemler');
          },
        ),
      ]),
      const SizedBox(height: 8),
      if (_hatalar['kalemler'] != null) _HataYazi(_hatalar['kalemler']!),
      for (final (i, k) in _kalemler.indexed)
        Padding(
          key: ObjectKey(k),
          padding: const EdgeInsets.only(bottom: 8),
          child: _KalemKarti(
            k: k,
            sira: i + 1,
            kdvDahil: _kdvDahil,
            hatalar: {for (final e in _hatalar.entries) if (e.key.startsWith('kalemler.$i.')) e.key.substring('kalemler.$i.'.length): e.value},
            sec: () => _kalemSec(k),
            sil: () => setState(() {
              _kalemler.remove(k);
              k.dispose();
              _hatalar = {};
            }),
            degisti: () {
              setState(() {});
              if (_hatalar.keys.any((e) => e.startsWith('kalemler.$i.'))) {
                setState(() => _hatalar = {..._hatalar}..removeWhere((e, _) => e.startsWith('kalemler.$i.')));
              }
            },
          ),
        ),
      if (_kalemler.isNotEmpty)
        _ToplamKiyas(kalem: kt, fark: fark, kdvDahil: _kdvDahil),
    ]);
  }

  Widget _altCubuk(PaRenk r) {
    final mq = MediaQuery.of(context);
    final t = sayiCoz(_toplam.text) ?? (_stok ? _kalemToplam : 0);
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + mq.padding.bottom),
      decoration: BoxDecoration(color: r.kart, border: Border(top: BorderSide(color: r.kenar))),
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 728),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_genelHata != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Icon(Icons.error_rounded, size: 18, color: r.eksi),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_genelHata!, style: TextStyle(color: r.eksi, fontSize: 12.5, fontWeight: FontWeight.w600))),
                ]),
              ),
            Row(children: [
              Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_odendi && TedarikDurum.odeme ? 'Peşin ödenecek' : 'Borç yazılacak', style: TextStyle(color: r.silik, fontSize: 11.5)),
                Text(Bicim.para((t * 100).round()), style: gosterim(18, renk: r.metin)),
              ]),
              const SizedBox(width: 14),
              Expanded(child: KaydetDugmesi(yazi: 'Kaydet', onPressed: _mesgul ? null : _kaydet, mesgul: _mesgul)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _HataYazi extends StatelessWidget {
  const _HataYazi(this.yazi);
  final String yazi;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, left: 4),
        child: Text(yazi, style: TextStyle(color: context.pa.eksi, fontSize: 12)),
      );
}

/// Kalemler toplamı ile fatura toplamı uyuşuyor mu?
class _ToplamKiyas extends StatelessWidget {
  const _ToplamKiyas({required this.kalem, required this.fark, required this.kdvDahil});
  final double kalem;
  final double? fark;
  final bool kdvDahil;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final f = fark;
    final uyumlu = f != null && f.abs() < 1;
    final renk = f == null ? r.silik : uyumlu ? r.arti : r.uyari;
    final ikon = f == null ? Icons.functions_rounded : uyumlu ? Icons.check_circle_rounded : Icons.warning_amber_rounded;
    final yazi = f == null
        ? 'Kalemler toplamı'
        : uyumlu
            ? 'Fatura toplamıyla uyuşuyor'
            : 'Fatura toplamından ${Bicim.para((f.abs() * 100).round())} ${f > 0 ? 'eksik' : 'fazla'}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: renk.withValues(alpha: r.koyu ? .14 : .07),
        borderRadius: Marka.yaricap,
        border: Border.all(color: renk.withValues(alpha: .3)),
      ),
      child: Row(children: [
        Icon(ikon, color: renk, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(yazi, style: TextStyle(color: f == null ? r.metin : renk, fontWeight: FontWeight.w700, fontSize: 13)),
            Text(kdvDahil ? 'KDV dahil fiyatlarla' : 'KDV eklenerek hesaplandı', style: TextStyle(color: r.silik, fontSize: 11.5)),
          ]),
        ),
        Text(Bicim.para((kalem * 100).round()), style: gosterim(16, renk: r.metin)),
      ]),
    );
  }
}

class _KalemKarti extends StatelessWidget {
  const _KalemKarti({
    required this.k,
    required this.sira,
    required this.kdvDahil,
    required this.hatalar,
    required this.sec,
    required this.sil,
    required this.degisti,
  });
  final _Kalem k;
  final int sira;
  final bool kdvDahil;
  final Map<String, String> hatalar;
  final VoidCallback sec;
  final VoidCallback sil;
  final VoidCallback degisti;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final eslesmedi = k.secim == null;
    final birimler = k.birimler;
    final okunanFarkli = k.okunanAd != null && k.okunanAd!.isNotEmpty && (k.secim == null || _kucuk(k.secim!.s('ad')) != _kucuk(k.okunanAd!));
    InputDecoration dek(String etiket, {String? hata, String? onEk, String? sonEk}) => InputDecoration(
          labelText: etiket,
          isDense: true,
          prefixText: onEk,
          suffixText: sonEk,
          errorText: hata == null ? null : '',
          errorStyle: const TextStyle(height: 0, fontSize: 0),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        );
    final sayiKlavye = const TextInputType.numberWithOptions(decimal: true);
    final sayiFiltre = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 12),
      decoration: BoxDecoration(
        color: r.kart,
        borderRadius: Marka.yaricap,
        border: Border.all(color: hatalar.isNotEmpty ? r.eksi.withValues(alpha: .6) : r.kenar),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: r.ic, borderRadius: BorderRadius.circular(6)),
            child: Text('$sira', style: TextStyle(color: r.soluk, fontWeight: FontWeight.w700, fontSize: 11.5)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Basilir(
              onTap: sec,
              olcek: .98,
              etiket: eslesmedi ? 'Kalem seç' : '${k.secim!.s('ad')}, değiştir',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        k.secim?.s('ad') ?? (k.yeni ? 'Yeni kalem' : 'Kalem seçin'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: hatalar['kalem'] != null ? r.eksi : r.metin),
                      ),
                      if (okunanFarkli)
                        Text('Faturada: ${k.okunanAd}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 11.5))
                      else if (k.secim != null)
                        Text(k.secim!.s('tip') == 'stok' ? 'Stok kalemi' : 'Ürün', style: TextStyle(color: r.silik, fontSize: 11.5)),
                    ]),
                  ),
                  if (k.yeni)
                    Container(
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: r.uyari.withValues(alpha: .14), borderRadius: BorderRadius.circular(6)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.fiber_new_rounded, size: 13, color: r.uyari),
                        const SizedBox(width: 3),
                        Text('Eşleşmedi', style: TextStyle(color: r.uyari, fontSize: 11, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  Icon(Icons.unfold_more_rounded, size: 18, color: r.silik),
                ]),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Kalemi kaldır',
            visualDensity: VisualDensity.compact,
            onPressed: sil,
            icon: Icon(Icons.delete_outline_rounded, color: r.silik, size: 20),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (k.yeni) ...[
              const SizedBox(height: 8),
              TextField(
                controller: k.ad,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => degisti(),
                decoration: dek('Yeni stok kalemi adı', hata: hatalar['kalem'] ?? hatalar['yeni_ad']),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Text('Birim', style: TextStyle(color: r.silik, fontSize: 12)),
                const SizedBox(width: 10),
                for (final b in const ['adet', 'kg', 'lt']) ...[
                  _MiniCip(yazi: b, secili: k.yeniBirim == b, onTap: () {
                    k.yeniBirim = b;
                    degisti();
                  }),
                  const SizedBox(width: 6),
                ],
              ]),
            ],
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: k.miktar,
                  keyboardType: sayiKlavye,
                  inputFormatters: sayiFiltre,
                  onChanged: (_) => degisti(),
                  decoration: dek('Miktar', hata: hatalar['miktar'], sonEk: birimler.length > 1 && !k.yeni ? null : k.birimAdi),
                ),
              ),
              if (!k.yeni && birimler.length > 1) ...[
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: PopupMenuButton<int>(
                    tooltip: 'Birim seç',
                    initialValue: k.birim,
                    shape: RoundedRectangleBorder(borderRadius: Marka.yaricap),
                    onSelected: (v) {
                      // Fiyat yeni birime göre çevrilsin (kg → g gibi).
                      final f = sayiCoz(k.fiyat.text);
                      final eski = k.carpan;
                      k.birim = v;
                      if (f != null) k.fiyat.text = tlAlan(f / eski * k.carpan);
                      degisti();
                    },
                    itemBuilder: (_) => [for (final (i, b) in birimler.indexed) PopupMenuItem(value: i, child: Text(b.s('ad')))],
                    child: InputDecorator(
                      decoration: dek('Birim'),
                      child: Row(children: [
                        Expanded(child: Text(k.birimAdi, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.metin, fontSize: 15))),
                        Icon(Icons.arrow_drop_down_rounded, color: r.silik, size: 20),
                      ]),
                    ),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: k.fiyat,
                  keyboardType: sayiKlavye,
                  inputFormatters: sayiFiltre,
                  onChanged: (_) => degisti(),
                  decoration: dek('Birim fiyat', hata: hatalar['fiyat'], onEk: '₺ '),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: k.kdv,
                  keyboardType: sayiKlavye,
                  inputFormatters: sayiFiltre,
                  onChanged: (_) => degisti(),
                  decoration: dek('KDV', hata: hatalar['kdv'], onEk: '%'),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Text(
                  !k.yeni && k.carpan != 1 && (sayiCoz(k.miktar.text) ?? 0) > 0
                      ? '= ${miktarAlan((sayiCoz(k.miktar.text) ?? 0) * k.carpan)} ${birimler.first.s('ad')} stoğa girer'
                      : hatalar.values.where((e) => e.length > 8).firstOrNull ?? '',
                  style: TextStyle(color: hatalar.isNotEmpty ? r.eksi : r.silik, fontSize: 11.5),
                ),
              ),
              Text(Bicim.para((k.tutar(kdvDahil: kdvDahil) * 100).round()), style: TextStyle(fontWeight: FontWeight.w700, color: r.metin, fontSize: 13.5)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _MiniCip extends StatelessWidget {
  const _MiniCip({required this.yazi, required this.secili, required this.onTap});
  final String yazi;
  final bool secili;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Semantics(
      selected: secili,
      child: Basilir(
        onTap: onTap,
        etiket: yazi,
        olcek: .94,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: secili ? r.birincil : r.ic,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(yazi, style: TextStyle(color: secili ? (r.koyu ? Marka.gece : Colors.white) : r.metin, fontWeight: FontWeight.w600, fontSize: 12.5)),
          ),
        ),
      ),
    );
  }
}

class _SecimKutusu extends StatelessWidget {
  const _SecimKutusu({required this.ikon, required this.yazi, this.alt, this.bos = false, this.hata, required this.onTap});
  final IconData ikon;
  final String yazi;
  final String? alt;
  final bool bos;
  final String? hata;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Basilir(
        onTap: onTap,
        olcek: .98,
        etiket: '$yazi${alt != null && alt!.isNotEmpty ? ', $alt' : ''}. Değiştir',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: r.ic,
            borderRadius: Marka.yaricap,
            border: hata != null ? Border.all(color: r.eksi, width: 1.5) : null,
          ),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: r.kart, borderRadius: Marka.yaricap),
              child: Icon(ikon, size: 20, color: r.birincil),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(yazi, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: bos ? r.silik : r.metin)),
                if (alt != null && alt!.isNotEmpty) Text(alt!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 12)),
              ]),
            ),
            Icon(Icons.unfold_more_rounded, color: r.silik),
          ]),
        ),
      ),
      if (hata != null) _HataYazi(hata!),
    ]);
  }
}

class _TarihKutusu extends StatelessWidget {
  const _TarihKutusu({required this.ad, required this.gun, required this.onTap, this.not, this.hata});
  final String ad;
  final DateTime? gun;
  final VoidCallback onTap;
  final String? not;
  final String? hata;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final g = gun;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Basilir(
        onTap: onTap,
        olcek: .97,
        etiket: '$ad ${g == null ? 'seçilmedi' : Bicim.gunAyYil(g)}. Değiştir',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: r.ic, borderRadius: Marka.yaricap, border: hata != null ? Border.all(color: r.eksi, width: 1.5) : null),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 12))),
                  if (not != null) ...[
                    const SizedBox(width: 4),
                    Text(not!, style: TextStyle(color: r.birincil, fontSize: 11, fontWeight: FontWeight.w700)),
                  ],
                ]),
                const SizedBox(height: 1),
                Text(g == null ? 'Seçin' : '${g.day} ${Bicim.gunAyKisa(g).split(' ').last} ${g.year}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: gosterim(16, renk: g == null ? r.silik : r.metin)),
              ]),
            ),
            Icon(Icons.event_rounded, color: r.silik, size: 20),
          ]),
        ),
      ),
      if (hata != null) _HataYazi(hata!),
    ]);
  }
}

class _Anahtar extends StatelessWidget {
  const _Anahtar({required this.yazi, required this.deger, required this.degisti, this.alt});
  final String yazi;
  final String? alt;
  final bool deger;
  final ValueChanged<bool>? degisti;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return MergeSemantics(
      child: Basilir(
        onTap: degisti == null ? null : () => degisti!(!deger),
        titresim: false,
        olcek: 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(yazi, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: r.metin)),
                if (alt != null) Text(alt!, style: TextStyle(color: r.silik, fontSize: 12)),
              ]),
            ),
            Switch(value: deger, onChanged: degisti),
          ]),
        ),
      ),
    );
  }
}

/* ───────────────────────── Aramalı seçim sayfası ───────────────────────── */

class _AramaliSecim extends StatefulWidget {
  const _AramaliSecim({
    required this.baslik,
    required this.ipucu,
    required this.ogeler,
    required this.eslesir,
    required this.satir,
    this.secili,
    this.yeniOgesi,
    this.ilkArama = '',
  });
  final String baslik;
  final String ipucu;
  final List<Map<String, dynamic>> ogeler;
  final bool Function(Map<String, dynamic> oge, String sorgu) eslesir;
  final (String, String, IconData) Function(Map<String, dynamic> oge, PaRenk r) satir;
  final Map<String, dynamic>? secili;
  final Map<String, dynamic> Function(String sorgu)? yeniOgesi;
  final String ilkArama;
  @override
  State<_AramaliSecim> createState() => _AramaliSecimState();
}

class _AramaliSecimState extends State<_AramaliSecim> {
  late final _c = TextEditingController(text: widget.ilkArama);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final mq = MediaQuery.of(context);
    final q = _kucuk(_c.text.trim());
    final liste = q.isEmpty ? widget.ogeler : widget.ogeler.where((e) => widget.eslesir(e, q)).toList();
    final yeni = widget.yeniOgesi;
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SizedBox(
        height: mq.size.height * .82,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 8),
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: r.kenar, borderRadius: BorderRadius.circular(2)))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
            child: Row(children: [
              Expanded(child: Semantics(header: true, child: Text(widget.baslik, style: gosterim(19, renk: r.metin)))),
              IconButton(tooltip: 'Kapat', onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.close_rounded, color: r.silik)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _c,
              autofocus: widget.ogeler.length > 8 && widget.ilkArama.isEmpty,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: widget.ipucu,
                prefixIcon: Icon(Icons.search_rounded, color: r.silik),
                suffixIcon: _c.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Temizle',
                        onPressed: () => setState(_c.clear),
                        icon: Icon(Icons.close_rounded, color: r.silik),
                      ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(8, 0, 8, 16 + mq.padding.bottom),
              itemCount: math.min(liste.length, 300) + (yeni != null ? 1 : 0) + (liste.isEmpty && yeni == null ? 1 : 0),
              itemBuilder: (_, i) {
                if (yeni != null && i == 0) {
                  final ad = _c.text.trim();
                  return _SecimSatiri(
                    ikon: Icons.add_circle_rounded,
                    baslik: ad.isEmpty ? 'Yeni stok kalemi' : 'Yeni kalem: “$ad”',
                    alt: 'Listede yoksa yeni stok kartı açılır',
                    vurgu: true,
                    onTap: () => Navigator.of(context).pop(yeni(ad)),
                  );
                }
                final j = i - (yeni != null ? 1 : 0);
                if (liste.isEmpty) return const BosDurum(baslik: 'Sonuç yok', ikon: Icons.search_off_rounded);
                final e = liste[j];
                final (b, a, ik) = widget.satir(e, r);
                final sec = widget.secili != null && identical(widget.secili, e);
                return _SecimSatiri(ikon: ik, baslik: b, alt: a, secili: sec, onTap: () => Navigator.of(context).pop(e));
              },
            ),
          ),
        ]),
      ),
    );
  }
}

class _SecimSatiri extends StatelessWidget {
  const _SecimSatiri({required this.ikon, required this.baslik, required this.alt, required this.onTap, this.secili = false, this.vurgu = false});
  final IconData ikon;
  final String baslik;
  final String alt;
  final VoidCallback onTap;
  final bool secili;
  final bool vurgu;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Basilir(
      onTap: onTap,
      olcek: .98,
      etiket: baslik,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(color: secili ? r.birincilYumusak : null, borderRadius: Marka.yaricap),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: vurgu ? r.birincilYumusak : r.ic, borderRadius: Marka.yaricap),
            child: Icon(ikon, size: 19, color: vurgu ? r.birincil : r.soluk),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: vurgu ? r.birincil : r.metin)),
              if (alt.isNotEmpty) Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 12)),
            ]),
          ),
          if (secili) Icon(Icons.check_rounded, color: r.birincil),
        ]),
      ),
    );
  }
}
