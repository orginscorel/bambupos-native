import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/online_merkezi.dart';
import 'ortak.dart';

/// ONLINE SİPARİŞLER (web OnlineSiparisHost.vue): şeritte "Online" düğmesi,
/// sipariş çekmecesi (Yeni / Aktif / Geçmiş), yeni sipariş penceresi (kabul
/// + hazırlık süresi + menü eşleştirme / ret), teslim + tahsilat, iptal,
/// kurye atama, kurye kasaları ve kuryeden gelen uyarılar.
/// Eklentiler kapalıyken [OnlineMerkezi.gorunur] false → hiçbir şey çizilmez.

const _retNedenleri = ['Ürün tükendi', 'Yoğunluk', 'İşletme kapalı', 'Adres hizmet dışı', 'Müşteri isteği'];
const _iptalNedenleri = ['Müşteri vazgeçti', 'Adrese ulaşılamadı', 'Ürün tükendi', 'Platform iptal etti'];
const _kuryeBildirimTuru = {
  'ulasilamiyor': 'Müşteriye ulaşılamıyor',
  'adres': 'Adres bulunamıyor',
  'gecikme': 'Gecikecek',
  'ariza': 'Araç arızası',
  'kaza': 'Kaza / acil durum',
  'iade': 'Sipariş geri getiriliyor',
  'diger': 'Kurye mesajı',
};

Map<String, dynamic> _j(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Map<String, dynamic>> _l(Object? v) => (v as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
int _id(Map<String, dynamic> m) => (m['id'] as num?)?.toInt() ?? int.tryParse('${m['id']}') ?? 0;
int _sayi(Object? v, [int y = 0]) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? y;
String? _m(Object? v) => v == null || '$v'.isEmpty ? null : '$v';

Color _renk(Object? hex, Color yedek) {
  final s = '${hex ?? ''}'.replaceAll('#', '');
  if (s.length != 6) return yedek;
  final n = int.tryParse(s, radix: 16);
  return n == null ? yedek : Color(0xFF000000 | n);
}

String _kalemFiyat(Map<String, dynamic> k) => para((_sayi(k['birim_minor']) + _sayi(k['secenek_minor'])) * _sayi(k['adet'], 1));

/* ═════════════ Şerit düğmesi ═════════════ */

class OnlineDugmesi extends StatelessWidget {
  const OnlineDugmesi({super.key, required this.merkez});
  final OnlineMerkezi merkez;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: merkez,
        builder: (context, _) {
          OnlineMerkezi.izle?.call('dugme build gorunur=${merkez.gorunur}');
          if (!merkez.gorunur) return const SizedBox.shrink();
          final yeni = merkez.yeniler.length;
          final aktif = merkez.aktifler.length;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Material(
              color: yeni > 0 ? Renk.hata : Renk.markaAcik,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => onlineCekmeceAc(context, merkez, sekme: yeni > 0 ? 'yeni' : 'aktif'),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.delivery_dining_rounded, size: 18, color: yeni > 0 ? Colors.white : Renk.marka),
                    const SizedBox(width: 6),
                    Text('Online', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: yeni > 0 ? Colors.white : Renk.marka)),
                    if (yeni > 0 || aktif > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                        decoration: BoxDecoration(color: yeni > 0 ? Colors.white : Renk.marka, borderRadius: BorderRadius.circular(999)),
                        child: Text(yeni > 0 ? '$yeni yeni' : '$aktif',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: yeni > 0 ? Renk.hata : Colors.white)),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
          );
        },
      );
}

/* ═════════════ Katman: yeni sipariş penceresini açar, kurye uyarıları ═════════════ */

class OnlineKatmani extends StatefulWidget {
  const OnlineKatmani({super.key, required this.merkez, required this.child});
  final OnlineMerkezi merkez;
  final Widget child;

  @override
  State<OnlineKatmani> createState() => _OnlineKatmaniState();
}

class _OnlineKatmaniState extends State<OnlineKatmani> {
  int? _acik;

  @override
  void initState() {
    super.initState();
    widget.merkez.addListener(_degisti);
  }

  @override
  void dispose() {
    widget.merkez.removeListener(_degisti);
    super.dispose();
  }

