import 'package:flutter/material.dart';
import '../app/hareket.dart';

import '../app/tema.dart';
import '../core/api.dart';
import 'cerceve.dart';
import 'kasa_kapanisi.dart' show syDugme;
import 'ortak.dart';
import 'urun_gorseli.dart';
import '../app/dokun.dart';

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
      if (a == null || !mounted) return;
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
    if (await fireGirisiAc(context, ilkTur: ilkTur)) await _yukle(sessiz: true);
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

/// FİRE GİRİŞ PENCERESİ v2 (2026-12-11) — web FireGirisModal ile aynı düzen.
/// Geniş ekranda iki bölme (solda görselli ürün / malzeme seçici, sağda boy,
/// servis, adet, sebep, "stoktan düşecek" önizlemesi); dar ekranda tam sayfa,
/// seçim → ayrıntı. Tezgâhtan ve Fire ekranından açılır. Kaydedilirse true döner.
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
  final k = await pencereAc<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      final ekran = MediaQuery.sizeOf(ctx);
      final dar = ekran.width < 900;
      return Dialog(
        insetPadding: dar ? EdgeInsets.zero : const EdgeInsets.all(20),
        backgroundColor: Renk.yuzey,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(dar ? 0 : 18)),
        child: SizedBox(
          width: dar ? ekran.width : (ekran.width - 40).clamp(0, 1180).toDouble(),
          height: dar ? ekran.height : (ekran.height - 40).clamp(0, 860).toDouble(),
          child: _FireGiris(veri: veri, ilkTur: ilkTur, dar: dar),
        ),
      );
    },
  );
  return k == true;
}

class _FireGiris extends StatefulWidget {
  const _FireGiris({required this.veri, required this.ilkTur, required this.dar});
  final Map<String, dynamic> veri;
  final String ilkTur;
  final bool dar;

  @override
  State<_FireGiris> createState() => _FireGirisState();
}

class _FireGirisState extends State<_FireGiris> {
  static const _sebepIkon = <String, IconData>{
    'hatali_uretim': Icons.local_cafe_outlined,
    'dokuldu': Icons.water_drop_outlined,
    'kirildi': Icons.broken_image_outlined,
    'bozuldu': Icons.schedule_rounded,
    'skt': Icons.event_busy_outlined,
    'musteri_iade': Icons.undo_rounded,
    'deneme': Icons.auto_awesome_outlined,
    'personel': Icons.person_outline_rounded,
    'kayip': Icons.visibility_off_outlined,
    'diger': Icons.sticky_note_2_outlined,
  };

  late String _tur = widget.ilkTur;
  final _ara = TextEditingController();
  final _kg = TextEditingController(text: '0,250');
  final _miktar = TextEditingController(text: '1');
  final _not = TextEditingController();
  String _kategori = '';
  Map<String, dynamic>? _urun;
  int? _boy;
  final Map<int, Set<int>> _secim = {};
  int _adet = 1;
  Map<String, dynamic>? _malzeme;
  bool _alt = false;
  bool _paket = false; // 2026-12-31: miktar paket (şişe…) cinsinden
  bool _herMod = false; // adet × miktar: "3 adet, her biri 250 ml"
  final _her = TextEditingController();
  late String _sebep = widget.ilkTur == 'malzeme' ? 'dokuldu' : 'hatali_uretim';
  bool _kaydediliyor = false;
  String? _hata;
  Map<String, dynamic>? _oniz;
  int _onizNo = 0;

