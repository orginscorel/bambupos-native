import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/modeller.dart';
import 'ortak.dart';
import 'ust_bildirim.dart';
import 'mali_bekleme.dart';

/// Ödeme al: nakit / kart. Nakitte alınan tutar kalandan fazlaysa sunucuya
/// KALAN gönderilir, fark para üstü olarak gösterilir.
/// Başarılıysa güncel adisyon döner.
Future<Adisyon?> odemeAc(BuildContext context, Adisyon adisyon) {
  return pencereAc<Adisyon>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: _Odeme(adisyon: adisyon)),
    ),
  );
}

class _Odeme extends StatefulWidget {
  const _Odeme({required this.adisyon});
  final Adisyon adisyon;

  @override
  State<_Odeme> createState() => _OdemeState();
}

class _OdemeState extends State<_Odeme> {
  String _yontem = 'cash';
  String _girdi = ''; // kuruş cinsinden rakamlar
  bool _gonderiliyor = false;
  String? _hata;
  String? _maliBekleniyor; // MALİ CİHAZ: null değilse cihaz sonucu bekleniyor (modal)

  int get _kalan => widget.adisyon.kalan;
  int get _tutar => _girdi.isEmpty ? _kalan : int.parse(_girdi);
  int get _gonderilecek => _tutar > _kalan ? _kalan : _tutar;
  int get _paraUstu => _yontem == 'cash' && _tutar > _kalan ? _tutar - _kalan : 0;

  void _tus(String t) {
    HapticFeedback.selectionClick();
    setState(() {
      _hata = null;
      if (t == '⌫') {
        if (_girdi.isNotEmpty) _girdi = _girdi.substring(0, _girdi.length - 1);
      } else if (t == '00') {
        if (_girdi.isNotEmpty && _girdi.length < 8) _girdi += '00';
      } else if (_girdi.length < 9) {
        _girdi = (_girdi + t).replaceFirst(RegExp(r'^0+'), '');
      }
    });
  }

  void _hazir(int minor) => setState(() {
        _girdi = minor.toString();
        _hata = null;
      });