  void _degisti() {
    OnlineMerkezi.izle?.call('katman degisti');
    final m = widget.merkez;
    if (_acik != null || !m.islem || !mounted) return;
    final s = m.yeniler.where((x) => !m.kapatilan.contains(_id(x))).firstOrNull;
    if (s == null) return;
    _acik = _id(s);
    m.kapatilan.add(_acik!);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await yeniSiparisPenceresi(context, m, _acik!);
      _acik = null;
    });
  }

  @override
  // StackFit.expand: alttaki ekran eskisi gibi SIKI ölçü alır (yerleşim aynen).
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        widget.child,
        Positioned(
          right: 12,
          bottom: 12,
          child: ListenableBuilder(
            listenable: widget.merkez,
            builder: (context, _) {
              final l = widget.merkez.kuryeBildirimleri;
              OnlineMerkezi.izle?.call('kurye uyari build ${l.length}');
              if (l.isEmpty) return const SizedBox.shrink();
              return ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final b in l) _KuryeBildirimi(b: b, merkez: widget.merkez),
                ]),
              );
            },
          ),
        ),
      ]);
}

class _KuryeBildirimi extends StatelessWidget {
  const _KuryeBildirimi({required this.b, required this.merkez});
  final Map<String, dynamic> b;
  final OnlineMerkezi merkez;

  @override
  Widget build(BuildContext context) {
    OnlineMerkezi.izle?.call('kurye kart build');
    final acil = b['tur'] == 'kaza';
    final alt = [_m(b['kurye']), _m(b['siparis']), _m(b['saat'])].whereType<String>().join(' · ');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: acil ? Renk.hataZemin : Renk.yuzey,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: acil ? Renk.hata : Renk.uyariKenar, width: acil ? 2 : 1),
        boxShadow: kartGolge,
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.delivery_dining_rounded, size: 20, color: acil ? Renk.hata : Renk.uyari),
        const SizedBox(width: 8),
        Flexible(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(_kuryeBildirimTuru['${b['tur']}'] ?? '${b['tur']}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: acil ? Renk.hata : Renk.yazi)),
            if (alt.isNotEmpty) Text(alt, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
            if (_m(b['not']) != null) Text('“${b['not']}”', style: TextStyle(fontSize: 12.5, color: Renk.yazi)),
          ]),
        ),
        const SizedBox(width: 8),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
          onPressed: () => merkez.kuryeBildirimiTamam(_id(b)),
          child: const Text('Tamam'),
        ),
      ]),
    );
  }
}

/* ═════════════ Çekmece ═════════════ */

Future<void> onlineCekmeceAc(BuildContext context, OnlineMerkezi m, {String sekme = 'aktif'}) =>
    cekmeceAc<void>(context, baslik: 'Online siparişler', genislik: 520, icerik: (_) => _Cekmece(merkez: m, ilkSekme: sekme));

class _Cekmece extends StatefulWidget {
  const _Cekmece({required this.merkez, required this.ilkSekme});
  final OnlineMerkezi merkez;
  final String ilkSekme;

  @override
  State<_Cekmece> createState() => _CekmeceState();
}

class _CekmeceState extends State<_Cekmece> {
  late String _sekme = widget.ilkSekme;
  int? _islemde;

  OnlineMerkezi get m => widget.merkez;

  Future<void> _yap(int id, Future<void> Function() f, {String? ok}) async {
    setState(() => _islemde = id);
    try {
      await f();
      if (ok != null && mounted) context.bildir2(ok, '');
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('İşlem yapılamadı', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _islemde = null);
    }
  }

  ({String hedef, String ad})? _sonraki(Map<String, dynamic> s) {
    final d = s['durum'];
    final kendi = s['kurye_tipi'] == 'restoran';
    if (d == 'kabul' || d == 'hazir') return kendi ? (hedef: 'yolda', ad: 'Yola çıktı') : (hedef: 'teslim', ad: 'Kuryeye verildi');
    if (d == 'yolda') return (hedef: 'teslim', ad: 'Teslim edildi');
    return null;
  }

