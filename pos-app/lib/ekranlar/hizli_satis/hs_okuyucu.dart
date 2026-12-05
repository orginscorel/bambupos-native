// BARKOD OKUYUCU test penceresi — web Index.vue "okp" birebir. Okuyucu bilgisayara
// klavye gibi bağlanır; hızlı tuş dizisi (≥ 6 karakter, tuş arası ort. < 35 ms)
// + Enter okuyucu okutması sayılır. Pencere açıkken okutulan ürün sepete EKLENMEZ;
// tuşları pencere kendisi yakalar (ekranın genel dinleyicisi pencere üstteyken susar).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import 'hs_ortak.dart';

/// Web okuyucuOnce: "az önce" / "5 dk önce" / "2 sa önce" / tarih.
String hsOkuyucuOnce(DateTime? son, [DateTime? simdi]) {
  if (son == null) return 'henüz okutma yok';
  final dk = (simdi ?? DateTime.now()).difference(son).inMinutes;
  if (dk < 1) return 'az önce';
  if (dk < 60) return '$dk dk önce';
  if (dk < 1440) return '${dk ~/ 60} sa önce';
  String iki(int n) => n.toString().padLeft(2, '0');
  return '${iki(son.day)}.${iki(son.month)}.${son.year} ${iki(son.hour)}:${iki(son.minute)}';
}

/// Durum: 'aktif' (son 30 dk içinde okutma) | 'bekliyor' | 'yok'.
String hsOkuyucuDurum(DateTime? son, [DateTime? simdi]) {
  if (son == null) return 'yok';
  return (simdi ?? DateTime.now()).difference(son).inMinutes < 30 ? 'aktif' : 'bekliyor';
}

/// [okundu]: pencere açıkken okuyucuyla okutulan kod (ekran okuyucu durumunu günceller,
/// sunucuya bildirir). [sonKod] / [oturumOkutma]: web okuyucu.sonKod / okuyucu.oturum.
Future<void> hsOkuyucuPenceresi(BuildContext context, {required DateTime? sonOkutma, String? sonKod, int oturumOkutma = 0, ValueChanged<String>? okundu}) =>
    hsPencere<void>(
      context,
      baslik: 'Barkod okuyucu',
      genislik: HsBoy.md,
      ust: true,
      govde: (_) => _Okuyucu(son: sonOkutma, sonKod: sonKod, oturum: oturumOkutma, okundu: okundu),
    );

class _Okuyucu extends StatefulWidget {
  const _Okuyucu({required this.son, this.sonKod, required this.oturum, this.okundu});
  final DateTime? son;
  final String? sonKod;
  final int oturum;
  final ValueChanged<String>? okundu;

  @override
  State<_Okuyucu> createState() => _OkuyucuState();
}

