import 'dart:async';

import 'package:flutter/material.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import 'mali_bekleme.dart';
import 'ortak.dart';

/// FİŞSİZ SATIŞLAR (2026-12-06) — web FissizSatislar.vue ile birebir.
/// Mali cihaz açık işletmede internet/Windows kopukken normal yoldan alınmış, mali fişi
/// kesilmemiş kapalı adisyonlar. Kasada köşede turuncu uyarı → pencere:
///   • Nakit adisyon: "Mali fiş bas" (ödeme kaydına dokunmaz)
///   • Kartlı / indirimli: cihazdan elle kesip fiş no ile "Elle kestim"
class FissizCip extends StatefulWidget {
  const FissizCip({super.key});

  @override
  State<FissizCip> createState() => _FissizCipState();
}

class _FissizCipState extends State<FissizCip> {
  List<Map<String, dynamic>> _liste = const [];
  Timer? _saat;

  @override
  void initState() {
    super.initState();
    _yukle();
    _saat = Timer.periodic(const Duration(seconds: 60), (_) => _yukle());
  }

  @override
  void dispose() {
    _saat?.cancel();
    super.dispose();
  }

  Future<void> _yukle() async {
    try {
      final r = await context.api.get('/api/v1/fiscal/fissiz?gun=7');
      final l = (r is Map && r['adisyonlar'] is List) ? (r['adisyonlar'] as List) : const [];
      if (mounted) setState(() => _liste = [for (final x in l) if (x is Map) x.cast<String, dynamic>()]);
    } catch (_) {/* yetki yok / kapalı */}
  }

  @override
  Widget build(BuildContext context) {
    if (_liste.isEmpty) return const SizedBox.shrink();
    final toplam = _liste.fold<int>(0, (t, a) => t + ((a['tutar_minor'] as num?)?.toInt() ?? 0));
    return Material(
      color: Renk.marka,
      elevation: 6,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await pencereAc<void>(context: context, builder: (_) => _FissizPencere(api: context.api, ilk: _liste));
          _yukle();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(8)),
                child: const Icon(Icons.receipt_long_rounded, color: Colors.white, size: 18),
              ),
              Positioned(
                right: -6,
                top: -6,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  height: 20,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
                  child: Text('${_liste.length}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Renk.marka)),
                ),
              ),
            ]),
            const SizedBox(width: 12),
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Mali fişi kesilmemiş satış', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
              Text('${_tlMetni(toplam)} · Görüntüle', style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 12)),
            ]),
          ]),
        ),
      ),
    );
  }
}

String _tlMetni(num m) {
  final s = (m / 100).toStringAsFixed(2).split('.');
  return '₺${s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')},${s[1]}';
}

class _FissizPencere extends StatefulWidget {
  const _FissizPencere({required this.api, required this.ilk});
  final Api api;
  final List<Map<String, dynamic>> ilk;

  @override
  State<_FissizPencere> createState() => _FissizPencereState();
}

class _FissizPencereState extends State<_FissizPencere> {
  late List<Map<String, dynamic>> _liste = widget.ilk;
  final Map<int, String> _hata = {};
  final List<(int, String?)> _basilan = [];
  final TextEditingController _no = TextEditingController();
  int? _elleAcik;
  bool _mesgul = false;

  @override
  void dispose() {
    _no.dispose();
    super.dispose();
  }

  Future<void> _yukle() async {
    try {
      final r = await widget.api.get('/api/v1/fiscal/fissiz');
      final l = (r is Map && r['adisyonlar'] is List) ? (r['adisyonlar'] as List) : const [];
      if (mounted) {
        setState(() {
          _liste = [for (final x in l) if (x is Map) x.cast<String, dynamic>()];
          if (r is Map && r['is_gunu_basi'] != null) _isGunuBasi = '${r['is_gunu_basi']}';
        });
      }
    } catch (_) {}
  }

  String? _isGunuBasi;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  int _id(Map a) => (a['order_id'] as num).toInt();
  int _tutar(Map a) => (a['tutar_minor'] as num?)?.toInt() ?? 0;
  List<Map> _odemeler(Map a) => (a['odemeler'] as List? ?? const []).cast<Map>();
  bool _kartli(Map a) => _odemeler(a).any((o) => o['yontem'] != 'cash');
  String _yontem(String y) => switch (y) { 'cash' => 'Nakit', 'credit_card' || 'debit_card' => 'Kart', 'meal_card' => 'Yemek kartı', _ => y };

  String _zaman(String? s) {
    final d = DateTime.tryParse(s ?? '')?.toLocal();
    if (d == null) return '';
    final n = DateTime.now();
    final bugun = d.year == n.year && d.month == n.month && d.day == n.day;
    String iki(int v) => v.toString().padLeft(2, '0');
    return '${bugun ? 'Bugün' : '${iki(d.day)}.${iki(d.month)}'} ${iki(d.hour)}:${iki(d.minute)}';
  }