  Future<void> _ilerlet(Map<String, dynamic> s, String hedef) async {
    final id = _id(s);
    if (hedef == 'teslim' && s['kurye_tipi'] == 'restoran') {
      final tahsil = await _tahsilSor(context, s);
      if (tahsil == null) return;
      await _yap(id, () => m.ilerlet(id, 'teslim', tahsil: tahsil),
          ok: '#${s['kod']} teslim edildi · ${tahsil == 'nakit' ? 'nakit' : 'kart'} tahsilat kasaya işlendi');
      return;
    }
    await _yap(id, () => m.ilerlet(id, hedef), ok: hedef == 'teslim' ? '#${s['kod']} kuryeye verildi · sipariş kapandı' : null);
  }

  Future<void> _iptal(Map<String, dynamic> s) async {
    final neden = await _nedenSor(context, '#${s['kod']} iptal edilsin mi?', 'Adisyon iptal edilir ve platforma bildirilir.', _iptalNedenleri, 'İptal et');
    if (neden == null) return;
    await _yap(_id(s), () => m.iptal(_id(s), neden));
  }

  Future<void> _kuryeSec(Map<String, dynamic> s) async {
    final secili = _sayi(_j(s['kurye'])['id']);
    final k = await pencereAc<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Kurye seç'),
        children: [
          for (final k in m.kuryeler)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, _id(k)),
              child: Row(children: [
                Icon(_id(k) == secili ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 18, color: Renk.marka),
                const SizedBox(width: 10),
                Expanded(child: Text('${k['ad'] ?? ''}', style: const TextStyle(fontSize: 15))),
              ]),
            ),
        ],
      ),
    );
    if (k == null || k == secili) return;
    await _yap(_id(s), () => m.kuryeAta(_id(s), k), ok: 'Kurye atandı');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: m,
        builder: (context, _) {
          final liste = switch (_sekme) {
            'yeni' => m.yeniler,
            'aktif' => m.aktifler,
            _ => m.bitenler,
          };
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
              child: Row(children: [
                for (final (k, ad, n) in [('yeni', 'Yeni', m.yeniler.length), ('aktif', 'Aktif', m.aktifler.length), ('gecmis', 'Geçmiş', 0)])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: SecimHapi(
                      secili: _sekme == k,
                      vurgu: k == 'yeni' && n > 0 ? Renk.hata : null,
                      bas: () => setState(() => _sekme = k),
                      etiket: n > 0 ? '$ad  $n' : ad,
                    ),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: m.sessiz ? 'Sesi aç' : 'Sesi kapat',
                  onPressed: () => m.sessiz = !m.sessiz,
                  icon: Icon(m.sessiz ? Icons.volume_off_outlined : Icons.volume_up_outlined),
                ),
                if (m.kurye)
                  IconButton(
                    tooltip: 'Kurye kasaları',
                    onPressed: () => _kuryeKasalari(context, m),
                    icon: const Icon(Icons.account_balance_wallet_outlined),
                  ),
              ]),
            ),
            Expanded(
              child: liste.isEmpty
                  ? Center(
                      child: Text(
                        switch (_sekme) {
                          'yeni' => 'Bekleyen yeni sipariş yok.',
                          'aktif' => 'Şu an hazırlanan sipariş yok.',
                          _ => 'Son 3 saatte biten sipariş yok.',
                        },
                        style: TextStyle(color: Renk.ikinci),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: liste.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => _kart(liste[i]),
                    ),
            ),
          ]);
        },
      );

  Widget _kart(Map<String, dynamic> s) {
    final id = _id(s);
    final durum = '${s['durum']}';
    final kendi = s['kurye_tipi'] == 'restoran';
    final kalan = s['kalan_dk'] == null ? null : _sayi(s['kalan_dk']);
    final sonraki = _sonraki(s);
    final mesgul = _islemde == id;
    final calisan = const {'yeni', 'kabul', 'hazir', 'yolda'}.contains(durum);
    final kuryeAd = _m(_j(s['kurye'])['ad']);
    return Container(
      decoration: BoxDecoration(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: durum == 'yeni' ? Renk.hata : Renk.cizgi, width: durum == 'yeni' ? 2 : 1),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: _renk(s['renk'], Renk.marka), borderRadius: BorderRadius.circular(6)),
            child: Text('${s['platform_ad'] ?? ''}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
          const SizedBox(width: 8),
          Text('#${s['kod'] ?? id}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.yazi)),
          if (s['test'] == true) ...[
            const SizedBox(width: 6),
            Text('TEST', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Renk.uyari)),
          ],
          const Spacer(),
          Text('${s['saat'] ?? ''} · ${s['dakika'] ?? 0} dk', style: TextStyle(fontSize: 12, color: Renk.soluk)),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: Text(_m(s['musteri']) ?? 'Müşteri', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi))),
          if (_m(s['tel']) != null)
            InkWell(
              onTap: () => launchUrl(Uri.parse('tel:${'${s['tel']}'.replaceAll(' ', '')}')),
              child: Text('${s['tel']}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.marka)),
            ),
        ]),
        if (_m(s['adres']) != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.place_outlined, size: 14, color: Renk.soluk),
              const SizedBox(width: 4),
              Expanded(
                child: Text([s['adres'], s['tarif']].map(_m).whereType<String>().join(' · '), style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
              ),
            ]),
          ),
        const SizedBox(height: 6),
        for (final k in _l(s['kalemler']))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${k['adet']}× ', style: const TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: '${k['ad'] ?? ''}'),
                  if ((k['secenekler'] as List? ?? const []).isNotEmpty)
                    TextSpan(text: ' · ${(k['secenekler'] as List).join(', ')}', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
                  if (_m(k['not']) != null) TextSpan(text: ' · ${k['not']}', style: TextStyle(fontSize: 12, color: Renk.uyari)),
                ]), style: TextStyle(fontSize: 13.5, color: Renk.yazi)),
              ),
              Text(_kalemFiyat(k), style: TextStyle(fontSize: 13, color: Renk.ikinci)),
            ]),
          ),
        if (_m(s['not']) != null)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text('“${s['not']}”', style: TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic, color: Renk.uyari))),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(para(_sayi(s['toplam_minor'])), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Renk.yazi)),
          _etiket('${s['odeme_ad'] ?? ''}', Renk.ic, Renk.yazi),
          _etiket(kendi ? (kuryeAd != null ? 'Kurye: $kuryeAd' : 'Kendi kuryemiz') : 'Platform kuryesi', Renk.ic, Renk.ikinci),
          if (kalan != null && calisan)
            _etiket(kalan < 0 ? '${-kalan} dk gecikti' : '$kalan dk kaldı', kalan < 0 ? Renk.hataZemin : Renk.basariZemin, kalan < 0 ? Renk.hata : Renk.basari),
        ]),
        if (_m(s['hata']) != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('${s['hata']}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.hata))),
        if (_m(s['red_nedeni']) != null && (durum == 'iptal' || durum == 'red'))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${durum == 'red' ? 'Reddedildi' : 'İptal'}: ${s['red_nedeni']}', style: TextStyle(fontSize: 12.5, color: Renk.hata)),
          ),
        if (m.islem && calisan) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (durum == 'yeni')
              FilledButton(onPressed: () => yeniSiparisPenceresi(context, m, id), child: const Text('Aç · kabul et'))
            else ...[
              if (m.kurye && m.kuryeAtar && kendi && durum != 'yolda' && m.kuryeler.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: mesgul ? null : () => _kuryeSec(s),
                  icon: const Icon(Icons.delivery_dining_outlined, size: 17),
                  label: Text(kuryeAd ?? 'Kurye seç'),
                ),
              if (sonraki != null)
                FilledButton(onPressed: mesgul ? null : () => _ilerlet(s, sonraki.hedef), child: Text(sonraki.ad)),
              if (kendi && (_m(s['lat']) != null || _m(s['adres']) != null))
                OutlinedButton.icon(
                  onPressed: () => launchUrl(
                    _m(s['lat']) != null && _m(s['lng']) != null
                        ? Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${s['lat']},${s['lng']}')
                        : Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('${s['adres']}')}'),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.navigation_outlined, size: 16),
                  label: const Text('Yol tarifi'),
                ),
              TextButton(onPressed: mesgul ? null : () => _iptal(s), child: Text('İptal', style: TextStyle(color: Renk.hata))),
            ],
          ]),
        ],
      ]),
    );
  }
}

