import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/hareket.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../../core/durum.dart';
import '../../core/tema.dart';
import '../../ortak/gorev_foto.dart';
import '../../ortak/ortak.dart';

/// FATURA BELGELERİ: GET /api/v1/tedarik/belge/{id} (oturum çerezli).
/// Görseller küçük resim → tam ekran yakınlaştırılabilir görüntüleyici
/// (görev fotoğraflarıyla aynı). PDF/XML → geçici klasöre indirilip
/// cihazın belge görüntüleyicisiyle açılır.
class BelgeSeridi extends StatelessWidget {
  const BelgeSeridi({super.key, required this.belgeler});
  final List<Map<String, dynamic>> belgeler;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final gorseller = belgeler.where((b) => b.b('gorsel')).toList();
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final b in belgeler)
        if (b.b('gorsel'))
          Basilir(
            onTap: () => fotoBuyut(context, gorseller, gorseller.indexOf(b)),
            etiket: '${b.s('ad', 'Belge')}, büyüt',
            child: Container(
              width: 96,
              height: 116,
              decoration: BoxDecoration(borderRadius: Marka.yaricap, border: Border.all(color: r.kenar)),
              clipBehavior: Clip.antiAlias,
              child: Stack(fit: StackFit.expand, children: [
                KorumaliFoto(url: b.s('url'), boyut: 96),
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(6)),
                    child: const Icon(Icons.zoom_in_rounded, size: 16, color: Colors.white),
                  ),
                ),
              ]),
            ),
          )
        else
          _DosyaKutusu(b),
    ]);
  }
}

class _DosyaKutusu extends StatefulWidget {
  const _DosyaKutusu(this.b);
  final Map<String, dynamic> b;
  @override
  State<_DosyaKutusu> createState() => _DosyaKutusuState();
}

class _DosyaKutusuState extends State<_DosyaKutusu> {
  bool _mesgul = false;

  Future<void> _ac() async {
    setState(() => _mesgul = true);
    try {
      await belgeAc(widget.b);
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final b = widget.b;
    final pdf = b.s('mime').contains('pdf') || b.s('ad').toLowerCase().endsWith('.pdf');
    return Basilir(
      onTap: _mesgul ? null : _ac,
      etiket: '${b.s('ad', 'Belge')}, dosyayı aç',
      child: Container(
        width: 96,
        height: 116,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: r.ic, borderRadius: Marka.yaricap, border: Border.all(color: r.kenar)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (_mesgul)
            const Yukleyici(boyut: 26)
          else
            Icon(pdf ? Icons.picture_as_pdf_rounded : Icons.description_rounded, size: 32, color: pdf ? r.eksi : r.birincil),
          const SizedBox(height: 6),
          Text(b.s('ad', pdf ? 'PDF' : 'Belge'), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: r.metin, height: 1.2)),
          const SizedBox(height: 2),
          Text('Dosyayı aç', style: TextStyle(fontSize: 10.5, color: r.birincil, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

/// Belgeyi indirip cihazda açar. Hata olursa kısa bildirim.
Future<void> belgeAc(Map<String, dynamic> b) async {
  if (kIsWeb) {
    bildir('Belge bu önizlemede açılamaz', mesaj: 'Telefondaki uygulamada açılır.', tur: BildirimTur.bilgi);
    return;
  }
  try {
    final bayt = await Uyg.api.indir(b.s('url'), kabul: '*/*');
    final dizin = Directory('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}belgeler');
    if (!dizin.existsSync()) dizin.createSync(recursive: true);
    var ad = b.s('ad', 'belge-${b.i('id')}').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (!ad.contains('.')) ad += b.s('mime').contains('pdf') ? '.pdf' : b.s('mime').contains('xml') ? '.xml' : '';
    final f = File('${dizin.path}${Platform.pathSeparator}${b.i('id')}-$ad');
    await f.writeAsBytes(bayt, flush: true);
    final s = await OpenFilex.open(f.path, type: b.s('mime').isEmpty ? null : b.s('mime'));
    if (s.type == ResultType.noAppToOpen) {
      bildir('Bu dosyayı açacak uygulama yok', mesaj: 'Cihaza bir PDF görüntüleyici kurun.', tur: BildirimTur.uyari);
    } else if (s.type != ResultType.done) {
      bildir('Belge açılamadı', mesaj: s.message, tur: BildirimTur.hata);
    }
  } on ApiHata catch (e) {
    bildir('Belge indirilemedi', mesaj: e.kod == null ? 'Bağlantınızı kontrol edin.' : e.mesaj, tur: BildirimTur.hata);
  } catch (_) {
    bildir('Belge açılamadı', mesaj: 'Dosya cihaza kaydedilemedi.', tur: BildirimTur.hata);
  }
}

/// Boyut yazısı: 1.2 MB / 340 KB
String boyutYaz(int bayt) => bayt >= 1024 * 1024 ? '${Bicim.ondalik(bayt / 1024 / 1024)} MB' : '${(bayt / 1024).ceil()} KB';
