// HIZLI SATIŞ — pencerelerin ortak parçaları (tuş takımı, bip, düğmeler).
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../app/hareket.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/ses.dart';
import '../../app/dokun.dart';

/// Okuma sesi: iyi = kısa onay, kötü = uyarı (web bip 1320/220 Hz).
void hsBip(bool iyi) {
  if (iyi) {
    HapticFeedback.selectionClick();
  } else {
    HapticFeedback.heavyImpact();
  }
  if (!kIsWeb) BildirimSesi.okuma(iyi);
}

/// Metne tuş takımından bir tuş uygular (web tus(): 'sil', tek virgül, uzunluk sınırı).
String hsTusUygula(String metin, String t, {int enCok = 9}) {
  if (t == 'sil') return metin.isEmpty ? metin : metin.substring(0, metin.length - 1);
  if (t == 'C') return '';
  if (t == ',' && metin.contains(',')) return metin;
  if (metin.length >= enCok) return metin;
  return metin + t;
}

/// Büyük dokunmatik tuş takımı (7-8-9 / 4-5-6 / 1-2-3 / , 0 sil).
class HsTusTakimi extends StatelessWidget {
  const HsTusTakimi({super.key, required this.bas, this.tuslar = const ['7', '8', '9', '4', '5', '6', '1', '2', '3', ',', '0', 'sil'], this.yukseklik = 52});
  final void Function(String) bas;
  final List<String> tuslar;
  final double yukseklik;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, k) {
        final g = (k.maxWidth - 12) / 3;
        return Wrap(spacing: 6, runSpacing: 6, children: [
          for (final t in tuslar)
            SizedBox(
              width: g,
              height: yukseklik,
              child: Material(
                color: Renk.ic,
                borderRadius: BorderRadius.circular(10),
                child: Dokun(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => bas(t),
                  child: Center(
                    child: t == 'sil'
                        ? Icon(Icons.backspace_outlined, size: 20, color: Renk.ikinci)
                        : Text(t, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: Renk.yazi)),
                  ),
                ),
              ),
            ),
        ]);
      });
}

/// Pencerelerdeki büyük tutar göstergesi.
class HsTutarKutusu extends StatelessWidget {
  const HsTutarKutusu({super.key, required this.etiket, required this.deger, this.renk, this.buyuk = true});
  final String etiket;
  final String deger;
  final Color? renk;
  final bool buyuk;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Text(etiket, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.soluk)),
          const Spacer(),
          Text(deger, style: TextStyle(fontSize: buyuk ? 26 : 18, fontWeight: FontWeight.w800, color: renk ?? Renk.yazi)),
        ]),
      );
}

/// Alt çubuk düğmesi (dolu / ikincil).
Widget hsDugme(String etiket, VoidCallback? bas, {IconData? ikon, bool ikincil = false, Color? renk, double yukseklik = 48}) {
  final stil = ikincil
      ? OutlinedButton.styleFrom(minimumSize: Size(0, yukseklik), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)))
      : FilledButton.styleFrom(minimumSize: Size(0, yukseklik), backgroundColor: renk, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)));
  final yazi = Text(etiket, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800));
  if (ikincil) {
    return ikon == null ? OutlinedButton(style: stil, onPressed: bas, child: yazi) : OutlinedButton.icon(style: stil, onPressed: bas, icon: Icon(ikon, size: 18), label: yazi);
  }
  return ikon == null ? FilledButton(style: stil, onPressed: bas, child: yazi) : FilledButton.icon(style: stil, onPressed: bas, icon: Icon(ikon, size: 18), label: yazi);
}

/// Pencere içi hata / uyarı şeridi.
Widget hsUyari(String metin, {bool hata = true}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: (hata ? Renk.hata : const Color(0xFFD97706)).withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
      child: Text(metin, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: hata ? Renk.hata : const Color(0xFFB45309))),
    );

