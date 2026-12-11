import 'package:flutter/material.dart';

import '../app/tema.dart';
import '../core/api.dart';
import 'cerceve.dart';
import 'kasa_kapanisi.dart' show syDugme;
import 'ortak.dart';

/// FİRE / ZAYİ (2026-12-11) — web Panel/Inventory/Fire.vue ve işletme yönetimi ile aynı uçlar.
///   GET  /api/v1/fire?range=today|yesterday|week|month|30d  (from/to)
///   GET  /api/v1/fire/secenekler · POST /api/v1/fire · POST /api/v1/fire/{id}/iptal
/// Ürün firesi: hatalı yapılan ürün → reçete + seçilen ambalaj (karton bardak, kapak,
/// tutamaç, pipet) stoktan düşer, satış oluşmaz. Malzeme firesi: düşen karton bardak.
/// Barista/kasiyer (stock.waste) girer; iptal yalnız stock.adjust.
class FireEkrani extends StatefulWidget {
  const FireEkrani({super.key});

  @override
  State<FireEkrani> createState() => _FireEkraniState();
}

String _tl(num m) {
  final s = (m / 100).toStringAsFixed(2).split('.');
  return '₺${s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')},${s[1]}';
}

String _miktar(num milli, String? birim) {
  final v = milli / 1000;
  final y = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
  return '${y.replaceAll('.', ',')} ${birim == null || birim.isEmpty ? 'adet' : birim}';
}

String _zaman(String? s) {
  final d = DateTime.tryParse(s ?? '')?.toLocal();
  if (d == null) return '—';
  String iki(int v) => v.toString().padLeft(2, '0');
  return '${iki(d.day)}.${iki(d.month)} ${iki(d.hour)}:${iki(d.minute)}';
}

const _donemler = [('today', 'Bugün'), ('yesterday', 'Dün'), ('week', 'Bu hafta'), ('month', 'Bu ay'), ('30d', 'Son 30 gün'), ('ozel', 'Tarih seç')];

