// ÖZEL SİPARİŞLER (pastane) — liste ekranı. Yalnız işletme türü yeteneği
// `ozel_siparis` açıkken menüde görünür (kabuk.dart ekranGorunur).
// Uçlar: GET/POST /api/v1/ozel-siparisler* (os_api.dart).
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../ortak.dart';
import 'os_api.dart';
import 'os_form.dart';
import 'os_kart.dart';
import '../../app/dokun.dart';

class OzelSiparisEkrani extends StatefulWidget {
  const OzelSiparisEkrani({super.key});

  @override
  State<OzelSiparisEkrani> createState() => _OzelSiparisEkraniState();
}

const _sekmeler = [('aktif', 'Yaklaşan'), ('bugun', 'Bugün'), ('yarin', 'Yarın'), ('gecmis', 'Geçmiş')];

class _OzelSiparisEkraniState extends State<OzelSiparisEkrani> {
  late final OsApi _api = OsApi(context.durum.api);
  final _ara = TextEditingController();
  String _kapsam = 'aktif';
  OsListe? _liste;
  bool _yukleniyor = true;
  String? _hata;
  final Set<int> _islemde = {};
  Timer? _araZaman;
  Timer? _yenileZaman;
  int _istek = 0;

  @override
  void initState() {
    super.initState();
    _yukle();
    _yenileZaman = Timer.periodic(const Duration(seconds: 60), (_) => _yukle(sessiz: true));
  }

  @override
  void dispose() {
    _araZaman?.cancel();
    _yenileZaman?.cancel();
    _ara.dispose();
    super.dispose();
  }

  Future<void> _yukle({bool sessiz = false}) async {
    final no = ++_istek;
    if (!sessiz) setState(() => _yukleniyor = _liste == null);
    try {
      final l = await _api.liste(kapsam: _kapsam, q: _ara.text);
      if (!mounted || no != _istek) return;
      setState(() {
        _liste = l;
        _hata = null;
        _yukleniyor = false;
      });
    } on ApiHata catch (e) {
      if (!mounted || no != _istek) return;
      setState(() {
        _yukleniyor = false;
        if (!sessiz || _liste == null) _hata = e.mesaj;
      });
    }
  }

  void _kapsamSec(String k) {
    if (k == _kapsam) return;
    setState(() => _kapsam = k);
    _yukle();
  }

  void _aramaDegisti(String _) {
    _araZaman?.cancel();
    _araZaman = Timer(const Duration(milliseconds: 350), _yukle);
  }

  void _guncelle(OzelSiparis s) {
    final l = _liste;
    if (l == null) return;
    final i = l.siparisler.indexWhere((x) => x.id == s.id);
    if (i >= 0) setState(() => l.siparisler[i] = s);
  }

  Future<void> _durum(OzelSiparis s, String durum) async {
    if (durum == 'iptal' &&
        !await onayla(context, 'Sipariş #${s.no} iptal edilsin mi?', '${s.musteriAd} · ${s.urun}\nBu işlem geri alınamaz.', onay: 'İptal et', tehlikeli: true)) {
      return;
    }
    if (!mounted) return;
    setState(() => _islemde.add(s.id));
    try {
      final y = await _api.durum(s.id, durum);
      if (!mounted) return;
      _guncelle(y);
      context.bildir2('Sipariş #${y.no}', y.durumAd);
      unawaited(_yukle(sessiz: true));
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Durum değiştirilemedi', osHataMetni(e), hata: true);
    } finally {
      if (mounted) setState(() => _islemde.remove(s.id));
    }
  }

  Future<void> _form([OzelSiparis? s]) async {
    final r = await osFormPenceresi(context, api: _api, siparis: s);
    if (r == null || !mounted) return;
    context.bildir2(s == null ? 'Özel sipariş #${r.siparis.no} kaydedildi' : 'Sipariş #${r.siparis.no} güncellendi', '${r.siparis.musteriAd} · ${r.siparis.teslimYazi}');
    _guncelle(r.siparis);
    unawaited(_yukle(sessiz: true));
  }

