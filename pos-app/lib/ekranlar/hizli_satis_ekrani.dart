import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/durum.dart';
import '../core/ses.dart';
import 'ortak.dart';
import 'tezgah_ekrani.dart' show nakitPenceresi;

/// HIZLI SATIŞ (web Panel/HizliSatis/Index.vue) — market / manav / bakkal.
/// Yalnız işletme türünün akışı 'hizli_satis' ise görünür.
///  - Barkod: el okuyucu klavye gibi yazar → arama kutusu Enter ile çözer
///    ("3*kod" = 3 adet). Önce eldeki katalog, sonra sunucu (terazi barkodu,
///    koli barkodu).
///  - Tartılı ürün: kg / gram girişi + dara.
///  - Çoklu sepet, kampanya hesabı sunucuda (hesapla), Nakit / Kart / diğer.
/// Uçlar: /api/v1/hizli-satis/{ayarlar,katalog,barkod,hesapla,tamamla}.
class HizliSatisEkrani extends StatefulWidget {
  const HizliSatisEkrani({super.key});

  @override
  State<HizliSatisEkrani> createState() => _HizliSatisEkraniState();
}

Map<String, dynamic> _j(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Map<String, dynamic>> _l(Object? v) => (v as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
int _i(Object? v, [int y = 0]) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? y;

class _HUrun {
  _HUrun(this.ham);
  final Map<String, dynamic> ham;
  int get id => _i(ham['id']);
  String get ad => '${ham['ad'] ?? ''}';
  int? get kategoriId => ham['kategori_id'] == null ? null : _i(ham['kategori_id']);
  int get fiyat => _i(ham['fiyat_minor']);
  String? get barkod => ham['barkod'] as String?;
  String? get kod => ham['kod'] as String?;
  bool get tartili => ham['tartili'] == true;
  bool get satista => ham['satista'] != false;
  String? get gorsel => ham['gorsel'] as String?;
  bool get stokTakip => ham['stok_takip'] == true;
  num? get stok => ham['stok'] as num?;
  String get birim => '${ham['birim'] ?? 'adet'}';
  List<Map<String, dynamic>> get ekBarkodlar => _l(ham['ek_barkodlar']);
  late final String arama = aramaAnahtari('$ad ${barkod ?? ''} ${kod ?? ''}');
}

class _HSatir {
  _HSatir({required this.uid, required this.urun, this.qty = 1, this.gram, this.dara});
  final String uid;
  final _HUrun urun;
  int qty;
  final int? gram;
  final Map<String, dynamic>? dara;

  int get tutar => gram != null ? (urun.fiyat * gram! / 1000).round() : urun.fiyat * qty;

  Map<String, dynamic> json() => {'uid': uid, 'urun': urun.ham, 'qty': qty, 'gram': gram, 'dara': dara};
  static _HSatir jsondan(Map<String, dynamic> j) => _HSatir(
        uid: '${j['uid']}',
        urun: _HUrun(_j(j['urun'])),
        qty: _i(j['qty'], 1),
        gram: j['gram'] == null ? null : _i(j['gram']),
        dara: j['dara'] == null ? null : _j(j['dara']),
      );
}

class _HSepet {
  _HSepet(this.id);
  final int id;
  final List<_HSatir> satirlar = [];
  int get araToplam => satirlar.fold(0, (t, s) => t + s.tutar);
  int get adet => satirlar.fold(0, (t, s) => t + (s.gram != null ? 1 : s.qty));
}

String _kg(int gram) => '${(gram / 1000).toStringAsFixed(3).replaceAll('.', ',')} kg';

class _HizliSatisEkraniState extends State<HizliSatisEkrani> {
  late final UygulamaDurumu _d = context.durum;
  Api get _api => _d.api;

  List<_HUrun> _urunler = const [];
  List<Map<String, dynamic>> _kategoriler = const [];
  List<int> _hizli = const [];
  bool _yukleniyor = true;
  Object? _kat; // null = hızlı tuşlar / ilk kategori

  List<({String k, String ad})> _yontemler = const [];
  List<Map<String, dynamic>> _daralar = const [];
  bool _kampanyaVar = false;

  final List<_HSepet> _sepetler = [_HSepet(1)];
  int _aktifId = 1;
  String? _sonEklenen;

  final _ara = TextEditingController();
  final _odak = FocusNode();

  Map<String, dynamic>? _kampanya;
  String _kampanyaImza = '';
  Timer? _kampanyaZaman;
  bool _islem = false;

  _HSepet get _aktif => _sepetler.firstWhere((s) => s.id == _aktifId, orElse: () => _sepetler.first);
  String get _depo => 'hizli_satis_sepet_${_d.oturum?.operatorId ?? 0}';

  @override
  void initState() {
    super.initState();
    _geriYukle();
    _yukle();
  }

  @override
  void dispose() {
    _kampanyaZaman?.cancel();
    _ara.dispose();
    _odak.dispose();
    super.dispose();
  }

  /* ───────── yükleme ───────── */

  Future<void> _yukle() async {
    try {
      final a = _j(await _api.get('/api/v1/hizli-satis/ayarlar'));
      _yontemler = [for (final y in _l(a['yontemler'])) (k: '${y['k']}', ad: '${y['ad']}')];
      _daralar = _l(a['daralar']);
      _kampanyaVar = a['kampanya_var'] == true;
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Satış ayarları alınamadı', e.mesaj, hata: true);
    }
    await _katalogYukle();
    _kampanyaHesapla();
  }

  Future<void> _katalogYukle() async {
    try {
      final v = _j(await _api.get('/api/v1/hizli-satis/katalog'));
      if (!mounted) return;
      setState(() {
        _urunler = [for (final u in _l(v['urunler'])) _HUrun(u)];
        _kategoriler = _l(v['kategoriler']);
        _hizli = [for (final x in (v['hizli'] as List? ?? const [])) _i(x)];
        _kat ??= _hizli.isNotEmpty ? 'hizli' : (_kategoriler.isNotEmpty ? _i(_kategoriler.first['id']) : null);
      });
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Ürünler yüklenemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  /* ───────── sepetler ───────── */

  void _geriYukle() {
    try {
      final ham = _d.tercihOku(_depo);
      if (ham == null) return;
      final v = _j(jsonDecode(ham));
      final l = <_HSepet>[];
      for (final s in _l(v['s'])) {
        l.add(_HSepet(_i(s['id'], 1))..satirlar.addAll(_l(s['satirlar']).map(_HSatir.jsondan)));
      }
      if (l.isEmpty) return;
      _sepetler
        ..clear()
        ..addAll(l);
      final a = _i(v['a'], l.first.id);
      _aktifId = l.any((s) => s.id == a) ? a : l.first.id;
    } catch (_) {}
  }

  void _sakla() {
    unawaited(_d.tercihYaz(
        _depo,
        jsonEncode({
          's': [
            for (final s in _sepetler) {'id': s.id, 'satirlar': [for (final x in s.satirlar) x.json()]},
          ],
          'a': _aktifId,
        })));
  }

  void _degis(VoidCallback f) {
    setState(f);
    _sakla();
    _kampanyaHesapla();
  }

  void _odakla() {
    if (mounted) _odak.requestFocus();
  }

  /* ───────── ekleme / barkod ───────── */

  void _bip(bool iyi) {
    if (iyi) {
      HapticFeedback.selectionClick();
      // Masaüstünde haptic duyulmaz → kısa "okundu" bipi (market/manav/bakkal tarama).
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

  Future<void> _ekle(_HUrun u, {int? gram, int adet = 1, Map<String, dynamic>? dara}) async {
    if (!u.satista) {
      context.bildir2('${u.ad} satışa kapalı', 'Ürün tükendi olarak işaretli.', hata: true);
      _bip(false);
      return;
    }
    if (gram == null && u.tartili) {
      final r = await _tartiPenceresi(u);
      if (r == null) {
        _odakla();
        return;
      }
      gram = r.gram;
      dara = r.dara;
    }
    final uid = '${DateTime.now().microsecondsSinceEpoch}';
    _degis(() {
      final l = _aktif.satirlar;
      final var_ = gram == null ? l.where((s) => s.urun.id == u.id && s.gram == null).firstOrNull : null;
      if (var_ != null) {
        var_.qty = math.min(999, var_.qty + adet);
        _sonEklenen = var_.uid;
      } else {
        l.add(_HSatir(uid: uid, urun: u, qty: gram == null ? math.min(999, adet) : 1, gram: gram, dara: dara));
        _sonEklenen = uid;
      }
    });
    _bip(true);
    _odakla();
  }

  Future<void> _araEnter() async {
    var q = _ara.text.trim();
    if (q.isEmpty) return;
    var n = 1;
    final m = RegExp(r'^(\d{1,3})\s*[*xX]\s*(.+)$').firstMatch(q);
    if (m != null) {
      n = int.parse(m.group(1)!).clamp(1, 999);
      q = m.group(2)!.trim();
    }
    // 1) Katalogda tam barkod / kod.
    final yerel = _urunler.where((u) => u.barkod == q || u.kod == q).firstOrNull;
    if (yerel != null) {
      _ara.clear();
      await _ekle(yerel, adet: n);
      return;
    }
    // 2) Ek / koli barkodu.
    for (final u in _urunler) {
      final ek = u.ekBarkodlar.where((b) => b['barkod'] == q).firstOrNull;
      if (ek != null) {
        _ara.clear();
        await _ekle(u, adet: _i(ek['carpan'], 1) * n);
        return;
      }
    }
    // 3) Ada göre tek eşleşme.
    final ad = aramaAnahtari(q);
    final eslesen = _urunler.where((u) => u.arama.contains(ad)).toList();
    if (!RegExp(r'^\d{6,}$').hasMatch(q) && eslesen.length == 1) {
      _ara.clear();
      await _ekle(eslesen.first, adet: n);
      return;
    }
    if (!RegExp(r'^\d{4,}$').hasMatch(q)) {
      setState(() {}); // aramayı ızgarada göster
      return;
    }
    // 4) Sunucu: terazi barkodu (gramlı), bilinmeyen barkod.
    try {
      final v = _j(await _api.get('/api/v1/hizli-satis/barkod', sorgu: {'kod': q}));
      final u = v['urun'] == null ? null : _HUrun(_j(v['urun']));
      _ara.clear();
      if (u != null) {
        final gram = v['gram'] == null ? null : _i(v['gram']);
        await _ekle(u, gram: gram, adet: _i(v['adet'], 1) * (gram != null ? 1 : n));
      }
    } on ApiHata catch (e) {
      _bip(false);
      if (mounted) context.bildir2(e.kod == 404 ? '$q barkodlu ürün bulunamadı' : 'Barkod okunamadı', e.kod == 404 ? '' : e.mesaj, hata: true);
      _ara.selection = TextSelection(baseOffset: 0, extentOffset: _ara.text.length);
    }
    _odakla();
  }

  /* ───────── kampanya (sunucuda) ───────── */

  void _kampanyaHesapla() {
    _kampanyaZaman?.cancel();
    final s = _aktif;
    final imza = jsonEncode([s.id, for (final x in s.satirlar) [x.urun.id, x.qty, x.gram]]);
    if (!_kampanyaVar || s.satirlar.isEmpty) {
      _kampanya = null;
      _kampanyaImza = imza;
      return;
    }
    _kampanyaZaman = Timer(const Duration(milliseconds: 200), () async {
      try {
        final v = _j(await _api.post('/api/v1/hizli-satis/hesapla', {
          'kalemler': [
            for (final x in s.satirlar)
              {'product_id': x.urun.id, 'qty': x.gram != null ? 1 : x.qty, 'gram': x.gram, 'birim_minor': x.gram != null ? x.tutar : x.urun.fiyat},
          ],
          'kupon': null,
        }));
        if (!mounted) return;
        setState(() {
          _kampanya = v;
          _kampanyaImza = imza;
        });
      } catch (_) {
        if (mounted) {
          setState(() {
            _kampanya = null;
            _kampanyaImza = imza;
          });
        }
      }
    });
  }

  int get _kampanyaMinor {
    final s = _aktif;
    final imza = jsonEncode([s.id, for (final x in s.satirlar) [x.urun.id, x.qty, x.gram]]);
    return imza == _kampanyaImza ? _i(_kampanya?['toplam_minor']) : 0;
  }

  int get _toplam => math.max(0, _aktif.araToplam - _kampanyaMinor);

  /* ───────── ödeme ───────── */

  String? get _kartK =>
      _yontemler.where((y) => y.k == 'credit_card').firstOrNull?.k ?? _yontemler.where((y) => y.k == 'debit_card').firstOrNull?.k;

  Future<void> _ode(String yontem) async {
    final s = _aktif;
    if (s.satirlar.isEmpty || _islem) return;
    // Kampanya hesabı bitsin (en çok 3 sn).
    for (var i = 0; i < 60 && (_kampanyaZaman?.isActive ?? false); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!mounted) return;
    final toplam = _toplam;
    int? alinan;
    if (yontem == 'cash') {
      final r = await nakitPenceresi(context, toplam);
      if (r == null) {
        _odakla();
        return;
      }
      alinan = r > 0 ? r : null;
    }
    setState(() => _islem = true);
    try {
      final v = _j(await _api.post('/api/v1/hizli-satis/tamamla', {
        'anahtar': 'hs${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 20)}',
        'kalemler': [
          for (final x in s.satirlar)
            {
              'product_id': x.urun.id,
              'qty': x.gram != null ? 1 : x.qty,
              'gram': x.gram,
              'birim_minor': null,
              if (x.gram != null && x.dara != null && _i(x.dara!['gram']) > 0) ...{
                'dara': _i(x.dara!['gram']),
                'dara_ad': x.dara!['ad'],
                'dara_urun': x.dara!['urun_id'],
              },
            },
        ],
        'odemeler': [
          {'method': yontem, 'amount_minor': toplam, 'tendered_minor': ?alinan},
        ],
        'veresiye_cari_id': null,
      }));
      _degis(() {
        s.satirlar.clear();
        if (_sepetler.length > 1) {
          _sepetler.remove(s);
          _aktifId = _sepetler.last.id;
        }
      });
      final ustu = _i(v['para_ustu_minor']);
      if (mounted) {
        await _sonucGoster(_i(v['toplam_minor'], toplam), ustu, _i(v['id']));
      }
      unawaited(_katalogYukle());
    } on ApiHata catch (e) {
      final hatalar = e.govde?['errors'];
      final ilk = hatalar is Map && hatalar.isNotEmpty ? '${(hatalar.values.first as List?)?.firstOrNull ?? e.mesaj}' : e.mesaj;
      if (mounted) context.bildir2('Satış tamamlanamadı', ilk, hata: true);
    } finally {
      if (mounted) setState(() => _islem = false);
      _odakla();
    }
  }

  Future<void> _sonucGoster(int toplam, int ustu, int no) async {
    final kapat = Timer(Duration(milliseconds: ustu > 0 ? 6000 : 2200), () {
      if (mounted) Navigator.of(context, rootNavigator: true).maybePop();
    });
    await pencereAc<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.check_circle_rounded, size: 56, color: Renk.basari),
            const SizedBox(height: 8),
            Text('Satış tamamlandı · #$no', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(para(toplam), style: TextStyle(fontSize: 15, color: Renk.ikinci)),
            if (ustu > 0) ...[
              const SizedBox(height: 14),
              Text('PARA ÜSTÜ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Renk.soluk, letterSpacing: .8)),
              Text(para(ustu), style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: Renk.basari)),
            ],
          ]),
        ),
      ),
    );
    kapat.cancel();
  }

  /* ───────── tartı ───────── */

  Future<({int gram, Map<String, dynamic>? dara})?> _tartiPenceresi(_HUrun u) {
    final c = TextEditingController();
    Map<String, dynamic>? dara;
    var mod = 'kg';
    int brut() {
      final t = c.text.replaceAll(',', '.').trim();
      final n = double.tryParse(t) ?? 0;
      return mod == 'kg' ? (n * 1000).round() : n.round();
    }

    return pencereAc<({int gram, Map<String, dynamic>? dara})>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, yenile) {
        final b = brut();
        final net = math.max(0, b - _i(dara?['gram']));
        return AlertDialog(
          title: Text(u.ad),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${para(u.fiyat)} / kg', style: TextStyle(color: Renk.ikinci)),
              const SizedBox(height: 10),
              Row(children: [
                for (final m in const ['kg', 'gram']) ...[
                  SecimHapi(etiket: m == 'kg' ? 'Kilogram' : 'Gram', secili: mod == m, bas: () => yenile(() => mod = m)),
                  const SizedBox(width: 6),
                ],
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: c,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: mod == 'kg' ? 'Ağırlık (ör. 1,250)' : 'Gram (ör. 750)', border: const OutlineInputBorder(), suffixText: mod),
                onChanged: (_) => yenile(() {}),
                onSubmitted: (_) {
                  if (net > 0) Navigator.pop(ctx, (gram: net, dara: dara));
                },
              ),
              if (_daralar.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Dara', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.soluk)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  SecimHapi(etiket: 'Yok', secili: dara == null, bas: () => yenile(() => dara = null)),
                  for (final x in _daralar)
                    SecimHapi(
                      etiket: '${x['ad'] ?? ''} ${_i(x['gram'])} g',
                      secili: dara != null && dara!['ad'] == x['ad'] && _i(dara!['gram']) == _i(x['gram']),
                      bas: () => yenile(() => dara = x),
                    ),
                ]),
              ],
              const SizedBox(height: 14),
              if (b > 0)
                Text(
                  '${_kg(net)}${dara != null ? ' (dara ${_i(dara!['gram'])} g)' : ''}  ·  ${para((u.fiyat * net / 1000).round())}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
            FilledButton(onPressed: net > 0 ? () => Navigator.pop(ctx, (gram: net, dara: dara)) : null, child: const Text('Sepete ekle')),
          ],
        );
      }),
    );
  }

  /* ───────── çizim ───────── */

  List<_HUrun> get _gorunen {
    final q = aramaAnahtari(_ara.text.trim());
    if (q.isNotEmpty && !RegExp(r'^\d{6,}$').hasMatch(q)) return _urunler.where((u) => u.arama.contains(q)).take(60).toList();
    if (_kat == 'hizli') {
      final m = {for (final u in _urunler) u.id: u};
      return [for (final id in _hizli) ?m[id]];
    }
    if (_kat is int) return _urunler.where((u) => u.kategoriId == _kat).toList();
    return _urunler.take(60).toList();
  }

  /// DAR ekran: kategoriler yatay şerit — chip görünümü.
  List<Widget> _katChipleri() => [
        if (_hizli.isNotEmpty)
          SecimHapi(etiket: 'Hızlı tuşlar', ikon: Icons.bolt_rounded, secili: _kat == 'hizli' && _ara.text.isEmpty, bas: () => _katSec('hizli')),
        for (final k in _kategoriler)
          SecimHapi(etiket: '${k['ad'] ?? ''}', secili: _kat == _i(k['id']) && _ara.text.isEmpty, bas: () => _katSec(_i(k['id']))),
      ];

  /// Kategori adına göre ikon (web katIkon ile aynı).
  IconData _katIkon(String ad) {
    final a = ad.toLowerCase();
    if (a.contains('tatlı') || a.contains('pasta') || a.contains('çikolata')) return Icons.cake_outlined;
    if (a.contains('meyve') || a.contains('sebze') || a.contains('manav')) return Icons.eco_outlined;
    if (a.contains('içecek') || a.contains('su') || a.contains('meşrubat') || a.contains('gazoz')) return Icons.local_drink_outlined;
    if (a.contains('atıştır') || a.contains('cips') || a.contains('kuruyemiş')) return Icons.cookie_outlined;
    if (a.contains('temizlik') || a.contains('deterjan')) return Icons.cleaning_services_outlined;
    return Icons.shopping_bag_outlined;
  }

  /// GENİŞ ekran SOL MENÜ (web kasa paneli gibi): ikon kutusu + tam ad (2 satır) + ürün sayısı.
  Widget _solMenuOgesi(String etiket, IconData? ikon, Object kimlik, [int? adet]) {
    final secili = _kat == kimlik && _ara.text.isEmpty;
    final vurgu = secili ? Renk.marka : Renk.ikinci;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: secili ? Renk.markaAcik : Colors.transparent,
        borderRadius: koseYuvarlak,
        child: InkWell(
          borderRadius: koseYuvarlak,
          onTap: () => _katSec(kimlik),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: koseYuvarlak,
              border: Border.all(color: secili ? Renk.markaKenar : Renk.cizgi),
            ),
            child: Row(children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: secili ? Renk.markaKenar : Renk.ic, borderRadius: BorderRadius.circular(9)),
                child: Icon(ikon ?? Icons.label_outline_rounded, size: 18, color: vurgu),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(etiket,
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

  List<Widget> _solMenu() => [
        if (_hizli.isNotEmpty) _solMenuOgesi('Hızlı tuşlar', Icons.bolt_rounded, 'hizli'),
        for (final k in _kategoriler)
          _solMenuOgesi('${k['ad'] ?? ''}', _katIkon('${k['ad'] ?? ''}'), _i(k['id']),
              _urunler.where((u) => u.kategoriId == _i(k['id'])).length),
      ];

  @override
  Widget build(BuildContext context) {
    final genis = MediaQuery.sizeOf(context).width >= 900;
    final ust = Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: Renk.yuzey, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          // Barkod/arama geniş ekranda tüm satırı kaplamasın — web gibi makul genişlik, sola yaslı.
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: genis ? 560 : double.infinity),
                child: TextField(
                  controller: _ara,
                  focusNode: _odak,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _araEnter(),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Barkod okutun ya da ürün arayın  (3*barkod = 3 adet)',
                    prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                    suffixIcon: _ara.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _ara.clear();
                              setState(() {});
                              _odakla();
                            },
                            icon: const Icon(Icons.close_rounded, size: 18)),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 38,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final s in _sepetler)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: SecimHapi(
                  ikon: Icons.shopping_basket_outlined,
                  etiket: 'Sepet ${_sepetler.indexOf(s) + 1}${s.adet > 0 ? ' · ${s.adet}' : ''}',
                  secili: s.id == _aktifId,
                  bas: () => _degis(() => _aktifId = s.id),
                  kapat: _sepetler.length > 1 && s.satirlar.isEmpty ? () => _degis(() {
                        _sepetler.remove(s);
                        if (_aktifId == s.id) _aktifId = _sepetler.last.id;
                      }) : null,
                ),
              ),
            IconButton(
              tooltip: 'Yeni sepet (müşteri bekletme)',
              onPressed: () => _degis(() {
                final id = _sepetler.map((s) => s.id).fold(0, math.max) + 1;
                _sepetler.add(_HSepet(id));
                _aktifId = id;
              }),
              icon: const Icon(Icons.add_rounded),
            ),
          ]),
        ),
        // Dar ekranda kategoriler üstte yatay şerit (geniş ekranda SOL panelde — web gibi).
        if (!genis) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [for (final c in _katChipleri()) Padding(padding: const EdgeInsets.only(right: 6), child: c)],
            ),
          ),
        ],
      ]),
    );

    final izgara = _yukleniyor
        ? const Center(child: CircularProgressIndicator())
        : _gorunen.isEmpty
            ? Center(child: Text(_ara.text.isEmpty ? 'Bu bölümde ürün yok.' : 'Eşleşen ürün yok.', style: TextStyle(color: Renk.ikinci)))
            : GridView.builder(
                padding: const EdgeInsets.all(10),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 190, mainAxisExtent: 150, crossAxisSpacing: 8, mainAxisSpacing: 8),
                itemCount: _gorunen.length,
                itemBuilder: (_, i) => _urunKarti(_gorunen[i]),
              );

    if (genis) {
      return Column(children: [
        ust,
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // SOL KATEGORİ PANELİ (web kasa 2026-11-15 ile aynı): üst yatay şerit yerine
            // solda dikey liste — ekranlar tutarlı olsun.
            Container(
              width: 188,
              decoration: BoxDecoration(color: Renk.yuzey, border: Border(right: BorderSide(color: Renk.cizgi))),
              child: ListView(padding: const EdgeInsets.all(8), children: _solMenu()),
            ),
            Expanded(child: izgara),
            Container(
              width: 400,
              decoration: BoxDecoration(color: Renk.yuzey, border: Border(left: BorderSide(color: Renk.cizgi))),
              child: _sepetPaneli(),
            ),
          ]),
        ),
      ]);
    }
    return Column(children: [
      ust,
      Expanded(child: izgara),
      Material(
        color: Renk.yuzey,
        child: InkWell(
          onTap: _aktif.satirlar.isEmpty
              ? null
              : () => cekmeceAc<void>(context, baslik: 'Sepet', icerik: (_) => StatefulBuilder(builder: (_, yen) => _sepetPaneli(yenile: () => yen(() {})))),
          child: Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
            child: Row(children: [
              Icon(Icons.shopping_basket_outlined, color: Renk.marka),
              const SizedBox(width: 10),
              Text(_aktif.satirlar.isEmpty ? 'Sepet boş' : '${_aktif.adet} ürün', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(para(_toplam), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const Icon(Icons.keyboard_arrow_up_rounded),
            ]),
          ),
        ),
      ),
    ]);
  }

  void _katSec(Object k) {
    setState(() {
      _kat = k;
      _ara.clear();
    });
    _odakla();
  }

  Widget _urunKarti(_HUrun u) {
    final stokYok = u.stokTakip && (u.stok ?? 1) <= 0;
    return Opacity(
      opacity: u.satista ? 1 : .45,
      child: Material(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _ekle(u),
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: Renk.cizgi)),
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(8)),
                    clipBehavior: Clip.antiAlias,
                    child: u.gorsel == null
                        ? Center(
                            child: Text(u.ad.isEmpty ? '?' : u.ad.characters.first.toUpperCase(),
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.soluk)))
                        : CachedNetworkImage(imageUrl: u.gorsel!, fit: BoxFit.cover, errorWidget: (_, _, _) => const SizedBox()),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(u.ad, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.25)),
                  ),
                ]),
              ),
              Row(children: [
                Expanded(
                  child: Text('${para(u.fiyat)}${u.tartili ? ' /kg' : ''}',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.marka)),
                ),
                if (u.tartili) Icon(Icons.scale_outlined, size: 16, color: Renk.soluk),
              ]),
              if (!u.satista || stokYok)
                Text(!u.satista ? 'Satışa kapalı' : 'Stok yok', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.hata)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _sepetPaneli({VoidCallback? yenile}) {
    final s = _aktif;
    void tazele(VoidCallback f) {
      _degis(f);
      yenile?.call();
    }

    final kampanyaSatirlari = _l(_kampanya?['satirlar']);
    final kartK = _kartK;
    final diger = _yontemler.where((y) => y.k != 'cash' && y.k != kartK).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: s.satirlar.isEmpty
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.qr_code_scanner_rounded, size: 40, color: Renk.soluk),
                  const SizedBox(height: 8),
                  Text('Barkod okutun ya da ürüne dokunun.', style: TextStyle(color: Renk.ikinci)),
                ]),
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                itemCount: s.satirlar.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: Renk.cizgi),
                itemBuilder: (_, i) {
                  final x = s.satirlar[s.satirlar.length - 1 - i]; // son eklenen üstte
                  return AnimatedContainer(
                    duration: Hareket.kisa,
                    color: _sonEklenen == x.uid ? Renk.markaAcik : Colors.transparent,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(x.urun.ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                          Text(
                            x.gram != null
                                ? '${_kg(x.gram!)} × ${para(x.urun.fiyat)}/kg${x.dara != null ? ' · dara ${_i(x.dara!['gram'])} g' : ''}'
                                : '${para(x.urun.fiyat)} / adet',
                            style: TextStyle(fontSize: 12, color: Renk.ikinci),
                          ),
                        ]),
                      ),
                      if (x.gram == null) ...[
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => tazele(() {
                            x.qty--;
                            if (x.qty <= 0) s.satirlar.remove(x);
                          }),
                          icon: const Icon(Icons.remove_rounded, size: 18),
                        ),
                        Text('${x.qty}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => tazele(() => x.qty = math.min(999, x.qty + 1)),
                          icon: const Icon(Icons.add_rounded, size: 18),
                        ),
                      ] else
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Sil',
                          onPressed: () => tazele(() => s.satirlar.remove(x)),
                          icon: Icon(Icons.delete_outline_rounded, size: 18, color: Renk.hata),
                        ),
                      SizedBox(width: 78, child: Text(para(x.tutar), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800))),
                    ]),
                  );
                },
              ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_kampanyaMinor > 0) ...[
            Row(children: [
              Text('Ara toplam', style: TextStyle(color: Renk.ikinci)),
              const Spacer(),
              Text(para(s.araToplam), style: TextStyle(color: Renk.ikinci)),
            ]),
            for (final k in kampanyaSatirlari)
              Row(children: [
                Expanded(child: Text('${k['ad'] ?? 'Kampanya'}', style: TextStyle(color: Renk.basari, fontWeight: FontWeight.w600))),
                Text('−${para(_i(k['tutar_minor']))}', style: TextStyle(color: Renk.basari, fontWeight: FontWeight.w700)),
              ]),
            const SizedBox(height: 4),
          ],
          Row(children: [
            Text('Toplam', style: TextStyle(fontSize: 14, color: Renk.ikinci)),
            const Spacer(),
            if (s.satirlar.isNotEmpty)
              TextButton(
                onPressed: () async {
                  if (await onayla(context, 'Sepet temizlensin mi?', '', onay: 'Temizle', tehlikeli: true)) tazele(s.satirlar.clear);
                  _odakla();
                },
                child: Text('Temizle', style: TextStyle(color: Renk.hata)),
              ),
            Text(para(_toplam), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            if (_yontemler.any((y) => y.k == 'cash'))
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 58), backgroundColor: Renk.basari),
                  onPressed: s.satirlar.isEmpty || _islem ? null : () => _ode('cash'),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Nakit', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ),
              ),
            if (kartK != null) ...[
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 58)),
                  onPressed: s.satirlar.isEmpty || _islem ? null : () => _ode(kartK),
                  icon: const Icon(Icons.credit_card_rounded),
                  label: const Text('Kart', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ]),
          if (diger.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final y in diger) OutlinedButton(onPressed: s.satirlar.isEmpty || _islem ? null : () => _ode(y.k), child: Text(y.ad)),
              ]),
            ),
        ]),
      ),
    ]);
  }
}
