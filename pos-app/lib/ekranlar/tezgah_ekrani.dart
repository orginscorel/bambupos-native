import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import 'cerceve.dart' show kabukTumuAc;
import 'urun_gorseli.dart';
import '../core/bicim.dart';
import '../core/ses.dart';
import '../core/durum.dart';
import '../core/katalog_deposu.dart';
import '../core/modeller.dart';
import 'ortak.dart';
import 'urun_secimi.dart';

/// KAFE TEZGÂHI (web Panel/Tezgah/Index.vue) — yalnız işletme türü
/// self servis kafe olan işletmede (oturum isletme_turu.tezgah == true).
///  - Çoklu sepet (sekme), cihazda saklanır.
///  - Tek dokunuş: boy düğmesi (K / O / B) varsayılan seçeneklerle ekler;
///    kart seçenek penceresini açar.
///  - Ödeme: Nakit (para üstü) / Kart / diğer açık yöntemler → sipariş
///    barista ekranına düşer, sıra no verilir.
///  - Siparişler çekmecesi: Hazır · Teslim edildi · etiket / fiş.
/// Uçlar: /api/v1/tezgah/{ayarlar,tamamla,aktif,{id}/durum,{id}/etiket,{id}/fis,{id}/hazirlik}.
class TezgahEkrani extends StatefulWidget {
  const TezgahEkrani({super.key});

  @override
  State<TezgahEkrani> createState() => _TezgahEkraniState();
}

class _Satir {
  _Satir({
    required this.anahtar,
    required this.urunId,
    required this.ad,
    this.gorsel,
    this.varyantId,
    required this.secenekler,
    required this.detay,
    required this.adet,
    required this.not,
    required this.birim,
  });

  factory _Satir.jsondan(Map<String, dynamic> j) => _Satir(
        anahtar: '${j['anahtar']}',
        urunId: (j['urunId'] as num).toInt(),
        ad: '${j['ad'] ?? ''}',
        gorsel: j['gorsel'] as String?,
        varyantId: (j['varyantId'] as num?)?.toInt(),
        secenekler: [for (final x in (j['secenekler'] as List? ?? const [])) (x as num).toInt()],
        detay: '${j['detay'] ?? ''}',
        adet: (j['adet'] as num?)?.toInt() ?? 1,
        not: '${j['not'] ?? ''}',
        birim: (j['birim'] as num?)?.toInt() ?? 0,
      );

  final String anahtar;
  final int urunId;
  final String ad;
  final String? gorsel;
  final int? varyantId;
  final List<int> secenekler;
  final String detay;
  int adet;
  final String not;
  final int birim;

  Map<String, dynamic> json() => {
        'anahtar': anahtar,
        'urunId': urunId,
        'ad': ad,
        'gorsel': gorsel,
        'varyantId': varyantId,
        'secenekler': secenekler,
        'detay': detay,
        'adet': adet,
        'not': not,
        'birim': birim,
      };
}

class _Sepet {
  _Sepet(this.id);
  factory _Sepet.jsondan(Map<String, dynamic> j) => _Sepet((j['id'] as num).toInt())
    ..musteri = '${j['musteri'] ?? ''}'
    ..nerede = j['nerede'] == 'burada' ? 'burada' : 'paket'
    ..satirlar.addAll([for (final s in (j['satirlar'] as List? ?? const [])) _Satir.jsondan((s as Map).cast<String, dynamic>())]);

  final int id;
  String musteri = '';
  String nerede = 'paket';
  final List<_Satir> satirlar = [];

  int get adet => satirlar.fold(0, (t, x) => t + x.adet);
  int get toplam => satirlar.fold(0, (t, x) => t + x.birim * x.adet);

  Map<String, dynamic> json() => {'id': id, 'musteri': musteri, 'nerede': nerede, 'satirlar': [for (final s in satirlar) s.json()]};
}

String _kisaBoy(String ad) {
  final a = ad.toLowerCase();
  if (a.startsWith('küç') || a.startsWith('kuc')) return 'K';
  if (a.startsWith('ort')) return 'O';
  if (a.startsWith('büy') || a.startsWith('buy')) return 'B';
  if (a.startsWith('tek')) return 'Tek';
  if (a.startsWith('dub')) return 'Duble';
  return ad.length > 4 ? ad.substring(0, 4) : ad;
}

class _TezgahEkraniState extends State<TezgahEkrani> {
  late final UygulamaDurumu _d = context.durum;
  Api get _api => _d.api;

  Katalog? _katalog;
  bool _yukleniyor = true;
  Object _kat = 'sik';
  final _ara = TextEditingController();

  List<({String k, String ad})> _yontemler = const [];
  bool _odemeYetkisi = false;
  bool _hazirlamaYetkisi = false;
  int _siradaki = 1;

  final List<_Sepet> _sepetler = [_Sepet(1)];
  int _aktifId = 1;
  String? _sonEklenen;
  Timer? _sonZaman;

  List<Map<String, dynamic>> _siparisler = const [];
  Timer? _yoklama;
  bool _gonderiliyor = false;

  _Sepet get _aktif => _sepetler.firstWhere((s) => s.id == _aktifId, orElse: () => _sepetler.first);
  String get _depo => 'tz_sepet_${_d.oturum?.operatorId ?? 0}';

  @override
  void initState() {
    super.initState();
    _geriYukle();
    _yukle();
    _yoklama = Timer.periodic(const Duration(seconds: 8), (_) => _siparisYukle());
    unawaited(_stokYukle());
    unawaited(_yaziciYukle());
  }

  @override
  void dispose() {
    _yoklama?.cancel();
    _sonZaman?.cancel();
    _ara.dispose();
    super.dispose();
  }

  /* ───────── yükleme ───────── */