  List<Widget> _eylemler(OzelSiparis s, bool yazabilir) {
    if (!yazabilir || s.kapali) return const [];
    final bekle = _islemde.contains(s.id);
    final sonraki = s.sonrakiDurum;
    return [
      osDugme('İptal', Icons.close_rounded, bekle ? null : () => _durum(s, 'iptal'), renk: Renk.hata),
      osDugme('Düzenle', Icons.edit_outlined, bekle ? null : () => _form(s)),
      sonraki == null
          ? const SizedBox.shrink()
          : osDugme(osIlerletYazi(sonraki), sonraki == 'teslim' ? Icons.check_circle_outline_rounded : Icons.arrow_forward_rounded,
              bekle ? null : () => _durum(s, sonraki),
              ana: true, renk: sonraki == 'teslim' ? Renk.basari : null),
    ];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, k) {
        final genis = k.maxWidth >= 760;
        final l = _liste;
        final oz = l?.ozet ?? osBosOzet;
        final yazabilir = l?.yazabilir ?? false;
        final yatay = genis ? 18.0 : 12.0;
        final yeni = FilledButton.icon(
          onPressed: yazabilir ? () => _form() : null,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(genis ? 'Yeni özel sipariş' : 'Yeni', style: const TextStyle(fontWeight: FontWeight.w700)),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 40), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        );
        final arama = SizedBox(
          height: 38,
          width: genis ? 260 : null,
          child: TextField(
            controller: _ara,
            onChanged: _aramaDegisti,
            style: const TextStyle(fontSize: 13.5),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Müşteri, telefon, ürün, #no',
              hintStyle: TextStyle(fontSize: 13.5, color: Renk.soluk),
              prefixIcon: Icon(Icons.search_rounded, size: 17, color: Renk.soluk),
              prefixIconConstraints: const BoxConstraints(minWidth: 34),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              filled: true,
              fillColor: Renk.yuzey,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: Renk.cizgi)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: Renk.cizgi)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: Renk.marka)),
            ),
          ),
        );
        final sekmeler = SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(color: Renk.yuzey, border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(9)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final (k, ad) in _sekmeler)
                Material(
                  color: k == _kapsam ? Renk.markaAcik : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  child: Dokun(
                    borderRadius: BorderRadius.circular(7),
                    onTap: () => _kapsamSec(k),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      child: Text(ad, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: k == _kapsam ? Renk.marka : Renk.ikinci)),
                    ),
                  ),
                ),
            ]),
          ),
        );
        final ozet = Wrap(spacing: 8, runSpacing: 8, children: [
          osOzetCip('Geciken', oz.geciken, tehlike: true, bas: () => _kapsamSec('aktif')),
          osOzetCip('Bugün', oz.bugun, secili: _kapsam == 'bugun', bas: () => _kapsamSec('bugun')),
          osOzetCip('Yarın', oz.yarin, secili: _kapsam == 'yarin', bas: () => _kapsamSec('yarin')),
          osOzetCip('Hazır', oz.hazir, bas: () => _kapsamSec('aktif')),
        ]);
        final bas = Container(
          padding: EdgeInsets.fromLTRB(yatay, 14, yatay, 12),
          decoration: BoxDecoration(color: Renk.yuzey, border: Border(bottom: BorderSide(color: Renk.cizgi))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.cake_outlined, size: 22, color: Renk.marka),
              const SizedBox(width: 8),
              Expanded(child: Text('Özel siparişler', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.yazi))),
              IconButton(tooltip: 'Yenile', onPressed: _yukle, icon: Icon(Icons.refresh_rounded, color: Renk.ikinci)),
              const SizedBox(width: 4),
              yeni,
            ]),
            const SizedBox(height: 10),
            ozet,
            const SizedBox(height: 10),
            genis
                ? Row(children: [sekmeler, const Spacer(), arama])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sekmeler, const SizedBox(height: 8), arama]),
          ]),
        );
        Widget govde;
        if (_yukleniyor) {
          govde = const Center(child: CircularProgressIndicator());
        } else if (_hata != null && l == null) {
          govde = _bos('Liste alınamadı', _hata!, Icons.cloud_off_rounded, yenile: true);
        } else if (l == null || l.siparisler.isEmpty) {
          govde = _bos(
            _ara.text.trim().isNotEmpty ? 'Aramaya uyan sipariş yok' : 'Bu sekmede sipariş yok',
            'Pasta, börek tepsisi gibi ileri tarihli siparişleri “Yeni özel sipariş” ile kaydedin; teslim günü burada ve hızlı satışta görünür.',
            Icons.cake_outlined,
          );
        } else {
          final sutun = (k.maxWidth / 400).floor().clamp(1, 4);
          final kartlar = [for (final s in l.siparisler) OsKart(s: s, durumAd: l.durumlar[s.durum], eylemler: _eylemler(s, yazabilir))];
          govde = RefreshIndicator(
            onRefresh: _yukle,
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(yatay, 12, yatay, 24),
              itemCount: (kartlar.length / sutun).ceil(),
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (var j = 0; j < sutun; j++) ...[
                      if (j > 0) const SizedBox(width: 12),
                      Expanded(child: i * sutun + j < kartlar.length ? kartlar[i * sutun + j] : const SizedBox.shrink()),
                    ],
                  ]),
                ),
              ),
            ),
          );
        }
        return ColoredBox(
          color: Renk.zemin,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [bas, Expanded(child: govde)]),
        );
      });

  Widget _bos(String baslik, String metin, IconData ikon, {bool yenile = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(ikon, size: 40, color: Renk.soluk),
            const SizedBox(height: 10),
            Text(baslik, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.yazi)),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(metin, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Renk.soluk)),
            ),
            if (yenile) ...[const SizedBox(height: 12), OutlinedButton(onPressed: _yukle, child: const Text('Yeniden dene'))],
          ]),
        ),
      );
}