class _FireEkraniState extends State<FireEkrani> {
  Map<String, dynamic>? _veri;
  String? _hata;
  bool _yukleniyor = false;
  String _donem = 'today';
  DateTimeRange? _aralik;
  Map<String, dynamic>? _giris;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  List<Map<String, dynamic>> _liste(Object? x) => [for (final e in (x is List ? x : const [])) if (e is Map) e.cast<String, dynamic>()];
  Map<String, dynamic> get _ozet => (_veri?['ozet'] is Map) ? (_veri!['ozet'] as Map).cast<String, dynamic>() : const {};
  int _sayi(Object? v) => (v as num?)?.toInt() ?? 0;
  bool get _maliyet => _veri?['maliyet_gorur'] != false;
  String _gun(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  Future<void> _yukle({bool sessiz = false}) async {
    if (!sessiz) setState(() => _yukleniyor = true);
    try {
      final sorgu = _donem == 'ozel' && _aralik != null
          ? {'from': _gun(_aralik!.start), 'to': _gun(_aralik!.end)}
          : {'range': _donem == 'ozel' ? 'today' : _donem};
      final r = await context.api.get('/api/v1/fire', sorgu: sorgu);
      if (mounted && r is Map) setState(() => (_veri = r.cast<String, dynamic>(), _hata = null));
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    } catch (_) {
      if (mounted) setState(() => _hata = 'Fire raporu yüklenemedi');
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  Future<void> _donemSec(String d) async {
    if (d == 'ozel') {
      final simdi = DateTime.now();
      final a = await showDateRangePicker(
        context: context,
        firstDate: DateTime(simdi.year - 2),
        lastDate: simdi,
        initialDateRange: _aralik ?? DateTimeRange(start: simdi.subtract(const Duration(days: 6)), end: simdi),
        locale: const Locale('tr'),
      );
      if (a == null) return;
      _aralik = a;
    }
    setState(() => _donem = d);
    await _yukle();
  }

  Future<void> _iptal(Map<String, dynamic> k) async {
    final ok = await onayla(context, 'Fire kaydı iptal edilsin mi?', '${k['ad']} — düşülen malzemeler stoğa geri eklenir.', onay: 'İptal et', tehlikeli: true);
    if (!ok || !mounted) return;
    try {
      await context.api.post('/api/v1/fire/${k['id']}/iptal', const {});
      if (mounted) context.bildir2('Fire iptal edildi', '${k['ad']}');
      await _yukle(sessiz: true);
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('İptal edilemedi', e.mesaj, hata: true);
    }
  }

  /* ───────── fire girişi ───────── */

  Future<void> _girisAc(String ilkTur) async {
    if (_giris == null) {
      try {
        final r = await context.api.get('/api/v1/fire/secenekler');
        if (r is Map) _giris = r.cast<String, dynamic>();
      } on ApiHata catch (e) {
        if (mounted) context.bildir2('Liste yüklenemedi', e.mesaj, hata: true);
        return;
      }
    }
    if (!mounted) return;
    final kaydedildi = await cekmeceAc<bool>(context,
        baslik: 'Fire gir', genislik: 560, icerik: (ctx) => _FireGiris(veri: _giris!, ilkTur: ilkTur, sebepler: _liste(_veri?['sebep_secenekleri'])));
    if (kaydedildi == true) await _yukle(sessiz: true);
  }

  /* ───────── parçalar ───────── */

  BoxDecoration get _kartSus => BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(14), border: Border.all(color: Kabuk.line));

  Widget _ust(bool dar) {
    final yazabilir = _veri?['yazabilir'] == true;
    final kimlik = Row(children: [
      Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: BorderRadius.circular(12)),
        child: Icon(Icons.delete_sweep_outlined, size: 24, color: Renk.uyari),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Fire / zayi', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -.3)),
          const SizedBox(height: 3),
          Text('Hatalı yapılan ürün, düşen bardak, bozulan süt — stoktan düşer, satış oluşmaz',
              style: TextStyle(fontSize: 12.5, color: Kabuk.soft, height: 1.4)),
        ]),
      ),
    ]);
    final malzeme = syDugme('Malzeme firesi', yazabilir ? () => _girisAc('malzeme') : null, ikon: dar ? null : Icons.inventory_2_outlined, yukseklik: 38);
    final urun = syDugme('Ürün firesi', yazabilir ? () => _girisAc('urun') : null, birincil: true, ikon: Icons.add_rounded, yukseklik: 38);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: _kartSus,
      child: dar
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              kimlik,
              if (yazabilir) ...[const SizedBox(height: 12), Row(children: [Expanded(child: malzeme), const SizedBox(width: 8), Expanded(child: urun)])],
            ])
          : Row(children: [Expanded(child: kimlik), if (yazabilir) ...[malzeme, const SizedBox(width: 8), urun]]),
    );
  }

  Widget _donemSerit() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (k, ad) in _donemler) ...[
            SecimHapi(
              etiket: k == 'ozel' && _donem == 'ozel' && _aralik != null ? '${_gun(_aralik!.start).substring(5)} → ${_gun(_aralik!.end).substring(5)}' : ad,
              secili: _donem == k,
              ikon: k == 'ozel' ? Icons.calendar_month_outlined : null,
              bas: () => _donemSec(k),
            ),
            const SizedBox(width: 6),
          ],
        ]),
      );

  Widget _kpi(double g, bool dar) {
    final sebep = _liste(_veri?['sebepler']).firstOrNull;
    final ogeler = <(IconData, String, String, String, Color, Color)>[
      (Icons.delete_outline_rounded, 'Fire maliyeti', _maliyet ? _tl(_sayi(_ozet['maliyet_minor'])) : '—', '${_sayi(_ozet['kayit'])} kayıt · alış maliyetiyle', Renk.uyari, Renk.uyariZemin),
      (Icons.local_cafe_outlined, 'Ürün firesi', '${_sayi(_ozet['urun_adet'])} adet', _maliyet ? '${_tl(_sayi(_ozet['urun_maliyet_minor']))} · reçete + ambalaj' : 'reçete + ambalaj', Renk.marka, Renk.markaAcik),
      (Icons.inventory_2_outlined, 'Malzeme firesi', _maliyet ? _tl(_sayi(_ozet['malzeme_maliyet_minor'])) : '—', 'bardak, süt, ambalaj…', Renk.marka, Renk.markaAcik),
      (Icons.report_gmailerrorred_outlined, 'En çok sebep', '${sebep?['ad'] ?? '—'}', sebep == null ? 'bu dönemde fire yok' : '${_sayi(sebep['adet'])} kayıt', Kabuk.soft, Renk.ic),
    ];
    Widget kutu((IconData, String, String, String, Color, Color) o) => Container(
          padding: EdgeInsets.all(dar ? 12 : 14),
          decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(14), border: Border.all(color: Kabuk.line)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!dar) ...[
              Container(width: 40, height: 40, decoration: BoxDecoration(color: o.$6, borderRadius: BorderRadius.circular(11)), child: Icon(o.$1, size: 20, color: o.$5)),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Kabuk.soft)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(o.$3, style: TextStyle(fontSize: dar ? 19 : 22, fontWeight: FontWeight.w800, color: Renk.yazi, letterSpacing: -.3)),
                ),
                Text(o.$4, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Kabuk.soft)),
              ]),
            ),
          ]),
        );
    final sutun = g >= 1000 ? 4 : 2;
    final satirlar = <Widget>[];
    for (var i = 0; i < ogeler.length; i += sutun) {
      if (i > 0) satirlar.add(const SizedBox(height: 10));
      satirlar.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var j = i; j < i + sutun && j < ogeler.length; j++) ...[if (j > i) const SizedBox(width: 10), Expanded(child: kutu(ogeler[j]))],
        ]),
      ));
    }
    return Column(children: satirlar);
  }

  Widget _kart(String baslik, String rakam, Widget govde) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: _kartSus,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Kabuk.line))),
            child: Row(children: [
              Expanded(child: Text(baslik, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800))),
              if (rakam.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(99)),
                  child: Text(rakam, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Kabuk.soft)),
                ),
            ]),
          ),
          govde,
        ]),
      );

  Widget _bos(String metin) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: Column(children: [
          Container(width: 58, height: 58, decoration: BoxDecoration(color: Renk.basariZemin, shape: BoxShape.circle), child: Icon(Icons.check_rounded, size: 30, color: Renk.basari)),
          const SizedBox(height: 10),
          Text(metin, textAlign: TextAlign.center, style: TextStyle(color: Kabuk.soft)),
        ]),
      );

  Widget _sebepler() {
    final l = _liste(_veri?['sebepler']);
    final tepe = l.fold<int>(1, (a, s) => _sayi(s['maliyet_minor']) > a ? _sayi(s['maliyet_minor']) : a);
    return _kart('Sebeplere göre', '${l.length}', l.isEmpty
        ? _bos('Bu dönemde fire yok.')
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Column(children: [
              for (final s in l)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('${s['ad']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                      Text(_maliyet ? _tl(_sayi(s['maliyet_minor'])) : '${_sayi(s['adet'])} kayıt', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: (_sayi(s['maliyet_minor']) / tepe).clamp(.03, 1).toDouble(),
                        minHeight: 7,
                        backgroundColor: Renk.ic,
                        valueColor: AlwaysStoppedAnimation(Renk.uyari),
                      ),
                    ),
                  ]),
                ),
            ]),
          ));
  }

  Widget _kalemler() {
    final l = _liste(_veri?['kalemler']).take(10).toList();
    final p = _liste(_veri?['personel']);
    return _kart('En çok fire verilen', '', l.isEmpty
        ? _bos('Bu dönemde fire yok.')
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final k in l)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Kabuk.line))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${k['ad']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${k['tur'] == 'urun' ? 'Ürün' : 'Malzeme'} · ${_sayi(k['kayit'])} kayıt', style: TextStyle(fontSize: 12, color: Kabuk.soft)),
                    ]),
                  ),
                  Text(_miktar(_sayi(k['miktar_milli']), k['birim']?.toString()), style: TextStyle(color: Kabuk.soft)),
                  if (_maliyet) ...[const SizedBox(width: 12), Text(_tl(_sayi(k['maliyet_minor'])), style: const TextStyle(fontWeight: FontWeight.w800))],
                ]),
              ),
            if (p.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final x in p)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(border: Border.all(color: Kabuk.line), borderRadius: BorderRadius.circular(99)),
                      child: Text('${x['ad']} · ${_sayi(x['adet'])} kayıt${_maliyet ? ' · ${_tl(_sayi(x['maliyet_minor']))}' : ''}', style: const TextStyle(fontSize: 12)),
                    ),
                ]),
              ),
          ]));
  }

  Widget _kayitlar(bool dar) {
    final l = _liste(_veri?['kayitlar']);
    final iptalEder = _veri?['iptal_edebilir'] == true;
    return _kart('Fire kayıtları', '${l.length}', l.isEmpty
        ? _bos('Bu dönemde fire kaydı yok.')
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final k in l)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Kabuk.line))),
                child: Row(children: [
                  if (!dar) SizedBox(width: 86, child: Text(_zaman(k['zaman']?.toString()), style: TextStyle(color: Kabuk.soft, fontSize: 12.5))),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${k['ad']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        [if (dar) _zaman(k['zaman']?.toString()), '${k['sebep_ad']}', _miktar(_sayi(k['miktar_milli']), k['birim']?.toString()), if (k['kim'] != null) '${k['kim']}', if ((k['not'] ?? '').toString().isNotEmpty) '${k['not']}']
                            .join(' · '),
                        style: TextStyle(fontSize: 12, color: Kabuk.soft),
                      ),
                    ]),
                  ),
                  if (_maliyet) Text(_tl(_sayi(k['maliyet_minor'])), style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (iptalEder) IconButton(tooltip: 'İptal et', onPressed: () => _iptal(k), icon: Icon(Icons.undo_rounded, color: Kabuk.soft, size: 20)),
                ]),
              ),
          ]));
  }

  @override
  Widget build(BuildContext context) {
    final g = MediaQuery.sizeOf(context).width;
    final dar = g < 640;
    return ColoredBox(
      color: Kabuk.sunken,
      child: RefreshIndicator(
        onRefresh: () => _yukle(sessiz: true),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: g >= 1024 ? const EdgeInsets.fromLTRB(22, 18, 22, 28) : const EdgeInsets.fromLTRB(14, 12, 14, 22),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 13.5, color: Kabuk.ink),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _ust(dar),
              const SizedBox(height: 12),
              _donemSerit(),
              const SizedBox(height: 12),
              if (_veri == null && _yukleniyor)
                const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
              else ...[
                _kpi(g, dar),
                if (_hata != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Renk.hataZemin, borderRadius: BorderRadius.circular(10)),
                    child: Text(_hata!, style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600)),
                  ),
                ],
                const SizedBox(height: 14),
                if (g >= 1100)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 2, child: _sebepler()),
                    const SizedBox(width: 14),
                    Expanded(flex: 3, child: _kalemler()),
                  ])
                else ...[_sebepler(), const SizedBox(height: 14), _kalemler()],
                const SizedBox(height: 14),
                _kayitlar(dar),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Fire giriş çekmecesi: Ürün (boy + stoklu seçenekler + adet) ya da Malzeme (miktar + birim) + sebep + not.
