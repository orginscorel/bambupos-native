// YÖNETİCİ ONAYI (web OnayPenceresi.vue): yetkisi olmayan işlemde (fiyat değiştirme,
// indirim, iade, silme) yönetici PIN'ini girer. PIN önce sunucuda doğrulanır
// (POST hizli-satis/onay); geçerse PIN döner ve asıl istek bu PIN'le tekrarlanır.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import 'hs_api.dart';
import 'hs_ortak.dart';

/// [islem]: 'fiyat' | 'indirim' | 'iade' | 'sil'. Dönüş: doğrulanmış PIN (vazgeçilirse null).
Future<String?> hsOnayPenceresi(BuildContext context, {required HsApi api, required String mesaj, required String islem}) =>
    hsPencere<String>(
      context,
      baslik: 'Yönetici onayı',
      genislik: HsBoy.sm,
      ust: true,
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
    if (_c.text.length < 2 || _bekle) return; // PIN en az 2 hane; uzunluğu sunucu denetler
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
  Widget build(BuildContext context) => hsGovde(
        icerik: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.shield_outlined, size: 18, color: Renk.uyari)),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '${widget.mesaj.trim()} Yetkili kişi '),
                    const TextSpan(text: "kendi PIN'ini", style: TextStyle(fontWeight: FontWeight.w700)),
                    const TextSpan(text: ' girsin.'),
                  ]),
                  style: TextStyle(fontSize: 13.5, height: 1.35, color: Renk.yazi),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 56,
            child: TextField(
              controller: _c,
              autofocus: true,
              obscureText: true,
              textAlign: TextAlign.center,
              textAlignVertical: TextAlignVertical.center,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: 15, color: Renk.yazi),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.marka)),
              ),
              onChanged: (_) => setState(() => _hata = ''),
              onSubmitted: (_) => _onayla(),
            ),
          ),
          if (_hata.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(_hata, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Renk.hata)),
          ],
          const SizedBox(height: 12),
          HsTuslar(bas: _tus, yukseklik: 54, tuslar: const ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', 'sil']),
        ]),
        alt: [
          hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false),
          hsAltDugme(_bekle ? 'Doğrulanıyor…' : 'Onayla', _c.text.length >= 2 && !_bekle ? _onayla : null),
        ],
      );
}