Widget _etiket(String metin, Color zemin, Color renk) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(6)),
      child: Text(metin, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: renk)),
    );

/* ═════════════ Yeni sipariş penceresi ═════════════ */

Future<void> yeniSiparisPenceresi(BuildContext context, OnlineMerkezi m, int id) => pencereAc<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _YeniSiparis(merkez: m, id: id),
    );

class _YeniSiparis extends StatefulWidget {
  const _YeniSiparis({required this.merkez, required this.id});
  final OnlineMerkezi merkez;
  final int id;

  @override
  State<_YeniSiparis> createState() => _YeniSiparisState();
}

class _YeniSiparisState extends State<_YeniSiparis> {
  int _dk = 20;
  bool _red = false;
  String _neden = '';
  bool _is = false;
  String? _hata;
  final Map<int, String> _esle = {};
  List<({String v, String ad})> _urunler = const [];

  OnlineMerkezi get m => widget.merkez;
  Map<String, dynamic>? get _s => m.siparisler.where((x) => _id(x) == widget.id).firstOrNull;

  @override
  void initState() {
    super.initState();
    final s = _s;
    if (s != null) {
      _dk = _sayi(s['hazirlik_dk'], 20);
      final es = _l(s['eslesmeler']);
      for (var i = 0; i < es.length; i++) {
        _esle[i] = es[i]['product_id'] != null ? '${es[i]['product_id']}:${es[i]['variant_id'] ?? ''}' : '';
      }
    }
    m.addListener(_degisti);
    _urunYukle();
  }

