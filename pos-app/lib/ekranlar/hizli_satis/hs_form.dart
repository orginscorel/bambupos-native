// HIZLI SATIŞ — pencere form parçaları (web .cs-*, .ind-*, .vr-*, .uf-*, .dr-*
// sınıflarının ölçüleri): giriş kutusu, seçim düğmesi, kenarlı küçük düğme,
// alan başlığı, kesik kenar. Pencere kabuğu hs_ortak.dart hsPencere/hsGovde.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../app/dokun.dart';

/// Dar (telefon) düzen mi — web `sm:` kırılımı (640 px).
bool hsDar(BuildContext c) => MediaQuery.sizeOf(c).width < 640;

/// Alan başlığı: koyu 13/w700 + isteğe bağlı soluk ek ("(isteğe bağlı)").
Widget hsAlanBasligi(String t, {String? ek, bool zorunlu = false}) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Text.rich(
    TextSpan(
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.yazi),
      children: [
        TextSpan(text: t),
        if (zorunlu) TextSpan(text: ' *', style: TextStyle(color: Renk.hata)),
        if (ek != null) TextSpan(text: ' $ek', style: TextStyle(fontWeight: FontWeight.w400, color: Renk.ikinci)),
      ],
    ),
  ),
);

/// Web düz giriş kutusu (`.cs-in`, `.vr-in`, `.uf-in` …): sabit yükseklik,
/// köşe [kose], 1 px kenar, odakta marka rengi.
Widget hsGiris(
  TextEditingController c, {
  double yukseklik = 46,
  double yaziBoyu = 14.5,
  FontWeight kalinlik = FontWeight.w400,
  double kose = 12,
  double kenar = 1,
  TextAlign hiza = TextAlign.start,
  String? ipucu,
  Widget? onEk,
  Widget? sonEk,
  TextInputType? tur,
  List<TextInputFormatter>? bicim,
  int? enCok,
  bool odak = false,
  bool etkin = true,
  bool buyukHarf = false,
  double harfAraligi = 0,
  FocusNode? odakDugumu,
  ValueChanged<String>? degis,
  ValueChanged<String>? gonder,
}) => Builder(
  builder: (ctx) {
    OutlineInputBorder k(Color r, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(kose), borderSide: BorderSide(color: r, width: w));
    return SizedBox(
      height: yukseklik,
      child: TextField(
        controller: c,
        focusNode: odakDugumu,
        autofocus: odak,
        enabled: etkin,
        maxLines: 1,
        textAlign: hiza,
        textAlignVertical: TextAlignVertical.center,
        keyboardType: tur,
        textCapitalization: buyukHarf ? TextCapitalization.characters : TextCapitalization.none,
        inputFormatters: [...?bicim, if (enCok != null) LengthLimitingTextInputFormatter(enCok)],
        style: TextStyle(fontSize: yaziBoyu, fontWeight: kalinlik, color: Renk.yazi, letterSpacing: harfAraligi, fontFeatures: const [FontFeature.tabularFigures()]),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Renk.yuzey,
          hintText: ipucu,
          hintStyle: TextStyle(fontSize: yaziBoyu, fontWeight: kalinlik, color: Renk.soluk.withValues(alpha: .75), letterSpacing: 0),
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: ((yukseklik - yaziBoyu * 1.5) / 2).clamp(0, 40).toDouble()),
          prefixIcon: onEk,
          prefixIconConstraints: const BoxConstraints(minWidth: 40),
          suffixIcon: sonEk,
          suffixIconConstraints: const BoxConstraints(minWidth: 40),
          border: k(Renk.cizgi, kenar),
          enabledBorder: k(Renk.cizgi, kenar),
          disabledBorder: k(Renk.cizgi, kenar),
          focusedBorder: k(Renk.marka, kenar < 1.5 ? 1.5 : kenar),
        ),
        onChanged: degis,
        onSubmitted: gonder,
      ),
    );
  },
);

/// Web seçim düğmesi (`.cs-sec`, `.ind-sec`, `.uf-sec` …): 2 px kenar,
/// seçiliyken marka kenarı + açık marka zemin.
Widget hsSecim({required Widget child, required bool secili, required VoidCallback bas, double yukseklik = 42, double kose = 10, double kenar = 2, EdgeInsets? dolgu}) => Builder(
  builder: (_) => Material(
    color: secili ? Renk.markaAcik : Renk.yuzey,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(kose),
      side: BorderSide(color: secili ? Renk.marka : Renk.cizgi, width: kenar),
    ),
    child: Dokun(
      borderRadius: BorderRadius.circular(kose),
      onTap: bas,
      child: Container(
        constraints: BoxConstraints(minHeight: yukseklik),
        padding: dolgu ?? const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        child: DefaultTextStyle.merge(
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: secili ? Renk.marka : Renk.yazi),
          child: IconTheme.merge(data: IconThemeData(color: secili ? Renk.marka : Renk.ikinci), child: child),
        ),
      ),
    ),
  ),
);

/// Web `.hs-mini`/`.cs-adet button` benzeri kenarlı küçük düğme.
Widget hsKenarliDugme({required Widget child, VoidCallback? bas, double yukseklik = 34, double? genislik, double kose = 9, Color? renk, Color? zemin, Color? kenar, EdgeInsets dolgu = const EdgeInsets.symmetric(horizontal: 9)}) =>
    Builder(
      builder: (_) => Opacity(
        opacity: bas == null ? .45 : 1,
        child: Material(
          color: zemin ?? Renk.yuzey,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kose), side: BorderSide(color: kenar ?? Renk.cizgi)),
          child: Dokun(
            borderRadius: BorderRadius.circular(kose),
            onTap: bas,
            child: Container(
              height: yukseklik,
              width: genislik,
              padding: genislik == null ? dolgu : EdgeInsets.zero,
              child: Align(
                widthFactor: genislik == null ? 1 : null,
                child: DefaultTextStyle.merge(
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: renk ?? Renk.yazi),
                  child: IconTheme.merge(data: IconThemeData(color: renk ?? Renk.yazi, size: 15), child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );

/// Kırmızı hata satırı (web `text-danger font-semibold`).
Widget hsHataYazi(String t) => Builder(
  builder: (_) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.hata)),
  ),
);

/// Kesik çizgili yuvarlak kenar (web `border-style: dashed`).
class HsKesikKenar extends StatelessWidget {
  const HsKesikKenar({super.key, required this.child, this.renk, this.kalinlik = 2, this.kose = 14, this.kesik = 6, this.bosluk = 4});
  final Widget child;
  final Color? renk;
  final double kalinlik;
  final double kose;
  final double kesik;
  final double bosluk;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _KesikBoya(renk ?? Renk.cizgi, kalinlik, kose, kesik, bosluk),
    child: child,
  );
}

class _KesikBoya extends CustomPainter {
  _KesikBoya(this.renk, this.kalinlik, this.kose, this.kesik, this.bosluk);
  final Color renk;
  final double kalinlik;
  final double kose;
  final double kesik;
  final double bosluk;

  @override
  void paint(Canvas canvas, Size size) {
    final y = kalinlik / 2;
    final yol = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(y, y, size.width - kalinlik, size.height - kalinlik), Radius.circular(kose)));
    final kalem = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = kalinlik;
    for (final m in yol.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + kesik), kalem);
        d += kesik + bosluk;
      }
    }
  }

  @override
  bool shouldRepaint(_KesikBoya e) => e.renk != renk || e.kalinlik != kalinlik || e.kose != kose;
}