/// Fire girişi — tezgâhtan da açılır (2026-12-11, web Tezgah › "Fire" düğmesi).
/// Kaydedilirse true döner.
Future<bool> fireGirisiAc(BuildContext context, {String ilkTur = 'urun'}) async {
  Map<String, dynamic> veri;
  try {
    final r = await context.api.get('/api/v1/fire/secenekler');
    if (r is! Map) return false;
    veri = r.cast<String, dynamic>();
  } on ApiHata catch (e) {
    if (context.mounted) context.bildir2('Liste yüklenemedi', e.mesaj, hata: true);
    return false;
  }
  if (!context.mounted) return false;
  final sebepler = (veri['sebepler'] is List ? veri['sebepler'] as List : const [])
      .whereType<Map>()
      .map((m) => m.cast<String, dynamic>())
      .toList();
  final k = await cekmeceAc<bool>(context,
      baslik: 'Fire gir', genislik: 560, icerik: (ctx) => _FireGiris(veri: veri, ilkTur: ilkTur, sebepler: sebepler));
  return k == true;
}

class _FireGiris extends StatefulWidget {
  const _FireGiris({required this.veri, required this.ilkTur, required this.sebepler});
  final Map<String, dynamic> veri;
  final String ilkTur;
  final List<Map<String, dynamic>> sebepler;