  @override
  void dispose() {
    m.removeListener(_degisti);
    super.dispose();
  }

  /// Sipariş başka cihazdan kabul/red edildiyse pencere kapanır.
  void _degisti() {
    if (!mounted) return;
    final s = _s;
    if (s == null || s['durum'] != 'yeni') {
      Navigator.of(context).maybePop();
    } else {
      setState(() {});
    }
  }

  Future<void> _urunYukle() async {
    try {
      final l = await m.urunler();
      if (!mounted) return;
      setState(() => _urunler = [
            for (final u in l)
              if (_l(u['varyantlar']).isEmpty)
                (v: '${u['id']}:', ad: '${u['ad'] ?? ''}')
              else
                for (final v in _l(u['varyantlar'])) (v: '${u['id']}:${v['id']}', ad: '${u['ad'] ?? ''} · ${v['ad'] ?? ''}'),
          ]);
    } catch (_) {}
  }

  Future<void> _kabul() async {
    final s = _s;
    if (s == null || _is) return;
    if (_esle.values.any((v) => v.isEmpty)) {
      setState(() => _hata = 'Eşleşmeyen ürünleri menünüzden seçin.');
      return;
    }
    final es = _l(s['eslesmeler']);
    final eslesme = <Map<String, dynamic>>[];
    _esle.forEach((i, v) {
      final eski = i < es.length ? '${es[i]['product_id']}:${es[i]['variant_id'] ?? ''}' : '';
      if (v.isEmpty || v == eski) return;
      final p = v.split(':');
      eslesme.add({'i': i, 'product_id': int.parse(p[0]), 'variant_id': p.length > 1 && p[1].isNotEmpty ? int.parse(p[1]) : null});
    });
    setState(() {
      _is = true;
      _hata = null;
    });
    try {
      await m.kabul(widget.id, _dk, eslesme);
      if (mounted) {
        context.bildir2('${s['platform_ad']} #${s['kod']} kabul edildi', '$_dk dk hazırlık');
        Navigator.of(context).pop();
      }
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    } finally {
      if (mounted) setState(() => _is = false);
    }
  }