  /// Tek adisyon: iş açılır, BÜYÜK bekleme penceresi (adım/talimat/geri sayım) gösterilir.
  Future<bool> _bas(Map<String, dynamic> a) async {
    final id = _id(a);
    setState(() => _hata.remove(id));
    int isId;
    try {
      final r = await widget.api.post('/api/v1/fiscal/fissiz/$id/bas', const {});
      isId = ((r as Map)['is_id'] as num).toInt();
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata[id] = e.mesaj);
      return false;
    }
    if (!mounted) return false;
    final r = await maliBeklemeAc(context,
        odemeIdleri: const [],
        isId: isId,
        tutarMinor: _tutar(a),
        yontem: 'Sonradan fiş',
        altBaslik: '${a['baslik']}',
        aciklama: 'Adisyonun mali fişi cihazda basılıyor. Ödeme alınmaz; yalnız fiş kesilir.');
    if (!mounted) return false;
    if (r.sonuc == MaliSonuc.basarili) {
      setState(() {
        _basilan.insert(0, (id, r.mesaj));
        _liste = _liste.where((x) => _id(x) != id).toList();
      });
      return true;
    }
    if (r.sonuc == MaliSonuc.red) setState(() => _hata[id] = r.mesaj ?? 'Basılamadı');
    return false;
  }

  Future<void> _tumunuBas() async {
    setState(() => _mesgul = true);
    try {
      for (final a in _liste.where((x) => x['basilabilir'] == true).toList()) {
        if (!await _bas(a)) break; // hata/gecikmede dur — kullanıcı görsün
      }
      await _yukle();
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _tekBas(Map<String, dynamic> a) async {
    setState(() => _mesgul = true);
    try {
      await _bas(a);
      await _yukle();
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _elleKaydet(Map<String, dynamic> a) async {
    final id = _id(a);
    final no = _no.text.trim();
    if (no.isEmpty) return setState(() => _hata[id] = 'Fişin numarasını yazın (ör. Z3-F15).');
    setState(() => _mesgul = true);
    try {
      await widget.api.post('/api/v1/fiscal/fissiz/$id/elle', {'fis_no': no});
      _basilan.insert(0, (id, no));
      _elleAcik = null;
      await _yukle();
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata[id] = e.mesaj);
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Widget _seritHucre(String ad, String sayi, String alt, Color renk, {Color? zemin, Color? nokta}) => Expanded(
        child: Container(
          color: zemin,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (nokta != null) ...[
                Container(width: 8, height: 8, decoration: BoxDecoration(color: nokta, shape: BoxShape.circle)),
                const SizedBox(width: 6),
              ],
              Flexible(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.ikinci))),
            ]),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(sayi, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: renk)),
            ),
            Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
          ]),
        ),
      );

  Widget _grupBasligi(String ad, int adet, Color renk, Color zemin, {Widget? sag}) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Row(children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: renk, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Text(ad, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(99)),
            child: Text('$adet', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: renk)),
          ),
          const Spacer(),
          sag ?? const SizedBox.shrink(),
        ]),
      );

  Widget _satir(Map<String, dynamic> a, bool dar) {
    final id = _id(a);
    final basilir = a['basilabilir'] == true;
    final kartli = _kartli(a);
    final dugme = basilir
        ? FilledButton(onPressed: _mesgul ? null : () => _tekBas(a), child: const Text('Mali fiş bas'))
        : OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: Renk.uyari, side: BorderSide(color: Renk.uyariKenar)),
            onPressed: _mesgul ? null : () => setState(() { _elleAcik = _elleAcik == id ? null : id; _no.clear(); }),
            child: Text(_elleAcik == id ? 'Vazgeç' : 'Fiş no gir'),
          );
    final tutar = Text(_tlMetni(_tutar(a)), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.cizgi)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: kartli ? Renk.markaAcik : Renk.basariZemin, borderRadius: BorderRadius.circular(12)),
            child: Icon(kartli ? Icons.credit_card_rounded : Icons.payments_outlined, size: 20, color: kartli ? Renk.marka : Renk.basari),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${a['baslik']}', style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 5),
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(_zaman(a['kapanis']?.toString()), style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
                for (final o in _odemeler(a))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                    decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(6)),
                    child: Text('${_yontem('${o['yontem']}')} ${_tlMetni(o['tutar_minor'] as num)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
              ]),
            ]),
          ),
          if (!dar) ...[
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [tutar, const SizedBox(height: 8), dugme]),
          ],
        ]),
        if (dar) ...[const SizedBox(height: 10), Row(children: [Expanded(child: tutar), dugme])],
        if (!basilir && a['neden'] != null)
          Padding(
            padding: const EdgeInsets.only(left: 52, top: 6),
            child: Text('${a['neden']}', style: TextStyle(fontSize: 12.5, color: Renk.uyari, height: 1.45)),
          ),
        if (_elleAcik == id)
          Container(
            margin: const EdgeInsets.only(left: 52, top: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: BorderRadius.circular(10), border: Border.all(color: Renk.uyariKenar)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('1. POS cihazında ${_tlMetni(_tutar(a))} tutarında satış fişini kesin.', style: TextStyle(fontSize: 12.5, color: Renk.ikinci, height: 1.5)),
              Text('2. Fişin üzerindeki numarayı yazıp kaydedin. Adisyon "fişlendi" olarak işaretlenir.', style: TextStyle(fontSize: 12.5, color: Renk.ikinci, height: 1.5)),
              const SizedBox(height: 10),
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
              FilledButton(onPressed: _mesgul ? null : () => _elleKaydet(a), child: const Text('Kaydet')),
              ]),
            ]),
          ),
        if (_hata[id] != null)
          Padding(
            padding: const EdgeInsets.only(left: 52, top: 6),
            child: Text(_hata[id]!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.hata)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dar = MediaQuery.sizeOf(context).width < 640;
    final otomatik = _liste.where((a) => a['basilabilir'] == true).length;
    final elle = _liste.length - otomatik;
    final toplam = _liste.fold<int>(0, (t, a) => t + _tutar(a));
    final yan = dar ? 16.0 : 22.0;
    return Dialog(
      backgroundColor: Renk.yuzey,
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 800),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: EdgeInsets.fromLTRB(yan, 18, 12, 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.receipt_long_rounded, size: 22, color: Renk.marka),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Mali fişi kesilmemiş satışlar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('Bağlantı kopukken alınan ödemeler. Ödeme kayıtları ve raporlar doğru; eksik olan yalnızca mali fiş.',
                      style: TextStyle(fontSize: 13, color: Renk.ikinci, height: 1.5)),
                  if (_isGunuBasi != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(color: Renk.bilgiZemin, borderRadius: BorderRadius.circular(99)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.calendar_today_rounded, size: 12, color: Renk.bilgi),
                        const SizedBox(width: 5),
                        Text('Açık iş günü · ${_zaman(_isGunuBasi)}\'den beri', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.bilgi)),
                      ]),
                    ),
                  ],
                ]),
              ),
              IconButton(onPressed: () => Navigator.pop(context), icon: Icon(Icons.close_rounded, color: Renk.ikinci)),
            ]),
          ),
          if (_liste.isNotEmpty)
            Container(
              margin: EdgeInsets.fromLTRB(yan, 0, yan, 14),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.cizgi)),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _seritHucre('Toplam', _tlMetni(toplam), '${_liste.length} adisyon', Renk.marka, zemin: Renk.markaAcik),
                  VerticalDivider(width: 1, color: Renk.cizgi),
                  _seritHucre('Otomatik basılır', '$otomatik', _tlMetni(_liste.where((a) => a['basilabilir'] == true).fold<int>(0, (t, a) => t + _tutar(a))), Renk.basari, nokta: Renk.basari),
                  VerticalDivider(width: 1, color: Renk.cizgi),
                  _seritHucre('Cihazdan kesilecek', '$elle', _tlMetni(_liste.where((a) => a['basilabilir'] != true).fold<int>(0, (t, a) => t + _tutar(a))), Renk.uyari, nokta: Renk.uyari),
                ]),
              ),
            ),
          Flexible(
            child: ListView(shrinkWrap: true, padding: EdgeInsets.fromLTRB(yan, 0, yan, 16), children: [
              for (final (id, fis) in _basilan)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: Renk.basariZemin, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Icon(Icons.check_rounded, size: 16, color: Renk.basari),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Adisyon #$id fişlendi${fis != null ? ' · $fis' : ''}',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.basari)),
                    ),
                  ]),
                ),
              if (_liste.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Column(children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(color: Renk.basariZemin, shape: BoxShape.circle),
                      child: Icon(Icons.check_rounded, size: 26, color: Renk.basari),
                    ),
                    const SizedBox(height: 10),
                    const Text('Tüm satışlar fişlendi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text('Mali fişi eksik adisyon kalmadı.', style: TextStyle(color: Renk.ikinci)),
                  ]),
                ),
              if (otomatik > 0) ...[
                _grupBasligi('Otomatik basılır', otomatik, Renk.basari, Renk.basariZemin,
                    sag: otomatik > 1
                        ? FilledButton.icon(
                            onPressed: _mesgul ? null : _tumunuBas,
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12)),
                            icon: const Icon(Icons.print_outlined, size: 15),
                            label: const Text('Tümünü bas'),
                          )
                        : null),
                for (final a in _liste.where((a) => a['basilabilir'] == true)) Padding(padding: const EdgeInsets.only(bottom: 8), child: _satir(a, dar)),
              ],
              if (elle > 0) ...[
                _grupBasligi('Cihazdan kesilecek', elle, Renk.uyari, Renk.uyariZemin),
                for (final a in _liste.where((a) => a['basilabilir'] != true)) Padding(padding: const EdgeInsets.only(bottom: 8), child: _satir(a, dar)),
              ],
            ]),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(yan, 12, yan, 16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
            child: Text('Açık iş günü gösterilir (gün sonu alınınca liste sıfırlanır). Sonradan basımda müşteriden ödeme alınmaz.',
                style: TextStyle(fontSize: 12, color: Renk.ikinci, height: 1.5)),
          ),
        ]),
      ),
    );
  }
}
