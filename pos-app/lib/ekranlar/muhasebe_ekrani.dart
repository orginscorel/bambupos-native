import 'dart:async';

import 'package:flutter/material.dart';

import '../app/tema.dart';
import '../core/api.dart';
import 'cerceve.dart';
import 'kasa_kapanisi.dart' show syDugme;
import 'mali_bekleme.dart';
import 'ortak.dart';

/// MUHASEBELEŞTİRME (2026-12-09 işletme kararı) — web Panel/Payments/Muhasebelestirme.vue ile birebir.
/// Kasadaki "Mali fişi kesilmemiş satış" köşe kartı + penceresinin yerine Tümü › Muhasebeleştirme.
///   • Yalnız tamamı NAKİT ödenmiş, mali fişi kesilmemiş kapalı adisyonlar (kartlı slip POS'ta kesilir).
///   • "Mali fiş bas" → ortak bekleme penceresi (ödeme alınmaz, yalnız fiş kesilir).
///   • Servis/yuvarlama farkı olan → cihazdan elle kesip fiş no ile "Elle kestim".
///   • Altta dönemde muhasebeleştirilenler (otomatik / elle).
class MuhasebeEkrani extends StatefulWidget {
  const MuhasebeEkrani({super.key});

  @override
  State<MuhasebeEkrani> createState() => _MuhasebeEkraniState();
}

String _tl(num m) {
  final s = (m / 100).toStringAsFixed(2).split('.');
  return '₺${s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')},${s[1]}';
}

String _zaman(String? s) {
  final d = DateTime.tryParse(s ?? '')?.toLocal();
  if (d == null) return '—';
  final n = DateTime.now();
  final bugun = d.year == n.year && d.month == n.month && d.day == n.day;
  String iki(int v) => v.toString().padLeft(2, '0');
  return '${bugun ? 'Bugün' : '${iki(d.day)}.${iki(d.month)}'} ${iki(d.hour)}:${iki(d.minute)}';
}

class _MuhasebeEkraniState extends State<MuhasebeEkrani> {
  static const _donemler = [('gun', 'Açık iş günü'), ('7', 'Son 7 gün'), ('30', 'Son 30 gün')];
  String _donem = 'gun';
  Map<String, dynamic>? _veri;
  String? _yukHata;
  bool _yukleniyor = false;
  bool _mesgul = false;
  final Map<int, String> _hata = {};
  final TextEditingController _no = TextEditingController();
  int? _elleAcik;
  Timer? _saat;

