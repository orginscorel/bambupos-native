import 'dart:async';

import 'package:flutter/material.dart';

import '../app/tema.dart';
import '../core/api.dart';

/// MALİ CİHAZ BEKLEME PENCERESİ (İnPOS GMP3, 2026-12-06).
///
/// Ödeme cihaza gittiyse (sunucu `pending` döndü) ekranı kapatan bir pencere açılır:
///   bekleniyor (dönen simge + süre) → başarılı (yeşil, 1,3 sn sonra kendiliğinden kapanır)
///   → ya da hata (kırmızı, cihazın/sunucunun mesajı, "Tamam").
/// Yoklama: ~90 sn boyunca her 2,5 sn'de payments/{id}/query.
enum MaliSonuc { basarili, red, gecikti }

typedef MaliYoklama = Future<({String durum, String? mesaj})> Function(int odemeId);

Future<({MaliSonuc sonuc, String? mesaj})> maliBeklemeAc(
  BuildContext context, {
  required List<int> odemeIdleri,
  required MaliYoklama yokla,
  String aciklama = 'Fiş cihazda basılıyor. Kartla ödemede kartı POS cihazına okutun.',
}) async {
  final r = await showDialog<({MaliSonuc sonuc, String? mesaj})>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MaliBekleme(idler: odemeIdleri, yokla: yokla, aciklama: aciklama),
  );
  return r ?? (sonuc: MaliSonuc.gecikti, mesaj: null);
}

class _MaliBekleme extends StatefulWidget {
  const _MaliBekleme({required this.idler, required this.yokla, required this.aciklama});
  final List<int> idler;
  final MaliYoklama yokla;
  final String aciklama;

  @override
  State<_MaliBekleme> createState() => _MaliBeklemeState();
}

class _MaliBeklemeState extends State<_MaliBekleme> {
  static const _sure = Duration(seconds: 90);
  late final DateTime _bitis = DateTime.now().add(_sure);
  late final List<int> _kalan = [...widget.idler];
  MaliSonuc? _sonuc;
  String? _mesaj;
  Timer? _saat;
  bool _kapandi = false;

  @override
  void initState() {
    super.initState();
    _saat = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _sonuc == null) setState(() {});
    });
    unawaited(_yokla());
  }

  @override
  void dispose() {
    _kapandi = true;
    _saat?.cancel();
    super.dispose();
  }

  Future<void> _yokla() async {
    while (!_kapandi && _kalan.isNotEmpty && DateTime.now().isBefore(_bitis)) {
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      for (final id in [..._kalan]) {
        if (_kapandi) return;
        try {
          final r = await widget.yokla(id);
          if (r.durum == 'succeeded') {
            _kalan.remove(id);
          } else if (r.durum == 'failed' || r.durum == 'cancelled') {
            _bitir(MaliSonuc.red, r.mesaj ?? 'Mali cihaz işlemi reddetti');
            return;
          }
        } on ApiHata catch (_) {
          // geçici ağ/sunucu hatası → beklemeye devam
        }
      }
    }
    if (_kapandi) return;
    if (_kalan.isEmpty) {
      _bitir(MaliSonuc.basarili, null);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      if (mounted) Navigator.of(context).pop((sonuc: MaliSonuc.basarili, mesaj: null));
    } else {
      _bitir(MaliSonuc.gecikti, 'Mali cihaz 90 saniyede yanıt vermedi. Ödemeyi Kasa › Sorgula ile kontrol edin.');
    }
  }

  void _bitir(MaliSonuc s, String? m) {
    if (!mounted) return;
    setState(() {
      _sonuc = s;
      _mesaj = m;
    });
  }

  @override
  Widget build(BuildContext context) {
    final kalanSn = _bitis.difference(DateTime.now()).inSeconds.clamp(0, 90);
    final (ikon, renk, zemin, baslik) = switch (_sonuc) {
      null => (null, Renk.marka, Renk.markaAcik, 'Mali cihazda ödeme bekleniyor…'),
      MaliSonuc.basarili => (Icons.check_circle_rounded, Renk.basari, Renk.basariZemin, 'Ödeme başarılı'),
      MaliSonuc.red => (Icons.error_rounded, Renk.hata, Renk.hataZemin, 'Ödeme alınamadı'),
      MaliSonuc.gecikti => (Icons.schedule_rounded, Renk.uyari, Renk.uyariZemin, 'Mali cihaz yanıtı gecikti'),
    };
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Renk.yuzey,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 30, 28, 22),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(color: zemin, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: ikon == null
                    ? SizedBox(width: 44, height: 44, child: CircularProgressIndicator(strokeWidth: 4, color: renk))
                    : Icon(ikon, size: 52, color: renk),
              ),
              const SizedBox(height: 18),
              Text(baslik,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Renk.yazi)),
              const SizedBox(height: 8),
              Text(
                _sonuc == null
                    ? widget.aciklama
                    : _sonuc == MaliSonuc.basarili
                        ? 'Mali fiş kesildi.'
                        : (_sonuc == MaliSonuc.red ? '$_mesaj\nSatış iptal edildi, sepet duruyor.' : _mesaj ?? ''),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.4, color: _sonuc == MaliSonuc.red ? Renk.hata : Renk.ikinci),
              ),
              if (_sonuc == null) ...[
                const SizedBox(height: 14),
                Text('$kalanSn sn', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
              ],
              if (_sonuc == MaliSonuc.red || _sonuc == MaliSonuc.gecikti) ...[
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: renk),
                    onPressed: () => Navigator.of(context).pop((sonuc: _sonuc!, mesaj: _mesaj)),
                    child: const Text('Tamam', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