  Future<void> _yukle() async {
    final k = await KatalogDeposu.ornek.yukle(_d);
    if (!mounted) return;
    setState(() {
      _katalog = k;
      _yukleniyor = false;
      if (k != null && k.sikKullanilan.isEmpty && _gorunurKategoriler(k).isNotEmpty) _kat = _gorunurKategoriler(k).first.id;
    });
    try {
      final r = (await _api.get('/api/v1/tezgah/ayarlar') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _yontemler = [
          for (final y in (r['yontemler'] as List? ?? const []).whereType<Map>()) (k: '${y['k']}', ad: '${y['ad']}'),
        ];
        _odemeYetkisi = r['odeme_yetkisi'] == true;
        _hazirlamaYetkisi = r['hazirlama_yetkisi'] == true;
        _siradaki = (r['siradaki_no'] as num?)?.toInt() ?? 1;
      });
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Tezgâh ayarları alınamadı', e.mesaj, hata: true);
    }
    unawaited(_siparisYukle());
  }

  Future<void> _siparisYukle() async {
    try {
      final r = (await _api.get('/api/v1/tezgah/aktif') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _siparisler = (r['siparisler'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _siradaki = (r['siradaki_no'] as num?)?.toInt() ?? _siradaki;
      });
    } catch (_) {}
  }

  /* ───────── sepetler (cihazda saklı) ───────── */

  void _geriYukle() {
    try {
      final ham = _d.tercihOku(_depo);
      if (ham == null) return;
      final v = (jsonDecode(ham) as Map).cast<String, dynamic>();
      final l = [for (final s in (v['s'] as List? ?? const [])) _Sepet.jsondan((s as Map).cast<String, dynamic>())];
      if (l.isEmpty) return;
      _sepetler
        ..clear()
        ..addAll(l);
      final a = (v['a'] as num?)?.toInt();
      _aktifId = l.any((s) => s.id == a) ? a! : l.first.id;
    } catch (_) {}
  }

  void _sakla() {
    unawaited(_d.tercihYaz(_depo, jsonEncode({'s': [for (final s in _sepetler) s.json()], 'a': _aktifId})));
  }

  void _degis(VoidCallback f) {
    setState(f);
    _sakla();
  }

  void _yeniSepet() => _degis(() {
        final id = _sepetler.map((s) => s.id).fold(0, math.max) + 1;
        _sepetler.add(_Sepet(id));
        _aktifId = id;
      });

  Future<void> _sepetiKapat(_Sepet s, {bool sor = true}) async {
    if (sor && s.satirlar.isNotEmpty && !await onayla(context, '${_etiket(s)} silinsin mi?', 'Sepetteki ürünler silinir.', onay: 'Sil', tehlikeli: true)) return;
    _degis(() {
      _sepetler.remove(s);
      if (_sepetler.isEmpty) _sepetler.add(_Sepet(1));
      if (!_sepetler.any((x) => x.id == _aktifId)) _aktifId = _sepetler.last.id;
    });
  }

  String _etiket(_Sepet s) => s.musteri.trim().isNotEmpty ? s.musteri.trim() : 'Sepet ${_sepetler.indexOf(s) + 1}';

  /* ───────── ekleme ───────── */

  List<Kategori> _gorunurKategoriler(Katalog k) => k.doluKategoriler.where((c) => _posUrunleri(k.kategoriUrunleri(c.id)).isNotEmpty).toList();

  List<Urun> _posUrunleri(List<Urun> l) => l.where((u) {
        final ch = u.ham['channels'];
        return ch is! List || ch.isEmpty || ch.contains('pos');
      }).toList();

  List<Urun> get _gorunen {
    final k = _katalog;
    if (k == null) return const [];
    final q = aramaAnahtari(_ara.text.trim());
    if (q.isNotEmpty) return _posUrunleri(k.urunler).where((u) => u.arama.contains(q)).toList();
    if (_kat == 'sik') return _posUrunleri(k.sikKullanilan).take(24).toList();
    return _posUrunleri(k.kategoriUrunleri(_kat as int));
  }

  List<int> _varsayilanlar(Urun u) => [for (final g in u.gruplar) ...g.secenekler.where((s) => s.varsayilan).map((s) => s.id)];

  /// Zorunlu grupların varsayılanı varsa tek dokunuşla eklenebilir.
  bool _hizliEklenir(Urun u) => u.gruplar.every((g) {
        final n = g.secenekler.where((s) => s.varsayilan).length;
        return n >= g.enAz && (!g.zorunlu || n >= math.max(1, g.enAz));
      });

  int _grupFiyati(SecenekGrubu g, List<int> ids) {
    final f = g.secenekler.where((s) => ids.contains(s.id)).map((s) => s.fiyat).toList()..sort((a, b) => b - a);
    return f.skip(math.max(0, g.ucretsizLimit)).fold(0, (t, x) => t + x);
  }

  int _birim(Urun u, int? varyantId, List<int> ids) {
    final v = u.varyantlar.where((x) => x.id == varyantId).firstOrNull;
    return (v != null ? v.fiyat : u.fiyat) + u.gruplar.fold(0, (t, g) => t + _grupFiyati(g, ids));
  }

  /// Ses/haptic geri bildirim — eklendi (kısa onay) / bulunamadı-tükendi (çift bip).
  /// Hızlı satışla aynı; market/manav/bakkal taramasında sesli onay verir.
  void _bip(bool iyi) {
    if (iyi) {
      HapticFeedback.selectionClick();
      if (Platform.isWindows) BildirimSesi.onay();
    } else {
      HapticFeedback.heavyImpact();
      if (Platform.isWindows) {
        BildirimSesi.bip();
      } else {
        SystemSound.play(SystemSoundType.alert);
      }
    }
  }

  void _koy(Urun u, int? varyantId, List<int> ids, int adet, String not, {int? birim}) {
    _bip(true);
    final v = u.varyantlar.where((x) => x.id == varyantId).firstOrNull;
    final sirali = [...ids]..sort();
    final anahtar = [u.id, v?.id ?? 0, sirali.join('-'), not].join('|');
    final sec = [for (final g in u.gruplar) ...g.secenekler.where((s) => ids.contains(s.id) && !s.varsayilan).map((s) => s.ad)];
    _degis(() {
      final s = _aktif;
      final var_ = s.satirlar.where((x) => x.anahtar == anahtar).firstOrNull;
      if (var_ != null) {
        var_.adet = math.min(99, var_.adet + adet);
      } else {
        s.satirlar.add(_Satir(
          anahtar: anahtar,
          urunId: u.id,
          ad: u.ad,
          gorsel: u.gorsel,
          varyantId: v?.id,
          secenekler: sirali,
          detay: [?v?.ad, ...sec].join(' · '),
          adet: adet,
          not: not,
          birim: birim ?? _birim(u, v?.id, ids),
        ));
      }
      _sonEklenen = anahtar;
    });
    HapticFeedback.selectionClick();
    _sonZaman?.cancel();
    _sonZaman = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _sonEklenen = null);
    });
  }

  // DÜZENLE MODU (web duzenleModu): kalem ikonu açıkken ürüne dokununca satış yerine
  // ürün düzenleme formu açılır (ad/fiyat/satışta/kategori/hızlı).
  bool _duzenleModu = false;
  bool get _duzenleYetki => context.durum.oturum?.yetki('catalog.update') ?? false;

  Future<void> _urunDokun(Urun u) async {
    if (_duzenleModu) {
      await _urunDuzenle(u);
      return;
    }
    if (!u.mevcut) {
      _bip(false);
      return;
    }
    if (u.varyantlar.isEmpty && u.gruplar.isEmpty) {
      _koy(u, null, const [], 1, '');
      return;
    }
    await _pencere(u);
  }

  /// Ürün düzenleme formu (web UrunFormu — çekirdek alanlar; görsel yükleme native'de
  /// image_picker olmadığından henüz yok, mevcut görsel korunur).
  Future<void> _urunDuzenle(Urun u) async {
    final k = _katalog;
    final ok = await cekmeceAc<bool>(
      context,
      baslik: 'Ürün düzenle',
      genislik: 460,
      icerik: (_) => _UrunDuzenleForm(urun: u, kategoriler: k == null ? const [] : _gorunurKategoriler(k)),
    );
    if (ok == true && mounted) {
      _bip(true);
      await _yukle();
    }
  }

  /// Stok paneli (web /api/v1/tezgah/stok — kritik/azalan hammaddeler, salt-okunur).
  Future<void> _stokAc() async {
    await cekmeceAc<void>(context, baslik: 'Stok', genislik: 520, icerik: (_) => const _StokPaneli());
  }

  Future<void> _boyDokun(Urun u, Varyant v) async {
    if (!u.mevcut) return;
    if (!_hizliEklenir(u)) {
      await _pencere(u);
      return;
    }
    _koy(u, v.id, _varsayilanlar(u), 1, '');
  }

  Future<void> _pencere(Urun u, {_Satir? duzenle}) async {
    final s = await urunSecimiAc(context, u, kanal: 'pickup', ilkNot: duzenle?.not, onay: duzenle == null ? 'Sepete ekle' : 'Güncelle');
    if (s == null || !mounted) return;
    if (duzenle != null) _degis(() => _aktif.satirlar.remove(duzenle));
    _koy(u, s.varyantId, s.secenekler, s.adet, (s.not ?? '').trim(), birim: s.birimFiyat);
  }

  void _adet(_Satir x, int d) => _degis(() {
        x.adet = math.min(99, x.adet + d);
        if (x.adet <= 0) _aktif.satirlar.remove(x);
      });

  /* ───────── ödeme ───────── */

  ({String k, String ad})? get _kart =>
      _yontemler.where((y) => y.k == 'credit_card').firstOrNull ?? _yontemler.where((y) => y.k != 'cash').firstOrNull;

  Future<void> _ode(String yontem) async {
    final s = _aktif;
    if (s.satirlar.isEmpty || !_odemeYetkisi || _gonderiliyor) return;
    int? alinan;
    if (yontem == 'cash') {
      final r = await nakitPenceresi(context, s.toplam);
      if (r == null) return;
      alinan = r > 0 ? r : null;
    }
    final anahtar = '${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(1 << 30)}';
    setState(() => _gonderiliyor = true);
    try {
      final v = (await _api.post('/api/v1/tezgah/tamamla', {
        'kalemler': [
          for (final x in s.satirlar)
            {'product_id': x.urunId, 'variant_id': x.varyantId, 'option_ids': x.secenekler, 'qty': x.adet, 'note': x.not.isEmpty ? null : x.not},
        ],
        'odemeler': [
          {'method': yontem, 'amount_minor': s.toplam, 'tendered_minor': alinan},
        ],
        'musteri': s.musteri.trim().isEmpty ? null : s.musteri.trim(),
        'nerede': s.nerede,
        'anahtar': anahtar,
      }) as Map)
          .cast<String, dynamic>();
      if (_sepetler.length > 1) {
        await _sepetiKapat(s, sor: false);
      } else {
        _degis(() {
          s.satirlar.clear();
          s.musteri = '';
          s.nerede = 'paket';
        });
      }
      final ustu = (v['para_ustu_minor'] as num?)?.toInt() ?? 0;
      if (mounted) setState(() => _sonSiparis = (id: (v['id'] as num?)?.toInt() ?? 0, baslik: '${v['baslik'] ?? 'Sipariş'}', ustu: ustu));
      if (_stokAcik) unawaited(_stokYukle());
      if (mounted) context.bildir2('${v['baslik']} barista ekranına gönderildi', ustu > 0 ? 'Para üstü ${para(ustu)}' : '');
      unawaited(_siparisYukle());
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Sipariş tamamlanamadı', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  /* ───────── çizim — web Panel/Tezgah/Index.vue (toparlı görünüm 2026-11-15) birebir ─────────
     Ölçüler web CSS'inden: üst çubuk 42px sade düğmeler, kategori paneli 204px (≥1100) /
     yatay haplar (<1100), ürün ızgarası auto-fill minmax(128px) gap 8, kart görseli 74px,
     sağ panel 420px (≥1100) / 360px; ≤760px tek sütun (uygulamada alt sepet çubuğu). */

  static const _turuncu = Color(0xFFD97706); // web .ub.uyari / stok kritik simgesi
  static const _turuncuKoyu = Color(0xFFB45309); // web .tz-yuy
  static const List<BoxShadow> _golge = [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))];

  // Stok (web stok.eklenti + stokUyari/stokKritik): üst çubuk düğmesi ve rozeti.
  bool _stokAcik = false;
  int _stokUyari = 0;
  int _stokKritik = 0;

  Future<void> _stokYukle() async {
    try {
      final r = (await _api.get('/api/v1/tezgah/stok') as Map).cast<String, dynamic>();
      final l = (r['kalemler'] as List? ?? const []).whereType<Map>();
      if (!mounted) return;
      setState(() {
        _stokAcik = r['acik'] == true;
        _stokUyari = l.where((k) => k['durum'] != 'iyi').length;
        _stokKritik = l.where((k) => k['durum'] == 'kritik' || k['durum'] == 'bitti').length;
      });
    } catch (_) {}
  }

  // Yazıcılar (web yazici.liste): fiş yazıcısı yoksa üst çubukta turuncu nokta + sepette uyarı.
  bool _yaziciYuklendi = false;
  List<Map<String, dynamic>> _yazicilar = const [];
  bool get _fisUyari => _yaziciYuklendi && !_yazicilar.any((y) => y['fis'] == true);

  Future<void> _yaziciYukle() async {
    try {
      final r = (await _api.get('/api/v1/tezgah/yazici') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _yazicilar = (r['yazicilar'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _yaziciYuklendi = true;
      });
    } catch (_) {}
  }

  Future<void> _yaziciPaneliAc() async {
    await cekmeceAc<void>(context, baslik: 'Fiş ve etiket', genislik: 520, icerik: (_) => _YaziciPaneli(api: _api, siradaki: _siradaki));
    unawaited(_yaziciYukle());
  }

  // Son gönderilen sipariş (web sonSiparis): sepetin altında "… gönderildi · para üstü" satırı.
  ({int id, String baslik, int ustu})? _sonSiparis;

  Future<void> _sonFisEtiket() async {
    final s = _sonSiparis;
    if (s == null) return;
    Future<void> bas(String tur) async {
      try {
        final r = (await _api.post('/api/v1/tezgah/${s.id}/$tur', const <String, dynamic>{}) as Map).cast<String, dynamic>();
        final n = (r['basilan'] as num?)?.toInt() ?? 0;
        if (mounted) {
          context.bildir2(switch (tur) { 'etiket' => '$n etiket yazıcıya gönderildi', 'hazirlik' => 'Barista fişi yazıcıya gönderildi', _ => 'Fiş yazıcıya gönderildi' }, '');
        }
      } on ApiHata catch (e) {
        if (mounted) context.bildir2('Yazdırılamadı', e.mesaj, hata: true);
      }
    }

    await cekmeceAc<void>(
      context,
      baslik: '${s.baslik} · fiş ve etiket',
      genislik: 420,
      icerik: (c) => Padding(
        padding: const EdgeInsets.all(14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (tur, ad, ikon) in [('fis', 'Fişi bas', Icons.receipt_long_outlined), ('etiket', 'Bardak etiketlerini bas', Icons.local_offer_outlined), ('hazirlik', 'Barista fişini bas', Icons.local_cafe_outlined)])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), alignment: Alignment.centerLeft),
                onPressed: () => bas(tur),
                icon: Icon(ikon, size: 19),
                label: Text(ad, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
              ),
            ),
        ]),
      ),
    );
  }

  void _katSec(Object id) => setState(() {
        _kat = id;
        _ara.clear();
      });

  /// Web katIkon: tatlı/pasta → pasta; atıştırmalık/sandviç/yemek → çatal-bıçak;
  /// soğuk/frozen/çay/ferah → bardak; diğerleri → kahve fincanı.
  IconData _katIkon(String ad) {
    final a = ad.toLowerCase();
    if (a.contains('tatlı') || a.contains('pasta')) return Icons.cake_outlined;
    if (a.contains('atıştır') || a.contains('sandviç') || a.contains('yemek')) return Icons.restaurant_outlined;
    if (a.contains('soğuk') || a.contains('frozen') || a.contains('çay') || a.contains('ferah')) return Icons.local_drink_outlined;
    return Icons.local_cafe_outlined;
  }

  List<({String ad, Object id, IconData ikon, int? adet})> _katOgeleri() {
    final k = _katalog;
    if (k == null) return const [];
    return [
      (ad: 'Sık satılan', id: 'sik', ikon: Icons.trending_up_rounded, adet: null),
      for (final c in _gorunurKategoriler(k)) (ad: c.ad, id: c.id, ikon: _katIkon(c.ad), adet: _posUrunleri(k.kategoriUrunleri(c.id)).length),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final g = MediaQuery.sizeOf(context);
    final dar = g.width <= 760; // web @media (max-width: 760px)
    final orta = g.width < 1100; // web @media (max-width: 1100px)
    final alcak = !dar && g.height <= 760; // web (max-height: 760px) and (min-width: 761px)

    final govde = orta
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _katYatay(),
            const SizedBox(height: 10),
            Expanded(child: _izgara(alcak)),
          ])
        : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 204, child: _katDikey()),
            const SizedBox(width: 10),
            Expanded(child: _izgara(alcak)),
          ]);

    final sol = ColoredBox(
      color: Renk.ic,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _ustCubuk(g.width, dar),
          const SizedBox(height: 10),
          Expanded(child: govde),
        ]),
      ),
    );

    if (!dar) {
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: sol),
        Container(
          width: orta ? 360 : 420,
          decoration: BoxDecoration(color: Renk.yuzey, border: Border(left: BorderSide(color: Renk.cizgi))),
          child: _sepetPaneli(alcak: alcak),
        ),
      ]);
    }
    // Dar ekran: web sepeti ürünlerin altına koyar; uygulamada alt çubuktan açılır.
    final s = _aktif;
    return Column(children: [
      Expanded(child: sol),
      Material(
        color: Renk.yuzey,
        child: InkWell(
          onTap: () => cekmeceAc<void>(context, baslik: _etiket(s), icerik: (_) => StatefulBuilder(builder: (_, yen) => _sepetPaneli(yenile: () => yen(() {})))),
          child: Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
            child: Row(children: [
              Icon(Icons.shopping_bag_outlined, color: Renk.marka),
              const SizedBox(width: 10),
              Text(s.satirlar.isEmpty ? 'Sepet boş' : '${s.adet} ürün', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(para(s.toplam), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(width: 6),
              const Icon(Icons.keyboard_arrow_up_rounded),
            ]),
          ),
        ),
      ),
    ]);
  }

  /* ── üst çubuk (web .tz-ust) ── */

  Widget _ustCubuk(double w, bool dar) {
    final hazir = _siparisler.where((s) => s['durum'] == 'hazir').length;
    final bekleyen = _siparisler.where((s) => s['durum'] != 'teslim').length;
    final yazili = w >= 1280; // web: .yz etiketleri 1280px altında gizli
    final menu = _ub(ikon: Icons.dashboard_outlined, ipucu: 'Menü — diğer ekranlar', bas: kabukTumuAc);
    final dugmeler = <Widget>[
      if (!dar)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: 'Sıradaki ', style: TextStyle(fontSize: 13, color: Renk.soluk)),
              TextSpan(text: '#$_siradaki', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.yazi)),
            ]),
          ),
        ),
      _ub(
        ikon: Icons.assignment_outlined,
        ipucu: 'Hazırlanan siparişler',
        etiket: yazili ? 'Siparişler' : null,
        koyu: true,
        vurgu: hazir > 0,
        rozet: bekleyen,
        bas: _siparislerCekmecesi,
      ),
      if (_stokAcik)
        _ub(
          ikon: Icons.inventory_2_outlined,
          ipucu: 'Stok — kritik ve azalan hammaddeler',
          ikonRengi: _stokKritik > 0 ? _turuncu : null,
          rozet: _stokUyari,
          bas: () async {
            await _stokAc();
            unawaited(_stokYukle());
          },
        ),
      if (_duzenleYetki)
        _ub(
          ikon: _duzenleModu ? Icons.check_rounded : Icons.edit_outlined,
          ipucu: _duzenleModu ? 'Düzenlemeyi bitir' : 'Ürün, fiyat ve ek ürünleri düzenle',
          etiket: yazili ? (_duzenleModu ? 'Bitti' : 'Düzenle') : null,
          dolu: _duzenleModu,
          bas: () => setState(() => _duzenleModu = !_duzenleModu),
        ),
      _ub(
        ikon: Icons.print_outlined,
        ipucu: 'Fiş ve etiket — yazıcı, önizleme',
        ikonRengi: _fisUyari ? _turuncu : null,
        nokta: _fisUyari,
        bas: _yaziciPaneliAc,
      ),
      if (_d.oturum?.operatorVar == true) _ub(ikon: Icons.lock_outline_rounded, ipucu: 'Ekranı kilitle — geri dönmek için PIN gerekir', bas: _d.kilitle),
    ];
    final aralikli = <Widget>[
      for (var i = 0; i < dugmeler.length; i++) ...[if (i > 0) const SizedBox(width: 6), dugmeler[i]],
    ];
    if (dar) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [menu, const SizedBox(width: 6), Expanded(child: _araKutusu())]),
        const SizedBox(height: 8),
        SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(top: 6, right: 6), child: Row(children: aralikli)),
      ]);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 5, right: 5), // rozetler (-5px) kırpılmasın
      child: Row(children: [
        menu,
        const SizedBox(width: 6),
        Expanded(child: _araKutusu()),
        const SizedBox(width: 6),
        ...aralikli,
      ]),
    );
  }

  /// Web .tz-ust .ub: 42px, köşe 12, sade (kenarsız, hafif gölge), simge 19.
  Widget _ub({
    required IconData ikon,
    required String ipucu,
    String? etiket,
    int rozet = 0,
    bool vurgu = false,
    bool dolu = false,
    bool koyu = false,
    bool nokta = false,
    Color? ikonRengi,
    VoidCallback? bas,
  }) {
    final zemin = dolu ? Renk.marka : (vurgu ? Renk.markaAcik : Renk.yuzey);
    final renk = dolu ? Colors.white : (vurgu ? Renk.marka : (koyu ? Renk.yazi : Renk.soluk));
    final yuvarlak = BorderRadius.circular(12);
    return Tooltip(
      message: ipucu,
      child: Stack(clipBehavior: Clip.none, children: [
        DecoratedBox(
          decoration: BoxDecoration(borderRadius: yuvarlak, boxShadow: _golge),
          child: Material(
            color: zemin,
            borderRadius: yuvarlak,
            child: InkWell(
              borderRadius: yuvarlak,
              onTap: bas,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 42, minHeight: 42, maxHeight: 42),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(ikon, size: 19, color: ikonRengi ?? renk),
                    if (etiket != null) ...[
                      const SizedBox(width: 6),
                      Text(etiket, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: renk)),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (rozet > 0)
          Positioned(
            top: -5,
            right: -5,
            child: Container(
              constraints: const BoxConstraints(minWidth: 18),
              height: 18,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: vurgu ? Renk.marka : Renk.yazi, borderRadius: BorderRadius.circular(999)),
              child: Text('$rozet', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: vurgu ? Colors.white : Renk.yuzey)),
            ),
          ),
        if (nokta)
          Positioned(
            top: 7,
            right: 7,
            child: Container(width: 7, height: 7, decoration: const BoxDecoration(color: _turuncu, shape: BoxShape.circle)),
          ),
      ]),
    );
  }

  /// Web .tz-ara: 42px, kenarsız, hafif gölge; odakta marka kenarı.
  Widget _araKutusu() {
    final dolu = _ara.text.trim().isNotEmpty;
    final kenar = OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.transparent));
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), boxShadow: _golge),
      child: SizedBox(
        height: 42,
        child: TextField(
          controller: _ara,
          onChanged: (_) => setState(() {}),
          style: TextStyle(fontSize: 15, color: Renk.yazi),
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Renk.yuzey,
            hintText: 'Ürün ara (latte, mocha…)',
            hintStyle: TextStyle(fontSize: 15, color: Renk.soluk),
            prefixIcon: Icon(Icons.search_rounded, size: 18, color: Renk.soluk),
            prefixIconConstraints: const BoxConstraints(minWidth: 40),
            suffixIcon: dolu ? IconButton(onPressed: () => setState(_ara.clear), icon: Icon(Icons.close_rounded, size: 16, color: Renk.soluk)) : null,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: kenar,
            enabledBorder: kenar,
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.marka)),
          ),
        ),
      ),
    );
  }

  /* ── kategoriler (web .tz-kat) ── */

  Widget _katDikey() {
    final l = _katOgeleri();
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: l.length,
      separatorBuilder: (_, _) => const SizedBox(height: 7),
      itemBuilder: (_, i) {
        final o = l[i];
        final on = _kat == o.id && _ara.text.trim().isEmpty;
        final sekil = RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: on ? Renk.marka : Renk.cizgi));
        return Material(
          color: on ? Renk.markaAcik : Renk.yuzey,
          shape: sekil,
          child: InkWell(
            customBorder: sekil,
            onTap: () => _katSec(o.id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 66),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(9, 8, 10, 8),
                child: Row(children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(color: on ? Renk.marka : Renk.ic, borderRadius: BorderRadius.circular(12)),
                    child: Icon(o.ikon, size: 23, color: on ? Colors.white : Renk.soluk),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(o.ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: Renk.yazi)),
                  ),
                  if (o.adet != null)
                    Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(999)),
                      child: Text('${o.adet}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.soluk)),
                    ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  /// <1100px: yatay haplar (web .tz-kat flex-direction: row; sayı gizli).
  Widget _katYatay() {
    final l = _katOgeleri();
    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: l.length,
        separatorBuilder: (_, _) => const SizedBox(width: 7),
        itemBuilder: (_, i) {
          final o = l[i];
          final on = _kat == o.id && _ara.text.trim().isEmpty;
          final sekil = StadiumBorder(side: BorderSide(color: on ? Renk.marka : Renk.cizgi));
          return Material(
            color: on ? Renk.markaAcik : Renk.yuzey,
            shape: sekil,
            child: InkWell(
              customBorder: sekil,
              onTap: () => _katSec(o.id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: on ? Renk.marka : Renk.ic, shape: BoxShape.circle),
                    child: Icon(o.ikon, size: 19, color: on ? Colors.white : Renk.soluk),
                  ),
                  const SizedBox(width: 11),
                  Text(o.ad, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }

  /* ── ürün ızgarası (web .tz-izgara / .tz-urun) ── */

  Widget _izgara(bool alcak) {
    if (_yukleniyor) return Center(child: Text('Menü yükleniyor…', style: TextStyle(color: Renk.soluk)));
    final l = _gorunen;
    final bos = _ara.text.trim().isNotEmpty
        ? 'Eşleşen ürün yok.'
        : _katalog == null
            ? 'Menü yüklenemedi.'
            : _kat == 'sik'
                ? 'Henüz satış yok — bir kategori seçin.'
                : 'Bu kategoride ürün yok.';
    return LayoutBuilder(builder: (_, kutu) {
      const bosluk = 8.0;
      final n = math.max(1, ((kutu.maxWidth + bosluk) / (128 + bosluk)).floor());
      final satirlar = [for (var i = 0; i < l.length; i += n) l.sublist(i, math.min(i + n, l.length))];
      final ust = <Widget>[if (_duzenleModu) _duzenBandi()];
      return ListView.builder(
        padding: const EdgeInsets.only(bottom: 12),
        itemCount: ust.length + (l.isEmpty ? 1 : satirlar.length),
        itemBuilder: (_, i) {
          if (i < ust.length) return Padding(padding: const EdgeInsets.only(bottom: bosluk), child: ust[i]);
          if (l.isEmpty) {
            return Padding(padding: const EdgeInsets.symmetric(vertical: 30), child: Text(bos, textAlign: TextAlign.center, style: TextStyle(color: Renk.soluk)));
          }
          final s = satirlar[i - ust.length];
          return Padding(
            padding: const EdgeInsets.only(bottom: bosluk),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = 0; j < n; j++) ...[
                  if (j > 0) const SizedBox(width: bosluk),
                  Expanded(child: j < s.length ? _urunKarti(s[j], alcak) : const SizedBox.shrink()),
                ],
              ]),
            ),
          );
        },
      );
    });
  }

  Widget _duzenBandi() => Container(
        padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
        decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.marka)),
        child: Row(children: [
          Icon(Icons.edit_outlined, size: 17, color: Renk.marka),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Düzenleme açık. ', style: TextStyle(fontWeight: FontWeight.w800)),
                const TextSpan(text: 'Fiyatını ya da adını değiştirmek istediğiniz ürüne dokunun.'),
              ]),
              style: TextStyle(fontSize: 13.5, color: Renk.marka),
            ),
          ),
        ]),
      );

  Widget _gorselYedek(double ikon) => Container(color: Renk.ic, alignment: Alignment.center, child: Icon(Icons.local_cafe_outlined, size: ikon, color: Renk.soluk));

  Widget _urunKarti(Urun u, bool alcak) {
    final boylar = u.varyantlar;
    final fiyat = boylar.isNotEmpty ? para(boylar.map((v) => v.fiyat).reduce(math.min)) : para(u.fiyat);
    final pasif = !u.mevcut && !_duzenleModu;
    final gorsel = u.gorsel;

    Widget alt(Widget icerik, VoidCallback? bas) => Expanded(
          child: Material(
            color: Renk.yuzey,
            child: InkWell(onTap: pasif ? null : bas, child: Center(child: icerik)),
          ),
        );

    final eylem = (_duzenleModu || boylar.length <= 1)
        ? [
            alt(
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(_duzenleModu ? Icons.edit_outlined : Icons.add_rounded, size: 15, color: Renk.soluk),
                const SizedBox(width: 5),
                Text(_duzenleModu ? 'Düzenle' : 'Ekle', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.soluk)),
              ]),
              () => _urunDokun(u),
            ),
          ]
        : [
            for (var i = 0; i < boylar.length; i++) ...[
              if (i > 0) Container(width: 1, color: Renk.cizgi),
              alt(Text(_kisaBoy(boylar[i].ad), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)), () => _boyDokun(u, boylar[i])),
            ],
          ];

    final kart = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: pasif ? null : () => _urunDokun(u),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    height: alcak ? 64 : 74,
                    child: Stack(fit: StackFit.expand, children: [
                      if (gorsel == null) _gorselYedek(30) else UrunGorseli(gorsel, yedek: _gorselYedek(30), onbellekGenislik: 320),
                      if (!u.mevcut)
                        Positioned(
                          left: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: Renk.hata, borderRadius: BorderRadius.circular(999)),
                            child: const Text('Tükendi', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 5),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Text(u.ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.25, fontWeight: FontWeight.w800, color: Renk.yazi)),
                  ),
                  const SizedBox(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Text('$fiyat${boylar.length > 1 ? '’den' : ''}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.marka)),
                  ),
                ]),
              ),
            ),
          ),
        ),
        Container(height: 1, color: Renk.cizgi),
        SizedBox(height: 38, child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: eylem)),
      ]),
    );

    return Opacity(
      opacity: pasif ? .5 : 1,
      child: Stack(children: [
        Positioned.fill(child: kart),
        if (_duzenleModu)
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(color: Renk.marka, shape: BoxShape.circle),
              child: const Icon(Icons.edit_outlined, size: 13, color: Colors.white),
            ),
          ),
        // IntrinsicHeight için ölçü taşıyan görünmez kopya (Positioned.fill boyut vermez).
        IgnorePointer(child: Opacity(opacity: 0, child: kart)),
      ]),
    );
  }

  /* ── sağ panel: sepetler (web .tz-sag) ── */

  Widget _sepetPaneli({VoidCallback? yenile, bool alcak = false}) {
    final s = _aktif;
    void tazele(VoidCallback f) {
      _degis(f);
      yenile?.call();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sekmeler(tazele),
      _musteriAlani(s, tazele, alcak),
      Expanded(child: _sepetListesi(s, tazele)),
      if (_sonSiparis != null) _sonSatiri(),
      if (_fisUyari) _fisUyariSatiri(),
      _altBolum(s, tazele, alcak),
    ]);
  }

  /// Web .tz-sekmeler: kart sekmeler (seçili: üstte 3px marka çizgisi) + kesik çizgili "+".
  Widget _sekmeler(void Function(VoidCallback) tazele) {
    Widget sekme(_Sepet s) {
      final on = s.id == _aktifId;
      return GestureDetector(
        onTap: () => tazele(() => _aktifId = s.id),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
          child: Container(
            width: 88,
            padding: const EdgeInsets.fromLTRB(9, 5, 20, 6),
            decoration: BoxDecoration(
              color: on ? Renk.yuzey : Renk.ic,
              border: Border(top: BorderSide(color: on ? Renk.marka : Renk.cizgi, width: on ? 3 : 1), left: BorderSide(color: Renk.cizgi), right: BorderSide(color: Renk.cizgi)),
            ),
            child: Stack(clipBehavior: Clip.none, children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(_etiket(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: on ? Renk.yazi : Renk.soluk)),
                Text(s.satirlar.isEmpty ? 'boş' : para(s.toplam), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: on ? Renk.yazi : Renk.soluk)),
              ]),
              if (_sepetler.length > 1)
                Positioned(
                  top: -1,
                  right: -17,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(5),
                    onTap: () => _sepetiKapat(s),
                    child: SizedBox(width: 18, height: 18, child: Icon(Icons.close_rounded, size: 13, color: Renk.soluk)),
                  ),
                ),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final s in _sepetler) Padding(padding: const EdgeInsets.only(right: 4), child: sekme(s)),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 4),
            child: Tooltip(
              message: 'Yeni sipariş (sıradaki müşteri)',
              child: CustomPaint(
                painter: _KesikKenar(renk: Renk.marka, yaricap: 10),
                child: Material(
                  color: Renk.markaAcik,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      _yeniSepet();
                      tazele(() {});
                    },
                    child: SizedBox(width: 36, height: 36, child: Icon(Icons.add_rounded, size: 18, color: Renk.marka)),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  /// Web .tz-musteri: müşteri adı (kişi simgeli) + Al-götür / Burada bölmeli düğme.
  Widget _musteriAlani(_Sepet s, void Function(VoidCallback) tazele, bool alcak) {
    final ad = Container(
      height: alcak ? 42 : 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
      child: Row(children: [
        Icon(Icons.person_outline_rounded, size: 17, color: Renk.soluk),
        const SizedBox(width: 8),
        Expanded(
          child: TextFormField(
            key: ValueKey('musteri-${s.id}'),
            initialValue: s.musteri,
            maxLength: 60,
            onChanged: (v) {
              s.musteri = v;
              _sakla();
              setState(() {});
            },
            style: TextStyle(fontSize: 15, color: Renk.yazi),
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              counterText: '',
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              hintText: 'Müşteri adı (bardağa yazılır)',
              hintStyle: TextStyle(fontSize: 15, color: Renk.soluk),
            ),
          ),
        ),
      ]),
    );

    Widget segDugme(String k, IconData ikon, String etiket, {required bool genis}) {
      final on = s.nerede == k;
      final d = DecoratedBox(
        decoration: BoxDecoration(
          color: on ? Renk.yuzey : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: on ? const [BoxShadow(color: Color(0x1F000000), blurRadius: 3, offset: Offset(0, 1))] : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => tazele(() => s.nerede = k),
          child: SizedBox(
            height: alcak ? 36 : 40,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: genis ? 0 : 9),
              child: Row(mainAxisSize: genis ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: 15, color: on ? Renk.yazi : Renk.soluk),
                const SizedBox(width: 6),
                Text(etiket, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: on ? Renk.yazi : Renk.soluk)),
              ]),
            ),
          ),
        ),
      );
      return genis ? Expanded(child: d) : d;
    }

    Widget seg({required bool genis}) => Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: genis ? MainAxisSize.max : MainAxisSize.min, children: [
            segDugme('paket', Icons.inventory_2_outlined, 'Al-götür', genis: genis),
            segDugme('burada', Icons.local_cafe_outlined, 'Burada', genis: genis),
          ]),
        );

    if (alcak) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        child: Row(children: [Expanded(child: ad), const SizedBox(width: 6), seg(genis: false)]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [ad, const SizedBox(height: 8), seg(genis: true)]),
    );
  }

  /// Web .tz-sepet: avatar (görsel/fincan) + ad/ayrıntı, kare −/+ düğmeleri, satır tutarı.
  Widget _sepetListesi(_Sepet s, void Function(VoidCallback) tazele) {
    if (s.satirlar.isEmpty) {
      return ListView(padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 36), children: [
        Icon(Icons.local_cafe_outlined, size: 30, color: Renk.soluk),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Ürüne dokunun ya da karttaki '),
            TextSpan(text: 'K · O · B', style: TextStyle(fontWeight: FontWeight.w800, color: Renk.yazi)),
            const TextSpan(text: ' ile boyu seçip tek dokunuşla ekleyin.'),
          ]),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, height: 1.5, color: Renk.soluk),
        ),
      ]);
    }

    Widget kare(IconData ikon, String ipucu, VoidCallback bas) => Tooltip(
          message: ipucu,
          child: Material(
            color: Renk.yuzey,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: Renk.cizgi)),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: bas,
              child: SizedBox(width: 38, height: 38, child: Icon(ikon, size: 15, color: Renk.yazi)),
            ),
          ),
        );

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: s.satirlar.length,
      itemBuilder: (_, i) {
        final x = s.satirlar[i];
        final u = _katalog?.urun(x.urunId);
        final gorsel = x.gorsel ?? u?.gorsel;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            decoration: BoxDecoration(color: _sonEklenen == x.anahtar ? Renk.markaAcik : Colors.transparent, borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: u == null || (u.varyantlar.isEmpty && u.gruplar.isEmpty) ? null : () => _pencere(u, duzenle: x),
                  child: Row(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 42,
                        height: 42,
                        child: gorsel == null ? _gorselYedek(18) : UrunGorseli(gorsel, yedek: _gorselYedek(18), onbellekGenislik: 120),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(x.ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
                        if (x.detay.isNotEmpty) Text(x.detay, style: TextStyle(fontSize: 12, height: 1.35, color: Renk.soluk)),
                        if (x.not.isNotEmpty) Text('“${x.not}”', style: TextStyle(fontSize: 12, height: 1.35, fontStyle: FontStyle.italic, color: Renk.soluk)),
                      ]),
                    ),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              kare(x.adet == 1 ? Icons.delete_outline_rounded : Icons.remove_rounded, x.adet == 1 ? 'Sil' : 'Azalt', () => tazele(() => _adet(x, -1))),
              SizedBox(width: 28, child: Text('${x.adet}', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.yazi))),
              kare(Icons.add_rounded, 'Artır', () => tazele(() => _adet(x, 1))),
              const SizedBox(width: 8),
              SizedBox(
                width: 70,
                child: Text(para(x.birim * x.adet), textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
              ),
            ]),
          ),
          _KesikCizgi(renk: Renk.cizgi),
        ]);
      },
    );
  }

  /// Web .tz-son: son gönderilen sipariş + para üstü + Fiş · etiket.
  Widget _sonSatiri() {
    final s = _sonSiparis!;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(Icons.check_circle_outline_rounded, size: 18, color: Renk.basari),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: s.baslik, style: const TextStyle(fontWeight: FontWeight.w800)),
              const TextSpan(text: ' gönderildi'),
              if (s.ustu > 0) ...[
                const TextSpan(text: ' · para üstü '),
                TextSpan(text: para(s.ustu), style: const TextStyle(fontWeight: FontWeight.w800)),
              ],
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: Renk.yazi),
          ),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
          onPressed: _sonFisEtiket,
          icon: const Icon(Icons.receipt_outlined, size: 15),
          label: const Text('Fiş · etiket', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  /// Web .tz-yuy: fiş yazıcısı tanımlı değil uyarısı + Ayarla.
  Widget _fisUyariSatiri() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Row(children: [
          const Icon(Icons.print_outlined, size: 15, color: _turuncuKoyu),
          const SizedBox(width: 6),
          const Expanded(child: Text('Fiş yazıcısı tanımlı değil — fiş basılmıyor.', style: TextStyle(fontSize: 12.5, color: _turuncuKoyu))),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: _turuncuKoyu,
              side: const BorderSide(color: _turuncuKoyu),
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: _yaziciPaneliAc,
            child: const Text('Ayarla', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );

  /// Web .tz-alt: Toplam (+ Boşalt), Nakit (koyu) / Kart (marka) 56px, diğer yöntemler ızgarası.
  Widget _altBolum(_Sepet s, void Function(VoidCallback) tazele, bool alcak) {
    final bos = s.satirlar.isEmpty;
    final kapali = bos || !_odemeYetkisi || _gonderiliyor;
    final kart = _kart;
    final digerleri = _yontemler.where((y) => y.k != 'cash' && y.k != kart?.k).toList();

    Widget anaDugme({required IconData ikon, required String etiket, required Color zemin, required Color yazi, required VoidCallback bas}) {
      final yuvarlak = BorderRadius.circular(12);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: yuvarlak,
          boxShadow: kapali ? null : const [BoxShadow(color: Color(0x800F172A), blurRadius: 14, spreadRadius: -8, offset: Offset(0, 6))],
        ),
        child: Material(
          color: kapali ? Renk.ic : zemin,
          shape: RoundedRectangleBorder(borderRadius: yuvarlak, side: BorderSide(color: kapali ? Renk.cizgi : Colors.transparent)),
          child: InkWell(
            borderRadius: yuvarlak,
            onTap: kapali ? null : bas,
            child: SizedBox(
              height: alcak ? 52 : 56,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: 20, color: kapali ? Renk.soluk : yazi),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(etiket, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kapali ? Renk.soluk : yazi)),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    final nakit = _yontemler.any((y) => y.k == 'cash')
        ? anaDugme(ikon: Icons.account_balance_wallet_outlined, etiket: 'Nakit', zemin: Renk.yazi, yazi: Renk.yuzey, bas: () => _ode('cash'))
        : null;
    final kartD = kart == null
        ? null
        : anaDugme(ikon: Icons.credit_card_rounded, etiket: kart.k == 'credit_card' ? 'Kart' : kart.ad, zemin: Renk.marka, yazi: Colors.white, bas: () => _ode(kart.k));

    return Container(
      padding: EdgeInsets.fromLTRB(12, alcak ? 8 : 10, 12, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('Toplam', style: TextStyle(fontSize: 14, color: Renk.yazi)),
          if (!bos) ...[
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () async {
                if (await onayla(context, 'Sepet boşaltılsın mı?', '', onay: 'Boşalt', tehlikeli: true)) tazele(s.satirlar.clear);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: Renk.cizgi)),
                child: Text('Boşalt', style: TextStyle(fontSize: 12, color: Renk.soluk)),
              ),
            ),
          ],
          const Spacer(),
          Text(para(s.toplam), style: TextStyle(fontSize: alcak ? 22 : 26, fontWeight: FontWeight.w800, color: Renk.yazi)),
        ]),
        if (!_odemeYetkisi) ...[
          SizedBox(height: alcak ? 6 : 8),
          Text('Ödeme alma yetkiniz yok.', style: TextStyle(fontSize: 12.5, color: Renk.hata)),
        ],
        SizedBox(height: alcak ? 6 : 8),
        Row(children: [
          if (nakit != null) Expanded(child: nakit),
          if (nakit != null && kartD != null) const SizedBox(width: 8),
          if (kartD != null) Expanded(child: kartD),
        ]),
        if (digerleri.isNotEmpty) ...[
          SizedBox(height: alcak ? 6 : 8),
          LayoutBuilder(builder: (_, kutu) {
            // web .dy: repeat(auto-fit, minmax(84px, 1fr)), gap 6
            const bosluk = 6.0;
            final n = math.max(1, math.min(digerleri.length, ((kutu.maxWidth + bosluk) / (84 + bosluk)).floor()));
            final gen = (kutu.maxWidth - bosluk * (n - 1)) / n;
            return Wrap(spacing: bosluk, runSpacing: bosluk, children: [
              for (final y in digerleri)
                SizedBox(
                  width: gen,
                  height: 36,
                  child: Opacity(
                    opacity: kapali ? .45 : 1,
                    child: Material(
                      color: Renk.yuzey,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9), side: BorderSide(color: Renk.cizgi)),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: kapali ? null : () => _ode(y.k),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(y.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.yazi)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]);
          }),
        ],
      ]),
    );
  }

  Future<void> _siparislerCekmecesi() async {
    await _siparisYukle();
    if (!mounted) return;
    await cekmeceAc<void>(context, baslik: 'Tezgâh siparişleri', genislik: 520, icerik: (_) => _SiparisListesi(ekran: this));
  }
}

