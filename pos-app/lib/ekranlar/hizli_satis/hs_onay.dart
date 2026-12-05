// YÖNETİCİ ONAYI (web OnayPenceresi.vue): yetkisi olmayan işlemde (fiyat değiştirme,
// indirim, iade, silme) yönetici PIN'ini girer. PIN önce sunucuda doğrulanır
// (POST hizli-satis/onay); geçerse PIN döner ve asıl istek bu PIN'le tekrarlanır.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../tezgah_pencereleri.dart' show tezgahPencere;
import 'hs_api.dart';
import 'hs_ortak.dart';

/// [islem]: 'fiyat' | 'indirim' | 'iade' | 'sil'. Dönüş: doğrulanmış PIN (vazgeçilirse null).
Future<String?> hsOnayPenceresi(BuildContext context, {required HsApi api, required String mesaj, required String islem}) =>
    tezgahPencere<String>(
      context,
      baslik: 'Yönetici onayı',
      altBaslik: mesaj,
      genislik: 400,
      govde: (_) => _Onay(api: api, mesaj: mesaj, islem: islem),
    );

class _Onay extends StatefulWidget {
  const _Onay({required this.api, required this.mesaj, required this.islem});
  final HsApi api;
  final String mesaj;
  final String islem;

  @override
  State<_Onay> createState() => _OnayState();
}

class _OnayState extends State<_Onay> {
  final _c = TextEditingController();
  String _hata = '';
  bool _bekle = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _tus(String t) => setState(() {
        _hata = '';
        _c.text = t == 'sil' ? (_c.text.isEmpty ? '' : _c.text.substring(0, _c.text.length - 1)) : (_c.text.length < 8 ? _c.text + t : _c.text);
      });

  Future<void> _onayla() async {
    if (_c.text.length < 4 || _bekle) return;
    setState(() => _bekle = true);
    try {
      await widget.api.onay(_c.text, widget.islem);
      if (mounted) Navigator.pop(context, _c.text);
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = hsHataMetni(e));
      _c.clear();
    } finally {
      if (mounted) setState(() => _bekle = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Yetkili bir yönetici PIN kodunu girsin.', style: TextStyle(fontSize: 13.5, color: Renk.ikinci)),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            obscureText: true,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 8),
            decoration: const InputDecoration(hintText: 'PIN', border: OutlineInputBorder()),
            onChanged: (_) => setState(() => _hata = ''),
            onSubmitted: (_) => _onayla(),
          ),
          if (_hata.isNotEmpty) ...[const SizedBox(height: 8), hsUyari(_hata)],
          const SizedBox(height: 12),
          HsTusTakimi(bas: _tus, tuslar: const ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', 'sil']),
          const SizedBox(height: 12),
          hsDugme(_bekle ? 'Doğrulanıyor…' : 'Onayla', _c.text.length >= 4 && !_bekle ? _onayla : null, ikon: Icons.verified_user_outlined),
        ]),
      );
}