  Future<void> _al() async {
    if (_gonderilecek <= 0) return;
    if (_yontem == 'card' && _tutar > _kalan) {
      setState(() => _hata = 'Kartla kalandan fazla tahsil edilemez.');
      return;
    }
    setState(() => _gonderiliyor = true);
    try {
      final r = await context.api.post('/api/v1/orders/${widget.adisyon.id}/pay', {
        'amount_minor': _gonderilecek,
        'method': _yontem,
        'expected_version': widget.adisyon.surum,
      });
      final yeni = Adisyon(((r as Map)['order'] as Map).cast<String, dynamic>());

      // MALİ CİHAZ (İnPOS GMP3): ödeme PENDING ise cihazda satış sürüyor (fiş basılıyor /
      // kart okutuluyor) → sonucu beklenir. Sunucu FiscalGate aktifse böyle döner; kapalıysa
      // ödeme anında 'succeeded' olur ve aşağıdaki akış aynen çalışır (geriye uyumlu).
      final payment = r['payment'] as Map?;
      if (payment != null && payment['status'] == 'pending') {
        final sonuc = await _maliPencere((payment['id'] as num).toInt());
        if (!mounted) return;
        if (sonuc != null) {
          Navigator.pop(context, sonuc);
        } else {
          setState(() => _gonderiliyor = false); // _hata _maliBekle içinde set edildi
        }
        return;
      }

      if (!mounted) return;
      final ustu = _paraUstu;
      Navigator.pop(context, yeni);
      // Üst bildirim uygulama katmanında: pencere kapansa da görünür.
      if (ustu > 0) UstBildirim.goster('Para üstü: ${para(ustu)}', sure: const Duration(seconds: 6));
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() {
        _gonderiliyor = false;
        _hata = e.mesaj;
      });
      context.durum.islemHatasi(e);
    }
  }

  /// MALİ CİHAZ bekleme penceresi (bekleniyor → başarılı → kapanır / hata yazılır).
  Future<Adisyon?> _maliPencere(int paymentId) async {
    final api = context.api;
    final r = await maliBeklemeAc(context, odemeIdleri: [paymentId],
        aciklama: _yontem == 'cash' ? 'Mali fiş cihazda basılıyor.' : 'Kartı POS cihazına okutun.',
        yokla: (id) async {
      final q = (await api.post('/api/v1/payments/$id/query') as Map).cast<String, dynamic>();
      return (
        durum: '${((q['payment'] as Map?) ?? const {})['status'] ?? ''}',
        mesaj: ((q['provider_result'] as Map?) ?? const {})['message']?.toString(),
      );
    });
    if (r.sonuc == MaliSonuc.basarili) {
      try {
        final o = await api.get('/api/v1/orders/${widget.adisyon.id}');
        final ham = (o as Map)['order'];
        return ham is Map ? Adisyon(ham.cast<String, dynamic>()) : widget.adisyon;
      } on ApiHata catch (_) {
        return widget.adisyon;
      }
    }
    if (mounted) setState(() => _hata = r.mesaj ?? 'Mali cihaz işlemi reddetti.');
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // MALİ CİHAZ beklerken keypad yerine "bekleniyor" ekranı (işlem bölünmesin).
    if (_maliBekleniyor != null) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          const CircularProgressIndicator(),
          const SizedBox(height: 20),
          const Text('Mali cihaz', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 6),
          Text(_maliBekleniyor!, textAlign: TextAlign.center, style: TextStyle(color: Renk.soluk)),
          const SizedBox(height: 10),
          Text('Tutar: ${para(_gonderilecek)}', style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      );
    }
    return _icerik(context);
  }

  Widget _icerik(BuildContext context) {
    Widget yontem(String k, String etiket, IconData ikon) => Expanded(
          child: Material(
            color: _yontem == k ? Renk.marka : Renk.yuzey,
            borderRadius: koseYuvarlak,
            child: InkWell(
              borderRadius: koseYuvarlak,
              onTap: () => setState(() => _yontem = k),
              child: Container(
                height: 52,
                decoration: BoxDecoration(borderRadius: koseYuvarlak, border: Border.all(color: _yontem == k ? Renk.marka : Renk.cizgi)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(ikon, color: _yontem == k ? Colors.white : Renk.yazi),
                  const SizedBox(width: 8),
                  Text(etiket, style: TextStyle(fontWeight: FontWeight.w700, color: _yontem == k ? Colors.white : Renk.yazi)),
                ]),
              ),
            ),
          ),
        );

    Widget tus(String t) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              onPressed: _gonderiliyor ? null : () => _tus(t),
              child: t == '⌫' ? const Icon(Icons.backspace_outlined) : Text(t, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ),
          ),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Ödeme · ${widget.adisyon.baslik}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          IconButton(onPressed: _gonderiliyor ? null : () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
        ]),
        const SizedBox(height: 4),
        Text('Kalan: ${para(_kalan)}', style: TextStyle(color: Renk.soluk, fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        Row(children: [
          yontem('cash', 'Nakit', Icons.payments_outlined),
          const SizedBox(width: 10),
          yontem('card', 'Kart', Icons.credit_card_rounded),
        ]),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: Renk.zemin, borderRadius: koseYuvarlak),
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_yontem == 'cash' ? 'Alınan' : 'Tahsil edilecek', style: TextStyle(color: Renk.soluk, fontSize: 12)),
            Text(para(_tutar), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
            if (_paraUstu > 0)
              Text('Para üstü: ${para(_paraUstu)}', style: TextStyle(color: Renk.basari, fontWeight: FontWeight.w800, fontSize: 16)),
            if (_tutar < _kalan)
              Text('Kısmi ödeme · kalacak ${para(_kalan - _tutar)}', style: TextStyle(color: Renk.uyari, fontWeight: FontWeight.w600)),
          ]),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ActionChip(label: const Text('Tamamı'), onPressed: () => _hazir(_kalan)),
          if (_kalan >= 200) ActionChip(label: const Text('Yarısı'), onPressed: () => _hazir(_kalan ~/ 2)),
          if (_yontem == 'cash')
            for (final b in const [5000, 10000, 20000, 50000, 100000])
              if (b >= _kalan) ActionChip(label: Text(para(b)), onPressed: () => _hazir(b)),
        ]),
        const SizedBox(height: 10),
        for (final s in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
          ['00', '0', '⌫'],
        ])
          Row(children: [for (final t in s) tus(t)]),
        if (_hata != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_hata!, style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: Renk.basari),
          onPressed: _gonderiliyor || _gonderilecek <= 0 ? null : _al,
          child: _gonderiliyor
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))
              : Text('${para(_gonderilecek)} tahsil et', style: const TextStyle(fontSize: 17)),
        ),
      ]),
    );
  }
}
