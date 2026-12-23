import 'dart:async';

import 'package:flutter/material.dart';

import '../app/hareket.dart';
import '../core/api.dart';
import 'cerceve.dart' show cihazTuru, platformAdi;
import 'giris_sahnesi.dart';
import 'ortak.dart';

/// İLK AÇILIŞ: cihaz kodu üretir, ekranda gösterir.
///
/// Yönetici konsolda (İşletme Yönetimi › Cihazlar → Yeni tanımlı cihaz)
/// kodu girip cihaza ad + açılacak ekranı seçer. Uygulama durumu birkaç
/// saniyede bir sorar; "tanımlandı" görünce kendiliğinden aktive olur.
/// Kod + gizli anahtar diskte tutulur: uygulama kapanıp açılsa da aynı kod
/// geçerli kalır (yönetici kodu girerken cihaz yeniden başlarsa iş bozulmaz).
///
/// 1.2.180: giriş sahnesi (mor zemin, tek beyaz panel): solda saat + "Yeni
/// cihaz" kartı; panelde 6 ayrı karoda kod (3'ten sonra tire), ömür çubuğu,
/// "Yönetici bekleniyor" rozeti + geri sayım, "Yeni kod üret"; sağda dört
/// adımlı çizelge + "Demo anahtarım var" (akış AYNEN). Üstte bakım duyurusu.
class AktivasyonEkrani extends StatefulWidget {
  const AktivasyonEkrani({super.key});

  @override
  State<AktivasyonEkrani> createState() => _AktivasyonEkraniState();
}

class _AktivasyonEkraniState extends State<AktivasyonEkrani> {
  static const _anahtar = 'aktivasyon';

  String? _kod;
  String? _gizli;
  DateTime? _bitis;

  /// Kodun toplam ömrü (ilerleme çubuğu); diskten okunan kodda 30 dk varsayılır.
  Duration _toplamSure = const Duration(minutes: 30);
  String _durum = 'yukleniyor';
  String? _hata;
  bool _tamamlaniyor = false;

  /// Tamamlama sunucuda reddedildiyse aynı kodla yeniden DENENMEZ (3 sn'lik
  /// döngü 429'a düşüyordu); kullanıcı "Yeni kod" ile baştan başlar.
  bool _tamamlaReddedildi = false;
  Timer? _sorgu;
  Timer? _saniye;

  @override
  void initState() {
    super.initState();
    _hazirla();
    _saniye = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _bitis != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _sorgu?.cancel();
    _saniye?.cancel();
    super.dispose();
  }

  Future<void> _hazirla() async {
    final kayitli = context.durum.tercihOku(_anahtar);
    if (kayitli != null) {
      final p = kayitli.split('|');
      final bitis = p.length == 3 ? DateTime.tryParse(p[2]) : null;
      if (bitis != null && bitis.isAfter(DateTime.now().add(const Duration(minutes: 1)))) {
        _kod = p[0];
        _gizli = p[1];
        _bitis = bitis;
        final k = bitis.difference(DateTime.now());
        if (k > _toplamSure) _toplamSure = k;
        _durum = 'bekliyor';
        setState(() {});
        _sorguyaBasla();
        return;
      }
    }
    await _yeniKod();
  }