/* ═════════════ Nakit penceresi ═════════════ */

/// Dönen: alınan tutar (kuruş); 0 = tam tutar / girilmedi; null = vazgeç.
Future<int?> nakitPenceresi(BuildContext context, int toplam) {
  final c = TextEditingController();
  int alinan() => ((double.tryParse(c.text.replaceAll(',', '.').trim()) ?? 0) * 100).round();
  final t = toplam / 100;
  final hizli = <int>{(t / 10).ceil() * 10, (t / 50).ceil() * 50, (t / 100).ceil() * 100, for (final b in const [200, 500, 1000]) if (b >= t) b}
      .where((x) => x * 100 > toplam)
      .toList()
    ..sort();
  return pencereAc<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, yenile) {
        final a = alinan();
        final eksik = a > 0 && a < toplam;
        return AlertDialog(
          title: const Text('Nakit ödeme'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(para(toplam), textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              TextField(
                controller: c,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Alınan (boş = tam tutar)', border: OutlineInputBorder(), suffixText: '₺'),
                onChanged: (_) => yenile(() {}),
                onSubmitted: (_) {
                  if (!eksik) Navigator.pop(ctx, alinan());
                },
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final h in hizli.take(4))
                  SecimHapi(etiket: '$h ₺', secili: c.text == '$h', bas: () => yenile(() => c.text = '$h')),
              ]),
              const SizedBox(height: 12),
              if (a > 0)
                Text(
                  eksik ? 'Alınan tutar toplamdan az' : 'Para üstü: ${para(a - toplam)}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: eksik ? Renk.hata : Renk.basari),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 46), backgroundColor: Renk.basari),
              onPressed: eksik ? null : () => Navigator.pop(ctx, alinan()),
              child: const Text('Ödemeyi al', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        );
      },
    ),
  );
}

