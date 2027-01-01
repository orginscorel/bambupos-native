import 'package:flutter/material.dart';

import '../app/tema.dart';
import '../core/mali_durum.dart';

/// MALİ CİHAZ BAĞLARI (2027-01-01) — İşletme Yönetimi › POS terminalleri ile aynı ayar.
///   • Her ÖKC'yi hangi bilgisayar yönetir: Otomatik (cihaza bağlı olan) ya da sabit bir bilgisayar.
///   • Bu kasanın ödemeleri hangi ÖKC'ye gider: Otomatik / belirli ÖKC / ÖKC'siz.
///   • Kısa kopmada ödemeyi yine cihaza gönder.
/// Ayar değiştirme yetkisi: İşletme Yönetimi › POS terminalleri yazma (md.gonderimYetki).
Future<void> maliBaglarPenceresi(BuildContext context, MaliDurum md) {
  return showDialog<void>(context: context, builder: (_) => _MaliBaglar(md: md));
}

class _MaliBaglar extends StatefulWidget {
  const _MaliBaglar({required this.md});
  final MaliDurum md;

  @override
  State<_MaliBaglar> createState() => _MaliBaglarDurum();
}

class _MaliBaglarDurum extends State<_MaliBaglar> {
  late final Map<int, String> _okc; // okcId → 'otomatik' | pcId
  String _kasa = 'otomatik'; // 'otomatik' | 'yok' | okcId
  late bool _kisa;
  bool _kaydediliyor = false;
  String? _hata;

  MaliDurum get md => widget.md;

  @override
  void initState() {
    super.initState();
    _okc = {
      for (final o in md.okcler) (o['id'] as num).toInt(): o['sabit'] == null ? 'otomatik' : '${o['sabit']}',
    };
    final bu = md.buKasa;
    if (bu != null) {
      for (final k in md.kasalar) {
        if ((k['id'] as num?)?.toInt() == bu) {
          final v = k['okc'];
          _kasa = v == null ? 'otomatik' : ((v as num).toInt() == 0 ? 'yok' : '$v');
        }
      }
    }
    _kisa = md.kisaKopma;
  }

  String _pcEtiket(Map<String, dynamic> b) {
    final durum = b['canli'] == true ? (b['cihaz_bagli'] == true ? 'açık · cihaza bağlı' : 'açık') : 'kapalı';
    return '${b['ad']} · $durum';
  }

  Future<void> _kaydet() async {
    setState(() {
      _kaydediliyor = true;
      _hata = null;
    });
    final girdi = <String, dynamic>{
      'okc': {for (final e in _okc.entries) '${e.key}': e.value},
      'kisa_kopma': _kisa,
      if (md.buKasa != null) 'kasa': {'${md.buKasa}': _kasa},
    };
    final h = await md.baglarKaydet(girdi);
    if (!mounted) return;
    if (h == null) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _kaydediliyor = false;
      _hata = h;
    });
  }

  Widget _baslik(String t, [String? alt]) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Renk.yazi)),
          if (alt != null) Text(alt, style: TextStyle(fontSize: 12, height: 1.4, color: Renk.ikinci)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final okcler = md.okcler;
    final pcler = md.bilgisayarlar;
    final cokOkc = okcler.length > 1;
    return AlertDialog(
      title: const Text('Bilgisayar ve kasa bağları'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(
              'Birden çok bilgisayarda BamBumPOS açık olabilir; hepsi ödeme alır. Mali cihazla yalnız yöneten bilgisayar konuşur.',
              style: TextStyle(fontSize: 12.5, height: 1.45, color: Renk.ikinci),
            ),
            const SizedBox(height: 14),
            for (final o in okcler) ...[
              _baslik(
                cokOkc ? 'Yöneten bilgisayar · ${o['ad']} (${o['seri']})' : 'Yöneten bilgisayar',
                md.yonetenAdi(o) == null ? 'Şu an yöneten yok' : 'Şu an yöneten: ${md.yonetenAdi(o)}',
              ),
              DropdownButtonFormField<String>(
                initialValue: _okc[(o['id'] as num).toInt()],
                isExpanded: true,
                items: [
                  const DropdownMenuItem(value: 'otomatik', child: Text('Otomatik — cihaza bağlı olan bilgisayar')),
                  for (final b in pcler) DropdownMenuItem(value: '${b['id']}', child: Text('Yalnız ${_pcEtiket(b)}', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: _kaydediliyor ? null : (v) => setState(() => _okc[(o['id'] as num).toInt()] = v ?? 'otomatik'),
              ),
              const SizedBox(height: 14),
            ],
            if (md.buKasa != null) ...[
              _baslik('Bu kasanın ödemeleri', 'Bu cihazdan alınan ödemelerin mali fişi hangi cihazda kesilsin.'),
              DropdownButtonFormField<String>(
                initialValue: _kasa,
                isExpanded: true,
                items: [
                  const DropdownMenuItem(value: 'otomatik', child: Text('Otomatik — şubedeki mali cihaz')),
                  for (final o in okcler) DropdownMenuItem(value: '${o['id']}', child: Text('${o['ad']} (${o['seri']})', overflow: TextOverflow.ellipsis)),
                  const DropdownMenuItem(value: 'yok', child: Text('Mali cihaz kullanma (normal ödeme)')),
                ],
                onChanged: _kaydediliyor ? null : (v) => setState(() => _kasa = v ?? 'otomatik'),
              ),
              const SizedBox(height: 10),
            ],
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _kisa,
              onChanged: _kaydediliyor ? null : (v) => setState(() => _kisa = v),
              title: Text('Kısa kopmada ödemeyi yine cihaza gönder', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Renk.yazi)),
              subtitle: Text(
                'Cihaz bağlantısı 60 sn\'den kısa koptuysa ödeme fişsize düşmez; BamBumPOS cihaza yeniden bağlanıp gönderir.',
                style: TextStyle(fontSize: 12, height: 1.4, color: Renk.ikinci),
              ),
            ),
            if (_hata != null) ...[
              const SizedBox(height: 8),
              Text(_hata!, style: TextStyle(fontSize: 12.5, color: Renk.hata)),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _kaydediliyor ? null : () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(onPressed: _kaydediliyor ? null : _kaydet, child: Text(_kaydediliyor ? 'Kaydediliyor…' : 'Kaydet')),
      ],
    );
  }
}