  Future<void> _reddet() async {
    if (_is) return;
    if (_neden.isEmpty) {
      setState(() => _hata = 'Ret nedenini seçin.');
      return;
    }
    setState(() {
      _is = true;
      _hata = null;
    });
    try {
      await m.reddet(widget.id, _neden);
      if (mounted) Navigator.of(context).pop();
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    } finally {
      if (mounted) setState(() => _is = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const SizedBox.shrink();
    final renk = _renk(s['renk'], Renk.marka);
    final kalemler = _l(s['kalemler']);
    final es = _l(s['eslesmeler']);
    Widget cip(String ad, bool secili, VoidCallback bas, {bool kirmizi = false}) =>
        SecimHapi(etiket: ad, secili: secili, bas: bas, vurgu: kirmizi ? Renk.hata : null);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 760),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: renk,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Yeni sipariş', style: TextStyle(fontSize: 12, color: Colors.white70)),
                  Text('${s['platform_ad'] ?? ''} · #${s['kod'] ?? ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(para(_sayi(s['toplam_minor'])), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
                Text('${s['odeme_ad'] ?? ''}${s['test'] == true ? ' · TEST' : ''}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ]),
            ]),
          ),
          Flexible(
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(18, 14, 18, 8), children: [
              Text([_m(s['musteri']) ?? 'Müşteri', _m(s['tel'])].whereType<String>().join(' · '),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi)),
              if (_m(s['adres']) != null)
                Text([s['adres'], s['tarif']].map(_m).whereType<String>().join(' · '), style: TextStyle(fontSize: 13, color: Renk.ikinci)),
              Text(s['kurye_tipi'] == 'restoran' ? 'Teslimat: kendi kuryemiz' : 'Teslimat: platform kuryesi',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.soluk)),
              const SizedBox(height: 10),
              for (var i = 0; i < kalemler.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Renk.zemin,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: (_esle[i] ?? '').isEmpty && es.isNotEmpty ? Renk.hata : Renk.cizgi),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: '${kalemler[i]['adet']}× ', style: const TextStyle(fontWeight: FontWeight.w800)),
                          TextSpan(text: '${kalemler[i]['ad'] ?? ''}'),
                        ]), style: TextStyle(fontSize: 14.5, color: Renk.yazi)),
                      ),
                      Text(_kalemFiyat(kalemler[i]), style: TextStyle(fontSize: 13, color: Renk.ikinci)),
                    ]),
                    if ((kalemler[i]['secenekler'] as List? ?? const []).isNotEmpty || _m(kalemler[i]['not']) != null)
                      Text(
                        [(kalemler[i]['secenekler'] as List? ?? const []).join(', '), _m(kalemler[i]['not'])].whereType<String>().where((x) => x.isNotEmpty).join(' · '),
                        style: TextStyle(fontSize: 12.5, color: Renk.ikinci),
                      ),
                    if (i < es.length) ...[
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        initialValue: (_esle[i] ?? '').isEmpty ? null : _esle[i],
                        isExpanded: true,
                        isDense: true,
                        decoration: InputDecoration(
                          labelText: (_esle[i] ?? '').isEmpty ? 'Menünüzde karşılığını seçin' : 'Menüde',
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          for (final u in _urunler) DropdownMenuItem(value: u.v, child: Text(u.ad, overflow: TextOverflow.ellipsis)),
                          if ((_esle[i] ?? '').isNotEmpty && !_urunler.any((u) => u.v == _esle[i]))
                            DropdownMenuItem(value: _esle[i], child: Text('${es[i]['ad'] ?? ''}', overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (v) => setState(() => _esle[i] = v ?? ''),
                      ),
                    ],
                  ]),
                ),
              if (_m(s['not']) != null) Text('“${s['not']}”', style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: Renk.uyari)),
              const SizedBox(height: 10),
              Text(_red ? 'Ret nedeni' : 'Hazırlık süresi', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.soluk)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (_red)
                  for (final n in _retNedenleri) cip(n, _neden == n, () => setState(() => _neden = n), kirmizi: true)
                else
                  for (final d in const [10, 15, 20, 25, 30, 45, 60]) cip('$d dk', _dk == d, () => setState(() => _dk = d)),
              ]),
              if (_hata != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_hata!, style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600))),
            ]),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
            child: Row(children: [
              TextButton(
                onPressed: () {
                  m.sonra(widget.id);
                  Navigator.of(context).pop();
                },
                child: const Text('Sonra'),
              ),
              const Spacer(),
              if (!_red) ...[
                TextButton(onPressed: () => setState(() => _red = true), child: Text('Reddet', style: TextStyle(color: Renk.hata))),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                  onPressed: _is ? null : _kabul,
                  child: Text('Kabul et · $_dk dk', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                ),
              ] else ...[
                TextButton(onPressed: () => setState(() => _red = false), child: const Text('Geri')),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46), backgroundColor: Renk.hata),
                  onPressed: _is ? null : _reddet,
                  child: const Text('Siparişi reddet', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

/* ═════════════ Küçük pencereler ═════════════ */

Future<String?> _tahsilSor(BuildContext context, Map<String, dynamic> s) => pencereAc<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('#${s['kod']} teslim edildi'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Müşteri nasıl ödedi? Tahsilat kasaya işlenir.'),
          const SizedBox(height: 12),
          Text(para(_sayi(s['toplam_minor'])), textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Row(children: [
            for (final (k, ad, odeme) in [('nakit', 'Nakit', 'kapida_nakit'), ('kart', 'Kart', 'kapida_kart')]) ...[
              if (k == 'kart') const SizedBox(width: 10),
              Expanded(
                child: s['odeme'] == odeme
                    ? FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 52)), onPressed: () => Navigator.pop(ctx, k), child: Text(ad))
                    : OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)), onPressed: () => Navigator.pop(ctx, k), child: Text(ad)),
              ),
            ],
          ]),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç'))],
      ),
    );