/* ═════════════ Siparişler çekmecesi ═════════════ */

class _SiparisListesi extends StatefulWidget {
  const _SiparisListesi({required this.ekran});
  final _TezgahEkraniState ekran;

  @override
  State<_SiparisListesi> createState() => _SiparisListesiState();
}

class _SiparisListesiState extends State<_SiparisListesi> {
  int? _islemde;
  Timer? _zaman;

  _TezgahEkraniState get e => widget.ekran;

  @override
  void initState() {
    super.initState();
    _zaman = Timer.periodic(const Duration(seconds: 5), (_) async {
      await e._siparisYukle();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _zaman?.cancel();
    super.dispose();
  }

  Future<void> _yap(int id, Future<String?> Function() f) async {
    setState(() => _islemde = id);
    try {
      final ok = await f();
      await e._siparisYukle();
      if (ok != null && mounted) context.bildir2(ok, '');
    } on ApiHata catch (x) {
      if (mounted) context.bildir2('İşlem yapılamadı', x.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _islemde = null);
    }
  }

  Future<String?> _bas(int id, String tur) async {
    final r = (await e._api.post('/api/v1/tezgah/$id/$tur', const <String, dynamic>{}) as Map).cast<String, dynamic>();
    final n = (r['basilan'] as num?)?.toInt() ?? 0;
    return switch (tur) {
      'etiket' => '$n etiket yazıcıya gönderildi',
      'hazirlik' => 'Barista fişi yazıcıya gönderildi',
      _ => 'Fiş yazıcıya gönderildi',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = e._siparisler;
    final bekleyen = l.where((s) => s['durum'] != 'teslim').toList();
    final teslim = l.where((s) => s['durum'] == 'teslim').take(12).toList();
    if (l.isEmpty) return Center(child: Text('Bugün tezgâh siparişi yok.', style: TextStyle(color: Renk.ikinci)));
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final s in bekleyen) _kart(s),
      if (teslim.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
          child: Text('TESLİM EDİLENLER', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Renk.soluk, letterSpacing: .6)),
        ),
        for (final s in teslim) _kart(s),
      ],
    ]);
  }

  Widget _kart(Map<String, dynamic> s) {
    final id = (s['id'] as num).toInt();
    final durum = '${s['durum']}';
    final mesgul = _islemde == id;
    final renk = switch (durum) { 'hazir' => Renk.basari, 'teslim' => Renk.soluk, _ => Renk.uyari };
    final kalemler = (s['kalemler'] as List? ?? const []).whereType<Map>();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: durum == 'hazir' ? Renk.basari : Renk.cizgi, width: durum == 'hazir' ? 2 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('#${s['no']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(width: 8),
          Expanded(child: Text('${s['musteri'] ?? s['baslik'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: renk.withValues(alpha: .12), borderRadius: BorderRadius.circular(999)),
            child: Text(switch (durum) { 'hazir' => 'Hazır · çağır', 'teslim' => 'Teslim edildi', _ => 'Hazırlanıyor' },
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: renk)),
          ),
        ]),
        Text('${s['saat'] ?? ''} · ${s['dakika'] ?? 0} dk · ${para((s['toplam_minor'] as num?)?.toInt() ?? 0)}', style: TextStyle(fontSize: 12, color: Renk.soluk)),
        const SizedBox(height: 6),
        for (final k in kalemler)
          Text(
            '${k['adet']}× ${k['ad']}${(k['detay'] ?? '').toString().isNotEmpty ? ' · ${k['detay']}' : ''}${(k['not'] ?? '').toString().isNotEmpty ? ' “${k['not']}”' : ''}',
            style: TextStyle(fontSize: 13.5, color: Renk.yazi),
          ),
        if ((s['not'] ?? '').toString().isNotEmpty) Text('“${s['not']}”', style: TextStyle(fontSize: 12.5, color: Renk.uyari)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          if (e._hazirlamaYetkisi && durum == 'hazirlaniyor')
            FilledButton(
              onPressed: mesgul ? null : () => _yap(id, () async {
                    await e._api.post('/api/v1/tezgah/$id/durum', {'to': 'hazir'});
                    return null;
                  }),
              child: const Text('Hazır'),
            ),
          if (e._hazirlamaYetkisi && durum != 'teslim')
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Renk.basari),
              onPressed: mesgul ? null : () => _yap(id, () async {
                    await e._api.post('/api/v1/tezgah/$id/durum', {'to': 'teslim'});
                    return null;
                  }),
              child: const Text('Teslim edildi'),
            ),
          OutlinedButton.icon(
            onPressed: mesgul ? null : () => _yap(id, () => _bas(id, 'etiket')),
            icon: const Icon(Icons.label_outline_rounded, size: 16),
            label: const Text('Etiket'),
          ),
          OutlinedButton.icon(
            onPressed: mesgul ? null : () => _yap(id, () => _bas(id, 'fis')),
            icon: const Icon(Icons.receipt_outlined, size: 16),
            label: const Text('Fiş'),
          ),
          OutlinedButton.icon(
            onPressed: mesgul ? null : () => _yap(id, () => _bas(id, 'hazirlik')),
            icon: const Icon(Icons.coffee_outlined, size: 16),
            label: const Text('Barista fişi'),
          ),
        ]),
      ]),
    );
  }
}