/// Basit metin kutusu (pencerelerde).
Widget hsKutu(TextEditingController c, String etiket,
        {TextInputType? tur, bool odak = false, ValueChanged<String>? gonder, ValueChanged<String>? degis, String? ipucu, int? enCok, bool gizli = false, String? sonEk, String? hata, bool etkin = true}) =>
    TextField(
      controller: c,
      autofocus: odak,
      keyboardType: tur,
      obscureText: gizli,
      maxLength: enCok,
      enabled: etkin,
      onSubmitted: gonder,
      onChanged: degis,
      decoration: InputDecoration(
        labelText: etiket,
        hintText: ipucu,
        isDense: true,
        counterText: '',
        suffixText: sonEk,
        errorText: hata,
        border: const OutlineInputBorder(),
      ),
    );

/// İki sütunlu pencere gövdesi (dar ekranda alt alta) + her zaman görünen alt çubuk.
/// Telefonda onay düğmesi kaydırma altında kalmasın.
Widget hsIkiSutun({required Widget sol, required Widget sag, required Widget alt}) => LayoutBuilder(builder: (_, k) {
      final genis = k.maxWidth >= 640;
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: genis
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: sol), const SizedBox(width: 16), Expanded(child: sag)])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 14), sag]),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
          child: alt,
        ),
      ]);
    });

/// Küçük kısayol düğmesi (banknot, ½ ⅓ ¼ …).
Widget hsCip({required Widget label, VoidCallback? onPressed}) => OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor: Renk.yazi,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      onPressed: onPressed,
      child: DefaultTextStyle.merge(style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14), child: label),
    );

/* ═════════ web BaseModal birebir (round 3) ═════════ */

/// Web BaseModal genişlikleri (1366 px ekranda ölçülen): sm / md / lg / xl.
abstract final class HsBoy {
  static const sm = 324.0;
  static const md = 432.0;
  static const lg = 567.0;
  static const xl = 756.0;
}

/// Web BaseModal: başlık (15 px kalın) + kapat, gövde, sağa yaslı alt düğmeler.
/// Telefonda (<640) alttan açılan sayfa (üst köşeler yuvarlak), en çok %90 yükseklik.
/// [ust]: web `ust` — pencere ortada değil üstte (ekran klavyesi için).
Future<T?> hsPencere<T>(
  BuildContext context, {
  required String baslik,
  double genislik = HsBoy.md,
  bool ust = false,
  bool kapatilabilir = true,
  required Widget Function(BuildContext) govde,
}) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: kapatilabilir,
      barrierLabel: baslik,
      barrierColor: const Color(0x8C0F172A),
      transitionDuration: Hareket.sure(const Duration(milliseconds: 140)),
      pageBuilder: (ctx, _, _) {
        final g = MediaQuery.sizeOf(ctx);
        final dar = g.width < 640;
        final kose = dar ? const BorderRadius.vertical(top: Radius.circular(14)) : BorderRadius.circular(14);
        final kutu = Material(
          color: Renk.yuzey,
          borderRadius: kose,
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 10, 10, 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
                child: Row(children: [
                  Expanded(child: Text(baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: dar ? 17 : 15, fontWeight: FontWeight.w700, color: Renk.yazi))),
                  if (kapatilabilir)
                    SizedBox(
                      width: 38,
                      height: 38,
                      child: IconButton(tooltip: 'Kapat', padding: EdgeInsets.zero, onPressed: () => Navigator.pop(ctx), icon: Icon(Icons.close_rounded, size: 20, color: Renk.soluk)),
                    ),
                ]),
              ),
              Flexible(child: govde(ctx)),
            ]),
          ),
        );
        final golgeli = DecoratedBox(
          decoration: BoxDecoration(borderRadius: kose, boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 30, spreadRadius: -8, offset: Offset(0, 10))]),
          child: kutu,
        );
        if (dar) {
          return Align(
            alignment: ust ? Alignment.topCenter : Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(top: ust ? 16 + MediaQuery.paddingOf(ctx).top : 0),
              child: ConstrainedBox(constraints: BoxConstraints(maxHeight: g.height * .9, maxWidth: g.width), child: golgeli),
            ),
          );
        }
        return Align(
          alignment: ust ? Alignment.topCenter : Alignment.center,
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, ust ? 27 : 24, 24, 24),
            child: ConstrainedBox(constraints: BoxConstraints(maxWidth: genislik, maxHeight: g.height * .9), child: golgeli),
          ),
        );
      },
      transitionBuilder: (_, a, _, c) => pencereGecisi(a, c, (a, c) => FadeTransition(opacity: a, child: c)),
    );

