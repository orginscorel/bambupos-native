// MÜŞTERİ EKRANI MONİTÖRÜ (2026-12-22): alt şerit simgesi + "Yerel çözünürlüğe ayarla".
// Windows müşteri monitörünü yanlış çözünürlükte sürüyorsa (Cofil: 1024×768, panel 16:9)
// kullanıcı TEK DÜĞMEYLE yalnız o monitörü yerel moda geçirir; 15 sn içinde "Koru"
// denmezse eski moda döner (Windows'un kendi davranışı gibi). ASLA kendiliğinden değişmez,
// kasa (birincil) monitörüne dokunulmaz.
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/ekran_bilgisi.dart';
import '../core/monitor_windows.dart';
import '../core/musteri_ekrani.dart';
import 'cerceve.dart' show SeritCihaz;
import '../app/hareket.dart' show pencereAc;

SeritCihaz? musteriMonitorOgesi(BuildContext context) {
  final me = MusteriEkrani.ornek;
  SeritCihaz olustur() {
    final m = me.monitor.value;
    if (m == null) return const SeritCihaz(ad: 'Müşteri ekranı', ikon: Icons.desktop_windows_outlined, balon: '');
    final oran = me.fizikselOran;
    final telafi = oran != null && (m.pikselOran / oran - 1).abs() > enBoyEsigi;
    return SeritCihaz(
      ad: 'Müşteri ekranı',
      ikon: Icons.desktop_windows_outlined,
      durum: m.yerelFarkli ? 'uyari' : 'iyi',
      balon: m.yerelFarkli ? 'Windows ${m.cozunurluk} sürüyor · yerel ${m.yerel}' : 'Monitör ${m.cozunurluk}',
      aciklama: 'Kasanın ikinci monitöründeki müşteri ekranı. Windows monitörü yerel çözünürlüğünden '
          'farklı (örn. 1024×768) sürerse görüntü yayvan ve bulanık olur. BamBumPOS en-boy oranını '
          'kendiliğinden düzeltir; en keskin görüntü için aşağıdaki düğmeyle monitörü yerel çözünürlüğe '
          'alabilirsiniz. Yalnız müşteri monitörü değişir, kasa ekranına dokunulmaz.',
      ayrintilar: [
        ('Windows çözünürlüğü', m.cozunurluk),
        if (m.boyutMetni.isNotEmpty) ('Monitör boyutu', m.boyutMetni),
        if (m.yerel.isNotEmpty) ('Yerel çözünürlük', m.yerel),
        if (m.ad.isNotEmpty) ('Monitör', m.ad),
        ('Ölçek', '%${(m.dpiOlcek * 100).round()}'),
        ('En-boy telafisi', telafi ? 'Açık' : 'Gerekmiyor'),
      ],
      eylem: m.yerelFarkli ? (ad: 'Yerel çözünürlüğe ayarla (${m.yerel})', bas: () => yerelCozunurlugeAyarla(context), kapat: true) : null,
    );
  }

  return SeritCihaz(ad: 'Müşteri ekranı', ikon: Icons.desktop_windows_outlined, balon: '', dinle: me.monitor, canli: olustur);
}

/// Onay → değiştir → 15 sn "Koru / Geri al".
Future<void> yerelCozunurlugeAyarla(BuildContext context) async {
  final me = MusteriEkrani.ornek;
  final m = me.monitor.value;
  if (m == null || !m.yerelFarkli || m.cihaz.isEmpty) return;
  final onay = await pencereAc<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Müşteri ekranı çözünürlüğü'),
      content: Text('Müşteri monitörü şu an ${m.cozunurluk} çalışıyor. Yerel çözünürlüğü ${m.yerel}.\n\n'
          'Yalnız müşteri monitörü ${m.yerel} yapılacak; kasa ekranı değişmez. Ekran birkaç saniye kararabilir. '
          'Görüntü düzgünse 15 saniye içinde "Koru"ya basın, basmazsanız eski ayara dönülür.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('${m.yerel} yap')),
      ],
    ),
  );
  if (onay != true || !context.mounted) return;
  final sonuc = MonitorWindows.coz(m.cihaz, m.yerelW, m.yerelH);
  if (sonuc != 0) {
    if (context.mounted) _bilgi(context, 'Değiştirilemedi', cdsMetni(sonuc));
    return;
  }
  await me.yenidenAc();
  if (!context.mounted) return;
  final koru = await pencereAc<bool>(context: context, barrierDismissible: false, builder: (_) => const _GeriSayim());
  if (koru != true) {
    MonitorWindows.coz(m.cihaz, m.pxW, m.pxH);
    await me.yenidenAc();
  }
}

void _bilgi(BuildContext context, String baslik, String metin) => pencereAc<void>(
      context: context,
      builder: (c) => AlertDialog(title: Text(baslik), content: Text(metin), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tamam'))]),
    );

class _GeriSayim extends StatefulWidget {
  const _GeriSayim();
  @override
  State<_GeriSayim> createState() => _GeriSayimState();
}

class _GeriSayimState extends State<_GeriSayim> {
  int _kalan = 15;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_kalan <= 1) {
        _t?.cancel();
        Navigator.pop(context, false);
        return;
      }
      setState(() => _kalan--);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Görüntü düzgün mü?'),
        content: Text('Müşteri ekranı yeni çözünürlükte. $_kalan saniye içinde onaylamazsanız eski ayara dönülür.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Geri al')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Koru')),
        ],
      );
}