/// ÜRÜN DÜZENLEME FORMU (web Panel/HizliSatis/UrunFormu.vue — çekirdek alanlar).
/// Kaydeder: POST /api/v1/hizli-satis/urun/{id}. Görsel yükleme native'de henüz yok
/// (image_picker paketi gerekir); mevcut görsel korunur.
class _UrunDuzenleForm extends StatefulWidget {
  const _UrunDuzenleForm({required this.urun, required this.kategoriler});
  final Urun urun;
  final List<Kategori> kategoriler;

  @override
  State<_UrunDuzenleForm> createState() => _UrunDuzenleFormState();
}

class _UrunDuzenleFormState extends State<_UrunDuzenleForm> {
  late final _ad = TextEditingController(text: widget.urun.ad);
  late final _fiyat = TextEditingController(text: (widget.urun.fiyat / 100).toStringAsFixed(2).replaceAll('.', ','));
  late bool _satista = widget.urun.mevcut;
  late bool _hizli = widget.urun.ham['hizli'] == true || widget.urun.ham['is_featured'] == true;
  late int? _kategori = widget.urun.kategoriId;
  bool _kaydediliyor = false;
  String? _hata;

  int? _kurus(String s) {
    final t = s.trim().replaceAll('.', '').replaceAll(',', '.');
    final d = double.tryParse(t);
    return d == null ? null : (d * 100).round();
  }