/// Pencere gövdesi: kayan içerik (web px-5 py-4) + kenarlıklı alt düğme çubuğu (sağa yaslı, sarmalı).
/// [altSatir]: alt düğmeler tek satırda (Row) — çocuklar Expanded olabilir.
Widget hsGovde({required Widget icerik, List<Widget> alt = const [], bool altSatir = false, EdgeInsets dolgu = const EdgeInsets.fromLTRB(20, 16, 20, 16)}) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(child: SingleChildScrollView(padding: dolgu, child: icerik)),
        if (alt.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
            child: altSatir
                ? Row(children: [for (final (i, w) in alt.indexed) ...[if (i > 0) const SizedBox(width: 8), w]])
                : Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: alt),
          ),
      ],
    );

/// Web BaseButton (md: 40 px, köşe 8). [birincil] dolu marka; değilse kenarlıklı.
Widget hsAltDugme(String etiket, VoidCallback? bas, {IconData? ikon, bool birincil = true, Color? renk, bool buyuk = false}) {
  final h = buyuk ? 44.0 : 40.0;
  final sekil = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  final icerik = Row(mainAxisSize: MainAxisSize.min, children: [
    if (ikon != null) ...[Icon(ikon, size: 16), const SizedBox(width: 6)],
    Text(etiket, style: TextStyle(fontSize: buyuk ? 15 : 14, fontWeight: FontWeight.w600)),
  ]);
  final pad = EdgeInsets.symmetric(horizontal: buyuk ? 20 : 16);
  if (!birincil) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, h),
        padding: pad,
        shape: sekil,
        foregroundColor: Renk.yazi,
        backgroundColor: Renk.yuzey,
        side: BorderSide(color: Renk.cizgiKoyu),
      ),
      onPressed: bas,
      child: icerik,
    );
  }
  return FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: Size(0, h),
      padding: pad,
      shape: sekil,
      backgroundColor: renk ?? Renk.marka,
      foregroundColor: Colors.white,
      disabledBackgroundColor: (renk ?? Renk.marka).withValues(alpha: .45),
      disabledForegroundColor: Colors.white,
    ),
    onPressed: bas,
    child: icerik,
  );
}

/// Web .hs-tus / .od-tuslar: kenarlıklı tuş ızgarası (3 sütun). Boş ('') tuş görünmez.
class HsTuslar extends StatelessWidget {
  const HsTuslar({super.key, required this.bas, this.tuslar = const ['7', '8', '9', '4', '5', '6', '1', '2', '3', ',', '0', 'sil'], this.yukseklik = 52, this.aralik = 8, this.kose = 12, this.yazi = 20, this.etkin = true});
  final void Function(String) bas;
  final List<String> tuslar;
  final double yukseklik;
  final double aralik;
  final double kose;
  final double yazi;
  final bool etkin;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: etkin ? 1 : .45,
        child: hsIzgara(sutun: 3, aralik: aralik, cocuklar: [
          for (final t in tuslar)
            SizedBox(
              height: yukseklik,
              child: t.isEmpty
                  ? null
                  : Material(
                      color: Renk.yuzey,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kose), side: BorderSide(color: Renk.cizgi)),
                      child: Dokun(
                        borderRadius: BorderRadius.circular(kose),
                        onTapDown: etkin ? (_) => bas(t) : null, // değdiği an işler
                        child: Center(
                          child: t == 'sil'
                              ? Icon(Icons.undo_rounded, size: 18, color: Renk.yazi)
                              : Text(t, style: TextStyle(fontSize: yazi, fontWeight: FontWeight.w700, color: Renk.yazi)),
                        ),
                      ),
                    ),
            ),
        ]),
      );
}