  Future<void> _yeniKod() async {
    _sorgu?.cancel();
    setState(() {
      _durum = 'yukleniyor';
      _hata = null;
      _tamamlaReddedildi = false;
    });
    try {
      final r = (await context.api.post('/api/v1/cihaz-aktivasyon/baslat') as Map).cast<String, dynamic>();
      _kod = r['kod']?.toString();
      _gizli = r['gizli']?.toString();
      _bitis = DateTime.tryParse(r['bitis']?.toString() ?? '')?.toLocal() ?? DateTime.now().add(const Duration(minutes: 30));
      final toplam = _bitis!.difference(DateTime.now());
      _toplamSure = toplam.inSeconds > 0 ? toplam : const Duration(minutes: 30);
      if (!mounted) return;
      await context.durum.tercihYaz(_anahtar, '$_kod|$_gizli|${_bitis!.toIso8601String()}');
      if (!mounted) return;
      setState(() => _durum = 'bekliyor');
      _sorguyaBasla();
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() {
        _durum = 'hata';
        _hata = e.mesaj;
      });
      // Bağlantı yoksa kendiliğinden yeniden dene.
      _sorgu = Timer(const Duration(seconds: 5), _yeniKod);
    }
  }

  void _sorguyaBasla() {
    _sorgu?.cancel();
    _sorgu = Timer.periodic(const Duration(seconds: 3), (_) => _durumSor());
    _durumSor();
  }

  Future<void> _durumSor() async {
    if (_kod == null || _gizli == null || _tamamlaniyor) return;
    if (_bitis != null && DateTime.now().isAfter(_bitis!)) {
      await _yeniKod();
      return;
    }
    try {
      final r = (await context.api.post('/api/v1/cihaz-aktivasyon/durum', {'kod': _kod, 'gizli': _gizli}) as Map);
      final d = r['durum']?.toString() ?? 'bekliyor';
      if (!mounted) return;
      if (d == 'gecersiz') {
        await _yeniKod();
      } else if ((d == 'tanimlandi' || d == 'aktif') && !_tamamlaReddedildi) {
        await _tamamla();
      } else if (_durum != d || _hata != null) {
        setState(() {
          _durum = d;
          _hata = null;
        });
      }
    } on ApiHata catch (e) {
      if (mounted && e.baglantiYok) setState(() => _hata = e.mesaj);
    }
  }

  /// Demo anahtarı (mağaza incelemesi): cihazın kodu Demo Kafe'ye tanımlanır,
  /// ardından olağan "Aktive Et" akışı çalışır.
  Future<void> _demoAc() async {
    // Metin denetleyicisini pencere kendisi tutar: kapanış animasyonu sürerken
    // atılmış denetleyici kullanılmasın (önceden pencere dönünce hemen atılıyordu).
    final anahtar = await pencereAc<String>(
      context: context,
      builder: (c) => const _DemoAnahtariPenceresi(),
    );
    if (!mounted || anahtar == null || anahtar.trim().isEmpty) return;
    try {
      await context.api.post('/api/v1/cihaz-aktivasyon/demo', {'kod': _kod, 'gizli': _gizli, 'anahtar': anahtar.trim()});
      if (!mounted) return;
      await _tamamla();
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    }
  }

  Future<void> _tamamla() async {
    if (_tamamlaniyor) return;
    setState(() {
      _tamamlaniyor = true;
      _durum = 'tanimlandi';
    });
    try {
      await context.api.post('/api/v1/cihaz-aktivasyon/tamamla', {'kod': _kod, 'gizli': _gizli});
      _sorgu?.cancel();
      if (!mounted) return;
      await context.durum.tercihYaz(_anahtar, null);
      if (!mounted) return;
      await context.durum.aktiveEdildi();
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() {
        _tamamlaniyor = false;
        _hata = e.mesaj;
        if (!e.baglantiYok) _tamamlaReddedildi = true;
        // 423: başka cihaza kilitli / izin kaldırılmış — sorgu durur, yönetici çözmeli.
        if (e.kod == 423) {
          _sorgu?.cancel();
          _durum = 'kilitli';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final platform = platformAdi();
    final tur = cihazTuru(context);
    return GirisIskeleti(
      ust: GirisUstCubuk(
        baslik: 'Yeni cihaz',
        altSatir: '$platform · henüz tanımlı değil',
        servisler: () => girisServisleri(context, yalnizBaglanti: true),
        dinle: sunucuBagli,
      ),
      sol: (kompakt) => _bilgi(kompakt, '${tur.$1} · $platform', tur.$2),
      panel: (dar) => GirisPaneli(dar: dar, sol: _kodKarti(), sag: _adimlar(dar)),
      alt: GirisAltCubuk(
        sol: 'Sunucu: ${context.api.taban.host}',
        solIkon: Icons.dns_rounded,
        sag: 'BamBumPOS ${context.durum.surum} · Tanımlama bekleniyor',
      ),
    );
  }

  /// Sol sütun: saat + "Yeni cihaz" kartı (bu cihaz henüz bir işletmeye tanımlı değil).
  Widget _bilgi(bool kompakt, String cihaz, IconData ikon) {
    final kart = Container(
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
      decoration: BoxDecoration(
        color: const Color(0x1FFFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x24FFFFFF)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Icon(ikon, size: 19, color: GirisRenk.marka),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(cihaz, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
            const Text('Henüz bir işletmeye tanımlı değil', style: TextStyle(color: Color(0xBFFFFFFF), fontSize: 11.5)),
          ]),
        ),
      ]),
    );
    if (kompakt) {
      return Row(children: [Expanded(child: Align(alignment: Alignment.centerLeft, child: kart)), const SizedBox(width: 10), const GirisSaati(boyut: 40)]);
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const GirisSaati(),
      const SizedBox(height: 30),
      const GirisAyrac(),
      const SizedBox(height: 20),
      const Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.info_outline_rounded, size: 16, color: Colors.white),
        SizedBox(width: 7),
        Text('YENİ CİHAZ', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 2.2)),
      ]),
      const SizedBox(height: 10),
      kart,
    ]);
  }

  Widget _kodKarti() {
    final kalan = _bitis?.difference(DateTime.now());
    final kod = _kod;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const PanelBasligi(ikon: Icons.devices_rounded, baslik: 'Cihaz tanımlama kodu', alt: 'Bu kodu yönetim panelinde girin'),
      const SizedBox(height: 18),
      SizedBox(
        height: 56,
        child: _durum == 'yukleniyor' || kod == null
            ? const Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6, color: GirisRenk.marka)))
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < kod.length; i++) ...[
                    if (i == 3 && kod.length > 4)
                      Container(
                        width: 10,
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(color: GirisRenk.cizgi2, borderRadius: BorderRadius.circular(2)),
                      ),
                    Container(
                      width: 40,
                      height: 54,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: GirisRenk.cizgi2, width: 1.5),
                        boxShadow: const [BoxShadow(color: GirisRenk.cizgi2, offset: Offset(0, 2.5))],
                      ),
                      child: Text(kod[i], style: const TextStyle(fontSize: 29, fontWeight: FontWeight.w800, color: GirisRenk.yazi, height: 1)),
                    ),
                  ],
                ]),
              ),
      ),
      const SizedBox(height: 16),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: kalan == null || _toplamSure.inSeconds <= 0 ? 0 : (kalan.inSeconds / _toplamSure.inSeconds).clamp(0.0, 1.0),
          minHeight: 5,
          backgroundColor: GirisRenk.markaAcik,
          color: GirisRenk.marka,
        ),
      ),
      const SizedBox(height: 9),
      Row(children: [
        Flexible(child: _durumSatiri()),
        const SizedBox(width: 8),
        if (kalan != null && !kalan.isNegative && _durum == 'bekliyor')
          Text('${kalan.inMinutes}:${(kalan.inSeconds % 60).toString().padLeft(2, '0')} sonra yenilenir',
              style: const TextStyle(fontSize: 12, color: GirisRenk.yazi3, fontFeatures: [FontFeature.tabularFigures()])),
      ]),
      if (_hata != null) ...[
        const SizedBox(height: 10),
        Text(_hata!, textAlign: TextAlign.center, style: const TextStyle(color: GirisRenk.kirmizi, fontWeight: FontWeight.w600, fontSize: 13)),
      ],
      const SizedBox(height: 16),
      PanelDugmesi(ikon: Icons.refresh_rounded, etiket: 'Yeni kod üret', bas: _tamamlaniyor ? null : _yeniKod),
    ]);
  }

  /// Durum rozeti: "Yönetici bekleniyor" (sarı, yanıp sönen nokta) · tanımlandı · eşlenemedi · kod alınamadı.
  Widget _durumSatiri() {
    final (renk, zemin, metin) = switch (_durum) {
      'tanimlandi' => (const Color(0xFF166534), const Color(0xFFDCFCE7), 'Kod tanımlandı, cihaz açılıyor…'),
      'kilitli' => (const Color(0xFF991B1B), const Color(0xFFFEE2E2), 'Cihaz eşlenemedi'),
      'hata' => (const Color(0xFF92400E), const Color(0xFFFEF3C7), 'Kod alınamadı, yeniden deneniyor…'),
      _ => (const Color(0xFF92400E), const Color(0xFFFEF3C7), 'Yönetici bekleniyor'),
    };
    final nokta = switch (_durum) {
      'tanimlandi' => const SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF16A34A))),
      'kilitli' => const Icon(Icons.lock_rounded, size: 12, color: Color(0xFFDC2626)),
      _ => const _YanipSonenNokta(),
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          nokta,
          const SizedBox(width: 7),
          Flexible(child: Text(metin, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: renk, fontWeight: FontWeight.w600, fontSize: 12))),
        ]),
      ),
    );
  }

  Widget _adimlar(bool dar) {
    final hane = _kod?.length ?? 6;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const PanelBasligi(ikon: Icons.link_rounded, baslik: 'Bu cihazı işletmenize bağlayın'),
      const SizedBox(height: 16),
      const _Adim(ikon: Icons.dashboard_rounded, baslik: 'Cihazlar sayfasını açın', alt: 'İşletme Yönetimi › Cihazlar'),
      _Adim(ikon: Icons.add_circle_rounded, baslik: '“Yeni tanımlı cihaz”a basın', alt: '${dar ? 'Yukarıdaki' : 'Yandaki'} $hane haneli kodu girin'),
      const _Adim(ikon: Icons.tune_rounded, baslik: 'Ad verin, ekranı seçin', alt: 'Sipariş, Kasa, Mutfak…'),
      const _Adim(ikon: Icons.check_circle_rounded, baslik: 'Kaydedin, cihaz açılır', alt: "Personel kendi PIN'iyle girer", son: true),
      const SizedBox(height: 14),
      // Mağaza incelemesi / tanıtım: işletmesi olmayan biri Demo Kafe'yi dener.
      PanelDugmesi(ikon: Icons.key_rounded, etiket: 'Demo anahtarım var', bas: _tamamlaniyor || _kod == null ? null : _demoAc),
    ]);
  }
}