  Future<void> _kaydet() async {
    final fiyatMinor = _kurus(_fiyat.text);
    if (_ad.text.trim().length < 2) {
      setState(() => _hata = 'Ürün adını yazın (en az 2 harf).');
      return;
    }
    if (fiyatMinor == null) {
      setState(() => _hata = 'Geçerli bir satış fiyatı yazın.');
      return;
    }
    setState(() {
      _kaydediliyor = true;
      _hata = null;
    });
    try {
      await context.api.post('/api/v1/hizli-satis/urun/${widget.urun.id}', {
        'ad': _ad.text.trim(),
        'fiyat_minor': fiyatMinor,
        'satista': _satista ? '1' : '0',
        'hizli': _hizli ? '1' : '0',
        if (_kategori != null) 'kategori_id': _kategori,
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiHata catch (e) {
      if (mounted) {
        setState(() {
          _kaydediliyor = false;
          _hata = e.mesaj;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _kaydediliyor = false;
          _hata = 'Kaydedilemedi, tekrar deneyin.';
        });
      }
    }
  }

  @override
  void dispose() {
    _ad.dispose();
    _fiyat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _ad,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Ürün adı', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _fiyat,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Satış fiyatı (₺)', border: OutlineInputBorder(), prefixText: '₺ '),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int?>(
          initialValue: _kategori,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Reyon / kategori', border: OutlineInputBorder()),
          items: [
            const DropdownMenuItem(value: null, child: Text('— kategori yok —')),
            for (final c in widget.kategoriler) DropdownMenuItem(value: c.id, child: Text(c.ad, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => _kategori = v),
        ),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Satışta'), value: _satista, onChanged: (v) => setState(() => _satista = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Hızlı tuş (Sık satılan)'), value: _hizli, onChanged: (v) => setState(() => _hizli = v)),
        if (_hata != null)
          Padding(padding: const EdgeInsets.only(top: 6, bottom: 2), child: Text(_hata!, style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600))),
        const SizedBox(height: 10),
        Text('Görseli web panelinden düzenleyebilirsiniz; burada ad, fiyat ve kategori güncellenir.',
            style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _kaydediliyor ? null : _kaydet,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          child: _kaydediliyor
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Kaydet', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }
}

/// STOK PANELİ (web Panel/Tezgah stok — GET /api/v1/tezgah/stok, salt-okunur).
class _StokPaneli extends StatefulWidget {
  const _StokPaneli();

  @override
  State<_StokPaneli> createState() => _StokPaneliState();
}

class _StokPaneliState extends State<_StokPaneli> {
  List<Map<String, dynamic>>? _kalemler;
  bool _acik = true; // stok eklentisi açık mı
  bool _yalnizUyari = true;
  String? _hata;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = (await context.api.get('/api/v1/tezgah/stok') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _acik = r['acik'] == true;
        _kalemler = [for (final k in (r['kalemler'] as List? ?? const [])) (k as Map).cast<String, dynamic>()];
        if (!_kalemler!.any((k) => k['durum'] != 'iyi')) _yalnizUyari = false;
      });
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    } catch (_) {
      if (mounted) setState(() => _hata = 'Stok alınamadı.');
    }
  }