  @override
  void initState() {
    super.initState();
    _yukle();
    _saat = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!_mesgul) _yukle(sessiz: true);
    });
  }

  @override
  void dispose() {
    _saat?.cancel();
    _no.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _liste(Object? x) => [for (final e in (x is List ? x : const [])) if (e is Map) e.cast<String, dynamic>()];
  List<Map<String, dynamic>> get _bekleyen => _liste(_veri?['adisyonlar']);
  List<Map<String, dynamic>> get _kesilen => _liste(_veri?['kesilenler']);
  Map<String, dynamic> get _ozet => (_veri?['ozet'] is Map) ? (_veri!['ozet'] as Map).cast<String, dynamic>() : const {};
  int _sayi(Object? v) => (v as num?)?.toInt() ?? 0;
  int _id(Map a) => (a['order_id'] as num).toInt();
  String get _donemAdi => _donemler.firstWhere((d) => d.$1 == _donem).$2;

  Future<void> _yukle({bool sessiz = false}) async {
    if (!sessiz && mounted) setState(() => _yukleniyor = true);
    try {
      final r = await context.api.get('/api/v1/fiscal/fissiz?donem=$_donem');
      if (mounted && r is Map) {
        setState(() {
          _veri = r.cast<String, dynamic>();
          _yukHata = null;
        });
      }
    } on ApiHata catch (e) {
      if (mounted) setState(() => _yukHata = e.mesaj);
    } catch (_) {
      if (mounted) setState(() => _yukHata = 'Liste yüklenemedi');
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  /// Tek adisyon: iş açılır, büyük bekleme penceresi gösterilir. true = başarılı.
  Future<bool> _bas(Map<String, dynamic> a) async {
    final id = _id(a);
    setState(() => _hata.remove(id));
    int isId;
    try {
      final r = await context.api.post('/api/v1/fiscal/fissiz/$id/bas', const {});
      isId = ((r as Map)['is_id'] as num).toInt();
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata[id] = e.mesaj);
      return false;
    }
    if (!mounted) return false;
    final r = await maliBeklemeAc(context,
        odemeIdleri: const [],
        isId: isId,
        tutarMinor: _sayi(a['tutar_minor']),
        yontem: 'Muhasebeleştirme',
        altBaslik: '${a['baslik']}',
        aciklama: 'Adisyonun mali fişi cihazda basılıyor. Ödeme alınmaz; yalnız fiş kesilir.');
    if (!mounted) return false;
    if (r.sonuc == MaliSonuc.basarili) return true;
    if (r.sonuc == MaliSonuc.red) setState(() => _hata[id] = r.mesaj ?? 'Basılamadı');
    return false;
  }

  Future<void> _calis(Future<void> Function() is_) async {
    setState(() => _mesgul = true);
    try {
      await is_();
      await _yukle(sessiz: true);
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _tumunuBas() => _calis(() async {
        for (final a in _bekleyen.where((x) => x['basilabilir'] == true).toList()) {
          if (!await _bas(a)) break; // hata/gecikmede dur — kasiyer görsün
        }
      });

  Future<void> _elleKaydet(Map<String, dynamic> a) async {
    final id = _id(a);
    final no = _no.text.trim();
    if (no.isEmpty) return setState(() => _hata[id] = 'Fiş numarasını yazın (ör. Z3-F15).');
    await _calis(() async {
      try {
        await context.api.post('/api/v1/fiscal/fissiz/$id/elle', {'fis_no': no});
        _elleAcik = null;
        _hata.remove(id);
      } on ApiHata catch (e) {
        _hata[id] = e.mesaj;
      }
    });
  }

  Widget _kutu(Widget c) => Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: koseYuvarlak, border: Border.all(color: Kabuk.line)),
        child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600), child: c),
      );

  Widget _kpi(double g, List<(String, String, String, bool)> ogeler) {
    final sutun = g >= 900 ? 4 : 2;
    final satirlar = <Widget>[];
    for (var i = 0; i < ogeler.length; i += sutun) {
      if (i > 0) satirlar.add(const SizedBox(height: 8));
      satirlar.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var j = i; j < i + sutun; j++) ...[
            if (j > i) const SizedBox(width: 8),
            Expanded(
              child: j >= ogeler.length
                  ? const SizedBox.shrink()
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(color: Kabuk.sunken, borderRadius: koseYuvarlak, border: Border.all(color: Kabuk.line)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(ogeler[j].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(ogeler[j].$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: ogeler[j].$4 ? FontWeight.w700 : FontWeight.w400,
                                color: ogeler[j].$4 ? Renk.uyari : Kabuk.soft)),
                        Text(ogeler[j].$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Kabuk.soft)),
                      ]),
                    ),
            ),
          ],
        ]),
      ));
    }
    return Column(children: satirlar);
  }

  Widget _tablo({required String baslik, required String ozet, required List<Widget> satirlar, required String bos, Widget? bosIkon}) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Kabuk.sunken, borderRadius: koseYuvarlak, border: Border.all(color: Kabuk.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Kabuk.line))),
            child: Row(children: [
              Expanded(child: Text(baslik, style: const TextStyle(fontWeight: FontWeight.w600))),
              Text(ozet, style: TextStyle(color: Kabuk.soft)),
            ]),
          ),
          if (satirlar.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (bosIkon != null) ...[bosIkon, const SizedBox(width: 6)],
                Flexible(child: Text(bos, textAlign: TextAlign.center, style: TextStyle(color: bosIkon != null ? Renk.basari : Kabuk.soft))),
              ]),
            )
          else
            for (var i = 0; i < satirlar.length; i++) ...[
              if (i > 0) Divider(height: 1, color: Kabuk.line),
              satirlar[i],
            ],
        ]),
      );

  Widget _bekleyenSatir(Map<String, dynamic> a, bool dar) {
    final id = _id(a);
    final basilir = a['basilabilir'] == true;
    final basDugme = syDugme('Mali fiş bas', _mesgul ? null : () => _calis(() async => _bas(a)), birincil: true, ikon: dar ? null : Icons.print_outlined, yukseklik: 34);
    final elleDugme = syDugme(_elleAcik == id ? 'Vazgeç' : 'Elle kestim', _mesgul ? null : () => setState(() {
          _elleAcik = _elleAcik == id ? null : id;
          _no.clear();
        }), yukseklik: 34);
    final Widget dugmeler = dar
        ? Row(children: [
            if (basilir) ...[Expanded(child: basDugme), const SizedBox(width: 6)],
            Expanded(child: elleDugme),
          ])
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (basilir) ...[basDugme, const SizedBox(width: 6)],
            elleDugme,
          ]);
    final bilgi = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${a['baslik']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 2),
      Text(_zaman(a['kapanis']?.toString()), style: TextStyle(fontSize: 12, color: Kabuk.soft)),
      if (!basilir && a['neden'] != null) Text('${a['neden']}', style: TextStyle(fontSize: 11.5, color: Kabuk.soft, height: 1.4)),
      if (_hata[id] != null) Text(_hata[id]!, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Renk.hata, height: 1.4)),
    ]);
    final tutar = Text(_tl(_sayi(a['tutar_minor'])), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (dar) ...[
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: bilgi), const SizedBox(width: 8), tutar]),
          const SizedBox(height: 8),
          dugmeler,
        ] else
          Row(children: [
            Expanded(child: bilgi),
            const SizedBox(width: 12),
            SizedBox(width: 110, child: Align(alignment: Alignment.centerRight, child: tutar)),
            const SizedBox(width: 12),
            dugmeler,
          ]),
        if (_elleAcik == id)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Renk.yuzey, borderRadius: koseYuvarlak, border: Border.all(color: Kabuk.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Cihazdan ${_tl(_sayi(a['tutar_minor']))} tutarında fişi kesin, numarasını yazıp kaydedin.',
                  style: TextStyle(fontSize: 12.5, color: Kabuk.soft, height: 1.45)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _no,
                    autofocus: true,
                    maxLength: 30,
                    onSubmitted: (_) => _elleKaydet(a),
                    decoration: const InputDecoration(hintText: 'Fiş numarası (ör. Z3-F15)', counterText: '', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                syDugme('Kaydet', _mesgul ? null : () => _elleKaydet(a), birincil: true, yukseklik: 34),
              ]),
            ]),
          ),
      ]),
    );
  }

  Widget _kesilenSatir(Map<String, dynamic> k) {
    final elle = k['yol'] == 'elle';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${k['baslik']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text('${_zaman(k['zaman']?.toString())} · Fiş ${k['fis'] ?? '—'}', style: TextStyle(fontSize: 12, color: Kabuk.soft)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: Kabuk.line)),
          child: Text(elle ? 'Elle' : 'Otomatik', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: elle ? Kabuk.brand : Renk.basari)),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 100,
          child: Text(_tl(_sayi(k['tutar_minor'])), textAlign: TextAlign.right, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = MediaQuery.sizeOf(context).width;
    final dar = g < 640;
    final bekleyen = _bekleyen;
    final kesilen = _kesilen;
    final otomatik = bekleyen.where((a) => a['basilabilir'] == true).length;
    final bekleyenTutar = _sayi(_ozet['bekleyen_tutar_minor']);
    final kesilenTutar = _sayi(_ozet['kesilen_tutar_minor']);

    return ColoredBox(
      color: Kabuk.sunken,
      child: RefreshIndicator(
        onRefresh: () => _yukle(sessiz: true),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: g >= 1024 ? const EdgeInsets.fromLTRB(18, 12, 18, 22) : const EdgeInsets.fromLTRB(14, 10, 14, 20),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 13, color: Kabuk.ink),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Renk.yuzey, borderRadius: koseYuvarlak, border: Border.all(color: Kabuk.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Flex(direction: dar ? Axis.vertical : Axis.horizontal, crossAxisAlignment: dar ? CrossAxisAlignment.stretch : CrossAxisAlignment.center, children: [
                  Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    const Text('Muhasebeleştirme', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    _kutu(DropdownButton<String>(
                      value: _donem,
                      isDense: true,
                      underline: const SizedBox(),
                      icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 14),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Kabuk.ink),
                      items: [for (final (k, e) in _donemler) DropdownMenuItem(value: k, child: Text(e))],
                      onChanged: (d) {
                        if (d == null || d == _donem) return;
                        setState(() => _donem = d);
                        _yukle();
                      },
                    )),
                  ]),
                  if (dar) const SizedBox(height: 10) else const Spacer(),
                  Row(mainAxisSize: dar ? MainAxisSize.max : MainAxisSize.min, children: [
                    syDugme('Yenile', _yukleniyor || _mesgul ? null : () => _yukle(), ikon: Icons.refresh_rounded, yukseklik: 32),
                    const SizedBox(width: 8),
                    Flexible(
                      fit: dar ? FlexFit.tight : FlexFit.loose,
                      child: syDugme(_mesgul ? 'Basılıyor…' : 'Tümünü bas ($otomatik)', _mesgul || otomatik == 0 ? null : _tumunuBas,
                          birincil: true, ikon: dar ? null : Icons.print_outlined, yukseklik: 32),
                    ),
                  ]),
                ]),
                const SizedBox(height: 12),
                Divider(height: 1, color: Kabuk.line),
                const SizedBox(height: 12),
                _kpi(g, [
                  ('Fişi kesilmemiş', '${_sayi(_ozet['bekleyen_adet'])} adisyon', 'Nakit ödenmiş, mali fişi yok', _sayi(_ozet['bekleyen_adet']) > 0),
                  ('Bekleyen tutar', _tl(bekleyenTutar), _donemAdi, bekleyenTutar > 0),
                  ('Muhasebeleştirilen', '${_sayi(_ozet['kesilen_adet'])} adisyon', 'Sonradan fişlenen', false),
                  ('Fişlenen tutar', _tl(kesilenTutar), 'Otomatik + elle', false),
                ]),
                const SizedBox(height: 12),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.info_outline_rounded, size: 15, color: Kabuk.soft)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(
                      TextSpan(style: TextStyle(fontSize: 12.5, color: Kabuk.soft, height: 1.45), children: const [
                        TextSpan(text: 'Yalnız '),
                        TextSpan(text: 'nakit', style: TextStyle(fontWeight: FontWeight.w700)),
                        TextSpan(text: ' ödenmiş ve mali fişi kesilmemiş adisyonlar listelenir. Kartlı satışların slibi POS cihazında kesildiği için burada görünmez. '),
                        TextSpan(text: 'Mali fiş bas', style: TextStyle(fontWeight: FontWeight.w700)),
                        TextSpan(text: ' ödeme almaz; yalnız fişi cihazdan çıkarır.'),
                      ]),
                    ),
                  ),
                ]),
                if (_yukHata != null) ...[
                  const SizedBox(height: 8),
                  Text(_yukHata!, style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 12),
                _tablo(
                  baslik: 'Mali fişi kesilmemiş nakit satışlar',
                  ozet: '${bekleyen.length} · ${_tl(bekleyenTutar)}',
                  satirlar: [for (final a in bekleyen) _bekleyenSatir(a, dar)],
                  bos: _veri == null && _yukleniyor ? 'Yükleniyor…' : 'Tüm nakit satışların mali fişi kesilmiş.',
                  bosIkon: _veri == null ? null : Icon(Icons.check_circle_outline_rounded, size: 17, color: Renk.basari),
                ),
                const SizedBox(height: 12),
                _tablo(
                  baslik: 'Muhasebeleştirilenler',
                  ozet: '${kesilen.length} · ${_tl(kesilenTutar)}',
                  satirlar: [for (final k in kesilen) _kesilenSatir(k)],
                  bos: '$_donemAdi içinde sonradan fişlenen adisyon yok.',
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
