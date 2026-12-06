import 'dart:async';

import 'package:flutter/material.dart';

import '../app/tema.dart';
import '../core/api.dart';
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
    return Material(
      color: Renk.uyari,
      borderRadius: BorderRadius.circular(99),
      elevation: 6,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: () async {
          await showDialog<void>(context: context, builder: (_) => _FissizPencere(api: context.api, ilk: _liste));
          _yukle();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              constraints: const BoxConstraints(minWidth: 24),
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
              child: Text('${_liste.length}', style: TextStyle(color: Renk.uyari, fontWeight: FontWeight.w900, fontSize: 12.5)),
            ),
            const SizedBox(width: 8),
            const Text('Mali fişi kesilmemiş satış', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
          ]),
        ),
      ),
    );
  }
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
  final Map<int, (String, Color)> _durum = {};
  final Map<int, TextEditingController> _no = {};
  int? _mesgul;

  @override
  void dispose() {
    for (final c in _no.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _yukle() async {
    try {
      final r = await widget.api.get('/api/v1/fiscal/fissiz?gun=7');
      final l = (r is Map && r['adisyonlar'] is List) ? (r['adisyonlar'] as List) : const [];
      if (mounted) setState(() => _liste = [for (final x in l) if (x is Map) x.cast<String, dynamic>()]);
    } catch (_) {}
  }

  String _tl(num m) {
    final s = (m / 100).toStringAsFixed(2).split('.');
    return '₺${s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')},${s[1]}';
  }

  String _yontem(String y) => switch (y) { 'cash' => 'Nakit', 'credit_card' || 'debit_card' => 'Kart', 'meal_card' => 'Yemek kartı', _ => y };

  void _yaz(int id, String m, Color c) => mounted ? setState(() => _durum[id] = (m, c)) : null;

  Future<void> _bas(int id) async {
    setState(() => _mesgul = id);
    _yaz(id, 'Mali cihaza gönderiliyor…', Renk.marka);
    try {
      final r = await widget.api.post('/api/v1/fiscal/fissiz/$id/bas', const {});
      final isId = (r as Map)['is_id'];
      final bitis = DateTime.now().add(const Duration(seconds: 90));
      while (DateTime.now().isBefore(bitis)) {
        await Future<void>.delayed(const Duration(seconds: 2));
        final j = (await widget.api.get('/api/v1/fiscal/is/$isId')) as Map;
        final d = '${j['durum']}';
        if (d == 'claimed') _yaz(id, 'Cihazda basılıyor…', Renk.marka);
        if (d == 'done') {
          _yaz(id, 'Mali fiş kesildi · ${j['fis'] ?? ''}', Renk.basari);
          await _yukle();
          return;
        }
        if (d == 'failed' || d == 'expired') return _yaz(id, '${j['hata'] ?? 'Basılamadı'}', Renk.hata);
        if (d == 'uncertain') return _yaz(id, 'Sonuç doğrulanıyor — cihazı kontrol edin; sistem kendisi netleştirir.', Renk.hata);
      }
      _yaz(id, 'Cihaz yanıt vermedi; biraz sonra yenileyin.', Renk.hata);
    } on ApiHata catch (e) {
      _yaz(id, e.mesaj, Renk.hata);
    } finally {
      if (mounted) setState(() => _mesgul = null);
    }
  }

  Future<void> _elle(int id) async {
    final no = (_no[id]?.text ?? '').trim();
    if (no.isEmpty) return _yaz(id, 'Cihazdan kestiğiniz fişin numarasını yazın (ör. Z3-F15).', Renk.hata);
    setState(() => _mesgul = id);
    try {
      await widget.api.post('/api/v1/fiscal/fissiz/$id/elle', {'fis_no': no});
      await _yukle();
    } on ApiHata catch (e) {
      _yaz(id, e.mesaj, Renk.hata);
    } finally {
      if (mounted) setState(() => _mesgul = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Renk.yuzey,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 720),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 12, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Mali fişi kesilmemiş satışlar', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Renk.yazi)),
                  const SizedBox(height: 4),
                  Text('İnternet ya da Windows bağlantısı kopukken alınan ödemeler. Ödeme kayıtları ve raporlar doğru; eksik olan mali fiş.',
                      style: TextStyle(fontSize: 13, color: Renk.ikinci, height: 1.45)),
                ]),
              ),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ]),
          ),
          Divider(height: 1, color: Renk.cizgi),
          Flexible(
            child: _liste.isEmpty
                ? Padding(padding: const EdgeInsets.all(28), child: Text('Fişsiz satış yok.', textAlign: TextAlign.center, style: TextStyle(color: Renk.ikinci)))
                : ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                    itemCount: _liste.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final a = _liste[i];
                      final id = (a['order_id'] as num).toInt();
                      final od = (a['odemeler'] as List? ?? const []).cast<Map>();
                      final kap = DateTime.tryParse('${a['kapanis'] ?? ''}')?.toLocal();
                      final d = _durum[id];
                      final basilir = a['basilabilir'] == true;
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(16)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('${a['baslik']}', style: TextStyle(fontWeight: FontWeight.w800, color: Renk.yazi)),
                                const SizedBox(height: 2),
                                Text(
                                  '${kap == null ? '' : '${kap.day.toString().padLeft(2, '0')}.${kap.month.toString().padLeft(2, '0')} ${kap.hour.toString().padLeft(2, '0')}:${kap.minute.toString().padLeft(2, '0')} · '}'
                                  '${od.map((o) => '${_yontem('${o['yontem']}')} ${_tl(o['tutar_minor'] as num)}').join(' + ')}',
                                  style: TextStyle(fontSize: 12, color: Renk.ikinci),
                                ),
                              ]),
                            ),
                            Text(_tl(a['tutar_minor'] as num), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: Renk.yazi)),
                          ]),
                          const SizedBox(height: 10),
                          if (basilir)
                            FilledButton(onPressed: _mesgul != null ? null : () => _bas(id), child: const Text('Mali fiş bas'))
                          else ...[
                            Text('${a['neden'] ?? ''}', style: TextStyle(fontSize: 12.5, color: Renk.uyari)),
                            const SizedBox(height: 8),
                            Row(children: [
                              Expanded(
                                child: TextField(
                                  controller: _no.putIfAbsent(id, TextEditingController.new),
                                  maxLength: 30,
                                  decoration: const InputDecoration(hintText: 'Fiş no (ör. Z3-F15)', counterText: '', isDense: true),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(onPressed: _mesgul != null ? null : () => _elle(id), child: const Text('Elle kestim')),
                            ]),
                          ],
                          if (d != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(d.$1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: d.$2))),
                        ]),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