  String _durumEtiket(String d) => switch (d) {
        'bitti' => 'Bitti',
        'kritik' => 'Kritik',
        'azalan' => 'Azalıyor',
        _ => 'Yeterli',
      };

  Color _durumRenk(String d) => (d == 'bitti' || d == 'kritik') ? Renk.hata : (d == 'azalan' ? Renk.uyari : Renk.basari);

  @override
  Widget build(BuildContext context) {
    if (_hata != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_hata!, style: TextStyle(color: Renk.hata))));
    }
    final k = _kalemler;
    if (k == null) return const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()));
    if (!_acik) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Stok takibi bu işletmede açık değil.', textAlign: TextAlign.center, style: TextStyle(color: Renk.ikinci)),
        ),
      );
    }
    final uyari = k.where((x) => x['durum'] != 'iyi').toList();
    final kritik = k.where((x) => x['durum'] == 'kritik' || x['durum'] == 'bitti').length;
    final liste = _yalnizUyari ? uyari : k;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Row(children: [
          Expanded(child: Text('$kritik kritik · ${uyari.length - kritik} azalıyor', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.soluk))),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: true, label: Text('Uyarı')), ButtonSegment(value: false, label: Text('Tümü'))],
            selected: {_yalnizUyari},
            onSelectionChanged: (v) => setState(() => _yalnizUyari = v.first),
          ),
        ]),
      ),
      Expanded(
        child: liste.isEmpty
            ? Center(child: Text(_yalnizUyari ? 'Kritik ya da azalan hammadde yok. 👍' : 'Stok kalemi yok.', style: TextStyle(color: Renk.ikinci)))
            : ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                itemCount: liste.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: Renk.cizgi),
                itemBuilder: (_, i) {
                  final x = liste[i];
                  final d = '${x['durum']}';
                  final renk = _durumRenk(d);
                  final miktar = tamSayi(x['miktar_milli']) / 1000;
                  return ListTile(
                    title: Text('${x['ad'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: x['kategori'] != null ? Text('${x['kategori']}') : null,
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: renk.withValues(alpha: .14), borderRadius: BorderRadius.circular(999)),
                        child: Text(_durumEtiket(d), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: renk)),
                      ),
                      const SizedBox(height: 2),
                      Text('${miktar.toStringAsFixed(miktar == miktar.roundToDouble() ? 0 : 1)} ${x['birim'] ?? ''}', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
                    ]),
                  );
                },
              ),
      ),
    ]);
  }
}


