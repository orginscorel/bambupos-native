// HIZLI SATIŞ — pencerelerin ortak parçaları (tuş takımı, bip, düğmeler).
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/ses.dart';

/// Okuma sesi: iyi = kısa onay, kötü = uyarı (web bip 1320/220 Hz).
void hsBip(bool iyi) {
  final win = !kIsWeb && Platform.isWindows;
  if (iyi) {
    HapticFeedback.selectionClick();
    if (win) BildirimSesi.onay();
  } else {
    HapticFeedback.heavyImpact();
    if (win) {
      BildirimSesi.bip();
    } else {
      SystemSound.play(SystemSoundType.alert);
    }
  }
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
                child: InkWell(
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