/// Eşit sütunlu ızgara (satır satır Row + Expanded). LayoutBuilder kullanmaz;
/// IntrinsicHeight içinde de çalışır.
Widget hsIzgara({required int sutun, double aralik = 6, required List<Widget> cocuklar, List<int>? oranlar}) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < cocuklar.length; i += sutun) ...[
          if (i > 0) SizedBox(height: aralik),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var j = 0; j < sutun; j++) ...[
              if (j > 0) SizedBox(width: aralik),
              Expanded(flex: oranlar?[j] ?? 1, child: i + j < cocuklar.length ? cocuklar[i + j] : const SizedBox.shrink()),
            ],
          ]),
        ],
      ],
    );

/// Web <kbd>: küçük kenarlıklı tuş adı.
Widget hsKbd(String t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(5), border: Border.all(color: Renk.cizgi)),
      child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Renk.yazi)),
    );

/// Web büyük tutar kutusu (.od-kutu / .tt-kutu / .pr-tutar): sağa yaslı rakam + birim.
Widget hsBuyukKutu(
  TextEditingController c, {
  FocusNode? odak,
  double yukseklik = 56,
  double yazi = 26,
  String birim = '₺',
  String? ipucu,
  String? onEk,
  bool vurgulu = false,
  bool etkin = true,
  bool ondalik = true,
  int enCok = 10,
  bool otomatikOdak = true,
  ValueChanged<String>? degis,
  ValueChanged<String>? gonder,
}) =>
    Opacity(
      opacity: etkin ? 1 : .5,
      child: Container(
        height: yukseklik,
        decoration: vurgulu
            ? BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Renk.marka.withValues(alpha: .15), spreadRadius: 4)])
            : null,
        child: TextField(
          controller: c,
          focusNode: odak,
          autofocus: otomatikOdak,
          enabled: etkin,
          keyboardType: TextInputType.numberWithOptions(decimal: ondalik),
          inputFormatters: [FilteringTextInputFormatter.allow(ondalik ? RegExp(r'[0-9.,]') : RegExp(r'[0-9]')), LengthLimitingTextInputFormatter(enCok)],
          textAlign: TextAlign.right,
          textAlignVertical: TextAlignVertical.center,
          expands: true,
          maxLines: null,
          style: TextStyle(fontSize: yazi, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()]),
          onChanged: degis,
          onSubmitted: gonder,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Renk.yuzey,
            hintText: ipucu,
            hintStyle: TextStyle(color: Renk.soluk.withValues(alpha: .6), fontWeight: FontWeight.w800, fontSize: yazi),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
            prefixIcon: onEk == null ? null : Padding(padding: const EdgeInsets.only(left: 14, right: 4), child: Text(onEk, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.soluk))),
            prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
            suffixIcon: Padding(padding: const EdgeInsets.only(left: 6, right: 14), child: Text(birim, style: TextStyle(fontSize: birim == '₺' ? 18 : 15, fontWeight: FontWeight.w700, color: Renk.soluk))),
            suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: vurgulu ? Renk.marka : Renk.cizgi, width: 2)),
            disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi, width: 2)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.marka, width: 2)),
          ),
        ),
      ),
    );

/// Web .tt-cipler / .hs-cip seçim çipi (40 px, köşe 10, 1.5 px kenar; seçili marka).
Widget hsSecCip({required Widget child, required bool secili, VoidCallback? bas, bool kesikli = false, double minGenislik = 58, double yukseklik = 40, String? ipucu}) {
  final r = BorderRadius.circular(10);
  final w = Material(
    color: secili ? Renk.markaAcik : Renk.yuzey,
    shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: secili ? Renk.marka : Renk.cizgi, width: 1.5)),
    child: Dokun(
      borderRadius: r,
      onTap: bas,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: minGenislik, minHeight: yukseklik),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          child: Center(
            widthFactor: 1,
            child: DefaultTextStyle.merge(
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: secili ? Renk.marka : (kesikli ? Renk.soluk : Renk.yazi), fontFeatures: const [FontFeature.tabularFigures()]),
              child: IconTheme.merge(data: IconThemeData(color: secili ? Renk.marka : (kesikli ? Renk.soluk : Renk.yazi)), child: child),
            ),
          ),
        ),
      ),
    ),
  );
  return ipucu == null || ipucu.isEmpty ? w : Tooltip(message: ipucu, child: w);
}
