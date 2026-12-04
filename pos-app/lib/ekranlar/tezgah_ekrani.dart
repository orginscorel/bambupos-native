import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import 'cerceve.dart' show BildirimZili, TemaDugmesi, KilitDugmesi;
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
      if (mounted) context.bildir2('${v['baslik']} barista ekranına gönderildi', ustu > 0 ? 'Para üstü ${para(ustu)}' : '');
      unawaited(_siparisYukle());
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Sipariş tamamlanamadı', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  /* ───────── çizim ───────── */

  @override
  Widget build(BuildContext context) {
    final genis = MediaQuery.sizeOf(context).width >= 900;
    final hazir = _siparisler.where((s) => s['durum'] == 'hazir').length;
    final bekleyen = _siparisler.where((s) => s['durum'] != 'teslim').length;

    final ust = Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: Renk.yuzey, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final s in _sepetler) _sepetSekmesi(s),
              IconButton(tooltip: 'Yeni sepet', onPressed: _yeniSepet, icon: const Icon(Icons.add_rounded)),
            ]),
          ),
        ),
        if (MediaQuery.sizeOf(context).width >= 600) ...[
          Text('Sıradaki #$_siradaki', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
          const SizedBox(width: 10),
        ],
        const SizedBox(width: 6),
        // STOK (web: kritik/azalan hammaddeler, salt-okunur).
        IconButton(tooltip: 'Stok — kritik ve azalan', onPressed: _stokAc, icon: const Icon(Icons.inventory_2_outlined)),
        const SizedBox(width: 2),
        // DÜZENLE (web: ürün/fiyat düzenle) — açıkken ürüne dokununca düzenleme formu açılır.
        if (_duzenleYetki) ...[
          OutlinedButton.icon(
            onPressed: () => setState(() => _duzenleModu = !_duzenleModu),
            icon: Icon(_duzenleModu ? Icons.check_rounded : Icons.edit_outlined, size: 18),
            label: Text(_duzenleModu ? 'Bitti' : 'Düzenle'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _duzenleModu ? Renk.basari : null,
              side: BorderSide(color: _duzenleModu ? Renk.basari : Renk.cizgi),
            ),
          ),
          const SizedBox(width: 6),
        ],
        FilledButton.icon(
          onPressed: () => _siparislerCekmecesi(),
          icon: const Icon(Icons.receipt_long_outlined, size: 18),
          label: Text(MediaQuery.sizeOf(context).width < 600
              ? (hazir > 0 ? '$hazir hazır' : 'Siparişler')
              : (hazir > 0 ? 'Siparişler · $hazir hazır' : 'Siparişler${bekleyen > 0 ? ' · $bekleyen' : ''}')),
        ),
        // Web ustsuz tezgah: geniş ekranda logo-header yok; bildirim/tema/kilit kendi üst
        // barında. Dar ekranda header kaldığı için burada tekrarlanmaz (taşmayı önler).
        if (genis) ...[
          const SizedBox(width: 4),
          const BildirimZili(),
          const TemaDugmesi(),
          const KilitDugmesi(),
        ],
      ]),
    );

    // Web kasa yerleşimi: geniş ekranda kategoriler SOLDA dikey panel + üstte arama;
    // dar ekranda eski üst yatay şerit (arama + kategoriler bir arada).
    final katalog = genis
        ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              width: 188,
              decoration: BoxDecoration(color: Renk.yuzey, border: Border(right: BorderSide(color: Renk.cizgi))),
              child: ListView(padding: const EdgeInsets.all(8), children: _solMenu()),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _aramaSerit(),
                Expanded(child: _izgara()),
              ]),
            ),
          ])
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _kategoriSeridi(),
            Expanded(child: _izgara()),
          ]);

    if (genis) {
      return Column(children: [
        ust,
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: katalog),
            Container(
              width: 380,
              decoration: BoxDecoration(color: Renk.yuzey, border: Border(left: BorderSide(color: Renk.cizgi))),
              child: _sepetPaneli(),
            ),
          ]),
        ),
      ]);
    }
    final s = _aktif;
    return Column(children: [
      ust,
      Expanded(child: katalog),
      Material(
        color: Renk.yuzey,
        child: InkWell(
          onTap: s.satirlar.isEmpty
              ? null
              : () => cekmeceAc<void>(context, baslik: _etiket(s), icerik: (_) => StatefulBuilder(builder: (_, yen) => _sepetPaneli(yenile: () => yen(() {})))),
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

  Widget _sepetSekmesi(_Sepet s) {
    final secili = s.id == _aktifId;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: SecimHapi(
        secili: secili,
        bas: () => _degis(() => _aktifId = s.id),
        kapat: _sepetler.length > 1 ? () => _sepetiKapat(s) : null,
        ikon: Icons.shopping_bag_outlined,
        etiket: '${_etiket(s)}${s.adet > 0 ? ' · ${s.adet}' : ''}',
      ),
    );
  }

  /// GENİŞ ekran SOL MENÜ öğesi: tam genişlik satır, seçili vurgulu, ad "…" ile kesilir.
  /// Kategori adına göre ikon (web katIkon ile aynı).
  IconData _katIkon(String ad) {
    final a = ad.toLowerCase();
    if (a.contains('tatlı') || a.contains('pasta')) return Icons.cake_outlined;
    if (a.contains('atıştır') || a.contains('sandviç') || a.contains('yemek') || a.contains('tost')) return Icons.restaurant_outlined;
    if (a.contains('soğuk') || a.contains('çay') || a.contains('ferah') || a.contains('meşrubat')) return Icons.local_drink_outlined;
    return Icons.local_cafe_outlined;
  }

  /// SOL MENÜ öğesi (web kasa gibi): ikon kutusu + tam ad (2 satır) + ürün sayısı rozeti.
  Widget _solMenuOgesi(String ad, Object kimlik, IconData? ikon, [int? adet]) {
    final secili = _kat == kimlik && _ara.text.trim().isEmpty;
    final vurgu = secili ? Renk.marka : Renk.ikinci;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: secili ? Renk.markaAcik : Colors.transparent,
        borderRadius: koseYuvarlak,
        child: InkWell(
          borderRadius: koseYuvarlak,
          onTap: () => setState(() {
            _kat = kimlik;
            _ara.clear();
          }),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(borderRadius: koseYuvarlak, border: Border.all(color: secili ? Renk.markaKenar : Renk.cizgi)),
            child: Row(children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: secili ? Renk.markaKenar : Renk.ic, borderRadius: BorderRadius.circular(9)),
                child: Icon(ikon ?? Icons.label_outline_rounded, size: 18, color: vurgu),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(ad,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, height: 1.15, fontWeight: secili ? FontWeight.w700 : FontWeight.w600, color: secili ? Renk.marka : Renk.yazi)),
              ),
              if (adet != null && adet > 0) ...[
                const SizedBox(width: 4),
                Text('$adet', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  List<Widget> _solMenu() {
    final k = _katalog;
    final kats = k == null ? const <Kategori>[] : _gorunurKategoriler(k);
    return [
      if (k != null && k.sikKullanilan.isNotEmpty) _solMenuOgesi('Sık satılan', 'sik', Icons.trending_up_rounded),
      for (final c in kats) _solMenuOgesi(c.ad, c.id, _katIkon(c.ad), _posUrunleri(k!.kategoriUrunleri(c.id)).length),
    ];
  }

  /// Yalnız arama kutusu (geniş ekran üst şeridi — kategoriler solda).
  Widget _aramaSerit() {
    final arama = _ara.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: Renk.zemin, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: SizedBox(
        height: 40,
        child: TextField(
          controller: _ara,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Ürün ara',
            prefixIcon: const Icon(Icons.search_rounded, size: 18),
            suffixIcon: arama ? IconButton(onPressed: () => setState(_ara.clear), icon: const Icon(Icons.close_rounded, size: 16)) : null,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
    );
  }

  Widget _kategoriSeridi() {
    final k = _katalog;
    final kats = k == null ? const <Kategori>[] : _gorunurKategoriler(k);
    final arama = _ara.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: Renk.zemin, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        SizedBox(
          width: 200,
          height: 40,
          child: TextField(
            controller: _ara,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Ürün ara',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              suffixIcon: arama ? IconButton(onPressed: () => setState(_ara.clear), icon: const Icon(Icons.close_rounded, size: 16)) : null,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              if (k != null && k.sikKullanilan.isNotEmpty) _katCip('Sık', 'sik', Icons.bolt_rounded),
              for (final c in kats) _katCip(c.ad, c.id, null),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _katCip(String ad, Object id, IconData? ikon) {
    final secili = _kat == id && _ara.text.trim().isEmpty;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: SecimHapi(
        secili: secili,
        ikon: ikon,
        bas: () => setState(() {
          _kat = id;
          _ara.clear();
        }),
        etiket: ad,
      ),
    );
  }

  Widget _izgara() {
    if (_yukleniyor) return const Center(child: CircularProgressIndicator());
    final l = _gorunen;
    if (l.isEmpty) {
      return Center(child: Text(_katalog == null ? 'Menü yüklenemedi.' : 'Bu bölümde ürün yok.', style: TextStyle(color: Renk.ikinci)));
    }
    return GridView.builder(
      padding: const EdgeInsets.all(10),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 210, mainAxisExtent: 214, crossAxisSpacing: 10, mainAxisSpacing: 10),
      itemCount: l.length,
      itemBuilder: (_, i) => _urunKarti(l[i]),
    );
  }

  Widget _urunKarti(Urun u) {
    final boylar = u.varyantlar;
    final fiyat = boylar.isNotEmpty ? para(boylar.map((v) => v.fiyat).reduce(math.min)) : para(u.fiyat);
    return Opacity(
      opacity: (u.mevcut || _duzenleModu) ? 1 : .45,
      child: Material(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _urunDokun(u),
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: u.gorsel == null
                    ? Container(color: Renk.ic, child: Icon(Icons.local_cafe_outlined, size: 34, color: Renk.soluk))
                    : CachedNetworkImage(
                        imageUrl: u.gorsel!,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => Container(color: Renk.ic),
                        errorWidget: (_, _, _) => Container(color: Renk.ic, child: Icon(Icons.local_cafe_outlined, size: 34, color: Renk.soluk)),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                child: Text(u.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
              ),
              // FİYAT (web .f ile aynı — hep görünür).
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 1, 10, 6),
                child: Text(u.mevcut ? '$fiyat${boylar.length > 1 ? '’den' : ''}' : 'Tükendi',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: u.mevcut ? Renk.marka : Renk.hata)),
              ),
              // EYLEM: tek varyant → "+ Ekle" butonu; çok varyant → K/O/B boy butonları (web .boylar).
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: _duzenleModu
                    ? SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          onPressed: () => _urunDuzenle(u),
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 8)),
                          icon: const Icon(Icons.edit_outlined, size: 17),
                          label: const Text('Düzenle', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      )
                    : boylar.length > 1
                        ? Row(children: [
                            for (final v in boylar.take(3))
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: EdgeInsets.zero),
                                    onPressed: u.mevcut ? () => _boyDokun(u, v) : null,
                                    child: Text(_kisaBoy(v.ad), style: const TextStyle(fontWeight: FontWeight.w800)),
                                  ),
                                ),
                              ),
                          ])
                        : SizedBox(
                            width: double.infinity,
                            child: FilledButton.tonalIcon(
                              onPressed: u.mevcut ? () => _urunDokun(u) : null,
                              style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 8)),
                              icon: const Icon(Icons.add_rounded, size: 17),
                              label: const Text('Ekle', style: TextStyle(fontWeight: FontWeight.w700)),
                            ),
                          ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// Sepet satırı avatarı (web tz-sepet .g): görsel varsa resim, yoksa marka renkli baş-harf.
  Widget _satirAvatar(Urun? u, String ad) {
    final g = u?.gorsel;
    final parcalar = ad.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final bas = parcalar.isEmpty
        ? '?'
        : parcalar.length == 1
            ? parcalar.first.characters.take(2).toString().toUpperCase()
            : (parcalar[0].characters.first + parcalar[1].characters.first).toUpperCase();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 42,
        height: 42,
        child: (g != null && g.isNotEmpty)
            ? CachedNetworkImage(
                imageUrl: g,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => _avatarHarf(bas),
                placeholder: (_, _) => Container(color: Renk.markaAcik),
              )
            : _avatarHarf(bas),
      ),
    );
  }

  Widget _avatarHarf(String bas) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Renk.marka, Renk.markaKoyu],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        alignment: Alignment.center,
        child: Text(bas, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
      );

  Widget _sepetPaneli({VoidCallback? yenile}) {
    final s = _aktif;
    void tazele(VoidCallback f) {
      _degis(f);
      yenile?.call();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Row(children: [
          Expanded(
            child: TextFormField(
              key: ValueKey('musteri-${s.id}'),
              initialValue: s.musteri,
              onChanged: (v) {
                s.musteri = v;
                _sakla();
              },
              decoration: const InputDecoration(isDense: true, hintText: 'Müşteri adı (bardağa)', border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(width: 8),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 'paket', label: Text('Al-götür')), ButtonSegment(value: 'burada', label: Text('Burada'))],
            selected: {s.nerede},
            onSelectionChanged: (v) => tazele(() => s.nerede = v.first),
          ),
        ]),
      ),
      Expanded(
        child: s.satirlar.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.local_cafe_outlined, size: 34, color: Renk.soluk),
                    const SizedBox(height: 10),
                    Text.rich(
                      TextSpan(children: [
                        const TextSpan(text: 'Ürüne dokunun ya da karttaki '),
                        TextSpan(text: 'K · O · B', style: TextStyle(fontWeight: FontWeight.w800, color: Renk.yazi)),
                        const TextSpan(text: ' ile boyu seçip tek dokunuşla ekleyin.'),
                      ]),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Renk.ikinci, height: 1.3),
                    ),
                  ]),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                itemCount: s.satirlar.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: Renk.cizgi),
                itemBuilder: (_, i) {
                  final x = s.satirlar[i];
                  final u = _katalog?.urun(x.urunId);
                  return AnimatedContainer(
                    duration: Hareket.kisa,
                    color: _sonEklenen == x.anahtar ? Renk.markaAcik : Colors.transparent,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      _satirAvatar(u, x.ad),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          onTap: u == null || (u.varyantlar.isEmpty && u.gruplar.isEmpty) ? null : () => _pencere(u, duzenle: x),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(x.ad, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                            if (x.detay.isNotEmpty) Text(x.detay, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
                            if (x.not.isNotEmpty) Text('“${x.not}”', style: TextStyle(fontSize: 12, color: Renk.uyari)),
                          ]),
                        ),
                      ),
                      IconButton(visualDensity: VisualDensity.compact, onPressed: () => tazele(() => _adet(x, -1)), icon: const Icon(Icons.remove_rounded, size: 18)),
                      Text('${x.adet}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      IconButton(visualDensity: VisualDensity.compact, onPressed: () => tazele(() => _adet(x, 1)), icon: const Icon(Icons.add_rounded, size: 18)),
                      SizedBox(width: 72, child: Text(para(x.birim * x.adet), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700))),
                    ]),
                  );
                },
              ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text('Toplam', style: TextStyle(fontSize: 14, color: Renk.ikinci)),
            const Spacer(),
            if (s.satirlar.isNotEmpty)
              TextButton(
                onPressed: () async {
                  if (await onayla(context, 'Sepet boşaltılsın mı?', '', onay: 'Boşalt', tehlikeli: true)) tazele(s.satirlar.clear);
                },
                child: Text('Boşalt', style: TextStyle(color: Renk.hata)),
              ),
            Text(para(s.toplam), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 8),
          if (!_odemeYetkisi)
            Text('Ödeme alma yetkiniz yok.', textAlign: TextAlign.center, style: TextStyle(color: Renk.ikinci))
          else ...[
            Row(children: [
              if (_yontemler.any((y) => y.k == 'cash'))
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 54),
                      backgroundColor: koyuTema.value ? const Color(0xFF334155) : const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: s.satirlar.isEmpty || _gonderiliyor ? null : () => _ode('cash'),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Nakit', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ),
              if (_kart != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 54)),
                    onPressed: s.satirlar.isEmpty || _gonderiliyor ? null : () => _ode(_kart!.k),
                    icon: const Icon(Icons.credit_card_rounded),
                    label: Text(_kart!.ad, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ]),
            if (_yontemler.where((y) => y.k != 'cash' && y.k != _kart?.k).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final y in _yontemler.where((y) => y.k != 'cash' && y.k != _kart?.k))
                    OutlinedButton(onPressed: s.satirlar.isEmpty || _gonderiliyor ? null : () => _ode(y.k), child: Text(y.ad)),
                ]),
              ),
          ],
        ]),
      ),
    ]);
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