  List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x is List ? x : const [])) if (e is Map) e.cast<String, dynamic>()];
  int _i(Object? x) => x is num ? x.toInt() : int.tryParse('$x') ?? 0;
  List<Map<String, dynamic>> get _sebepler => _l(widget.veri['sebepler']);
  bool get _secili => _tur == 'urun' ? _urun != null : _malzeme != null;

  @override
  void dispose() {
    _ara.dispose();
    _kg.dispose();
    _miktar.dispose();
    _her.dispose();
    _not.dispose();
    super.dispose();
  }

  void _turSec(String t) {
    if (t == _tur) return;
    setState(() {
      _tur = t;
      _urun = null;
      _malzeme = null;
      _oniz = null;
      _hata = null;
      _ara.clear();
      _sebep = t == 'malzeme' ? 'dokuldu' : 'hatali_uretim';
    });
  }

  String _sayi(int milli) {
    final v = milli / 1000;
    final s = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
    return s.replaceAll('.', ',');
  }

  String _miktarYaz(int milli, String birim) {
    if (birim == 'kg' && milli < 1000) return '$milli g';
    if (birim == 'lt' && milli < 1000) return '$milli ml';
    return '${_sayi(milli)} $birim';
  }

  double _ondalik(String t) => double.tryParse(t.trim().replaceAll(',', '.')) ?? 0;

  int get _urunMilli {
    final u = _urun;
    if (u == null) return 0;
    if (u['tartili'] == true) return (_ondalik(_kg.text) * 1000).round();
    return _adet * 1000;
  }

  int get _malzemeMilli {
    final m = _malzeme;
    if (m == null) return 0;
    final c = m['alt_carpan'];
    final pm = m['paket_milli'];
    if (_herMod) return (_ondalik(_miktar.text) * _ondalik(_her.text)).round(); // her biri g/ml = milli
    if (_paket && pm is num && pm > 0) return (_ondalik(_miktar.text) * pm).round();
    return (_ondalik(_miktar.text) * 1000 * (_alt && c is num && c > 0 ? 1 / c : 1)).round();
  }

  int? get _tahmin {
    if (_tur == 'urun') {
      final m = _oniz?['maliyet_minor'];
      return m is num ? m.toInt() : null;
    }
    final m = _malzeme?['maliyet_minor'];
    if (m is! num) return null;
    return (_malzemeMilli * m / 1000).round();
  }

  bool get _hazir => _tur == 'urun' ? (_urun != null && _urunMilli > 0 && _oniz?['recetesiz'] != true) : (_malzeme != null && _malzemeMilli > 0);

  void _urunSec(Map<String, dynamic> u) {
    final boylar = _l(u['boylar']);
    setState(() {
      _urun = u;
      _boy = boylar.isEmpty ? null : _i((boylar.where((b) => b['ad'] == 'Orta').firstOrNull ?? boylar.first)['id']);
      _secim.clear();
      for (final g in _l(u['gruplar'])) {
        final v = _l(g['secenekler']).where((o) => o['varsayilan'] == true).map((o) => _i(o['id'])).toList();
        if (v.isNotEmpty) _secim[_i(g['id'])] = g['coklu'] == true ? v.toSet() : {v.first};
      }
      _adet = 1;
      _hata = null;
    });
    _onizle();
  }

  Future<void> _onizle() async {
    final u = _urun;
    if (u == null || _urunMilli <= 0) {
      setState(() => _oniz = null);
      return;
    }
    final no = ++_onizNo;
    try {
      final r = await context.api.post('/api/v1/fire/onizle', {
        'product_id': u['id'],
        'variant_id': _boy,
        'option_ids': [for (final s in _secim.values) ...s],
        'miktar_milli': _urunMilli,
      });
      if (!mounted || no != _onizNo) return;
      setState(() => _oniz = r is Map ? r.cast<String, dynamic>() : null);
    } on ApiHata {
      if (mounted && no == _onizNo) setState(() => _oniz = null);
    }
  }

  Future<void> _kaydet() async {
    if (!_hazir || _kaydediliyor) return;
    setState(() => _hata = null);
    final govde = <String, dynamic>{'tur': _tur, 'sebep': _sebep, if (_not.text.trim().isNotEmpty) 'not': _not.text.trim()};
    if (_tur == 'urun') {
      final u = _urun!;
      govde['product_id'] = u['id'];
      if (_boy != null) govde['variant_id'] = _boy;
      govde['option_ids'] = [for (final s in _secim.values) ...s];
      if (u['tartili'] == true) {
        govde['miktar'] = _kg.text.trim();
      } else {
        govde['adet'] = _adet;
      }
    } else {
      govde['item_id'] = _malzeme!['id'];
      govde['miktar'] = _miktar.text.trim();
      govde['alt_birim'] = _alt && !_paket && !_herMod;
      if (_paket && !_herMod) govde['paket'] = true;
      if (_herMod) {
        govde['her_biri'] = _her.text.trim();
        govde['her_birim'] = 'alt';
      }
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

  /* ───────── parçalar ───────── */

  BoxDecoration _kutu({bool secili = false, Color? renk, Color? zemin}) => BoxDecoration(
        color: secili ? (zemin ?? Renk.markaAcik) : Renk.yuzey,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: secili ? (renk ?? Renk.marka) : Renk.cizgi, width: 1.5),
      );

  Widget _etiket(String t, {String? ek}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: t.toUpperCase(), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: .4, color: Renk.soluk)),
          if (ek != null) TextSpan(text: '  $ek', style: TextStyle(fontSize: 12, color: Renk.soluk)),
        ])),
      );

  Widget _dugme(String yazi, bool secili, VoidCallback bas, {String? alt, IconData? ikon, Color? renk, Color? zemin, double minW = 76}) => Material(
        color: Colors.transparent,
        child: Dokun(
          borderRadius: BorderRadius.circular(12),
          onTap: bas,
          child: Container(
            constraints: BoxConstraints(minWidth: minW, minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: _kutu(secili: secili, renk: renk, zemin: zemin),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (ikon != null) ...[Icon(ikon, size: 19, color: secili ? (renk ?? Renk.marka) : Renk.soluk), const SizedBox(width: 8)],
              Flexible(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: ikon != null ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
                  Text(yazi,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: secili && renk == null ? Renk.marka : Renk.yazi),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  if (alt != null) Text(alt, style: TextStyle(fontSize: 11, color: Renk.soluk)),
                ]),
              ),
            ]),
          ),
        ),
      );

  Widget _ust() {
    final sekme = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: widget.dar ? MainAxisSize.max : MainAxisSize.min, children: [
        for (final (t, ad, ik) in [('urun', 'Ürün firesi', Icons.local_cafe_outlined), ('malzeme', 'Malzeme firesi', Icons.inventory_2_outlined)])
          Expanded(
            flex: widget.dar ? 1 : 0,
            child: GestureDetector(
              onTap: () => _turSec(t),
              child: AnimatedContainer(
                duration: Hareket.sure(const Duration(milliseconds: 140)),
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: _tur == t ? Renk.yuzey : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: _tur == t ? [BoxShadow(color: Colors.black.withValues(alpha: .10), blurRadius: 4, offset: const Offset(0, 1))] : null,
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                  Icon(ik, size: 19, color: _tur == t ? Renk.marka : Renk.soluk),
                  const SizedBox(width: 8),
                  Text(ad, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tur == t ? Renk.marka : Renk.soluk)),
                ]),
              ),
            ),
          ),
      ]),
    );
    final baslik = Row(children: [
      Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: BorderRadius.circular(13)),
        child: Icon(Icons.delete_outline_rounded, color: Renk.uyari, size: 24),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Fire / zayi gir', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.yazi)),
          if (!widget.dar) Text('Stoktan düşer, satış oluşmaz. Maliyet kâr-zarara “fire” olarak yansır.', style: TextStyle(fontSize: 13, color: Renk.soluk)),
        ]),
      ),
      if (!widget.dar) ...[sekme, const SizedBox(width: 10)],
      IconButton(onPressed: () => Navigator.pop(context, false), icon: Icon(Icons.close_rounded, color: Renk.soluk, size: 26), tooltip: 'Kapat'),
    ]);
    return Container(
      padding: EdgeInsets.fromLTRB(20, widget.dar ? 12 + MediaQuery.paddingOf(context).top : 16, 12, 14),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Column(children: [baslik, if (widget.dar) ...[const SizedBox(height: 12), sekme]]),
    );
  }

  Widget _sol() {
    final k = _ara.text.trim().toLowerCase();
    final kategoriler = [for (final x in (widget.veri['kategoriler'] is List ? widget.veri['kategoriler'] as List : const [])) '$x'];
    final arama = TextField(
      controller: _ara,
      onChanged: (_) => setState(() {}),
      style: const TextStyle(fontSize: 16),
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search_rounded),
        hintText: _tur == 'urun' ? 'Ürün ara ya da barkod okut' : 'Malzeme ara (bardak, süt, kapak…)',
        filled: true,
        fillColor: Renk.yuzey,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi, width: 1.5)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi, width: 1.5)),
      ),
    );
    Widget liste;
    if (_tur == 'urun') {
      final l = _l(widget.veri['urunler'])
          .where((u) => k.isNotEmpty ? ('${u['ad']}'.toLowerCase().contains(k) || '${u['barkod'] ?? ''}' == k) : (_kategori.isEmpty || u['kategori'] == _kategori))
          .toList();
      liste = l.isEmpty
          ? _bos(Icons.inbox_outlined, 'Reçeteli ürün bulunamadı', 'Ürün firesi için ürünün reçetesi olmalı. Reçetesi olmayan bir şey bozulduysa “Malzeme firesi”ni kullanın.')
          : GridView.builder(
              padding: const EdgeInsets.only(bottom: 16),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 180, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: .82),
              itemCount: l.length,
              itemBuilder: (_, i) => _urunKart(l[i]),
            );
    } else {
      final l = _l(widget.veri['malzemeler']).where((m) => k.isEmpty || '${m['ad']}'.toLowerCase().contains(k)).toList();
      liste = l.isEmpty
          ? _bos(Icons.inbox_outlined, 'Stok kalemi yok', 'Önce Stok kartlarından malzeme ekleyin.')
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: l.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) => _malzemeSatir(l[i]),
            );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        arama,
        if (_tur == 'urun' && kategoriler.length > 1 && k.isEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final c in ['', ...kategoriler])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(c.isEmpty ? 'Tümü' : c),
                    selected: _kategori == c,
                    showCheckmark: false,
                    labelStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: _kategori == c ? Colors.white : Renk.yazi),
                    selectedColor: Renk.marka,
                    backgroundColor: Renk.yuzey,
                    side: BorderSide(color: _kategori == c ? Renk.marka : Renk.cizgi),
                    shape: const StadiumBorder(),
                    onSelected: (_) => setState(() => _kategori = c),
                  ),
                ),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        Expanded(child: liste),
      ]),
    );
  }

  Widget _bos(IconData ik, String b, String a) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(ik, size: 34, color: Renk.soluk),
            const SizedBox(height: 8),
            Text(b, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Renk.yazi)),
            const SizedBox(height: 4),
            Text(a, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: Renk.soluk)),
          ]),
        ),
      );

  Widget _gorsel(Object? url, IconData yedek, {double? boyut}) {
    final y = Container(color: Renk.ic, alignment: Alignment.center, child: Icon(yedek, color: Renk.soluk, size: boyut == null ? 30 : 22));
    return url is String && url.isNotEmpty ? UrunGorseli(url, yedek: y, onbellekGenislik: 360) : y;
  }

  Widget _urunKart(Map<String, dynamic> u) {
    final secili = _urun?['id'] == u['id'];
    final boylar = _l(u['boylar']);
    return Material(
      color: Colors.transparent,
      child: Dokun(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _urunSec(u),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Renk.yuzey,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: secili ? Renk.marka : Renk.cizgi, width: secili ? 2 : 1.5),
            boxShadow: secili ? [BoxShadow(color: Renk.markaAcik, spreadRadius: 3)] : null,
          ),
          child: Stack(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: _gorsel(u['gorsel'], Icons.local_cafe_outlined)),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${u['ad']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Renk.yazi, height: 1.2)),
                  const SizedBox(height: 2),
                  Text(boylar.isNotEmpty ? boylar.map((b) => b['ad']).join(' · ') : '${u['kategori'] ?? 'reçeteli'}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.soluk)),
                ]),
              ),
            ]),
            if (secili)
              Positioned(
                top: 8,
                right: 8,
                child: CircleAvatar(radius: 13, backgroundColor: Renk.marka, child: const Icon(Icons.check_rounded, size: 17, color: Colors.white)),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _malzemeSatir(Map<String, dynamic> m) {
    final secili = _malzeme?['id'] == m['id'];
    final stok = _i(m['stok_milli']);
    final mal = m['maliyet_minor'];
    return Material(
      color: Colors.transparent,
      child: Dokun(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() {
          _malzeme = m;
          _miktar.text = '1';
          _alt = false;
          _paket = false;
          _herMod = false;
          _her.clear();
          _hata = null;
        }),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: _kutu(secili: secili, zemin: Renk.yuzey),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(10)),
              child: Icon(Icons.inventory_2_outlined, color: Renk.soluk, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${m['ad']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.yazi)),
                Text.rich(TextSpan(style: TextStyle(fontSize: 12.5, color: Renk.soluk), children: [
                  const TextSpan(text: 'Stok: '),
                  TextSpan(text: '${_sayi(stok)} ${m['birim']}', style: TextStyle(fontWeight: FontWeight.w800, color: stok <= 0 ? Renk.hata : Renk.ikinci)),
                ])),
              ]),
            ),
            if (mal is num && mal > 0) Text('${_tl(mal)}/${m['birim']}', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
            if (secili) ...[const SizedBox(width: 10), CircleAvatar(radius: 13, backgroundColor: Renk.marka, child: const Icon(Icons.check_rounded, size: 17, color: Colors.white))],
          ]),
        ),
      ),
    );
  }

  Widget _adimci({required String deger, required VoidCallback eksi, required VoidCallback arti, bool eksiPasif = false, Widget? alan}) => Container(
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi, width: 1.5)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 56, height: 56, child: IconButton(onPressed: eksiPasif ? null : eksi, icon: const Icon(Icons.remove_rounded, size: 24))),
          Container(
            width: 76,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border.symmetric(vertical: BorderSide(color: Renk.cizgi))),
            child: alan ?? Text(deger, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.yazi)),
          ),
          SizedBox(width: 56, height: 56, child: IconButton(onPressed: arti, icon: const Icon(Icons.add_rounded, size: 24))),
        ]),
      );

  Widget _sag() {
    if (!_secili) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(20), border: Border.all(color: Renk.cizgi)),
              child: Icon(_tur == 'urun' ? Icons.local_cafe_outlined : Icons.inventory_2_outlined, size: 34, color: Renk.soluk),
            ),
            const SizedBox(height: 12),
            Text(_tur == 'urun' ? 'Fire verilen ürünü seçin' : 'Fire verilen malzemeyi seçin', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.yazi)),
            const SizedBox(height: 6),
            Text(
              _tur == 'urun'
                  ? 'Hatalı yapılan, dökülen ya da müşterinin almadığı ürün: reçetesi ve seçtiğiniz ambalaj stoktan düşer.'
                  : 'Düşen bardak, kesilen süt, bozulan meyve: yalnız o kalem stoktan düşer.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Renk.soluk, height: 1.4),
            ),
          ]),
        ),
      );
    }
    final u = _urun;
    final m = _malzeme;
    final ogeler = <Widget>[
      if (widget.dar)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() {
              _urun = null;
              _malzeme = null;
              _oniz = null;
            }),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: Text('Başka ${_tur == 'urun' ? 'ürün' : 'malzeme'} seç', style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.cizgi)),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(width: 56, height: 56, child: _gorsel(u?['gorsel'], u != null ? Icons.local_cafe_outlined : Icons.inventory_2_outlined, boyut: 22)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${(u ?? m)!['ad']}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Renk.yazi)),
              Text(u != null ? '${u['kategori'] ?? ''}' : 'Stokta ${_sayi(_i(m!['stok_milli']))} ${m['birim']}', style: TextStyle(fontSize: 13, color: Renk.soluk)),
            ]),
          ),
        ]),
      ),
    ];
    if (u != null) {
      final boylar = _l(u['boylar']);
      if (boylar.isNotEmpty) {
        ogeler.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _etiket('Boy'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final b in boylar)
              _dugme('${b['ad']}', _boy == _i(b['id']), () {
                setState(() => _boy = _i(b['id']));
                _onizle();
              }),
          ]),
        ]));
      }
      for (final g in _l(u['gruplar'])) {
        final gid = _i(g['id']);
        ogeler.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _etiket('${g['ad']}'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in _l(g['secenekler']))
              _dugme('${o['ad']}', _secim[gid]?.contains(_i(o['id'])) ?? false, () {
                setState(() {
                  final s = _secim.putIfAbsent(gid, () => <int>{});
                  final oid = _i(o['id']);
                  if (s.contains(oid)) {
                    s.remove(oid);
                  } else {
                    if (g['coklu'] != true) s.clear();
                    s.add(oid);
                  }
                });
                _onizle();
              }, alt: o['stoklu'] == true ? 'ambalaj düşer' : null),
          ]),
        ]));
      }
      ogeler.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _etiket(u['tartili'] == true ? 'Miktar (kg)' : 'Adet'),
        if (u['tartili'] == true)
          SizedBox(width: 200, child: TextField(controller: _kg, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => _onizle(), decoration: InputDecoration(isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))))
        else
          _adimci(
            deger: '$_adet',
            eksiPasif: _adet <= 1,
            eksi: () {
              setState(() => _adet = (_adet - 1).clamp(1, 500));
              _onizle();
            },
            arti: () {
              setState(() => _adet = (_adet + 1).clamp(1, 500));
              _onizle();
            },
          ),
      ]));
    } else if (m != null) {
      ogeler.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _etiket('Miktar'),
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _adimci(
            deger: _miktar.text,
            eksi: () => setState(() => _miktar.text = _sayi(((_ondalik(_miktar.text) - 1).clamp(0, 99999) * 1000).round())),
            arti: () => setState(() => _miktar.text = _sayi(((_ondalik(_miktar.text) + 1) * 1000).round())),
            alan: TextField(
              controller: _miktar,
              textAlign: TextAlign.center,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.yazi),
              decoration: const InputDecoration(border: InputBorder.none, isDense: true),
            ),
          ),
          _dugme('${m['birim']}', !_alt && !_paket && !_herMod, () => setState(() { _alt = false; _paket = false; _herMod = false; }), minW: 64),
          if (m['alt_birim'] != null) _dugme('${m['alt_birim']}', _alt && !_paket && !_herMod, () => setState(() { _alt = true; _paket = false; _herMod = false; }), minW: 64),
          if (m['paket_adi'] != null && m['paket_milli'] is num) _dugme('${m['paket_adi']}', _paket && !_herMod, () => setState(() { _paket = true; _alt = false; _herMod = false; }), minW: 64),
          if (m['birim'] == 'kg' || m['birim'] == 'lt') _dugme('adet ×', _herMod, () => setState(() { _herMod = true; _paket = false; _alt = false; }), minW: 64),
        ]),
        if (_herMod) ...[
          const SizedBox(height: 10),
          Row(children: [
            Text('Her biri', style: TextStyle(color: Renk.ikinci, fontWeight: FontWeight.w600)),
            const SizedBox(width: 10),
            SizedBox(
              width: 120,
              child: TextField(
                controller: _her,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(hintText: m['birim'] == 'kg' ? 'ör. 50' : 'ör. 250', suffixText: m['birim'] == 'kg' ? 'g' : 'ml', isDense: true),
              ),
            ),
          ]),
          if (_malzemeMilli > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('= ${(_malzemeMilli / 1000).toStringAsFixed(3).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '').replaceAll('.', ',')} ${m['birim']} fireye yazılacak',
                  style: TextStyle(color: Renk.basari, fontWeight: FontWeight.w700, fontSize: 13)),
            ),
        ],
      ]));
    }
    ogeler.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _etiket('Sebep'),
      LayoutBuilder(builder: (_, c) {
        final w = (c.maxWidth - 8) / 2;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in _sebepler)
            SizedBox(
              width: w,
              child: _dugme('${s['label']}', _sebep == s['value'], () => setState(() => _sebep = '${s['value']}'),
                  ikon: _sebepIkon['${s['value']}'] ?? Icons.sticky_note_2_outlined, renk: Renk.uyari, zemin: Renk.uyariZemin, minW: 0),
            ),
        ]);
      }),
    ]));
    ogeler.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _etiket('Not', ek: 'isteğe bağlı'),
      TextField(
        controller: _not,
        maxLength: 300,
        decoration: InputDecoration(
          hintText: 'ör. süt kesildi, müşteri soğuk istedi',
          counterText: '',
          filled: true,
          fillColor: Renk.yuzey,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi, width: 1.5)),
        ),
      ),
    ]));
    final o = _oniz;
    if (u != null && o != null) {
      final satirlar = _l(o['satirlar']);
      ogeler.add(Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.cizgi)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.inventory_2_outlined, size: 17, color: Renk.soluk),
            const SizedBox(width: 6),
            Text('Stoktan düşecek', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Renk.soluk)),
          ]),
          const SizedBox(height: 6),
          if (o['recetesiz'] == true)
            Text('Bu ürünün reçetesi yok; stoktan düşecek malzeme bilinmiyor. Malzeme firesi girin.', style: TextStyle(color: Renk.hata, fontSize: 13.5))
          else
            for (final (i, x) in satirlar.indexed)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: Renk.cizgi))),
                child: Row(children: [
                  Expanded(child: Text('${x['ad']}', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: Renk.yazi))),
                  Text(_miktarYaz(_i(x['miktar_milli']), '${x['birim']}'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
                  if (x['maliyet_minor'] is num) SizedBox(width: 80, child: Text(_tl(x['maliyet_minor'] as num), textAlign: TextAlign.end, style: TextStyle(fontSize: 13.5, color: Renk.soluk))),
                ]),
              ),
        ]),
      ));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      children: [for (final (i, w) in ogeler.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 18), child: w)],
    );
  }

  Widget _altCubuk() {
    final t = _tahmin;
    final bilgi = _hata != null
        ? Row(children: [
            Icon(Icons.error_outline_rounded, color: Renk.hata, size: 18),
            const SizedBox(width: 6),
            Expanded(child: Text(_hata!, style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w700, fontSize: 14))),
          ])
        : (t != null && _hazir)
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('Tahmini fire maliyeti', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
                Text(_tl(t), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Renk.uyari)),
              ])
            : Text(_secili ? 'Sebebi seçip kaydedin.' : (_tur == 'urun' ? 'Önce bir ürün seçin.' : 'Önce bir malzeme seçin.'), style: TextStyle(fontSize: 13.5, color: Renk.soluk));
    return Container(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + (widget.dar ? MediaQuery.paddingOf(context).bottom : 0)),
      decoration: BoxDecoration(color: Renk.yuzey, border: Border(top: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        Expanded(child: bilgi),
        if (!widget.dar) ...[
          SizedBox(
            height: 56,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                side: BorderSide(color: Renk.cizgi, width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('Vazgeç', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Renk.yazi)),
            ),
          ),
          const SizedBox(width: 12),
        ],
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: _hazir && !_kaydediliyor ? _kaydet : null,
            style: FilledButton.styleFrom(
              backgroundColor: Renk.hata,
              foregroundColor: Colors.white,
              disabledBackgroundColor: Renk.hata.withValues(alpha: .35),
              disabledForegroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 26),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: _kaydediliyor
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : const Icon(Icons.delete_outline_rounded, size: 22),
            label: Text(_kaydediliyor ? 'Kaydediliyor…' : 'Fireye yaz', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final govde = widget.dar
        ? (_secili ? ColoredBox(color: Renk.ic, child: _sag()) : _sol())
        : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _sol()),
            Container(
              width: 420,
              decoration: BoxDecoration(color: Renk.ic, border: Border(left: BorderSide(color: Renk.cizgi))),
              child: _sag(),
            ),
          ]);
    return Material(
      color: Renk.yuzey,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _ust(),
        Expanded(child: govde),
        _altCubuk(),
      ]),
    );
  }
}