Future<String?> _nedenSor(BuildContext context, String baslik, String aciklama, List<String> nedenler, String onay) {
  var secili = '';
  return pencereAc<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, yenile) => AlertDialog(
        title: Text(baslik),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(aciklama),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final n in nedenler) SecimHapi(etiket: n, secili: secili == n, vurgu: Renk.hata, bas: () => yenile(() => secili = n)),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Renk.hata),
            onPressed: secili.isEmpty ? null : () => Navigator.pop(ctx, secili),
            child: Text(onay),
          ),
        ],
      ),
    ),
  );
}

Future<void> _kuryeKasalari(BuildContext context, OnlineMerkezi m) => pencereAc<void>(
      context: context,
      builder: (_) => _KuryeKasalari(merkez: m),
    );

class _KuryeKasalari extends StatefulWidget {
  const _KuryeKasalari({required this.merkez});
  final OnlineMerkezi merkez;

  @override
  State<_KuryeKasalari> createState() => _KuryeKasalariState();
}

class _KuryeKasalariState extends State<_KuryeKasalari> {
  List<Map<String, dynamic>>? _liste;
  bool _alabilir = false;
  int? _is;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = await widget.merkez.kuryeKasasi();
      if (mounted) {
        setState(() {
          _liste = _l(r['kuryeler']);
          _alabilir = r['teslim_alabilir'] == true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _liste = const []);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Kurye kasaları'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Kuryelerin kapıda aldığı ve henüz kasaya teslim etmediği nakit.', style: TextStyle(color: Renk.ikinci)),
            const SizedBox(height: 10),
            if (_liste == null)
              const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
            else if (_liste!.isEmpty)
              Padding(padding: const EdgeInsets.all(12), child: Text('Kuryelerde bekleyen nakit yok.', style: TextStyle(color: Renk.ikinci)))
            else
              for (final k in _liste!)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${k['ad'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('${k['adet'] ?? 0} teslimat', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
                      ]),
                    ),
                    Text(para(_sayi(k['toplam_minor'])), style: const TextStyle(fontWeight: FontWeight.w800)),
                    if (_alabilir) ...[
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: _is == _sayi(k['kurye_id'])
                            ? null
                            : () async {
                                setState(() => _is = _sayi(k['kurye_id']));
                                try {
                                  await widget.merkez.kuryeKasasiTeslimAl(_sayi(k['kurye_id']));
                                  if (context.mounted) context.bildir2('${k['ad']}: ${para(_sayi(k['toplam_minor']))} nakit teslim alındı', '');
                                  await _yukle();
                                } on ApiHata catch (e) {
                                  if (context.mounted) context.bildir2('Teslim alınamadı', e.mesaj, hata: true);
                                } finally {
                                  if (mounted) setState(() => _is = null);
                                }
                              },
                        child: const Text('Teslim al'),
                      ),
                    ],
                  ]),
                ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat'))],
      );
}
