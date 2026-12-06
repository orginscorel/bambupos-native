// ÖZEL SİPARİŞ — hızlı satıştaki "Özel sipariş" paneli: yarın sonuna kadar teslim
// edilecek açık siparişler + gecikenler. "Kapora al" (tutar sorar) ve "Teslim et"
// (kalan varsa sepete ekler; yoksa doğrudan teslim edildi yapar). Sepete ekleme
// hızlı satış ekranında yapılır; panel yalnız seçimi döndürür.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../hizli_satis/hs_modeller.dart' show hsKurusOku;
import '../hizli_satis/hs_ortak.dart';
import '../ortak.dart';
import 'os_api.dart';
import 'os_form.dart';
import 'os_kart.dart';

/// [tur]: 'kapora' | 'kalan' (sepete eklenecek satır) · 'liste' (Özel siparişler ekranına git).
typedef OsPanelSonuc = ({String tur, OzelSiparis? siparis, int tutar});

Future<OsPanelSonuc?> osPanelPenceresi(
  BuildContext context, {
  required OsApi api,
  ({OsOzet ozet, List<OzelSiparis> yakin})? ilk,
  Set<int> sepette = const {},
  ValueChanged<OsOzet>? ozetDegisti,
}) =>
    hsPencere<OsPanelSonuc>(
      context,
      baslik: 'Özel siparişler · yakın teslimler',
      genislik: HsBoy.lg,
      govde: (_) => _OsPanel(api: api, ilk: ilk, sepette: sepette, ozetDegisti: ozetDegisti),
    );

class _OsPanel extends StatefulWidget {
  const _OsPanel({required this.api, required this.ilk, required this.sepette, this.ozetDegisti});
  final OsApi api;
  final ({OsOzet ozet, List<OzelSiparis> yakin})? ilk;
  final Set<int> sepette;
  final ValueChanged<OsOzet>? ozetDegisti;

  @override
  State<_OsPanel> createState() => _OsPanelState();
}