/* ───────── kesik çizgiler (web border: dashed) ───────── */

class _KesikCizgi extends StatelessWidget {
  const _KesikCizgi({required this.renk});
  final Color renk;
  @override
  Widget build(BuildContext context) => SizedBox(height: 1, width: double.infinity, child: CustomPaint(painter: _KesikKenar(renk: renk, yaricap: 0, cizgi: true)));
}

class _KesikKenar extends CustomPainter {
  const _KesikKenar({required this.renk, required this.yaricap, this.cizgi = false});
  final Color renk;
  final double yaricap;
  final bool cizgi;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final yol = Path();
    if (cizgi) {
      yol.moveTo(0, .5);
      yol.lineTo(size.width, .5);
    } else {
      yol.addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(yaricap)).deflate(.5));
    }
    for (final m in yol.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, math.min(d + 4, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_KesikKenar e) => e.renk != renk || e.yaricap != yaricap;
}

/* ───────── Fiş ve etiket paneli (web çekmece "Fiş ve etiket") ───────── */

class _YaziciPaneli extends StatefulWidget {
  const _YaziciPaneli({required this.api, required this.siradaki});
  final dynamic api;
  final int siradaki;
  @override
  State<_YaziciPaneli> createState() => _YaziciPaneliState();
}

class _YaziciPaneliState extends State<_YaziciPaneli> {
  bool _yukleniyor = true;
  List<Map<String, dynamic>> _l = const [];
  bool _yetki = false;
  bool _destek = false;
  String _isletme = '';
  int? _etiketId;
  int _mod = 2;
  bool _kaydediliyor = false;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = (await widget.api.get('/api/v1/tezgah/yazici') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _l = (r['yazicilar'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _yetki = r['ayarYetkisi'] == true;
        _destek = r['etiketDestekli'] == true;
        _isletme = '${r['isletme'] ?? ''}';
        final e = _l.where((y) => ((y['etiket'] as num?) ?? 0) > 0).firstOrNull;
        _etiketId = (e?['id'] as num?)?.toInt();
        _mod = ((e?['etiket'] as num?) ?? 2).toInt() == 1 ? 1 : 2;
        _yukleniyor = false;
      });
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() => _yukleniyor = false);
      context.bildir2('Yazıcılar alınamadı', e.mesaj, hata: true);
    }
  }

  Future<void> _kaydet() async {
    setState(() => _kaydediliyor = true);
    try {
      await widget.api.post('/api/v1/tezgah/etiket-ayar', {'printer_id': _etiketId, 'mod': _mod});
      if (mounted) context.bildir2('Etiket ayarı kaydedildi', '');
      await _yukle();
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Kaydedilemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _kaydediliyor = false);
    }
  }

  Widget _durum(IconData ikon, String baslik, String metin, bool tamam) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: tamam ? Renk.markaAcik : Renk.ic, borderRadius: BorderRadius.circular(10)),
            child: Icon(ikon, size: 18, color: tamam ? Renk.marka : const Color(0xFFD97706)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(baslik, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
              const SizedBox(height: 2),
              Text(metin, style: TextStyle(fontSize: 12.5, height: 1.4, color: tamam ? Renk.soluk : const Color(0xFFB45309))),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (_yukleniyor) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    final fis = _l.where((y) => y['fis'] == true).firstOrNull;
    final haz = _l.where((y) => y['hazirlik'] == true).firstOrNull;
    final et = _l.where((y) => ((y['etiket'] as num?) ?? 0) > 0).firstOrNull;
    return ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
      _durum(Icons.receipt_long_outlined, 'Fiş', fis != null ? '${fis['ad']} · ödeme alınınca otomatik basılır' : 'Otomatik fiş yazıcısı yok — ödeme alınınca fiş çıkmaz.', fis != null),
      _durum(Icons.local_cafe_outlined, 'Barista fişi', haz != null ? '${haz['ad']} · sipariş alınınca otomatik basılır' : 'Hazırlık yazıcısı yok — siparişler barista ekranında görünür, kâğıt çıkmaz.', haz != null),
      if (_destek)
        _durum(
          Icons.local_offer_outlined,
          'Bardak etiketi',
          et != null ? '${et['ad']} · ${((et['etiket'] as num?) ?? 0).toInt() == 2 ? 'ödeme alınınca otomatik basılır' : 'yalnız elle basılır'}' : 'Etiket yazıcısı seçilmedi — bardak etiketi basılmaz.',
          et != null,
        ),
      if (_l.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text('Tanımlı yazıcı yok. Yazıcıyı Ayarlar › Yazıcılar bölümünden ekleyin.', style: TextStyle(fontSize: 13, color: Renk.soluk)),
        ),
      if (_destek && _l.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Etiket yazıcısı', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Renk.yazi)),
        const SizedBox(height: 6),
        if (!_yetki)
          Text('Etiket ayarını yalnız yönetici değiştirebilir.', style: TextStyle(fontSize: 12.5, color: Renk.soluk))
        else ...[
          Wrap(spacing: 6, runSpacing: 6, children: [
            SecimHapi(etiket: 'Kapalı', secili: _etiketId == null, bas: () => setState(() => _etiketId = null)),
            for (final y in _l)
              SecimHapi(etiket: '${y['ad']}', secili: _etiketId == (y['id'] as num).toInt(), bas: () => setState(() => _etiketId = (y['id'] as num).toInt())),
          ]),
          if (_etiketId != null) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              SecimHapi(etiket: 'Otomatik bas', secili: _mod == 2, bas: () => setState(() => _mod = 2)),
              SecimHapi(etiket: 'Yalnız elle', secili: _mod == 1, bas: () => setState(() => _mod = 1)),
            ]),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(onPressed: _kaydediliyor ? null : _kaydet, child: Text(_kaydediliyor ? 'Kaydediliyor…' : 'Kaydet')),
          ),
        ],
      ],
      const SizedBox(height: 14),
      Text('Örnek fiş', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Renk.yazi)),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: Renk.cizgi)),
        child: DefaultTextStyle(
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.45, color: Color(0xFF0F172A)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_isletme.isEmpty ? 'İŞLETME' : _isletme.toUpperCase(), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
            Text('Sipariş #${widget.siradaki} · Al-götür', textAlign: TextAlign.center),
            const Text('--------------------------------', textAlign: TextAlign.center),
            Row(children: [const Expanded(child: Text('1 x Latte (Orta)')), Text(para(9500))]),
            Row(children: [const Expanded(child: Text('1 x Kurabiye')), Text(para(4500))]),
            const Text('--------------------------------', textAlign: TextAlign.center),
            Row(children: [const Expanded(child: Text('TOPLAM', style: TextStyle(fontWeight: FontWeight.w800))), Text(para(14000), style: const TextStyle(fontWeight: FontWeight.w800))]),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      Text('Gerçek siparişin fişi ve etiketleri için: Siparişler › fiş düğmesi.', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
    ]);
  }
}