class _OkuyucuState extends State<_Okuyucu> {
  final _tampon = StringBuffer();
  Duration? _ilk;
  Duration? _sonTus;
  String? _testKod;
  late int _oturum = widget.oturum;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_tus);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_tus);
    super.dispose();
  }

  bool _tus(KeyEvent e) {
    if (e is KeyUpEvent || !mounted) return false;
    final t = e.timeStamp;
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final kod = _tampon.toString();
      final ort = kod.length > 1 && _ilk != null && _sonTus != null ? (_sonTus! - _ilk!).inMicroseconds / 1000 / (kod.length - 1) : 999.0;
      _tampon.clear();
      if (kod.length >= 6 && ort < 35) {
        setState(() {
          _testKod = kod;
          _oturum++;
        });
        widget.okundu?.call(kod);
        return true;
      }
      return false;
    }
    final ch = e.character;
    if (ch != null && ch.length == 1 && ch.codeUnitAt(0) >= 32) {
      if (_sonTus == null || (t - _sonTus!).inMilliseconds > 80) {
        _tampon.clear();
        _ilk = t;
      }
      _tampon.write(ch);
      _sonTus = t;
      return true; // pencere açıkken okutma sepete gitmesin
    }
    return false;
  }

  Widget _kod(String s, Color renk) => Text(s, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: .4, color: renk, fontFeatures: const [FontFeature.tabularFigures()]));

  @override
  Widget build(BuildContext context) {
    final ok = _testKod != null;
    final durum = ok ? 'aktif' : hsOkuyucuDurum(widget.son);
    final (zemin, kenar, renk) = switch (durum) {
      'aktif' => (const Color(0xFFECFDF3), const Color(0xFFABEFC6), const Color(0xFF067647)),
      'bekliyor' => (const Color(0xFFFFFAEB), const Color(0xFFFEDF89), const Color(0xFFB54708)),
      _ => (Renk.ic, Renk.cizgi, Renk.yazi),
    };
    final alt = durum == 'yok' ? Renk.ikinci : renk;
    final baslik = ok
        ? 'Okuyucu çalışıyor'
        : switch (durum) {
            'aktif' => 'Okuyucu aktif',
            'bekliyor' => 'Son 30 dakikada okutma yok',
            _ => 'Bu kasada henüz okutma algılanmadı',
          };
    return hsGovde(
      icerik: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(12), border: Border.all(color: kenar)),
          child: Row(children: [
            Icon(Icons.qr_code_scanner_rounded, size: 28, color: renk),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(baslik, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: renk))),
                  if (ok) ...[const SizedBox(width: 4), Icon(Icons.check_rounded, size: 17, color: renk)],
                ]),
                if (ok)
                  Row(children: [Text('Okunan: ', style: TextStyle(fontSize: 12.5, color: alt)), _kod(_testKod!, alt)])
                else
                  Wrap(children: [
                    Text('Son okutma: ${hsOkuyucuOnce(widget.son)}', style: TextStyle(fontSize: 12.5, color: alt)),
                    if (widget.sonKod != null && widget.sonKod!.isNotEmpty) ...[Text(' · ', style: TextStyle(fontSize: 12.5, color: alt)), _kod(widget.sonKod!, alt)],
                  ]),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        _KesikliKutu(
          renk: ok ? const Color(0xFFABEFC6) : Renk.cizgiKoyu,
          kesikli: !ok,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
            child: Column(children: [
              Text(ok ? 'Okuyucu bağlı ve okuyor.' : 'Test için şimdi okuyucuyla herhangi bir barkod okutun.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Renk.yazi)),
              const SizedBox(height: 3),
              Text(
                ok ? 'Durum işletme yönetimi › Cihazlar › Barkod okuyucular ekranına da bildirildi.' : 'Bu pencere açıkken okutulan ürün sepete eklenmez.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Renk.ikinci),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'USB / Bluetooth okuyucu cihaza klavye gibi bağlanır; uygulama "takılı mı" bilgisini doğrudan okuyamaz. '
          'Okuyucunun hızlı tuş dizisi algılandığında okuyucu aktif sayılır. Okutma algılanmıyorsa kabloyu / Bluetooth '
          'eşleşmesini ve okuyucunun "Enter" (CR) son ekini kontrol edin.',
          style: TextStyle(fontSize: 12, height: 1.45, color: Renk.ikinci),
        ),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Bu oturumda okutma: '),
            TextSpan(text: '$_oturum', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi)),
          ]),
          style: TextStyle(fontSize: 12, color: Renk.ikinci),
        ),
      ]),
    );
  }
}

/// 2 px kesikli (ya da düz) kenarlı, köşesi 12 kutu (web .okp-test).
class _KesikliKutu extends StatelessWidget {
  const _KesikliKutu({required this.child, required this.renk, this.kesikli = true});
  final Widget child;
  final Color renk;
  final bool kesikli;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _Kesikli(renk, kesikli), child: child);
}

class _Kesikli extends CustomPainter {
  _Kesikli(this.renk, this.kesikli);
  final Color renk;
  final bool kesikli;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final yol = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)).deflate(1));
    if (!kesikli) {
      canvas.drawPath(yol, p);
      return;
    }
    for (final m in yol.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, d + 6), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Kesikli o) => o.renk != renk || o.kesikli != kesikli;
}