class _OsPanelState extends State<_OsPanel> {
  late OsOzet _ozet = widget.ilk?.ozet ?? osBosOzet;
  late List<OzelSiparis> _yakin = widget.ilk?.yakin ?? const [];
  late bool _yukleniyor = widget.ilk == null;
  String? _hata;
  final Set<int> _islemde = {};

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = await widget.api.ozet();
      if (!mounted) return;
      setState(() {
        _ozet = r.ozet;
        _yakin = r.yakin;
        _hata = null;
        _yukleniyor = false;
      });
      widget.ozetDegisti?.call(r.ozet);
    } on ApiHata catch (e) {
      if (mounted) {
        setState(() {
          _hata = e.mesaj;
          _yukleniyor = false;
        });
      }
    }
  }

  Future<void> _kapora(OzelSiparis s) async {
    final t = await osTutarSor(context, baslik: 'Kapora · #${s.no} ${s.musteriAd}', enCok: s.kalan, aciklama: 'Kalan ${para(s.kalan)} · tutar ${para(s.tutar)}');
    if (t == null || !mounted) return;
    Navigator.pop(context, (tur: 'kapora', siparis: s, tutar: t));
  }

  Future<void> _teslim(OzelSiparis s) async {
    if (s.kalan > 0) {
      Navigator.pop(context, (tur: 'kalan', siparis: s, tutar: s.kalan));
      return;
    }
    setState(() => _islemde.add(s.id));
    try {
      final y = await widget.api.durum(s.id, 'teslim');
      if (!mounted) return;
      context.bildir2('Sipariş #${y.no} teslim edildi', y.musteriAd);
      await _yukle();
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Teslim edilemedi', osHataMetni(e), hata: true);
    } finally {
      if (mounted) setState(() => _islemde.remove(s.id));
    }
  }

  Future<void> _yeni() async {
    final r = await osFormPenceresi(context, api: widget.api, kaporaAlani: true);
    if (r == null || !mounted) return;
    if (r.kapora > 0) {
      Navigator.pop(context, (tur: 'kapora', siparis: r.siparis, tutar: r.kapora));
      return;
    }
    context.bildir2('Özel sipariş #${r.siparis.no} kaydedildi', '${r.siparis.musteriAd} · ${r.siparis.teslimYazi}');
    unawaited(_yukle());
  }

  @override
  Widget build(BuildContext context) {
    Widget icerik;
    if (_yukleniyor) {
      icerik = const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
    } else if (_hata != null && _yakin.isEmpty) {
      icerik = Padding(padding: const EdgeInsets.all(8), child: hsUyari(_hata!));
    } else if (_yakin.isEmpty) {
      icerik = Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 8),
        child: Column(children: [
          Icon(Icons.cake_outlined, size: 36, color: Renk.soluk),
          const SizedBox(height: 8),
          Text('Bugün ve yarın teslim edilecek sipariş yok', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
        ]),
      );
    } else {
      icerik = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final s in _yakin) ...[
          OsKart(
            s: s,
            kisa: true,
            eylemler: widget.sepette.contains(s.id)
                ? [osRozet('Sepette', (Renk.markaAcik, Renk.marka, Renk.markaKenar), ikon: Icons.shopping_cart_outlined)]
                : [
                    osDugme('Kapora al', Icons.payments_outlined, s.kalan > 0 && !_islemde.contains(s.id) ? () => _kapora(s) : null),
                    osDugme(s.kalan > 0 ? 'Teslim et · ${para(s.kalan)}' : 'Teslim et', Icons.check_circle_outline_rounded,
                        _islemde.contains(s.id) ? null : () => _teslim(s),
                        ana: true, renk: Renk.basari),
                  ],
          ),
          const SizedBox(height: 10),
        ],
      ]);
    }
    return hsGovde(
      dolgu: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      icerik: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          osOzetCip('Geciken', _ozet.geciken, tehlike: true),
          osOzetCip('Bugün', _ozet.bugun),
          osOzetCip('Yarın', _ozet.yarin),
          osOzetCip('Hazır', _ozet.hazir),
        ]),
        const SizedBox(height: 12),
        icerik,
      ]),
      alt: [
        hsAltDugme('Tüm siparişler', () => Navigator.pop(context, (tur: 'liste', siparis: null, tutar: 0)), birincil: false, ikon: Icons.list_alt_rounded),
        hsAltDugme('Yeni özel sipariş', _yeni, ikon: Icons.add_rounded),
      ],
    );
  }
}

/// Tutar sor (boş başlar; 0 < tutar ≤ [enCok]).
Future<int?> osTutarSor(BuildContext context, {required String baslik, required int enCok, String? aciklama}) {
  final c = TextEditingController();
  return hsPencere<int>(
    context,
    baslik: baslik,
    genislik: HsBoy.sm + 40,
    govde: (ctx) => StatefulBuilder(builder: (ctx, yenile) {
      final t = hsKurusOku(c.text);
      final hata = t != null && t > enCok ? 'En çok ${para(enCok)} alınabilir.' : null;
      final gecerli = t != null && t > 0 && hata == null;
      void tamam() {
        if (gecerli) Navigator.pop(ctx, t);
      }

      return hsGovde(
        icerik: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (aciklama != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(aciklama, style: TextStyle(fontSize: 13, color: Renk.ikinci))),
          hsBuyukKutu(c, ipucu: '0,00', degis: (_) => yenile(() {}), gonder: (_) => tamam()),
          if (hata != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(hata, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.hata))),
        ]),
        alt: [
          hsAltDugme('Vazgeç', () => Navigator.pop(ctx), birincil: false),
          hsAltDugme('Sepete ekle', gecerli ? tamam : null, ikon: Icons.add_shopping_cart_rounded),
        ],
      );
    }),
  );
}