class _DemoAnahtariPenceresi extends StatefulWidget {
  const _DemoAnahtariPenceresi();

  @override
  State<_DemoAnahtariPenceresi> createState() => _DemoAnahtariPenceresiState();
}

class _DemoAnahtariPenceresiState extends State<_DemoAnahtariPenceresi> {
  final _alan = TextEditingController();

  @override
  void dispose() {
    _alan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Demo anahtarı'),
        content: TextField(
          controller: _alan,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(hintText: 'Size verilen demo anahtarı'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(context, _alan.text), child: const Text('Bağlan')),
        ],
      );
}

/// Zaman çizelgesi adımı: yuvarlak simge, alttaki adıma bağlanan ince çizgi.
class _Adim extends StatelessWidget {
  const _Adim({required this.ikon, required this.baslik, required this.alt, this.son = false});
  final IconData ikon;
  final String baslik;
  final String alt;
  final bool son;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Column(children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(shape: BoxShape.circle, color: son ? const Color(0xFFDCFCE7) : GirisRenk.markaAcik),
            child: Icon(ikon, size: 16, color: son ? GirisRenk.yesil : GirisRenk.marka),
          ),
          if (!son) Expanded(child: Container(width: 1.5, margin: const EdgeInsets.symmetric(vertical: 3), color: GirisRenk.cizgi2)),
        ]),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: 1, bottom: son ? 0 : 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(baslik, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: GirisRenk.yazi, height: 1.3)),
              Text(alt, style: const TextStyle(fontSize: 12, color: GirisRenk.yazi3, height: 1.35)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// "Yönetici bekleniyor" noktası: saniyede bir yanıp söner (yalnız kendi katmanını boyar).
class _YanipSonenNokta extends StatefulWidget {
  const _YanipSonenNokta();

  @override
  State<_YanipSonenNokta> createState() => _YanipSonenNoktaState();
}

class _YanipSonenNoktaState extends State<_YanipSonenNokta> {
  Timer? _t;
  bool _acik = true;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 600), (_) {
      if (mounted) setState(() => _acik = !_acik);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedOpacity(
          opacity: _acik ? 1 : .25,
          duration: Hareket.sure(const Duration(milliseconds: 200)),
          child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFF59E0B), shape: BoxShape.circle)),
        ),
      );
}