  @override
  State<_FireGiris> createState() => _FireGirisState();
}

class _FireGirisState extends State<_FireGiris> {
  late String _tur = widget.ilkTur;
  final _ara = TextEditingController();
  final _adet = TextEditingController(text: '1');
  final _miktar = TextEditingController(text: '1');
  final _not = TextEditingController();
  Map<String, dynamic>? _urun;
  int? _boy;
  final Map<int, Set<int>> _secim = {};
  Map<String, dynamic>? _malzeme;
  bool _alt = false;
  String _sebep = 'hatali_uretim';
  bool _kaydediliyor = false;
  String? _hata;

  List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x is List ? x : const [])) if (e is Map) e.cast<String, dynamic>()];

  @override
  void dispose() {
    _ara.dispose();
    _adet.dispose();
    _miktar.dispose();
    _not.dispose();
    super.dispose();
  }

  Future<void> _kaydet() async {
    setState(() => _hata = null);
    final govde = <String, dynamic>{'tur': _tur, 'sebep': _sebep, if (_not.text.trim().isNotEmpty) 'not': _not.text.trim()};
    if (_tur == 'urun') {
      if (_urun == null) return setState(() => _hata = 'Ürün seçin.');
      govde['product_id'] = _urun!['id'];
      if (_boy != null) govde['variant_id'] = _boy;
      govde['option_ids'] = [for (final s in _secim.values) ...s];
      if (_urun!['tartili'] == true) {
        govde['miktar'] = _adet.text.trim();
      } else {
        govde['adet'] = int.tryParse(_adet.text.trim()) ?? 1;
      }
    } else {
      if (_malzeme == null) return setState(() => _hata = 'Malzeme seçin.');
      govde['item_id'] = _malzeme!['id'];
      govde['miktar'] = _miktar.text.trim();
      govde['alt_birim'] = _alt;
    }
    setState(() => _kaydediliyor = true);
    try {
      final r = await context.api.post('/api/v1/fire', govde);
      final f = (r is Map && r['fire'] is Map) ? (r['fire'] as Map) : const {};
      if (!mounted) return;
      context.bildir2('Fireye yazıldı', '${f['ad'] ?? ''} · ${f['sebep_ad'] ?? ''}');
      Navigator.pop(context, true);
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    } finally {
      if (mounted) setState(() => _kaydediliyor = false);
    }
  }

  Widget _baslik(String t) => Padding(padding: const EdgeInsets.only(bottom: 6, top: 4), child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Kabuk.soft)));

  Widget _alan(TextEditingController c, String ipucu, {TextInputType? klavye}) => TextField(
        controller: c,
        keyboardType: klavye,
        decoration: InputDecoration(hintText: ipucu, isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
      );

  Widget _urunBolumu() {
    if (_urun == null) {
      final k = _ara.text.trim().toLowerCase();
      final l = _l(widget.veri['urunler']).where((u) => k.isEmpty || '${u['ad']}'.toLowerCase().contains(k) || '${u['barkod'] ?? ''}' == k).take(40).toList();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _ara,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: 'Ürün adı ya da barkod', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        const SizedBox(height: 8),
        if (l.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('Reçetesi ya da stok takibi olan ürün bulunamadı.', style: TextStyle(color: Kabuk.soft))),
        for (final u in l)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            title: Text('${u['ad']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(u['receteli'] == true ? 'reçeteli' : 'yalnız ambalaj'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => setState(() {
              _urun = u;
              final b = _l(u['boylar']);
              _boy = b.isEmpty ? null : (b.first['id'] as num).toInt();
              _secim.clear();
              _adet.text = '1';
            }),
          ),
      ]);
    }
    final u = _urun!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(border: Border.all(color: Kabuk.line), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(child: Text('${u['ad']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          TextButton(onPressed: () => setState(() => _urun = null), child: const Text('Değiştir')),
        ]),
      ),
      if (_l(u['boylar']).isNotEmpty) ...[
        const SizedBox(height: 10),
        _baslik('Boy'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final b in _l(u['boylar'])) SecimHapi(etiket: '${b['ad']}', secili: _boy == (b['id'] as num).toInt(), bas: () => setState(() => _boy = (b['id'] as num).toInt())),
        ]),
      ],
      for (final gr in _l(u['gruplar'])) ...[
        const SizedBox(height: 10),
        _baslik('${gr['ad']}'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final o in _l(gr['secenekler']))
            SecimHapi(
              etiket: '${o['ad']}${o['stoklu'] == true ? ' · stoktan düşer' : ''}',
              secili: _secim[(gr['id'] as num).toInt()]?.contains((o['id'] as num).toInt()) ?? false,
              bas: () => setState(() {
                final gid = (gr['id'] as num).toInt();
                final oid = (o['id'] as num).toInt();
                final s = _secim.putIfAbsent(gid, () => <int>{});
                if (s.contains(oid)) {
                  s.remove(oid);
                } else {
                  if (gr['coklu'] != true) s.clear();
                  s.add(oid);
                }
              }),
            ),
        ]),
      ],
      const SizedBox(height: 10),
      _baslik(u['tartili'] == true ? 'Miktar (kg)' : 'Adet'),
      _alan(_adet, '1', klavye: const TextInputType.numberWithOptions(decimal: true)),
    ]);
  }

  Widget _malzemeBolumu() {
    final l = _l(widget.veri['malzemeler']);
    final m = _malzeme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<int>(
        initialValue: m == null ? null : (m['id'] as num).toInt(),
        isExpanded: true,
        decoration: InputDecoration(hintText: 'Malzeme seçin (ör. Karton bardak orta)', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        items: [for (final x in l) DropdownMenuItem(value: (x['id'] as num).toInt(), child: Text('${x['ad']}', overflow: TextOverflow.ellipsis))],
        onChanged: (v) => setState(() {
          _malzeme = l.where((x) => (x['id'] as num).toInt() == v).firstOrNull;
          _alt = false;
        }),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _alan(_miktar, '1', klavye: const TextInputType.numberWithOptions(decimal: true))),
        if (m != null) ...[
          const SizedBox(width: 8),
          SecimHapi(etiket: '${m['birim']}', secili: !_alt, bas: () => setState(() => _alt = false)),
          if (m['alt_birim'] != null) ...[const SizedBox(width: 6), SecimHapi(etiket: '${m['alt_birim']}', secili: _alt, bas: () => setState(() => _alt = true))],
        ],
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Expanded(child: SecimHapi(etiket: 'Ürün firesi', ikon: Icons.local_cafe_outlined, secili: _tur == 'urun', bas: () => setState(() => _tur = 'urun'))),
            const SizedBox(width: 8),
            Expanded(child: SecimHapi(etiket: 'Malzeme firesi', ikon: Icons.inventory_2_outlined, secili: _tur == 'malzeme', bas: () => setState(() => _tur = 'malzeme'))),
          ]),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(10)),
            child: Text(
              _tur == 'urun'
                  ? 'Hatalı yapılan ya da müşterinin almadığı ürün: reçetesi ve seçtiğiniz ambalaj (karton bardak, kapak, tutamaç, pipet) stoktan düşer. Satış oluşmaz.'
                  : 'Tek bir stok kalemi: yere düşen karton bardak, kesilen süt. Yalnız o kalem stoktan düşer.',
              style: TextStyle(fontSize: 12.5, color: Kabuk.soft, height: 1.45),
            ),
          ),
          const SizedBox(height: 12),
          if (_tur == 'urun') _urunBolumu() else _malzemeBolumu(),
          const SizedBox(height: 14),
          _baslik('Sebep'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final s in widget.sebepler) SecimHapi(etiket: '${s['label']}', secili: _sebep == s['value'], bas: () => setState(() => _sebep = '${s['value']}')),
          ]),
          const SizedBox(height: 12),
          _alan(_not, 'Not (isteğe bağlı) — ör. süt kesildi'),
          if (_hata != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Renk.hataZemin, borderRadius: BorderRadius.circular(10)),
              child: Text(_hata!, style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600)),
            ),
          ],
        ]),
      ),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Kabuk.line))),
        child: SizedBox(
          height: 48,
          child: syDugme(_kaydediliyor ? 'Kaydediliyor…' : 'Fireyi kaydet', _kaydediliyor ? null : _kaydet, birincil: true, ikon: Icons.check_rounded, yukseklik: 48),
        ),
      ),
    ]);
  }
}
