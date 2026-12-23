// ÖZEL SİPARİŞ — kart ve küçük parçalar (liste ekranı + hızlı satış paneli ortak).
import 'package:flutter/material.dart';

import '../../app/tema.dart';
import '../../core/bicim.dart';
import 'os_api.dart';
import '../../app/dokun.dart';

/// Durum → (zemin, yazı, kenar).
(Color, Color, Color) osDurumRenk(String d) => switch (d) {
      'hazirlaniyor' => (Renk.uyariZemin, Renk.uyari, Renk.uyariKenar),
      'hazir' => (Renk.basariZemin, Renk.basari, Renk.basariKenar),
      'teslim' => (Renk.ic, Renk.soluk, Renk.cizgi),
      'iptal' => (Renk.hataZemin, Renk.hata, Renk.hataKenar),
      _ => (Renk.bilgiZemin, Renk.bilgi, Renk.bilgiKenar),
    };

Widget osRozet(String yazi, (Color, Color, Color) r, {IconData? ikon}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: r.$1, border: Border.all(color: r.$3), borderRadius: BorderRadius.circular(7)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        ikon == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(right: 4), child: Icon(ikon, size: 12, color: r.$2)),
        Text(yazi, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: r.$2)),
      ]),
    );

/// Sıradaki durum düğmesinin yazısı.
String osIlerletYazi(String sonraki) => switch (sonraki) {
      'hazirlaniyor' => 'Hazırlanıyor',
      'hazir' => 'Hazır',
      'teslim' => 'Teslim edildi',
      _ => sonraki,
    };

/// Kart: #no · durum, müşteri + telefon, teslim yazısı (gecikmişse kırmızı), ürün,
/// kişi sayısı, pasta yazısı (tırnak içinde), not, tutar / ödenen / kalan, eylemler.
class OsKart extends StatelessWidget {
  const OsKart({super.key, required this.s, this.durumAd, this.eylemler = const [], this.kisa = false});
  final OzelSiparis s;
  final String? durumAd;
  final List<Widget> eylemler;

  /// Hızlı satış panelinde: not ve adres gizli.
  final bool kisa;

  @override
  Widget build(BuildContext context) {
    final gec = s.gecikti && !s.kapali;
    final kenar = gec ? Renk.hataKenar : Renk.cizgi;
    final ikinci = TextStyle(fontSize: 12.5, color: Renk.ikinci);
    return Container(
      decoration: BoxDecoration(
        color: Renk.yuzey,
        border: Border.all(color: kenar, width: gec ? 1.5 : 1),
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(6)),
            child: Text('#${s.no}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Renk.marka, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
          const SizedBox(width: 8),
          // Dar kartta telefon ada sığmazsa alt satıra iner (kesilmesin).
          Expanded(
            child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(s.musteriAd, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Renk.yazi)),
              s.telefon.isEmpty ? const SizedBox.shrink() : Text(s.telefon, maxLines: 1, style: ikinci),
            ]),
          ),
          const SizedBox(width: 6),
          osRozet(durumAd ?? s.durumAd, osDurumRenk(s.durum)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(gec ? Icons.alarm_rounded : Icons.schedule_rounded, size: 15, color: gec ? Renk.hata : Renk.marka),
            const SizedBox(width: 4),
            Text(s.teslimYazi, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: gec ? Renk.hata : Renk.yazi)),
            gec
                ? Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text('Gecikti', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Renk.hata)),
                  )
                : const SizedBox.shrink(),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(s.teslimSekli == 'adres' ? Icons.local_shipping_outlined : Icons.storefront_outlined, size: 14, color: Renk.soluk),
            const SizedBox(width: 4),
            Text(s.teslimSekli == 'adres' ? 'Adrese teslim' : 'Gel-al', style: ikinci),
          ]),
        ]),
        if (!kisa && s.teslimSekli == 'adres' && s.adres.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(s.adres, maxLines: 2, overflow: TextOverflow.ellipsis, style: ikinci),
        ],
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: s.urun, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
            if (s.kisiSayisi != null) TextSpan(text: ' · ${s.kisiSayisi} kişilik', style: ikinci),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (s.pastaYazisi.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Renk.markaAcik,
              borderRadius: BorderRadius.circular(8),
              border: Border(left: BorderSide(color: Renk.marka, width: 3)),
            ),
            child: Text('“${s.pastaYazisi}”',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, fontStyle: FontStyle.italic, color: Renk.marka)),
          ),
        ],
        if (!kisa && s.not.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.sticky_note_2_outlined, size: 14, color: Renk.soluk)),
            const SizedBox(width: 5),
            Expanded(child: Text(s.not, maxLines: 3, overflow: TextOverflow.ellipsis, style: ikinci)),
          ]),
        ],
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(9)),
          child: Row(children: [
            _tutar('Tutar', s.tutar, Renk.yazi),
            _tutar('Ödenen', s.odenen, s.odenen > 0 ? Renk.basari : Renk.soluk),
            _tutar('Kalan', s.kalan, s.kalan > 0 && !s.kapali ? Renk.uyari : Renk.soluk),
          ]),
        ),
        if (eylemler.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.end, children: eylemler),
        ],
      ]),
    );
  }

  Widget _tutar(String ad, int minor, Color renk) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(ad, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Renk.soluk)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(para(minor), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: renk, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ]),
      );
}

/// Kart eylem düğmesi (34 px).
Widget osDugme(String etiket, IconData ikon, VoidCallback? bas, {bool ana = false, Color? renk}) {
  final r = renk ?? (ana ? Renk.marka : Renk.yazi);
  final sekil = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  final icerik = Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(ikon, size: 15),
    const SizedBox(width: 5),
    Text(etiket, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
  ]);
  if (ana) {
    return FilledButton(
      onPressed: bas,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        backgroundColor: r,
        foregroundColor: Colors.white,
        shape: sekil,
      ),
      child: icerik,
    );
  }
  return OutlinedButton(
    onPressed: bas,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 34),
      padding: const EdgeInsets.symmetric(horizontal: 11),
      foregroundColor: r,
      backgroundColor: Renk.yuzey,
      side: BorderSide(color: renk == null ? Renk.cizgi : r.withValues(alpha: .4)),
      shape: sekil,
    ),
    child: icerik,
  );
}

/// Özet çipi: "Geciken 2" (kırmızı) / "Bugün 3" …
Widget osOzetCip(String ad, int n, {bool tehlike = false, bool secili = false, VoidCallback? bas}) {
  final etkin = tehlike && n > 0;
  final zemin = etkin ? Renk.hataZemin : (secili ? Renk.markaAcik : Renk.yuzey);
  final renk = etkin ? Renk.hata : (secili ? Renk.marka : Renk.yazi);
  final kenar = etkin ? Renk.hataKenar : (secili ? Renk.marka : Renk.cizgi);
  return Material(
    color: zemin,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: kenar)),
    child: Dokun(
      borderRadius: BorderRadius.circular(10),
      onTap: bas,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(ad, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: renk)),
          const SizedBox(width: 6),
          Text('$n', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: renk, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
    ),
  );
}
